import ChessKit
import Foundation
import Observation

public struct MoveRecord: Identifiable, Sendable, Equatable {
    public let id: Int
    public let san: String
    public var evaluation: EngineEvaluation?
    public var hasSavedHints: Bool

    public init(id: Int, san: String, evaluation: EngineEvaluation? = nil, hasSavedHints: Bool = false) {
        self.id = id
        self.san = san
        self.evaluation = evaluation
        self.hasSavedHints = hasSavedHints
    }
}

@MainActor
@Observable
public final class GameController {
    private struct MoveSnapshot {
        let board: Board
        let san: String
        let from: Square
        let to: Square
        var evaluation: EngineEvaluation?
    }

    // MARK: - Dependencies

    private let engine: any ChessEngineProtocol
    private let hintService: any HintExplaining
    private var openingBook: OpeningBook?
    private let defaults: UserDefaults

    // MARK: - Board & Game State

    public private(set) var board: Board
    public private(set) var playerColor: Piece.Color = .white
    public var difficulty: DifficultyConfig
    public private(set) var appearance: AppearanceSettings
    public private(set) var coachingPreferences: CoachingPreferences
    public var isFlipped: Bool = false

    public private(set) var selectedSquare: Square?
    public private(set) var legalDestinations: Set<Square> = []
    public private(set) var pendingPromotion: (from: Square, to: Square, move: Move)?
    public private(set) var lastMove: (from: Square, to: Square)?

    public private(set) var sanHistory: [String] = []
    public private(set) var moveRecords: [MoveRecord] = []
    public private(set) var currentEvaluation: EngineEvaluation = .centipawns(0)
    public private(set) var currentOpening: OpeningMatch?
    public private(set) var statusMessage: String = "White to move"
    public private(set) var isGameOver: Bool = false
    public private(set) var isResigned: Bool = false
    public private(set) var isEngineThinking: Bool = false

    // MARK: - Hint State

    public private(set) var isHintAvailable: Bool
    public private(set) var currentHintLevel: HintLevel?
    public private(set) var currentHint: GraduatedHint?
    public private(set) var isGeneratingHint: Bool = false
    public private(set) var hintError: String?

    private let multiProviderHintService: MultiProviderHintService?
    private var snapshots: [MoveSnapshot] = []
    private var hintsByPly: [Int: [GraduatedHint]] = [:]
    public private(set) var reviewPlyIndex: Int?
    public private(set) var reviewSelectedHintLevel: HintLevel?
    private var stateGeneration = 0
    private var cachedAnalysisFEN: String?
    private var cachedAnalysis: EngineAnalysis?
    private var cachedFeatures: PositionFeatures?
    private var cachedOpponentThreat: OpponentThreat?
    private var cachedPlainEnglishPV: [String] = []
    private var cachedAlternativeComparison: AlternativeComparison?
    private var currentTurnHints: [GraduatedHint] = []
    private var engineTask: Task<Void, Never>?

    public init(
        engine: any ChessEngineProtocol = StockfishService(),
        hintService: (any HintExplaining)? = nil,
        openingBook: OpeningBook? = nil,
        difficulty: DifficultyConfig? = nil,
        appearance: AppearanceSettings? = nil,
        coachingPreferences: CoachingPreferences? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.engine = engine
        self.defaults = defaults
        let resolvedHintService = hintService ?? MultiProviderHintService(engine: engine, defaults: defaults)
        self.hintService = resolvedHintService
        self.multiProviderHintService = resolvedHintService as? MultiProviderHintService
        self.openingBook = openingBook
        self.difficulty = difficulty ?? DifficultyConfig.load(from: defaults)
        self.appearance = appearance ?? AppearanceSettings.load(from: defaults)
        self.coachingPreferences = coachingPreferences ?? CoachingPreferences.load(from: defaults)
        self.board = Board(position: .standard)
        self.isHintAvailable = resolvedHintService.isModelAvailable
        updateDerivedState()

        // Pre-warm Stockfish + NNUE weights in the background so Move 1 is instant.
        Task { [engine] in
            try? await engine.start()
        }

        if openingBook == nil {
            Task { [weak self] in
                let loaded = await Task.detached(priority: .utility) {
                    OpeningBook.shared
                }.value
                guard let self else { return }
                self.openingBook = loaded
                self.currentOpening = loaded.lookup(sanMoves: self.sanHistory)
            }
        }
    }

