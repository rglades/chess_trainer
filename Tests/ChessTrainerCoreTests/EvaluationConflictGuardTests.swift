import ChessKit
import ChessTrainerCore
import XCTest

final class EvaluationConflictGuardTests: XCTestCase {
    private func makeContext(eval: EngineEvaluation, level: HintLevel, bestMoveSAN: String = "Nf3") -> GroundedHintContext {
        let position = Position.standard
        let features = FeatureExtractor.extract(position: position, recommendedMoveSAN: bestMoveSAN)
        let analysis = EngineAnalysis(
            fen: FENParser.convert(position: position),
            bestMoveUCI: "g1f3",
            bestMoveSAN: bestMoveSAN,
            evaluation: eval,
            principalVariationUCI: ["g1f3"],
            principalVariationSAN: [bestMoveSAN],
            depth: 12
        )
        return GroundedHintContext(analysis: analysis, features: features, sideToMove: .white, level: level)
    }

    func testOverridesNegativeEvalConflict() {
        let context = makeContext(eval: .centipawns(-150), level: .reveal)
        let result = EvaluationConflictGuard.validate(
            explanation: "Nf3 is a winning move that gives White a decisive advantage.",
            context: context
        )

        XCTAssertTrue(result.wasOverriddenByGuard)
        XCTAssertTrue(result.text.contains("-1.50"))
        XCTAssertFalse(result.text.lowercased().contains("winning move"))
    }

    func testOverridesPositiveEvalConflict() {
        let context = makeContext(eval: .centipawns(250), level: .reveal)
        let result = EvaluationConflictGuard.validate(
            explanation: "Nf3 is a blunder leaving White in a lost position.",
            context: context
        )

        XCTAssertTrue(result.wasOverriddenByGuard)
        XCTAssertTrue(result.text.contains("+2.50"))
    }

    func testPassesConsistentExplanation() {
        let context = makeContext(eval: .centipawns(45), level: .reveal)
        let text = "Nf3 develops the knight toward the center and prepares kingside castling."
        let result = EvaluationConflictGuard.validate(explanation: text, context: context)

        XCTAssertFalse(result.wasOverriddenByGuard)
        XCTAssertEqual(result.text, text)
        XCTAssertEqual(result.bestMoveSAN, "Nf3")
    }

    func testCatchesMoveLeakOnPositionalHint() {
        let context = makeContext(eval: .centipawns(30), level: .idea, bestMoveSAN: "Nf3")
        let result = EvaluationConflictGuard.validate(
            explanation: "Try playing Nf3 to develop your knight.",
            context: context
        )

        XCTAssertTrue(result.wasOverriddenByGuard)
        XCTAssertNil(result.bestMoveSAN)
        XCTAssertFalse(result.text.contains("Nf3"))
    }

    func testPreservesFallbackNoticeOnNormalAndOverriddenHints() {
        let notice = "Apple Intelligence model disconnected — showing basic board hint."

        let normalCtx = makeContext(eval: .centipawns(40), level: .reveal)
        let normalResult = EvaluationConflictGuard.validate(
            explanation: "Nf3 develops the knight cleanly.",
            context: normalCtx,
            fallbackNotice: notice
        )
        XCTAssertFalse(normalResult.wasOverriddenByGuard)
        XCTAssertEqual(normalResult.fallbackNotice, notice)

        let conflictCtx = makeContext(eval: .centipawns(-200), level: .reveal)
        let conflictResult = EvaluationConflictGuard.validate(
            explanation: "Nf3 is a winning move for White.",
            context: conflictCtx,
            fallbackNotice: notice
        )
        XCTAssertTrue(conflictResult.wasOverriddenByGuard)
        XCTAssertEqual(conflictResult.fallbackNotice, notice)
    }

