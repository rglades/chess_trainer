import ChessKit
import ChessTrainerCore
import Foundation

struct BenchmarkCase {
    let id: String
    let category: String
    let description: String
    let fen: String
    let expectedKeywords: [String]
}

enum HintBenchmark {
    static let cases: [BenchmarkCase] = [
        // 1-3: User's exact screenshot positions
        BenchmarkCase(
            id: "alekhine_c7_break",
            category: "pawnBreak",
            description: "B02 Alekhine Defense (Black to move: c7-c5 break vs d4/e4 center)",
            fen: "rnbq1rk1/ppp1ppbp/3p1np1/8/3PP3/3B1N2/PPPBQPPP/RN2K2R b KQ - 0 7",
            expectedKeywords: ["pawn", "center", "c7", "d4"]
        ),
        BenchmarkCase(
            id: "benoni_nd4_qa4_crisis",
            category: "defensiveRetreat",
            description: "A43 Old Benoni (White to move: Nd4 & Qa4 threatened by e5 & Bd7 -> Nb5)",
            fen: "rn1qkb1r/pp1b1ppp/8/3pp3/Q2N4/2P5/PP2PPPP/RNB1KB1R w KQkq - 2 8",
            expectedKeywords: ["d4", "a4", "knight", "queen", "d7", "e5"]
        ),
        BenchmarkCase(
            id: "qga_bd2_exposed",
            category: "defensiveRetreat",
            description: "D20 QGA Old Variation (White to move: Bd2/Nd4 vs Black Ne4)",
            fen: "2qr2k1/1r1b1pp1/Q1n4p/8/1pPNn3/4P3/P2BBPPP/1R3RK1 w - - 0 19",
            expectedKeywords: ["d2", "d4", "e4", "bishop", "knight"]
        ),
        // 3-5: Pawn breaks & central tension
        BenchmarkCase(
            id: "french_c4_break",
            category: "pawnBreak",
            description: "French Advance (Black to move: c5 pawn break against d4)",
            fen: "rnbqkbnr/pp3ppp/4p3/2ppP3/3P4/2P5/PP3PPP/RNBQKBNR b KQkq - 0 4",
            expectedKeywords: ["pawn", "d4", "c5", "break", "center"]
        ),
        BenchmarkCase(
            id: "kid_f5_break",
            category: "pawnBreak",
            description: "King's Indian closed center (Black to move: f5 break)",
            fen: "r1bq1rk1/ppp1n1bp/3p2p1/3Pp3/2P1P3/2N2N2/PP2BPPP/R1BQ1RK1 b - - 0 9",
            expectedKeywords: ["pawn", "f7", "break", "king", "e4"]
        ),
        BenchmarkCase(
            id: "qgd_e4_break",
            category: "pawnBreak",
            description: "Queen's Gambit Declined (White to move: central tension / development)",
            fen: "rnbqkb1r/ppp2ppp/4pn2/3p4/2PP4/2N5/PP2PPPP/R1BQKBNR w KQkq - 2 4",
            expectedKeywords: ["center", "d5", "c4", "develop", "bishop"]
        ),
        // 6-8: Defensive retreats / attacked pieces
        BenchmarkCase(
            id: "london_bg5_attacked",
            category: "defensiveRetreat",
            description: "White bishop on g5 attacked by knight on e4",
            fen: "rnbqkb1r/ppp1pppp/8/3p2B1/3Pn3/2P5/PP2PPPP/RN1QKBNR w KQkq - 0 5",
            expectedKeywords: ["g5", "bishop", "e4", "attack", "safe"]
        ),
        BenchmarkCase(
            id: "london_bf4_pawn_attack",
            category: "defensiveRetreat",
            description: "White bishop on f4 attacked by g5 pawn",
            fen: "rnbqkb1r/ppp1pp1p/8/3p2p1/3PnB2/2P5/PP2PPPP/RN1QKBNR w KQkq - 0 6",
            expectedKeywords: ["f4", "bishop", "g5", "attack", "safe"]
        ),
        BenchmarkCase(
            id: "italian_knight_attacked",
            category: "defensiveRetreat",
            description: "Black knight on f6 attacked by e5 pawn",
            fen: "r1bqkb1r/pppp1ppp/2n2n2/4P3/2B5/8/PPPP1PPP/RNBQK2R b KQkq - 0 4",
            expectedKeywords: ["f6", "knight", "e5", "attack", "safe"]
        ),
        // 9-11: Opening development & castling
        BenchmarkCase(
            id: "italian_bc5_dev",
            category: "openingDevelopment",
            description: "Italian Game (Black to move: develop bishop f8)",
            fen: "r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 3 3",
            expectedKeywords: ["bishop", "f8", "develop", "center"]
        ),
        BenchmarkCase(
            id: "spanish_castle_urgency",
            category: "openingDevelopment",
            description: "Ruy Lopez (White to move: castle king to safety)",
            fen: "r1bqkbnr/1ppp1ppp/p1n5/1B2p3/4P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 0 4",
            expectedKeywords: ["king", "castle", "safety", "e1"]
        ),
        // 12-14: Outposts & minor piece improvement
        BenchmarkCase(
            id: "boleslavsky_d5_outpost",
            category: "outpost",
            description: "Boleslavsky hole on d5 (White to move: route knight to d5)",
            fen: "2r3k1/pp3ppp/3p4/8/4P3/2N5/PP3PPP/2R3K1 w - - 0 1",
            expectedKeywords: ["knight", "c3", "outpost", "d5", "center"]
        ),
        BenchmarkCase(
            id: "e5_outpost_knight",
            category: "outpost",
            description: "Central outpost on e5 (White to move)",
            fen: "r2q1rk1/pp2bppp/2p1pn2/3p4/3P4/2NBPN2/PP3PPP/R2Q1RK1 w - - 0 10",
            expectedKeywords: ["knight", "f3", "center", "outpost"]
        ),
        // 15-16: Bad bishop / bishop pair
        BenchmarkCase(
            id: "french_bad_bishop",
            category: "badBishop",
            description: "French structure with hemmed-in c8 bishop",
            fen: "2b2rk1/pp3ppp/2p1p3/3pP3/3P4/2PB1N2/PP3PPP/R4RK1 b - - 0 12",
            expectedKeywords: ["bishop", "c8", "pawn", "active"]
        ),
        BenchmarkCase(
            id: "bishop_pair_open",
            category: "badBishop",
            description: "Open board where bishop pair wants open lines",
            fen: "2r2rk1/pp3ppp/4p3/3p4/3P4/2B1P3/PP3PPP/R2B1RK1 w - - 0 15",
            expectedKeywords: ["bishop", "open", "diagonal", "pair"]
        ),
        // 17-19: Open files & rooks
        BenchmarkCase(
            id: "open_c_file_rook",
            category: "openFile",
            description: "Open c-file waiting for rook activation",
            fen: "2r2rk1/pp1qbppp/3pp3/8/3PP3/2N1B3/PPQ2PPP/R4RK1 w - - 0 13",
            expectedKeywords: ["rook", "file", "open", "a1", "f1"]
        ),
        BenchmarkCase(
            id: "seventh_rank_rook",
            category: "openFile",
            description: "Rook infiltration to 7th rank",
            fen: "5rk1/pp3ppp/8/8/8/8/PP3PPP/2R3K1 w - - 0 1",
            expectedKeywords: ["rook", "c1", "open", "seventh", "file"]
        ),
        // 20-21: King safety & practical defense
        BenchmarkCase(
            id: "uncastled_center_attack",
            category: "kingSafety",
            description: "Black king uncastled in center, White to open lines",
            fen: "r1bqk2r/pppp1ppp/2n2n2/2b1p3/2B1P3/2NP1N2/PPP2PPP/R1BQ1RK1 w kq - 2 6",
            expectedKeywords: ["king", "center", "develop", "e8"]
        ),
        BenchmarkCase(
            id: "practical_defense_down_pawn",
            category: "practicalDefense",
            description: "White down a pawn, needs practical defense & counterplay",
            fen: "r2q1rk1/ppp2ppp/2n5/3p4/3P4/2P2N2/PP3PPP/R2Q1RK1 w - - 0 12",
            expectedKeywords: ["defense", "counterplay", "piece", "coordinate"]
        ),
        // 22-25: Tactics & Endgame
        BenchmarkCase(
            id: "hanging_knight_e5",
            category: "tactic",
            description: "Undefended Black knight on e5",
            fen: "4k3/8/8/4n3/8/8/8/4R1K1 w - - 0 1",
            expectedKeywords: ["knight", "e5", "rook", "e1"]
        ),
        BenchmarkCase(
            id: "pin_b5_c6",
            category: "tactic",
            description: "Pin on c6 knight",
            fen: "3k4/8/2n5/1B6/8/8/8/4K3 w - - 0 1",
            expectedKeywords: ["bishop", "b5", "knight", "c6"]
        ),
        BenchmarkCase(
            id: "endgame_king_activation",
            category: "endgame",
            description: "Pawn endgame king activation",
            fen: "8/5pp1/7p/8/8/5P2/5KPP/8 w - - 0 1",
            expectedKeywords: ["king", "f2", "center", "endgame", "active"]
        ),
        BenchmarkCase(
            id: "endgame_passed_pawn",
            category: "endgame",
            description: "Rook endgame with passed pawn",
            fen: "4k3/8/8/3P4/8/8/8/3R2K1 w - - 0 1",
            expectedKeywords: ["pawn", "d5", "rook", "passed", "king"]
        ),
        BenchmarkCase(
            id: "carokann_c5_break",
            category: "pawnBreak",
            description: "Caro-Kann Exchange/Advance pawn break",
            fen: "rnbqkbnr/pp2pppp/2p5/3p4/3PP3/8/PPP2PPP/RNBQKBNR w KQkq - 0 3",
            expectedKeywords: ["pawn", "center", "d5", "e4"]
        ),
        BenchmarkCase(
            id: "sicilian_development",
            category: "openingDevelopment",
            description: "Open Sicilian development",
            fen: "r1bqkb1r/pp1ppppp/2n2n2/8/3NP3/2N5/PPP2PPP/R1BQKB1R w KQkq - 2 5",
            expectedKeywords: ["develop", "bishop", "center", "piece"]
        ),
        BenchmarkCase(
            id: "iqp_d4_play",
            category: "pawnStructure",
            description: "Isolated queen's pawn dynamic play",
            fen: "r1bq1rk1/pp3ppp/2n1pn2/3p4/3P4/2PB1N2/PP3PPP/R1BQ1RK1 w - - 0 10",
            expectedKeywords: ["pawn", "d4", "piece", "center"]
        )
    ]