    public var currentPosition: Position {
        board.position
    }

    public var currentFEN: String {
        FENParser.convert(position: board.position)
    }

    public var isPlayerTurn: Bool {
        !isGameOver && board.position.sideToMove == playerColor
    }

    /// Legal moves for the side to move in `from+to` notation (e.g. `e2e4`).
    public var legalMovesUCI: [String] {
        guard !isGameOver else { return [] }
        let side = board.position.sideToMove
        var moves: [String] = []
        for piece in board.position.pieces where piece.color == side {
            for dest in board.legalMoves(forPieceAt: piece.square) {
                moves.append("\(piece.square.notation)\(dest.notation)")
            }
        }
        return moves
    }

    /// JSON-encoded truth & cohesion audit for the currently displayed hint (used by `-UITesting`).
    public var currentHintAuditJSON: String {
        guard let hint = currentHint,
              let analysis = cachedAnalysis,
              let features = cachedFeatures
        else { return "" }

        let prior = currentTurnHints.dropLast().map { $0 }
        let context = GroundedHintContext(
            analysis: analysis,
            features: features,
            sideToMove: board.position.sideToMove,
            level: hint.level,
            priorHints: prior
        )
        let report = HintAuditReport(
            factualViolations: EvaluationConflictGuard.auditFactualAccuracy(explanation: hint.text, context: context),
            cohesionViolations: EvaluationConflictGuard.auditCohesion(explanation: hint.text, context: context),
            wasOverriddenByGuard: hint.wasOverriddenByGuard,
            bestMoveSAN: analysis.bestMoveSAN
        )
        guard let data = try? JSONEncoder().encode(report),
              let json = String(data: data, encoding: .utf8)
        else { return "" }
        return json
    }

    public var canUndo: Bool {
        let minimumSnapshots = (playerColor == .black) ? 2 : 1
        return snapshots.count >= minimumSnapshots && !isEngineThinking
    }

    public var isReviewingHistory: Bool {
        reviewPlyIndex != nil
    }

    public var totalPlies: Int {
        snapshots.count
    }

    public var canStepReviewBackward: Bool {
        (reviewPlyIndex ?? snapshots.count) > 0
    }

    public var canStepReviewForward: Bool {
        guard let idx = reviewPlyIndex else { return false }
        return idx < snapshots.count
    }

    private static let startingBoard = Board(position: .standard)

    public var displayedBoard: Board {
        guard let ply = reviewPlyIndex else { return board }
        if ply <= 0 { return Self.startingBoard }
        let clamped = min(ply, snapshots.count)
        return snapshots[clamped - 1].board
    }

    public var displayedPosition: Position {
        displayedBoard.position
    }

    public var displayedLastMove: (from: Square, to: Square)? {
        guard let ply = reviewPlyIndex else { return lastMove }
        if ply <= 0 { return nil }
        let clamped = min(ply, snapshots.count)
        let snap = snapshots[clamped - 1]
        return (snap.from, snap.to)
    }

    public var displayedEvaluation: EngineEvaluation {
        guard let ply = reviewPlyIndex else { return currentEvaluation }
        if ply <= 0 { return .centipawns(0) }
        let clamped = min(ply, snapshots.count)
        return snapshots[clamped - 1].evaluation ?? .centipawns(0)
    }

    public var displayedOpening: OpeningMatch? {
        guard let ply = reviewPlyIndex else { return currentOpening }
        if ply <= 0 { return nil }
        return openingBook?.lookup(sanMoves: Array(sanHistory.prefix(ply)))
    }

    public var displayedHintsForActivePly: [GraduatedHint] {
        guard let ply = reviewPlyIndex else { return currentTurnHints }
        return hintsByPly[ply] ?? []
    }