    func testRejectsHallucinatedPinAndFalseSquareClaimsOnQueensPawnBf4() {
        // 1. d4 d5 2. c3 e6 — White to move, Bf4 is recommended.
        let fen = "rnbqkbnr/ppp2ppp/4p3/3p4/3P4/2P5/PP2PPPP/RNBQKBNR w KQkq - 0 3"
        let position = Position(fen: fen)!
        let opening = OpeningBook.shared.lookup(sanMoves: ["d4", "d5", "c3", "e6"])
        let features = FeatureExtractor.extract(position: position, recommendedMoveSAN: "Bf4", opening: opening)

        XCTAssertTrue(features.pins.isEmpty)
        XCTAssertNil(features.recommendedMoveCreatesPin)
        XCTAssertTrue(features.imbalances.whiteBadBishops.isEmpty)
        XCTAssertEqual(features.enemyDevelopedMinors, 0)

        let analysis = EngineAnalysis(
            fen: fen,
            bestMoveUCI: "c1f4",
            bestMoveSAN: "Bf4",
            evaluation: .centipawns(8),
            principalVariationUCI: ["c1f4", "g8f6", "e2e3"],
            principalVariationSAN: ["Bf4", "Nf6", "e3"],
            depth: 14
        )
        let context = GroundedHintContext(analysis: analysis, features: features, sideToMove: .white, level: .reveal)

        let hallucinated = "Bf4 is the best move. It introduces a pin on the opposing knight, restricting its movement and limiting its ability to defend key squares in the center. This targets the strategic imbalance where your bishop remains passive while the opponent's pieces dominate the board."
        let violations = EvaluationConflictGuard.auditFactualAccuracy(explanation: hallucinated, context: context)
        XCTAssertTrue(violations.contains(where: { $0.contains("Hallucinated pin") }))
        XCTAssertTrue(violations.contains(where: { $0.contains("opponent piece dominance") }))

        let squareViolations = EvaluationConflictGuard.auditFactualAccuracy(
            explanation: "Bf4 targets the knight on c7 cleanly.",
            context: context
        )
        XCTAssertTrue(squareViolations.contains(where: { $0.contains("knight on c7") }))

        let validated = EvaluationConflictGuard.validate(explanation: hallucinated, context: context)
        XCTAssertTrue(validated.wasOverriddenByGuard)
        XCTAssertEqual(validated.bestMoveSAN, "Bf4")
        XCTAssertFalse(validated.text.lowercased().contains("pin"))
        XCTAssertTrue(EvaluationConflictGuard.auditFactualAccuracy(explanation: validated.text, context: context).isEmpty)
    }

    func testRejectsVagueFillerAndUsesOriginSquareNotation() {
        let context = makeContext(eval: .centipawns(30), level: .idea, bestMoveSAN: "Nf3")
        XCTAssertEqual(context.features.recommendedMoveOriginSquare, "g1")

        let vague = "Consider activating the minor piece in question for the position under analysis."
        let issues = EvaluationConflictGuard.detectRetryableIssues(explanation: vague, context: context)
        XCTAssertTrue(issues.contains(where: { $0.contains("in question") }))

        let validated = EvaluationConflictGuard.validate(explanation: vague, context: context)
        XCTAssertTrue(validated.wasOverriddenByGuard)
        XCTAssertTrue(validated.text.contains("knight on g1"))
        XCTAssertFalse(validated.text.lowercased().contains("in question"))
    }

    func testRejectsWrongColorOwnership() {
        // Exact Chigorin board: Black's bishop on g4 pins White's knight on f3 to queen on d1; White's best move is O-O or Be2.
        let fen = "rnbqk2r/1p2pp1p/p1p2p2/8/3P2b1/3B1N2/PPP2PPP/RNBQK2R w KQkq - 0 7"
        let position = Position(fen: fen)!
        let features = FeatureExtractor.extract(position: position, recommendedMoveSAN: "O-O")
        let analysis = EngineAnalysis(
            fen: fen,
            bestMoveUCI: "e1g1",
            bestMoveSAN: "O-O",
            evaluation: .centipawns(40),
            principalVariationUCI: ["e1g1", "b8d7"],
            principalVariationSAN: ["O-O", "Nd7"],
            depth: 14
        )
        let context = GroundedHintContext(analysis: analysis, features: features, sideToMove: .white, level: .idea)

        let wrongOwnership = "Your bishop on g4."
        let violations = EvaluationConflictGuard.auditFactualAccuracy(explanation: wrongOwnership, context: context)
        XCTAssertTrue(violations.contains(where: { $0.contains("Wrong piece ownership") }))

        let validated = EvaluationConflictGuard.validate(explanation: wrongOwnership, context: context)
        XCTAssertTrue(validated.wasOverriddenByGuard)
        XCTAssertFalse(validated.text.lowercased().contains("bishop on g4"))
        XCTAssertTrue(validated.text.contains("king on e1"))

        let wrongOpponent = "Try targeting the opponent's rook on a1."
        let oppViolations = EvaluationConflictGuard.auditFactualAccuracy(explanation: wrongOpponent, context: context)
        XCTAssertTrue(oppViolations.contains(where: { $0.contains("Wrong piece ownership") }))
    }

