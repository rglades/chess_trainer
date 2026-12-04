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
}