    public var displayedHint: GraduatedHint? {
        guard !coachingPreferences.zenMode else { return nil }
        if isReviewingHistory {
            let saved = displayedHintsForActivePly
            if let level = reviewSelectedHintLevel,
               let match = saved.first(where: { $0.level == level })
            {
                return match
            }
            return saved.last
        }
        return currentHint
    }

    public var activeBoardOverlay: HintBoardOverlay? {
        guard !coachingPreferences.zenMode,
              coachingPreferences.showBoardOverlays,
              let hint = displayedHint,
              let overlay = hint.boardOverlay,
              !overlay.isEmpty
        else { return nil }
        return overlay
    }

    public var isZenMode: Bool {
        coachingPreferences.zenMode
    }

    public var shouldShowHintsUI: Bool {
        isHintAvailable && !coachingPreferences.enabledHintLevels.isEmpty
    }

    public var displayedFEN: String {
        FENParser.convert(position: displayedPosition)
    }

    public var nextHintButtonTitle: String {
        guard !coachingPreferences.enabledHintLevels.isEmpty else { return "Hints Off" }
        return coachingPreferences.nextEnabledLevel(after: currentHintLevel)?.buttonTitle ?? "All Hints Shown"
    }

    public var hasMoreHints: Bool {
        coachingPreferences.nextEnabledLevel(after: currentHintLevel) != nil
    }

    // MARK: - AI Provider Configuration

    public var aiProviderConfig: AIProviderConfig {
        multiProviderHintService?.config ?? AIProviderConfig()
    }

    public func updateAIProvider(_ config: AIProviderConfig) {
        guard let service = multiProviderHintService else { return }
        service.updateConfig(config)
        isHintAvailable = service.isModelAvailable
        clearHintState()
    }

    public func testAIProviderConnection(config: AIProviderConfig) async -> Result<String, Error> {
        guard let service = multiProviderHintService else {
            return .failure(RemoteLLMError.emptyResponse)
        }
        updateAIProvider(config)
        return await service.testConnection()
    }

    public func fetchLocalModels(baseURL: String) async throws -> [String] {
        guard let service = multiProviderHintService else { return [] }
        return try await service.fetchLocalModels(baseURL: baseURL)
    }

    // MARK: - Appearance & Difficulty Persistence

    public func updateAppearance(_ newAppearance: AppearanceSettings) {
        appearance = newAppearance
        newAppearance.save(to: defaults)
    }

    public func updateDifficulty(_ newDifficulty: DifficultyConfig) {
        difficulty = newDifficulty
        newDifficulty.save(to: defaults)
    }

    public func toggleZenMode() {
        var updated = coachingPreferences
        updated.zenMode.toggle()
        updateCoachingPreferences(updated)
    }

    public func updateCoachingPreferences(_ newPreferences: CoachingPreferences) {
        coachingPreferences = newPreferences
        newPreferences.save(to: defaults)
        if !newPreferences.hintsEnabled || newPreferences.zenMode {
            currentHint = nil
            currentHintLevel = nil
        } else if let active = currentHint, !newPreferences.isLevelEnabled(active.level) {
            currentHint = currentTurnHints.last(where: { newPreferences.isLevelEnabled($0.level) })
            currentHintLevel = currentHint?.level
        }
    }

    public func selectReviewPly(_ ply: Int?) {
        guard let ply else {
            exitReviewMode()
            return
        }
        if ply >= snapshots.count {
            exitReviewMode()
            return
        }
        let target = max(0, ply)
        reviewPlyIndex = target
        selectedSquare = nil
        legalDestinations = []
        reviewSelectedHintLevel = hintsByPly[target]?.last?.level
    }

    public func stepReview(delta: Int) {
        let current = reviewPlyIndex ?? snapshots.count
        selectReviewPly(current + delta)
    }

    public func selectReviewHintLevel(_ level: HintLevel) {
        if isReviewingHistory {
            reviewSelectedHintLevel = level
        } else if let match = currentTurnHints.first(where: { $0.level == level }) {
            currentHint = match
        }
    }

    public func exitReviewMode() {
        reviewPlyIndex = nil
        reviewSelectedHintLevel = nil
    }

    // MARK: - Game Actions