    func testRejectsImpossible2DChessGeometry() {
        let context = makeContext(eval: .centipawns(30), level: .idea, bestMoveSAN: "Nf3")

        let fakeFile = EvaluationConflictGuard.auditFactualAccuracy(
            explanation: "Your knight on g1 should pressure the e8 file.",
            context: context
        )
        XCTAssertTrue(fakeFile.contains(where: { $0.contains("Invalid chess geometry") }))

        let knightBlocked = EvaluationConflictGuard.auditFactualAccuracy(
            explanation: "Your knight on g1 is blocked by the pawn on e2.",
            context: context
        )
        XCTAssertTrue(knightBlocked.contains(where: { $0.contains("knights jump") }))

        let knightDiagonal = EvaluationConflictGuard.auditFactualAccuracy(
            explanation: "Your knight on g1 can engage a diagonal.",
            context: context
        )
        XCTAssertTrue(knightDiagonal.contains(where: { $0.contains("diagonals") }))

        let knightPin = EvaluationConflictGuard.auditFactualAccuracy(
            explanation: "Your knight on f3 creates a new pin on the pawn on d5.",
            context: context
        )
        XCTAssertTrue(knightPin.contains(where: { $0.contains("knights cannot pin") }))

        // Discovered pin on Ne5 (knight f3 -> e5 unmasks bishop on g2 pinning d5 pawn to a8 rook)
        let discoveredFEN = "rnbq1rk1/p3bppp/4pn1p/1ppp4/3P4/2P1PNP1/PP1N1PBP/R1BQ1RK1 w - - 0 10"
        let discoveredPos = Position(fen: discoveredFEN)!
        let discoveredFeatures = FeatureExtractor.extract(position: discoveredPos, recommendedMoveSAN: "Ne5")
        XCTAssertEqual(discoveredFeatures.recommendedMoveCreatesPin?.pinnerPiece, "bishop")
        XCTAssertEqual(discoveredFeatures.recommendedMoveCreatesPin?.pinnerSquare, "g2")

        let ne5Analysis = EngineAnalysis(
            fen: discoveredFEN,
            bestMoveUCI: "f3e5",
            bestMoveSAN: "Ne5",
            evaluation: .centipawns(-22),
            principalVariationUCI: ["f3e5", "c8b7"],
            principalVariationSAN: ["Ne5", "Bb7"],
            depth: 14
        )
        let ne5Context = GroundedHintContext(
            analysis: ne5Analysis,
            features: discoveredFeatures,
            sideToMove: .white,
            level: .reveal,
            plainEnglishPV: FeatureExtractor.describePrincipalVariation(fen: discoveredFEN, pvUCI: ["f3e5", "c8b7"])
        )
        let fallback = EvaluationConflictGuard.cohesiveGroundedFallback(for: ne5Context)
        XCTAssertTrue(fallback.contains("bishop on g2"))
        XCTAssertFalse(fallback.contains("It pins"))

        let badDiag = EvaluationConflictGuard.auditFactualAccuracy(
            explanation: "Your bishop on g5 controls the a1-h8 diagonal.",
            context: makeContext(eval: .centipawns(10), level: .idea, bestMoveSAN: "Nf3")
        )
        XCTAssertTrue(badDiag.contains(where: { $0.contains("a1-h8 diagonal") }))
    }

