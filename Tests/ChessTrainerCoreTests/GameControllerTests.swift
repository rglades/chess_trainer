import ChessKit
import ChessTrainerCore
import XCTest

private actor MockEngine: ChessEngineProtocol {
    var analyzeCallCount = 0

    func start() async throws {}
    func stop() async {}

    func bestMove(fen: String, difficulty: DifficultyConfig) async throws -> EngineAnalysis {
        EngineAnalysis(
            fen: fen,
            bestMoveUCI: "e7e5",
            bestMoveSAN: "e5",
            evaluation: .centipawns(0),
            principalVariationUCI: ["e7e5"],
            principalVariationSAN: ["e5"],
            depth: 10
        )
    }

    func analyze(fen: String, depth: Int, moveTimeMs: Int) async throws -> EngineAnalysis {
        analyzeCallCount += 1
        return EngineAnalysis(
            fen: fen,
            bestMoveUCI: "g1f3",
            bestMoveSAN: "Nf3",
            evaluation: .centipawns(35),
            principalVariationUCI: ["g1f3", "b8c6"],
            principalVariationSAN: ["Nf3", "Nc6"],
            depth: depth
        )
    }

    func evaluateVariation(fen: String, moveSAN: String, depth: Int) async throws -> VariationEvaluation {
        VariationEvaluation(
            candidateMoveSAN: moveSAN,
            evaluation: .centipawns(20),
            opponentBestReplySAN: "e5",
            continuationSAN: ["e5"],
            depth: depth
        )
    }
}

private final class MockHintService: HintExplaining, @unchecked Sendable {
    let isModelAvailable: Bool

    init(isModelAvailable: Bool = true) {
        self.isModelAvailable = isModelAvailable
    }

    func generateHint(context: GroundedHintContext) async throws -> GraduatedHint {
        GraduatedHint(
            level: context.level,
            text: "Mock hint level \(context.level.rawValue)",
            engineEvalDisplay: context.analysis.evaluation.displayString(for: context.sideToMove),
            bestMoveSAN: context.level == .reveal ? context.analysis.bestMoveSAN : nil,
            wasOverriddenByGuard: false,
            openingName: context.features.opening?.displayTitle
        )
    }
}

@MainActor
final class GameControllerTests: XCTestCase {
    func testPlayerMoveAndUndo() async throws {
        let engine = MockEngine()
        let controller = GameController(engine: engine, hintService: MockHintService(), openingBook: OpeningBook.shared)

        controller.tapSquare(.e2)
        XCTAssertEqual(controller.selectedSquare, .e2)
        XCTAssertTrue(controller.legalDestinations.contains(.e4))

        controller.tapSquare(.e4)
        try await Task.sleep(for: .milliseconds(50))

        XCTAssertEqual(controller.sanHistory, ["e4", "e5"])
        XCTAssertEqual(controller.currentOpening?.eco, "C20")

        controller.undoMove()
        XCTAssertTrue(controller.sanHistory.isEmpty)
        XCTAssertTrue(controller.isPlayerTurn)
    }

    func testGraduatedHintsProgression() async throws {
        let suiteName = "testGraduatedHintsProgression-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let engine = MockEngine()
        let controller = GameController(
            engine: engine,
            hintService: MockHintService(isModelAvailable: true),
            coachingPreferences: CoachingPreferences(),
            defaults: defaults
        )

        XCTAssertTrue(controller.isHintAvailable)
        XCTAssertNil(controller.currentHintLevel)

        await controller.requestNextHint()
        XCTAssertEqual(controller.currentHintLevel, .idea)
        XCTAssertNil(controller.currentHint?.bestMoveSAN)

        await controller.requestNextHint()
        XCTAssertEqual(controller.currentHintLevel, .reveal)
        XCTAssertEqual(controller.currentHint?.bestMoveSAN, "Nf3")
        XCTAssertFalse(controller.hasMoreHints)

        // 1 depth-14 hint analysis + 1 depth-8 opponent threat probe reused across L1 -> L2.
        let calls = await engine.analyzeCallCount
        XCTAssertEqual(calls, 2)
    }

    func testUnavailableModelHidesHintButton() {
        let controller = GameController(engine: MockEngine(), hintService: MockHintService(isModelAvailable: false))
        XCTAssertFalse(controller.isHintAvailable)
    }

    func testLegalMovesUCIAndResignClearsSelectionState() {
        let controller = GameController(engine: MockEngine(), hintService: MockHintService())
        let moves = controller.legalMovesUCI
        XCTAssertEqual(moves.count, 20)
        XCTAssertTrue(moves.contains("e2e4"))

        controller.tapSquare(.e2)
        XCTAssertEqual(controller.selectedSquare, .e2)
        XCTAssertFalse(controller.legalDestinations.isEmpty)

        controller.resign()
        XCTAssertTrue(controller.isGameOver)
        XCTAssertTrue(controller.isResigned)
        XCTAssertNil(controller.selectedSquare)
        XCTAssertTrue(controller.legalDestinations.isEmpty)
        XCTAssertNil(controller.pendingPromotion)
        XCTAssertTrue(controller.legalMovesUCI.isEmpty)
    }