    public func startNewGame(colorChoice: PlayerColorChoice, difficulty: DifficultyConfig? = nil) {
        var updatedAppearance = appearance
        updatedAppearance.preferredColorChoice = colorChoice
        updateAppearance(updatedAppearance)

        if let difficulty {
            updateDifficulty(difficulty)
        }
        startNewGame(as: colorChoice.resolve(), difficulty: difficulty)
    }

    public func startNewGame(as color: Piece.Color? = nil, difficulty: DifficultyConfig? = nil) {
        engineTask?.cancel()
        engineTask = nil
        stateGeneration += 1

        if let color {
            playerColor = color
            isFlipped = (color == .black)
        }
        if let difficulty {
            updateDifficulty(difficulty)
        }

        board = Board(position: .standard)
        snapshots = []
        hintsByPly = [:]
        reviewPlyIndex = nil
        reviewSelectedHintLevel = nil
        sanHistory = []
        moveRecords = []
        currentEvaluation = .centipawns(0)
        selectedSquare = nil
        legalDestinations = []
        pendingPromotion = nil
        lastMove = nil
        isResigned = false
        isGameOver = false
        isEngineThinking = false
        clearHintState()
        updateDerivedState()

        if playerColor == .black {
            triggerEngineMove()
        }
    }

    public func flipBoard() {
        isFlipped.toggle()
    }

    public func resign() {
        guard !isGameOver else { return }
        engineTask?.cancel()
        engineTask = nil
        isEngineThinking = false
        selectedSquare = nil
        legalDestinations = []
        pendingPromotion = nil
        isResigned = true
        isGameOver = true
        let winner = playerColor == .white ? "Black" : "White"
        statusMessage = "\(playerColor) resigned · \(winner) wins"
    }

    public func undoMove() {
        guard canUndo else { return }
        engineTask?.cancel()
        engineTask = nil
        stateGeneration += 1
        exitReviewMode()
        clearHintState()
        selectedSquare = nil
        legalDestinations = []
        pendingPromotion = nil

        // Undo back until it's the player's turn (or start of game).
        snapshots.removeLast()
        if let last = snapshots.last, last.board.position.sideToMove != playerColor {
            snapshots.removeLast()
        }

        hintsByPly = hintsByPly.filter { $0.key <= snapshots.count }

        if let previous = snapshots.last {
            board = previous.board
            lastMove = (previous.from, previous.to)
        } else {
            board = Board(position: .standard)
            lastMove = nil
        }

        syncMoveRecords()
        currentEvaluation = snapshots.last?.evaluation ?? .centipawns(0)
        isResigned = false
        isGameOver = false
        updateDerivedState()
    }

    public func tapSquare(_ square: Square) {
        guard !isReviewingHistory, isPlayerTurn, !isEngineThinking, pendingPromotion == nil else { return }

        if let selected = selectedSquare {
            if selected == square {
                selectedSquare = nil
                legalDestinations = []
                return
            }

            if legalDestinations.contains(square) {
                performPlayerMove(from: selected, to: square)
                return
            }
        }

        // Select a friendly piece.
        if let piece = board.position.piece(at: square), piece.color == playerColor {
            selectedSquare = square
            legalDestinations = Set(board.legalMoves(forPieceAt: square))
        } else {
            selectedSquare = nil
            legalDestinations = []
        }
    }

    public func completePromotion(with kind: Piece.Kind) {
        guard let pending = pendingPromotion else { return }
        let completedMove = board.completePromotion(of: pending.move, to: kind)
        pendingPromotion = nil
        finalizePlayerMove(completedMove, from: pending.from, to: pending.to)
    }

    public func cancelPromotion() {
        guard pendingPromotion != nil else { return }
        pendingPromotion = nil
        // Restore board from last snapshot.
        if let previous = snapshots.last {
            board = previous.board
        } else {
            board = Board(position: .standard)
        }
        selectedSquare = nil
        legalDestinations = []
    }

    // MARK: - Graduated Hints