    func testBlocksCaptureAndAlternativeMoveLeaksBeforeLevel3() {
        let fen = "rnbqkbnr/ppp2ppp/4p3/3p4/3PP3/8/PPP2PPP/RNBQKBNR w KQkq - 0 3"
        let position = Position(fen: fen)!
        let features = FeatureExtractor.extract(position: position, recommendedMoveSAN: "exd5")
        let analysis = EngineAnalysis(
            fen: fen,
            bestMoveUCI: "e4d5",
            bestMoveSAN: "exd5",
            evaluation: .centipawns(35),
            principalVariationUCI: ["e4d5", "e6d5"],
            principalVariationSAN: ["exd5", "exd5"],
            depth: 12
        )
        let ideaContext = GroundedHintContext(analysis: analysis, features: features, sideToMove: .white, level: .idea)

        XCTAssertFalse(features.nudgeFocusCue?.contains("captures") == true)
        XCTAssertFalse(features.nudgeFocusCue?.contains("d5") == true)

        let captureLeak = EvaluationConflictGuard.validate(
            explanation: "Capture the d5 pawn to open the e-file. How does that help your development?",
            context: ideaContext
        )
        XCTAssertTrue(captureLeak.wasOverriddenByGuard)
        XCTAssertFalse(captureLeak.text.contains("captures"))
        XCTAssertFalse(captureLeak.text.contains("d5"))

        let ideaFallback = EvaluationConflictGuard.cohesiveGroundedFallback(
            for: GroundedHintContext(analysis: analysis, features: features, sideToMove: .white, level: .idea)
        )
        XCTAssertFalse(ideaFallback.contains("captures"))
        XCTAssertFalse(ideaFallback.contains("d5"))

        let takeLeak = EvaluationConflictGuard.validate(
            explanation: "Take on d5 to resolve central tension right away. What changes in the center?",
            context: ideaContext
        )
        XCTAssertTrue(takeLeak.wasOverriddenByGuard)

        let altMoveLeak = EvaluationConflictGuard.validate(
            explanation: "Consider playing Nf3 to maintain central tension. How can you coordinate your pieces?",
            context: ideaContext
        )
        XCTAssertTrue(altMoveLeak.wasOverriddenByGuard)

        let cleanStrategicHint = EvaluationConflictGuard.validate(
            explanation: "Central pawn tension shapes how both armies develop. Should you maintain the tension while mobilizing minor pieces or resolve it now?",
            context: ideaContext
        )
        XCTAssertFalse(cleanStrategicHint.wasOverriddenByGuard)
    }

    func testSquareAllowlistAndGeometryRejectsImpossiblePawnAndBishopClaims() {
        let alekhineFEN = "rnbq1rk1/ppp1ppbp/3p1np1/8/3PP3/3B1N2/PPPBQPPP/RN2K2R b KQ - 0 7"
        let pos = Position(fen: alekhineFEN)!
        let features = FeatureExtractor.extract(position: pos, recommendedMoveSAN: "c5")
        let analysis = EngineAnalysis(
            fen: alekhineFEN,
            bestMoveUCI: "c7c5",
            bestMoveSAN: "c5",
            evaluation: .centipawns(15),
            principalVariationUCI: ["c7c5"],
            principalVariationSAN: ["c5"],
            depth: 12
        )
        let l1Context = GroundedHintContext(analysis: analysis, features: features, sideToMove: .black, level: .idea)

        // Exact screenshot hallucination: pawn on c7 advancing toward empty e6
        let hallucinated = EvaluationConflictGuard.validate(
            explanation: "Your pawn on c7 needs to advance toward e6 to reinforce control of the center.",
            context: l1Context
        )
        XCTAssertTrue(hallucinated.wasOverriddenByGuard)
        XCTAssertFalse(hallucinated.text.contains("e6"))
        XCTAssertFalse(hallucinated.text.contains("c5"))

        let factualIssues = EvaluationConflictGuard.auditFactualAccuracy(
            explanation: "Your bishop on c8 controls d5.",
            context: l1Context
        )
        XCTAssertTrue(factualIssues.contains(where: { $0.contains("Invalid bishop geometry") }))

        let goodScore = EvaluationConflictGuard.scoreCandidate(
            "Your pawn on c7 can challenge White's center. How should it apply pressure?",
            context: l1Context
        )
        let badScore = EvaluationConflictGuard.scoreCandidate(
            "Your pawn on c7 needs to advance toward e6 to reinforce control of the center.",
            context: l1Context
        )
        XCTAssertGreaterThan(goodScore, 0)
        XCTAssertLessThan(badScore, 0)
    }