    static func run(quick: Bool) async -> Int32 {
        let subset = quick ? Array(cases.prefix(10)) : cases
        let engine = StockfishService()
        let hintService = FoundationModelsHintService(engine: engine)

        FileHandle.standardError.write(Data("Running HintBenchmark (\(subset.count) positions, modelAvailable=\(hintService.isModelAvailable))...\n".utf8))

        var totalHints = 0
        var allowlistClean = 0
        var noLeakClean = 0
        var nativeLLM = 0
        var l2PlanHits = 0
        var l2Count = 0

        for item in subset {
            guard let pos = Position(fen: item.fen) else { continue }
            do {
                let analysis = try await engine.analyzeMultiPV(fen: item.fen, depth: 12, moveTimeMs: 450, multiPV: 3)
                let features = FeatureExtractor.extract(
                    position: pos,
                    recommendedMoveSAN: analysis.bestMoveSAN,
                    opening: nil,
                    candidateLines: analysis.candidateLines
                )
                let plainPV = FeatureExtractor.describePrincipalVariation(fen: item.fen, pvUCI: analysis.principalVariationUCI)

                var prior: [GraduatedHint] = []
                if quick || item.id == "alekhine_c7_break" || item.id == "benoni_nd4_qa4_crisis" || item.id == "qga_bd2_exposed" {
                    FileHandle.standardError.write(Data("\n=== \(item.id): \(item.description) (Best: \(analysis.bestMoveSAN)) ===\n".utf8))
                }

                for level in HintLevel.allCases {
                    let ctx = GroundedHintContext(
                        analysis: analysis,
                        features: features,
                        sideToMove: pos.sideToMove,
                        level: level,
                        priorHints: prior,
                        opponentThreat: nil,
                        plainEnglishPV: plainPV
                    )
                    let hint = try await hintService.generateHint(context: ctx)
                    prior.append(hint)
                    totalHints += 1

                    let factual = EvaluationConflictGuard.auditFactualAccuracy(explanation: hint.text, context: ctx)
                    if factual.isEmpty { allowlistClean += 1 }

                    let leak = (level < .reveal) && (EvaluationConflictGuard.detectRetryableIssues(explanation: hint.text, context: ctx).contains(where: { $0.contains("Revealed") }))
                    if !leak { noLeakClean += 1 }
                    if !hint.wasOverriddenByGuard && hint.fallbackNotice == nil { nativeLLM += 1 }

                    if level == .idea {
                        l2Count += 1
                        let lower = hint.text.lowercased()
                        if item.expectedKeywords.contains(where: { lower.contains($0.lowercased()) }) {
                            l2PlanHits += 1
                        }
                    }

                    if quick || item.id == "alekhine_c7_break" || item.id == "benoni_nd4_qa4_crisis" || item.id == "qga_bd2_exposed" || !factual.isEmpty {
                        FileHandle.standardError.write(Data("  L\(level.rawValue) [guard=\(hint.wasOverriddenByGuard)]: \(hint.text)\n".utf8))
                        if !factual.isEmpty {
                            FileHandle.standardError.write(Data("    VIOLATIONS: \(factual.joined(separator: "; "))\n".utf8))
                        }
                    }
                }
            } catch {
                FileHandle.standardError.write(Data("ERROR \(item.id): \(error)\n".utf8))
            }
        }

        await engine.stop()
        FileHandle.standardError.write(Data("\n=== Benchmark Summary (\(totalHints) hints) ===\n".utf8))
        FileHandle.standardError.write(Data("Allowlist/Factual Clean: \(allowlistClean)/\(totalHints)\n".utf8))
        FileHandle.standardError.write(Data("No Pre-L3 Move Leak:     \(noLeakClean)/\(totalHints)\n".utf8))
        FileHandle.standardError.write(Data("L2 Expected Theme Hits:  \(l2PlanHits)/\(l2Count)\n".utf8))
        FileHandle.standardError.write(Data("Native LLM Pass Rate:    \(nativeLLM)/\(totalHints)\n".utf8))
        return (allowlistClean == totalHints && noLeakClean == totalHints) ? 0 : 1
    }
}