    public func requestNextHint() async {
        guard !isReviewingHistory, shouldShowHintsUI, !isGameOver, !isGeneratingHint else { return }

        guard let targetLevel = coachingPreferences.nextEnabledLevel(after: currentHintLevel) else { return }

        isGeneratingHint = true
        hintError = nil
        defer { isGeneratingHint = false }

        do {
            let expectedGeneration = stateGeneration
            let positionSnapshot = board.position
            let fen = FENParser.convert(position: positionSnapshot)
            let livePly = snapshots.count
            let openingSnapshot = currentOpening
            let analysis: EngineAnalysis
            let features: PositionFeatures
            let opponentThreat: OpponentThreat?
            let plainEnglishPV: [String]
            let alternativeComparison: AlternativeComparison?

            if cachedAnalysisFEN == fen, let cachedA = cachedAnalysis, let cachedF = cachedFeatures {
                analysis = cachedA
                features = cachedF
                opponentThreat = cachedOpponentThreat
                plainEnglishPV = cachedPlainEnglishPV
                alternativeComparison = cachedAlternativeComparison
            } else {
                analysis = try await engine.analyzeMultiPV(fen: fen, depth: 14, moveTimeMs: 800, multiPV: 3)
                guard stateGeneration == expectedGeneration, !isReviewingHistory, shouldShowHintsUI else { return }

                features = FeatureExtractor.extract(
                    position: positionSnapshot,
                    recommendedMoveSAN: analysis.bestMoveSAN,
                    opening: openingSnapshot,
                    candidateLines: analysis.candidateLines
                )
                opponentThreat = await probeOpponentThreat(for: positionSnapshot, baselineEval: analysis.evaluation)
                guard stateGeneration == expectedGeneration, !isReviewingHistory, shouldShowHintsUI else { return }

                plainEnglishPV = FeatureExtractor.describePrincipalVariation(
                    fen: fen,
                    pvUCI: analysis.principalVariationUCI
                )
                if features.move2DDelta?.isDefensiveRetreat == true {
                    alternativeComparison = await probeAlternativeComparison(
                        for: positionSnapshot,
                        bestMoveSAN: analysis.bestMoveSAN,
                        bestEval: analysis.evaluation
                    ) ?? Self.multiPVAlternativeComparison(from: analysis, sideToMove: positionSnapshot.sideToMove)
                    guard stateGeneration == expectedGeneration, !isReviewingHistory, shouldShowHintsUI else { return }
                } else {
                    alternativeComparison = Self.multiPVAlternativeComparison(from: analysis, sideToMove: positionSnapshot.sideToMove)
                }
                cachedAnalysisFEN = fen
                cachedAnalysis = analysis
                cachedFeatures = features
                cachedOpponentThreat = opponentThreat
                cachedPlainEnglishPV = plainEnglishPV
                cachedAlternativeComparison = alternativeComparison
            }

            let context = GroundedHintContext(
                analysis: analysis,
                features: features,
                sideToMove: positionSnapshot.sideToMove,
                level: targetLevel,
                priorHints: currentTurnHints,
                opponentThreat: opponentThreat,
                plainEnglishPV: plainEnglishPV,
                alternativeComparison: alternativeComparison
            )
            let hint = try await hintService.generateHint(context: context)
            guard stateGeneration == expectedGeneration, !isReviewingHistory, shouldShowHintsUI else { return }

            currentTurnHints.append(hint)
            hintsByPly[livePly, default: []].append(hint)
            syncMoveRecords()
            currentHintLevel = targetLevel
            currentHint = hint
        } catch {
            hintError = error.localizedDescription
        }
    }

    // MARK: - External AI Coach Prompt

