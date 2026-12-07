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

    func testCatchesMoveLeakOnNudge() {
        let context = makeContext(eval: .centipawns(30), level: .nudge, bestMoveSAN: "Nf3")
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
}