    func testCoachingPreferencesPersistenceAndLevelSkipping() {
        let suiteName = "CoachingPreferencesTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs = CoachingPreferences(
            hintsEnabled: true,
            level1Enabled: false,
            level2Enabled: true,
            showBoardOverlays: false
        )
        prefs.save(to: defaults)

        let loaded = CoachingPreferences.load(from: defaults)
        XCTAssertEqual(loaded, prefs)
        XCTAssertEqual(loaded.enabledHintLevels, [.reveal])
        XCTAssertEqual(loaded.nextEnabledLevel(after: nil), .reveal)
        XCTAssertNil(loaded.nextEnabledLevel(after: .reveal))

        // Verify legacy JSON with level3Enabled migrates cleanly.
        let legacyJSON = #"{"hintsEnabled":true,"level1Enabled":false,"level2Enabled":true,"level3Enabled":true,"showBoardOverlays":true,"zenMode":false}"#.data(using: .utf8)!
        let migrated = try! JSONDecoder().decode(CoachingPreferences.self, from: legacyJSON)
        XCTAssertEqual(migrated.enabledHintLevels, [.idea, .reveal])

        let disabled = CoachingPreferences(hintsEnabled: false)
        XCTAssertTrue(disabled.enabledHintLevels.isEmpty)
        XCTAssertNil(disabled.nextEnabledLevel(after: nil))
    }

    func testMoveHistoryReviewAndPerPlySavedHints() async throws {
        let controller = GameController(
            engine: MockEngine(),
            hintService: MockHintService(isModelAvailable: true),
            openingBook: OpeningBook.shared,
            coachingPreferences: CoachingPreferences()
        )

        // Play 1. e4 (engine replies 1... e5)
        controller.tapSquare(.e2)
        controller.tapSquare(.e4)
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertEqual(controller.sanHistory, ["e4", "e5"])

        // Request Level 1 hint at ply 2 (after 1... e5)
        await controller.requestNextHint()
        XCTAssertEqual(controller.currentHint?.level, .idea)
        XCTAssertEqual(controller.moveRecords[1].hasSavedHints, true)
        XCTAssertEqual(controller.moveRecords[0].hasSavedHints, false)

        // Review ply 1 (after 1. e4) — no hints were asked there, board is read-only
        controller.selectReviewPly(1)
        XCTAssertTrue(controller.isReviewingHistory)
        XCTAssertNil(controller.displayedHint)
        XCTAssertNotNil(controller.displayedPosition.piece(at: .e4))
        XCTAssertNil(controller.displayedPosition.piece(at: .e5))

        // Tapping squares during review must not mutate the board
        controller.tapSquare(.d2)
        XCTAssertNil(controller.selectedSquare)

        // Review ply 2 — saved hint appears (Wait: ply 2 == snapshots.count, so selectReviewPly(2) exits to live)
        controller.exitReviewMode()
        XCTAssertFalse(controller.isReviewingHistory)
        XCTAssertEqual(controller.displayedHint?.level, .idea)
    }

    func testZenModeHidesHintsAndOverlaysAndPreservesPreferences() async throws {
        let suiteName = "testZenMode-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let controller = GameController(
            engine: MockEngine(),
            hintService: MockHintService(isModelAvailable: true),
            openingBook: OpeningBook.shared,
            coachingPreferences: CoachingPreferences(
                hintsEnabled: true,
                level1Enabled: true,
                level2Enabled: false,
                showBoardOverlays: true,
                zenMode: false
            ),
            defaults: defaults
        )

        XCTAssertTrue(controller.shouldShowHintsUI)
        XCTAssertFalse(controller.isZenMode)

        await controller.requestNextHint()
        XCTAssertNotNil(controller.displayedHint)

        controller.toggleZenMode()
        XCTAssertTrue(controller.isZenMode)
        XCTAssertFalse(controller.shouldShowHintsUI)
        XCTAssertNil(controller.displayedHint)
        XCTAssertNil(controller.activeBoardOverlay)

        controller.toggleZenMode()
        XCTAssertFalse(controller.isZenMode)
        XCTAssertTrue(controller.shouldShowHintsUI)
        XCTAssertTrue(controller.coachingPreferences.hintsEnabled)
        XCTAssertFalse(controller.coachingPreferences.level2Enabled)
        XCTAssertTrue(controller.coachingPreferences.showBoardOverlays)
    }
}