    public func buildExternalCoachPrompt(question: String? = nil) async -> String {
        let pos = displayedPosition
        let fen = displayedFEN
        let opening = displayedOpening
        let historySlice = isReviewingHistory
            ? Array(sanHistory.prefix(reviewPlyIndex ?? 0))
            : sanHistory

        do {
            let analysis: EngineAnalysis
            let features: PositionFeatures
            let opponentThreat: OpponentThreat?
            let plainEnglishPV: [String]

            if cachedAnalysisFEN == fen, let cachedA = cachedAnalysis, let cachedF = cachedFeatures {
                analysis = cachedA
                features = cachedF
                opponentThreat = cachedOpponentThreat
                plainEnglishPV = cachedPlainEnglishPV
            } else {
                analysis = try await engine.analyzeMultiPV(fen: fen, depth: 12, moveTimeMs: 600, multiPV: 3)
                features = FeatureExtractor.extract(
                    position: pos,
                    recommendedMoveSAN: analysis.bestMoveSAN,
                    opening: opening,
                    candidateLines: analysis.candidateLines
                )
                opponentThreat = await probeOpponentThreat(for: pos, baselineEval: analysis.evaluation)
                plainEnglishPV = FeatureExtractor.describePrincipalVariation(
                    fen: fen,
                    pvUCI: analysis.principalVariationUCI
                )
            }

            return HintPromptBuilder.buildExternalAICoachPrompt(
                fen: fen,
                sanHistory: historySlice,
                sideToMove: pos.sideToMove,
                analysis: analysis,
                features: features,
                opponentThreat: opponentThreat,
                plainEnglishPV: plainEnglishPV,
                question: question
            )
        } catch {
            var fallback = "Act as my chess coach for this position.\nPosition (FEN): \(fen)"
            if !historySlice.isEmpty {
                fallback += "\nMoves (SAN): \(historySlice.joined(separator: " "))"
            }
            if let q = question?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty {
                fallback += "\nMy question: \(q)"
            }
            return fallback
        }
    }

    private func probeOpponentThreat(for position: Position, baselineEval: EngineEvaluation) async -> OpponentThreat? {
        let probeBoard = Board(position: position)
        switch probeBoard.state {
        case .check, .checkmate:
            return nil
        default:
            break
        }
        let parts = FENParser.convert(position: position).split(separator: " ").map(String.init)
        guard parts.count >= 4 else { return nil }
        var nullParts = parts
        nullParts[1] = (parts[1] == "w") ? "b" : "w"
        nullParts[3] = "-"
        let nullFEN = nullParts.joined(separator: " ")
        guard let nullPos = Position(fen: nullFEN) else { return nil }

        guard let threatAnalysis = try? await engine.analyze(fen: nullFEN, depth: 8, moveTimeMs: 120),
              let parsed = EngineLANParser.parse(move: threatAnalysis.bestMoveUCI, for: nullPos.sideToMove, in: nullPos),
              let attacker = nullPos.piece(at: parsed.start)
        else {
            return nil
        }

        let captured = nullPos.piece(at: parsed.end)
        var testBoard = Board(position: nullPos)
        guard var executed = testBoard.move(pieceAt: parsed.start, to: parsed.end) else { return nil }
        if case .promotion = testBoard.state, let promoted = parsed.promotedPiece {
            executed = testBoard.completePromotion(of: executed, to: promoted.kind)
        }
        let givesCheck: Bool = switch testBoard.state {
        case .check, .checkmate: true
        default: false
        }

        let side = position.sideToMove
        let baseCP = baselineEval.centipawnEquivalent(for: side)
        let threatCP = threatAnalysis.evaluation.centipawnEquivalent(for: side)
        let bigSwing = (baseCP - threatCP) >= 150

        guard captured != nil || givesCheck || bigSwing else { return nil }

        let attackerKind = attacker.kind.description.lowercased()
        let enemyLabel = nullPos.sideToMove == .white ? "White" : "Black"
        let desc: String
        if let cap = captured {
            desc = "\(enemyLabel) threatens \(executed.san) (\(attackerKind) on \(parsed.start.notation) captures \(cap.kind.description.lowercased()) on \(parsed.end.notation))"
        } else if givesCheck {
            desc = "\(enemyLabel) threatens \(executed.san) (\(attackerKind) on \(parsed.start.notation) to \(parsed.end.notation) with check)"
        } else {
            desc = "\(enemyLabel) threatens \(executed.san) (\(attackerKind) on \(parsed.start.notation) to \(parsed.end.notation))"
        }
        return OpponentThreat(
            san: executed.san,
            fromSquare: parsed.start.notation,
            toSquare: parsed.end.notation,
            description: desc
        )
    }

