import ChessKit
import ChessTrainerCore
import Foundation

private struct TestFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: @autoclosure () -> Bool, _ message: String, file: String = #fileID, line: Int = #line) throws {
    if !condition() {
        throw TestFailure(description: "\(file):\(line): \(message)")
    }
}

private func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String = "", file: String = #fileID, line: Int = #line) throws {
    if actual != expected {
        throw TestFailure(description: "\(file):\(line): Expected \(expected), got \(actual). \(message)")
    }
}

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

private func logLine(_ text: String) {
    FileHandle.standardError.write(Data((text + "\n").utf8))
}

@main
struct TestRunner {
    static func main() async {
        signal(SIGPIPE, SIG_IGN)
        if CommandLine.arguments.contains("--benchmark") {
            let code = await HintBenchmark.run(quick: false)
            exit(code)
        }
        if CommandLine.arguments.contains("--benchmark-quick") {
            let code = await HintBenchmark.run(quick: true)
            exit(code)
        }
        var passed = 0
        var failed = 0

        func run(_ name: String, _ block: () async throws -> Void) async {
            do {
                try await block()
                logLine("PASS  \(name)")
                passed += 1
            } catch {
                logLine("FAIL  \(name): \(error)")
                failed += 1
            }
        }

        // 1. OpeningBook
        await run("OpeningBook.italianGameMatch") {
            let book = OpeningBook.shared
            try expect(book.entryCount > 1000, "Expected >1000 openings, got \(book.entryCount)")
            let match = book.lookup(sanMoves: ["e4", "e5", "Nf3", "Nc6", "Bc4"])
            try expectEqual(match?.eco, "C50")
            try expect(match?.name.contains("Italian") == true, "Expected Italian Game")
        }

        await run("OpeningBook.sicilianAndPrefixFallback") {
            let sicilian = OpeningBook.shared.lookup(sanMoves: ["e4", "c5"])
            try expectEqual(sicilian?.eco, "B20")
            let qgd = OpeningBook.shared.lookup(sanMoves: ["d4", "d5", "c4", "e6", "Nc3", "Nf6", "a3", "h6"])
            try expect(qgd?.eco.hasPrefix("D") == true, "Expected D-series ECO")
            try expect((qgd?.plyCount ?? 99) <= 6, "Expected prefix <= 6 plies")
        }

        // 2. FeatureExtractor
        await run("FeatureExtractor.materialAndPinAndHangingAndMateAndPawns") {
            let matPos = Position(fen: "4k3/8/8/8/8/8/8/R3K3 w - - 0 1")!
            let matFeat = FeatureExtractor.extract(position: matPos)
            try expectEqual(matFeat.materialBalanceWhite, 5)

            let pinPos = Position(fen: "8/3k4/2n5/1B6/8/8/8/4K3 w - - 0 1")!
            let pinFeat = FeatureExtractor.extract(position: pinPos)
            try expectEqual(pinFeat.pins.count, 1)
            try expectEqual(pinFeat.pins[0].pinnedPiece, "knight")
            try expectEqual(pinFeat.pins[0].isAbsolute, true)
            try expectEqual(pinFeat.pins[0].lineDirection, "diagonal")

            let hangPos = Position(fen: "4k3/8/8/4n3/8/8/8/4R1K1 w - - 0 1")!
            let hangFeat = FeatureExtractor.extract(position: hangPos, recommendedMoveSAN: "Rxe5+")
            try expect(hangFeat.hangingPieces.contains { $0.square == "e5" && $0.pieceName == "knight" }, "Expected hanging knight on e5")
            try expectEqual(hangFeat.recommendedMoveGivesCheck, true)

            let matePos = Position(fen: "r1bqkb1r/pppp1ppp/2n2n2/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR w KQkq - 4 4")!
            let mateFeat = FeatureExtractor.extract(position: matePos, recommendedMoveSAN: "Qxf7#")
            try expectEqual(mateFeat.recommendedMoveIsCheckmate, true)

            let pawnPos = Position(fen: "4k3/8/8/7P/8/2P5/2P5/4K3 w - - 0 1")!
            let pawnFeat = FeatureExtractor.extract(position: pawnPos)
            try expectEqual(pawnFeat.pawnStructure.whiteDoubledFiles, ["c"])
            try expect(pawnFeat.pawnStructure.whitePassed.contains("h5"), "Expected passed pawn h5")
        }

        // 3. EvaluationConflictGuard
        await run("EvaluationConflictGuard.overridesAndLeakGuard") {
            let pos = Position.standard
            let features = FeatureExtractor.extract(position: pos, recommendedMoveSAN: "Nf3")
            let negAnalysis = EngineAnalysis(
                fen: FENParser.convert(position: pos),
                bestMoveUCI: "g1f3",
                bestMoveSAN: "Nf3",
                evaluation: .centipawns(-150),
                principalVariationUCI: ["g1f3"],
                principalVariationSAN: ["Nf3"],
                depth: 12
            )
            let negCtx = GroundedHintContext(analysis: negAnalysis, features: features, sideToMove: .white, level: .reveal)
            let negRes = EvaluationConflictGuard.validate(explanation: "Nf3 is a winning move.", context: negCtx)
            try expectEqual(negRes.wasOverriddenByGuard, true)
            try expect(negRes.text.contains("-1.50"), "Expected -1.50 in override text")

            let posAnalysis = EngineAnalysis(
                fen: FENParser.convert(position: pos),
                bestMoveUCI: "g1f3",
                bestMoveSAN: "Nf3",
                evaluation: .centipawns(250),
                principalVariationUCI: ["g1f3"],
                principalVariationSAN: ["Nf3"],
                depth: 12
            )
            let posCtx = GroundedHintContext(analysis: posAnalysis, features: features, sideToMove: .white, level: .reveal)
            let posRes = EvaluationConflictGuard.validate(explanation: "Nf3 is a blunder.", context: posCtx)
            try expectEqual(posRes.wasOverriddenByGuard, true)

            let okRes = EvaluationConflictGuard.validate(explanation: "Nf3 develops the knight.", context: posCtx)
            try expectEqual(okRes.wasOverriddenByGuard, false)

            let nudgeCtx = GroundedHintContext(analysis: posAnalysis, features: features, sideToMove: .white, level: .nudge)
            let leakRes = EvaluationConflictGuard.validate(explanation: "Play Nf3 now.", context: nudgeCtx)
            try expectEqual(leakRes.wasOverriddenByGuard, true)
            try expectEqual(leakRes.bestMoveSAN, nil)
        }

        // 4. HintPromptBuilder
        await run("HintPromptBuilder.groundedPrompts") {
            let fen = "r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 3 3"
            let pos = Position(fen: fen)!
            let opening = OpeningBook.shared.lookup(sanMoves: ["e4", "e5", "Nf3", "Nc6", "Bc4"])
            let features = FeatureExtractor.extract(position: pos, recommendedMoveSAN: "Bc5", opening: opening)
            let analysis = EngineAnalysis(
                fen: fen,
                bestMoveUCI: "f8c5",
                bestMoveSAN: "Bc5",
                evaluation: .centipawns(25),
                principalVariationUCI: ["f8c5", "c2c3"],
                principalVariationSAN: ["Bc5", "c3"],
                depth: 14
            )
            let prompt = HintPromptBuilder.buildPrompt(
                for: GroundedHintContext(analysis: analysis, features: features, sideToMove: .black, level: .nudge)
            )
            try expect(prompt.contains("C50 Italian Game"), "Expected Italian Game in prompt")
            try expect(prompt.contains("Avoid revealing the move Bc5"), "Expected nudge constraint")
        }

        // 4b. Live FoundationModelsHintService (if Apple Intelligence is available)
        await run("FoundationModelsHintService.liveHintGeneration") {
            let service = StockfishService()
            let hintService = FoundationModelsHintService(engine: service)
            guard hintService.isModelAvailable else {
                logLine("SKIP  FoundationModelsHintService (model unavailable)")
                return
            }

            let fen = FENParser.convert(position: .standard)
            let analysis = try await service.analyze(fen: fen, depth: 8, moveTimeMs: 400)
            let features = FeatureExtractor.extract(position: .standard, recommendedMoveSAN: analysis.bestMoveSAN)

            let nudge = try await hintService.generateHint(
                context: GroundedHintContext(analysis: analysis, features: features, sideToMove: .white, level: .nudge)
            )
            try expect(!nudge.text.isEmpty, "Expected non-empty Level 1 hint")
            logLine("  [LLM L1]: \(nudge.text)")

            let idea = try await hintService.generateHint(
                context: GroundedHintContext(analysis: analysis, features: features, sideToMove: .white, level: .idea)
            )
            try expect(!idea.text.isEmpty, "Expected non-empty Level 2 hint")
            logLine("  [LLM L2]: \(idea.text)")

            let reveal = try await hintService.generateHint(
                context: GroundedHintContext(analysis: analysis, features: features, sideToMove: .white, level: .reveal)
            )
            try expect(!reveal.text.isEmpty, "Expected non-empty Level 3 hint")
            logLine("  [LLM L3]: \(reveal.text)")

            // Audit 3 more diverse positions (Pin, Hanging Piece, Losing Position)
            let scenarios: [(name: String, fen: String, side: Piece.Color)] = [
                ("Diagonal Pin", "8/3k4/2n5/1B6/8/8/4P3/4K3 w - - 0 1", .white),
                ("Hanging Knight", "4k3/8/8/4n3/8/8/8/4R1K1 w - - 0 1", .white),
                ("Losing Defensive Position", "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNB1KBNR w KQkq - 0 1", .white)
            ]
            for scenario in scenarios {
                let pos = Position(fen: scenario.fen)!
                let scAnalysis = try await service.analyze(fen: scenario.fen, depth: 8, moveTimeMs: 300)
                let scFeatures = FeatureExtractor.extract(position: pos, recommendedMoveSAN: scAnalysis.bestMoveSAN)
                let l1 = try await hintService.generateHint(
                    context: GroundedHintContext(analysis: scAnalysis, features: scFeatures, sideToMove: scenario.side, level: .nudge)
                )
                let l3 = try await hintService.generateHint(
                    context: GroundedHintContext(analysis: scAnalysis, features: scFeatures, sideToMove: scenario.side, level: .reveal)
                )
                logLine("  [\(scenario.name) | best=\(scAnalysis.bestMoveSAN) eval=\(scAnalysis.evaluation.displayString)]")
                logLine("    L1: \(l1.text)")
                logLine("    L3: \(l3.text)")
                try expect(!l1.text.lowercased().contains("the engine"), "L1 should not mention 'the engine'")
                try expect(!l3.text.lowercased().contains("the engine"), "L3 should not mention 'the engine'")
                try expect(!l3.text.lowercased().contains("great choice"), "L3 should not praise unplayed move")
                try expect(!l3.text.lowercased().contains("student"), "L3 should not call player 'student'")
            }

            // Audit progressive L1 -> L2 -> L3 cohesion & truthfulness on 1. d4 d5 2. c3 e6 (Bf4)
            let qpFen = "rnbqkbnr/ppp2ppp/4p3/3p4/3P4/2P5/PP2PPPP/RNBQKBNR w KQkq - 0 3"
            let qpPos = Position(fen: qpFen)!
            let qpOpening = OpeningBook.shared.lookup(sanMoves: ["d4", "d5", "c3", "e6"])
            let qpAnalysis = try await service.analyze(fen: qpFen, depth: 10, moveTimeMs: 350)
            let qpFeatures = FeatureExtractor.extract(position: qpPos, recommendedMoveSAN: qpAnalysis.bestMoveSAN, opening: qpOpening)

            let qpCtx1 = GroundedHintContext(analysis: qpAnalysis, features: qpFeatures, sideToMove: .white, level: .nudge, priorHints: [])
            let qpL1 = try await hintService.generateHint(context: qpCtx1)
            let qpCtx2 = GroundedHintContext(analysis: qpAnalysis, features: qpFeatures, sideToMove: .white, level: .idea, priorHints: [qpL1])
            let qpL2 = try await hintService.generateHint(context: qpCtx2)
            let qpCtx3 = GroundedHintContext(analysis: qpAnalysis, features: qpFeatures, sideToMove: .white, level: .reveal, priorHints: [qpL1, qpL2])
            let qpL3 = try await hintService.generateHint(context: qpCtx3)

            logLine("  [Queen's Pawn (1. d4 d5 2. c3 e6) | best=\(qpAnalysis.bestMoveSAN) eval=\(qpAnalysis.evaluation.displayString)]")
            logLine("    L1 (guard=\(qpL1.wasOverriddenByGuard)): \(qpL1.text)")
            logLine("    L2 (guard=\(qpL2.wasOverriddenByGuard)): \(qpL2.text)")
            logLine("    L3 (guard=\(qpL3.wasOverriddenByGuard)): \(qpL3.text)")
            try expect(EvaluationConflictGuard.auditFactualAccuracy(explanation: qpL1.text, context: qpCtx1).isEmpty, "QP L1 must be factually accurate")
            try expect(EvaluationConflictGuard.auditFactualAccuracy(explanation: qpL2.text, context: qpCtx2).isEmpty, "QP L2 must be factually accurate")
            try expect(EvaluationConflictGuard.auditFactualAccuracy(explanation: qpL3.text, context: qpCtx3).isEmpty, "QP L3 must be factually accurate")
            try expect(EvaluationConflictGuard.auditCohesion(explanation: qpL3.text, context: qpCtx3).isEmpty, "QP L3 must pass cohesion audit")

            // Real-game Coaching Brief scenarios (User screenshots + live 3-turn game):
            let controller = await MainActor.run {
                GameController(
                    engine: service,
                    hintService: hintService,
                    openingBook: OpeningBook.shared,
                    difficulty: DifficultyPreset.intermediate.config
                )
            }

            let scenarioPositions: [(name: String, fen: String, san: String)] = [
                ("Retreat Bg5->Bf4 (Ne4 attacks Bg5)", "rnbqkb1r/ppp1pppp/8/3p2B1/3Pn3/2P5/PP2PPPP/RN1QKBNR w KQkq - 0 5", "Bf4"),
                ("Retreat Bf4->Bc1 (g5 attacks Bf4)", "rnbqkb1r/ppp1pp1p/8/3p2p1/3PnB2/2P5/PP2PPPP/RN1QKBNR w KQkq - 0 6", "Bc1"),
                ("Discovered Pin Nf3->Ne5 (Bg2 pins d5->a8)", "rnbq1rk1/p3bppp/4pn1p/1ppp4/3P4/2P1PNP1/PP1N1PBP/R1BQ1RK1 w - - 0 10", "Ne5")
            ]

            for scenario in scenarioPositions {
                guard let pos = Position(fen: scenario.fen) else { continue }
                let analysis = try await service.analyze(fen: scenario.fen, depth: 10, moveTimeMs: 350)
                let feat = FeatureExtractor.extract(position: pos, recommendedMoveSAN: analysis.bestMoveSAN)
                let pvText = FeatureExtractor.describePrincipalVariation(fen: scenario.fen, pvUCI: analysis.principalVariationUCI)
                let altComp: AlternativeComparison? = feat.move2DDelta?.isDefensiveRetreat == true
                    ? AlternativeComparison(alternativeSAN: "Bg3", opponentReplySAN: "h5", evalDropCP: 90, summary: "Tempting alternative Bg3 is weaker because the opponent can reply h5")
                    : nil

                let c1 = GroundedHintContext(analysis: analysis, features: feat, sideToMove: .white, level: .nudge, plainEnglishPV: pvText, alternativeComparison: altComp)
                let h1 = try await hintService.generateHint(context: c1)
                let c2 = GroundedHintContext(analysis: analysis, features: feat, sideToMove: .white, level: .idea, priorHints: [h1], plainEnglishPV: pvText, alternativeComparison: altComp)
                let h2 = try await hintService.generateHint(context: c2)
                let c3 = GroundedHintContext(analysis: analysis, features: feat, sideToMove: .white, level: .reveal, priorHints: [h1, h2], plainEnglishPV: pvText, alternativeComparison: altComp)
                let h3 = try await hintService.generateHint(context: c3)

                logLine("  [\(scenario.name) | best=\(analysis.bestMoveSAN)]")
                logLine("    L1 (guard=\(h1.wasOverriddenByGuard)): \(h1.text)")
                logLine("    L2 (guard=\(h2.wasOverriddenByGuard)): \(h2.text)")
                logLine("    L3 (guard=\(h3.wasOverriddenByGuard)): \(h3.text)")
                try expect(EvaluationConflictGuard.auditFactualAccuracy(explanation: h2.text, context: c2).isEmpty, "\(scenario.name) L2 must pass factual audit")
                try expect(EvaluationConflictGuard.auditFactualAccuracy(explanation: h3.text, context: c3).isEmpty, "\(scenario.name) L3 must pass factual audit")
            }

            // Live 3-turn played game via GameController requesting L1 -> L2 -> L3 on move 3:
            await MainActor.run { controller.tapSquare(.d2); controller.tapSquare(.d4) }
            try await Task.sleep(for: .milliseconds(700))
            await MainActor.run { controller.tapSquare(.c2); controller.tapSquare(.c4) }
            try await Task.sleep(for: .milliseconds(700))
            await controller.requestNextHint()
            await controller.requestNextHint()
            await controller.requestNextHint()
            let liveHintText = await MainActor.run { controller.displayedHint?.text ?? "" }
            let liveBest = await MainActor.run { controller.displayedHint?.bestMoveSAN ?? "" }
            logLine("  [Live Played Game Turn 3 | best=\(liveBest)]")
            logLine("    L3: \(liveHintText)")
            try expect(!liveHintText.isEmpty, "Expected non-empty live game hint")
        }

        // 5. StockfishService (Live Engine)
        await run("StockfishService.mateInOneAndEloAndVariation") {
            let service = StockfishService()
            let mateFen = "r1bqkb1r/pppp1ppp/2n2n2/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR w KQkq - 4 4"
            let mateAnalysis = try await service.analyze(fen: mateFen, depth: 8, moveTimeMs: 600)
            try expectEqual(mateAnalysis.bestMoveSAN, "Qxf7#")
            try expectEqual(mateAnalysis.evaluation, .mate(1))

            let startFen = FENParser.convert(position: .standard)
            let eloMove = try await service.bestMove(fen: startFen, difficulty: DifficultyPreset.intermediate.config)
            try expect(Move(san: eloMove.bestMoveSAN, position: .standard) != nil, "Expected legal SAN move, got \(eloMove.bestMoveSAN)")

            let variation = try await service.evaluateVariation(fen: startFen, moveSAN: "e4", depth: 8)
            try expectEqual(variation.candidateMoveSAN, "e4")
            try expect(variation.opponentBestReplySAN != nil, "Expected opponent reply")

            var caughtIllegal = false
            do {
                _ = try await service.evaluateVariation(fen: startFen, moveSAN: "Qh8", depth: 6)
            } catch is EngineError {
                caughtIllegal = true
            }
            try expect(caughtIllegal, "Expected EngineError for illegal move Qh8")

            // Concurrent Stockfish calls must serialize cleanly without interleaving.
            async let a1 = service.analyze(fen: startFen, depth: 6, moveTimeMs: 250)
            async let a2 = service.analyze(fen: mateFen, depth: 6, moveTimeMs: 250)
            let (r1, r2) = try await (a1, a2)
            try expect(Move(san: r1.bestMoveSAN, position: .standard) != nil, "Expected legal move for concurrent call 1")
            try expectEqual(r2.bestMoveSAN, "Qxf7#")

            // Cancelling a search mid-flight must NOT kill the stream for the next search.
            let cancelledTask = Task {
                try await service.analyze(fen: startFen, depth: 18, moveTimeMs: 2000)
            }
            try await Task.sleep(for: .milliseconds(25))
            cancelledTask.cancel()
            _ = try? await cancelledTask.value

            let afterCancel = try await service.analyze(fen: mateFen, depth: 6, moveTimeMs: 300)
            try expectEqual(afterCancel.bestMoveSAN, "Qxf7#")

            // Simulate 8 full alternating bestMove(level7) + analyze(depth 10) cycles to verify
            // difficulty-switching `isready` handshakes never race or drop responses.
            var simBoard = Board(position: .standard)
            for _ in 0..<8 {
                let fen = FENParser.convert(position: simBoard.position)
                let moveRes = try await service.bestMove(fen: fen, difficulty: DifficultyPreset.level7.config)
                guard let parsed = EngineLANParser.parse(move: moveRes.bestMoveUCI, for: simBoard.position.sideToMove, in: simBoard.position),
                      simBoard.move(pieceAt: parsed.start, to: parsed.end) != nil
                else {
                    throw TestFailure(description: "Invalid move \(moveRes.bestMoveUCI) in stress loop")
                }
                let postFen = FENParser.convert(position: simBoard.position)
                _ = try await service.analyze(fen: postFen, depth: 10, moveTimeMs: 80)
            }
        }

        // 6. GameController
        await run("GameController.movesUndoAndGraduatedHints") {
            let engine = MockEngine()
            let controller = await MainActor.run {
                GameController(engine: engine, hintService: MockHintService(isModelAvailable: true))
            }

            await MainActor.run {
                controller.tapSquare(.e2)
            }
            let legalHasE4 = await MainActor.run { controller.legalDestinations.contains(.e4) }
            try expect(legalHasE4, "Expected e4 in legal destinations")

            await MainActor.run {
                controller.tapSquare(.e4)
            }
            try await Task.sleep(for: .milliseconds(80))

            let history = await MainActor.run { controller.sanHistory }
            try expectEqual(history, ["e4", "e5"])
            let records = await MainActor.run { controller.moveRecords }
            try expectEqual(records.count, 2)
            try expect(records[0].evaluation != nil, "Expected evaluation on player move")
            try expect(records[1].evaluation != nil, "Expected evaluation on opponent move")
            try expectEqual(EngineEvaluation.centipawns(300).shortDisplayString, "+3.0")
            try expectEqual(EngineEvaluation.centipawns(-300).shortDisplayString, "-3.0")
            try expect(EngineEvaluation.centipawns(300).whiteAdvantageFraction > 0.7, "Expected >0.7 for +3.0")

            await controller.requestNextHint()
            let lvl1 = await MainActor.run { controller.currentHintLevel }
            try expectEqual(lvl1, .nudge)

            await controller.requestNextHint()
            let lvl2 = await MainActor.run { controller.currentHintLevel }
            try expectEqual(lvl2, .idea)

            await controller.requestNextHint()
            let lvl3 = await MainActor.run { controller.currentHintLevel }
            let revealMove = await MainActor.run { controller.currentHint?.bestMoveSAN }
            try expectEqual(lvl3, .reveal)
            try expectEqual(revealMove, "Nf3")

            // 1 post-opponent-move eval + 1 depth-14 hint analysis + 1 depth-8 opponent threat probe (reused across L1 -> L2 -> L3).
            let calls = await engine.analyzeCallCount
            try expectEqual(calls, 3)

            await MainActor.run {
                controller.undoMove()
            }
            let afterUndo = await MainActor.run { controller.sanHistory }
            try expect(afterUndo.isEmpty, "Expected empty history after undo")

            // When playing as Black, user cannot undo White's opening move.
            await MainActor.run {
                controller.startNewGame(as: .black)
            }
            try await Task.sleep(for: .milliseconds(80))
            let blackCanUndoInitial = await MainActor.run { controller.canUndo }
            try expectEqual(blackCanUndoInitial, false)
        }

        // 7. AIProviderConfig & MultiProviderHintService
        await run("AIProvider.localProviderPersistenceAndAvailability") {
            let suiteName = "ChessTrainer.CLITests.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suiteName)!
            defer { defaults.removePersistentDomain(forName: suiteName) }

            let emptyLocal = AIProviderConfig(
                kind: .localOpenAICompatible,
                localBaseURL: "",
                localModel: ""
            )
            let service = MultiProviderHintService(
                engine: StockfishService(),
                config: emptyLocal,
                defaults: defaults
            )
            try expectEqual(service.isModelAvailable, false)

            let localConfig = AIProviderConfig(
                kind: .localOpenAICompatible,
                localBaseURL: "http://localhost:11434/v1",
                localModel: "llama3.2"
            )
            service.updateConfig(localConfig)
            try expectEqual(service.isModelAvailable, true)
            try expectEqual(AIProviderConfig.load(from: defaults), localConfig)

            let appearance = AppearanceSettings(
                boardTheme: .walnutWood,
                pieceStyle: .modernBadge,
                preferredColorChoice: .random,
                colorScheme: .dark
            )
            appearance.save(to: defaults)
            try expectEqual(AppearanceSettings.load(from: defaults), appearance)

            let level5 = DifficultyPreset.level5.config
            level5.save(to: defaults)
            try expectEqual(DifficultyConfig.load(from: defaults), level5)
            try expectEqual(DifficultyPreset.allCases.count, 8)
            try expect([Piece.Color.white, Piece.Color.black].contains(PlayerColorChoice.random.resolve()), "Expected valid random color")

            // URL validation for local LLM endpoints
            _ = try RemoteHintClients.validatedEndpointURL(baseURL: "http://localhost:11434/v1", path: "/models")
            var rejectedRemoteHTTP = false
            do {
                _ = try RemoteHintClients.validatedEndpointURL(baseURL: "http://example.com/v1", path: "/models")
            } catch RemoteLLMError.nonLocalPlaintextURL {
                rejectedRemoteHTTP = true
            }
            try expect(rejectedRemoteHTTP, "Expected rejection of non-local plaintext http://")

            var rejectedFileScheme = false
            do {
                _ = try RemoteHintClients.validatedEndpointURL(baseURL: "file:///etc/passwd", path: "/models")
            } catch RemoteLLMError.invalidURL {
                rejectedFileScheme = true
            }
            try expect(rejectedFileScheme, "Expected rejection of file:// scheme")
        }

        // 8. StrategicPlaybook & Imbalance Detection
        await run("StrategicPlaybook.bundledCardsAndImbalanceMatching") {
            let playbook = StrategicPlaybook.shared
            try expect(playbook.cards.count >= 50, "Expected >=50 coaching cards, got \(playbook.cards.count)")
            try expectEqual(Set(playbook.cards.map(\.id)).count, playbook.cards.count, "Duplicate card IDs")

            let outpostFen = "2r3k1/pp3ppp/3p4/8/4P3/2N5/PP3PPP/2R3K1 w - - 0 1"
            let outpostPos = Position(fen: outpostFen)!
            let outpostFeat = FeatureExtractor.extract(position: outpostPos, recommendedMoveSAN: "Nd5")
            try expect(outpostFeat.imbalances.openFiles.contains("c"), "Expected open c-file")
            try expect(outpostFeat.imbalances.whiteAvailableOutpostSquares.contains("d5"), "Expected d5 outpost square")
            try expect(outpostFeat.matchedPlaybookCardIDs.contains("knight_outpost"), "Expected knight_outpost card")
            try expect(outpostFeat.matchedPlaybookCardIDs.contains("rook_open_file"), "Expected rook_open_file card")

            let analysis = EngineAnalysis(
                fen: outpostFen,
                bestMoveUCI: "c3d5",
                bestMoveSAN: "Nd5",
                evaluation: .centipawns(60),
                principalVariationUCI: ["c3d5"],
                principalVariationSAN: ["Nd5"],
                depth: 12
            )
            let ideaPrompt = HintPromptBuilder.buildPrompt(
                for: GroundedHintContext(analysis: analysis, features: outpostFeat, sideToMove: .white, level: .idea)
            )
            try expect(ideaPrompt.contains("Strategic Coaching Principles"), "Expected Coaching Principles in prompt")
            try expect(ideaPrompt.contains("Establishing a Knight Outpost"), "Expected outpost card in prompt")
        }

        // 9. Plan Detection & Square Allowlist Guard
        await run("PlanDetectionAndAllowlistGuard") {
            let alekhineFEN = "rnbq1rk1/ppp1ppbp/3p1np1/8/3PP3/3B1N2/PPPBQPPP/RN2K2R b KQ - 0 7"
            let alekhinePos = Position(fen: alekhineFEN)!
            let features = FeatureExtractor.extract(position: alekhinePos, recommendedMoveSAN: "c5")
            try expect(features.positionalPlan?.friendlyPawnBreaks.contains(where: { $0.pawnSquare == "c7" && $0.targetEnemyPawns.contains("d4") }) == true, "Expected c7->d4 pawn break")

            let analysis = EngineAnalysis(
                fen: alekhineFEN,
                bestMoveUCI: "c7c5",
                bestMoveSAN: "c5",
                evaluation: .centipawns(15),
                principalVariationUCI: ["c7c5"],
                principalVariationSAN: ["c5"],
                depth: 12
            )
            let l1Ctx = GroundedHintContext(analysis: analysis, features: features, sideToMove: .black, level: .nudge)
            let badOutput = EvaluationConflictGuard.validate(
                explanation: "Your pawn on c7 needs to advance toward e6 to reinforce control of the center.",
                context: l1Ctx
            )
            try expectEqual(badOutput.wasOverriddenByGuard, true)
            try expect(badOutput.text.contains("c7"), "Expected safe c7 fallback")
        }

        logLine("\nSummary: \(passed) passed, \(failed) failed")
        if failed > 0 {
            exit(1)
        }
    }
}