    func testActiveSquareAllowlistBlocksBystanderA1AndAttackMapLie() {
        // User's Benoni screenshot: White Qa4, Nd4, Black Bd7, pawn e5; best move Nb5.
        let fen = "rn1qkb1r/pp1b1ppp/8/3pp3/Q2N4/2P5/PP2PPPP/RNB1KB1R w KQkq - 2 8"
        let pos = Position(fen: fen)!
        let features = FeatureExtractor.extract(position: pos, recommendedMoveSAN: "Nb5")
        let threat = OpponentThreat(
            san: "Bxa4",
            fromSquare: "d7",
            toSquare: "a4",
            description: "Black's bishop on d7 threatens White's queen on a4"
        )
        let analysis = EngineAnalysis(
            fen: fen,
            bestMoveUCI: "d4b5",
            bestMoveSAN: "Nb5",
            evaluation: .centipawns(40),
            principalVariationUCI: ["d4b5", "a7a6"],
            principalVariationSAN: ["Nb5", "a6"],
            depth: 12
        )
        let ideaContext = GroundedHintContext(
            analysis: analysis,
            features: features,
            sideToMove: .white,
            level: .idea,
            opponentThreat: threat
        )

        let allowed = EvaluationConflictGuard.allowedSquares(for: ideaContext)
        XCTAssertTrue(allowed.contains("d4"))
        XCTAssertTrue(allowed.contains("e5"))
        XCTAssertTrue(allowed.contains("a4"))
        XCTAssertTrue(allowed.contains("d7"))
        XCTAssertFalse(allowed.contains("a1"))
        XCTAssertFalse(allowed.contains("h8"))

        let screenshotHallucination = "Your knight on d4 remains a key defender while the pawn on e5 exerts pressure from a1 to h8, creating tension across the central squares including d4 and e5. How can your knight shift to a safer square while maintaining influence over the squares a1 and d4 without exposing other pieces to immediate threat?"
        let validated = EvaluationConflictGuard.validate(explanation: screenshotHallucination, context: ideaContext)
        XCTAssertTrue(validated.wasOverriddenByGuard)
        XCTAssertFalse(validated.text.contains("a1"))
        XCTAssertFalse(validated.text.contains("h8"))

        // Attack-map check rejects false attack/guard claims
        let attackViolations = EvaluationConflictGuard.auditFactualAccuracy(
            explanation: "Your knight on d4 attacks e5.",
            context: ideaContext
        )
        XCTAssertTrue(attackViolations.contains(where: { $0.contains("False attack/defense claim") }))

        // Level 3 fallback has no Expected follow-up dump
        let revealFallback = EvaluationConflictGuard.cohesiveGroundedFallback(
            for: GroundedHintContext(
                analysis: analysis,
                features: features,
                sideToMove: .white,
                level: .reveal,
                opponentThreat: threat,
                plainEnglishPV: ["White plays Nb5", "Black plays a6"]
            )
        )
        XCTAssertTrue(revealFallback.contains("Nb5"))
        XCTAssertFalse(revealFallback.contains("Expected follow-up:"))
    }

    func testRejectsFriendlyFireAttackAndWrongColorDefenseClaims() {
        // User's Sicilian Rossolimo screenshot: White to move, Nh4 defends own g2 pawn (does NOT attack g2).
        let fen = "1rb1kb1r/p1q1nppp/2pp4/2p1p3/2P1P3/2NP1N2/PP3PPP/R1BQ1RK1 w k - 2 10"
        let pos = Position(fen: fen)!
        let features = FeatureExtractor.extract(position: pos, recommendedMoveSAN: "Nh4")
        let analysis = EngineAnalysis(
            fen: fen,
            bestMoveUCI: "f3h4",
            bestMoveSAN: "Nh4",
            evaluation: .centipawns(-6),
            principalVariationUCI: ["f3h4", "e7g6"],
            principalVariationSAN: ["Nh4", "Ng6"],
            depth: 12
        )
        let revealCtx = GroundedHintContext(analysis: analysis, features: features, sideToMove: .white, level: .reveal)

        let friendlyFire = "Play Nh4, moving your knight from f3 to h4. Nh4 attacks the pawn on g2."
        let violations = EvaluationConflictGuard.auditFactualAccuracy(explanation: friendlyFire, context: revealCtx)
        XCTAssertTrue(violations.contains(where: { $0.contains("Friendly-fire claim") && $0.contains("g2") }))

        let validated = EvaluationConflictGuard.validate(explanation: friendlyFire, context: revealCtx)
        XCTAssertTrue(validated.wasOverriddenByGuard)
        XCTAssertFalse(validated.text.lowercased().contains("attacks the pawn on g2"))

        // Correct phrasing ("defends the pawn on g2") must pass.
        let accurate = "Play Nh4, moving your knight from f3 to h4. Nh4 defends the pawn on g2."
        XCTAssertTrue(EvaluationConflictGuard.auditFactualAccuracy(explanation: accurate, context: revealCtx).isEmpty)

        // Defending an enemy piece ("defends the pawn on e5") must fail.
        let wrongDefense = "Play Nh4, moving your knight from f3 to h4. Nh4 defends the pawn on e5."
        let defViolations = EvaluationConflictGuard.auditFactualAccuracy(explanation: wrongDefense, context: revealCtx)
        XCTAssertTrue(defViolations.contains(where: { $0.contains("Wrong-color defense claim") && $0.contains("e5") }))
    }
}