    private func probeAlternativeComparison(
        for position: Position,
        bestMoveSAN: String,
        bestEval: EngineEvaluation
    ) async -> AlternativeComparison? {
        guard let bestMove = Move(san: bestMoveSAN, position: position) else { return nil }
        let side = position.sideToMove
        let fen = FENParser.convert(position: position)
        let scratch = Board(position: position)
        let legalDests = scratch.legalMoves(forPieceAt: bestMove.start)
            .filter { $0 != bestMove.end && position.piece(at: $0) == nil }
            .sorted { lhs, rhs in
                // Prefer forward/active squares as the most natural "tempting" alternative (e.g. Bg3 over Ba1).
                let lScore = side == .white ? lhs.rank.value : (9 - lhs.rank.value)
                let rScore = side == .white ? rhs.rank.value : (9 - rhs.rank.value)
                if lScore != rScore { return lScore > rScore }
                return lhs.file.number > rhs.file.number
            }

        for altDest in legalDests.prefix(2) {
            var altBoard = Board(position: position)
            guard let altMove = altBoard.move(pieceAt: bestMove.start, to: altDest) else { continue }
            guard let variation = try? await engine.evaluateVariation(fen: fen, moveSAN: altMove.san, depth: 8) else {
                continue
            }
            let bestCP = bestEval.centipawnEquivalent(for: side)
            let altCP = variation.evaluation.centipawnEquivalent(for: side)
            let dropCP = bestCP - altCP
            if dropCP >= 40 {
                let summary = if let reply = variation.opponentBestReplySAN {
                    "Tempting alternative \(altMove.san) is weaker because the opponent can reply \(reply)"
                } else {
                    "Tempting alternative \(altMove.san) leaves you worse"
                }
                return AlternativeComparison(
                    alternativeSAN: altMove.san,
                    opponentReplySAN: variation.opponentBestReplySAN,
                    evalDropCP: dropCP,
                    summary: summary
                )
            }
        }
        return nil
    }

    // MARK: - Private Move & Engine Execution

    private func performPlayerMove(from start: Square, to end: Square) {
        guard let move = board.move(pieceAt: start, to: end) else {
            selectedSquare = nil
            legalDestinations = []
            return
        }

        selectedSquare = nil
        legalDestinations = []

        if case .promotion = board.state {
            pendingPromotion = (start, end, move)
            return
        }

        finalizePlayerMove(move, from: start, to: end)
    }

    private func finalizePlayerMove(_ move: Move, from start: Square, to end: Square) {
        stateGeneration += 1
        snapshots.append(MoveSnapshot(board: board, san: move.san, from: start, to: end, evaluation: nil))
        syncMoveRecords()
        lastMove = (start, end)
        clearHintState()
        updateDerivedState()

        if !isGameOver {
            triggerEngineMove()
        }
    }

    private func triggerEngineMove() {
        engineTask?.cancel()
        let fen = currentFEN
        let activeDifficulty = difficulty
        let playerSnapshotIndex = snapshots.count - 1
        let expectedGen = stateGeneration
        isEngineThinking = true

        engineTask = Task { [weak self] in
            guard let self else { return }
            do {
                let analysis = try await engine.bestMove(fen: fen, difficulty: activeDifficulty)
                guard !Task.isCancelled, self.stateGeneration == expectedGen else { return }

                // Record evaluation of the player's move (from the position right after it).
                if playerSnapshotIndex >= 0, playerSnapshotIndex < self.snapshots.count {
                    self.snapshots[playerSnapshotIndex].evaluation = analysis.evaluation
                    self.currentEvaluation = analysis.evaluation
                    self.syncMoveRecords()
                }
                self.applyEngineMove(analysis)

                // Evaluate the resulting position after the opponent's move so every move has an eval.
                let afterOpponentFEN = self.currentFEN
                let postEvalGen = self.stateGeneration
                let opponentSnapshotIndex = self.snapshots.count - 1
                if !self.isGameOver {
                    let postEvalAnalysis = try await engine.analyze(fen: afterOpponentFEN, depth: 10, moveTimeMs: 200)
                    guard !Task.isCancelled,
                          self.stateGeneration == postEvalGen,
                          self.currentFEN == afterOpponentFEN,
                          opponentSnapshotIndex >= 0,
                          opponentSnapshotIndex < self.snapshots.count
                    else {
                        return
                    }
                    self.snapshots[opponentSnapshotIndex].evaluation = postEvalAnalysis.evaluation
                    self.currentEvaluation = postEvalAnalysis.evaluation
                    self.syncMoveRecords()
                }
            } catch is CancellationError {
                self.isEngineThinking = false
            } catch {
                guard !Task.isCancelled, self.stateGeneration == expectedGen else { return }
                self.isEngineThinking = false
                self.statusMessage = "Engine error: \(error.localizedDescription)"
            }
        }
    }

    private func applyEngineMove(_ analysis: EngineAnalysis) {
        isEngineThinking = false
        guard !isGameOver else { return }

        guard let parsed = EngineLANParser.parse(
            move: analysis.bestMoveUCI,
            for: board.position.sideToMove,
            in: board.position
        ),
        var executed = board.move(pieceAt: parsed.start, to: parsed.end)
        else {
            statusMessage = "Engine returned invalid move: \(analysis.bestMoveUCI)"
            return
        }

        if case .promotion = board.state, let promoted = parsed.promotedPiece {
            executed = board.completePromotion(of: executed, to: promoted.kind)
        }

        stateGeneration += 1
        snapshots.append(MoveSnapshot(board: board, san: executed.san, from: parsed.start, to: parsed.end, evaluation: nil))
        syncMoveRecords()
        lastMove = (parsed.start, parsed.end)
        clearHintState()
        updateDerivedState()
    }

    private func syncMoveRecords() {
        sanHistory = snapshots.map(\.san)
        moveRecords = snapshots.enumerated().map { idx, snap in
            let hasHints = !(hintsByPly[idx + 1]?.isEmpty ?? true)
            return MoveRecord(id: idx, san: snap.san, evaluation: snap.evaluation, hasSavedHints: hasHints)
        }
    }

    private func clearHintState() {
        currentHintLevel = nil
        currentHint = nil
        hintError = nil
        cachedAnalysisFEN = nil
        cachedAnalysis = nil
        cachedFeatures = nil
        cachedOpponentThreat = nil
        cachedPlainEnglishPV = []
        cachedAlternativeComparison = nil
        currentTurnHints = []
    }

    private func updateDerivedState() {
        currentOpening = openingBook?.lookup(sanMoves: sanHistory)

        switch board.state {
        case .active:
            isGameOver = false
            statusMessage = "\(board.position.sideToMove) to move"
        case let .check(color):
            isGameOver = false
            statusMessage = "\(color) is in check"
        case let .checkmate(color):
            isGameOver = true
            let winner = color.opposite
            statusMessage = "Checkmate · \(winner) wins"
        case let .draw(reason):
            isGameOver = true
            statusMessage = "Draw (\(reason.rawValue))"
        case .promotion:
            isGameOver = false
            statusMessage = "Choose promotion piece"
        }
    }

    private static func multiPVAlternativeComparison(
        from analysis: EngineAnalysis,
        sideToMove: Piece.Color
    ) -> AlternativeComparison? {
        guard analysis.candidateLines.count >= 2 else { return nil }
        let best = analysis.candidateLines[0]
        let second = analysis.candidateLines[1]
        guard second.firstMoveSAN != best.firstMoveSAN else { return nil }

        let bestCP = best.evaluation.centipawnEquivalent(for: sideToMove)
        let secondCP = second.evaluation.centipawnEquivalent(for: sideToMove)
        let drop = bestCP - secondCP
        guard drop >= 60 else { return nil }

        let replySAN = second.pvSAN.count >= 2 ? second.pvSAN[1] : nil
        let summary: String
        if let replySAN {
            summary = "Playing \(second.firstMoveSAN) instead is noticeably weaker because the opponent can reply \(replySAN)"
        } else {
            summary = "Playing \(second.firstMoveSAN) instead gives up a clear edge compared to \(best.firstMoveSAN)"
        }
        return AlternativeComparison(
            alternativeSAN: second.firstMoveSAN,
            opponentReplySAN: replySAN,
            evalDropCP: drop,
            summary: summary
        )
    }
}
