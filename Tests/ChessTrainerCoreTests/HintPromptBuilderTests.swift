import ChessKit
import ChessTrainerCore
import XCTest

final class HintPromptBuilderTests: XCTestCase {
    func testPromptIncludesAllGroundingData() {
        let fen = "r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 3 3"
        let position = Position(fen: fen)!
        let opening = OpeningBook.shared.lookup(sanMoves: ["e4", "e5", "Nf3", "Nc6", "Bc4"])
        let features = FeatureExtractor.extract(position: position, recommendedMoveSAN: "Bc5", opening: opening)
        let analysis = EngineAnalysis(
            fen: fen,
            bestMoveUCI: "f8c5",
            bestMoveSAN: "Bc5",
            evaluation: .centipawns(25),
            principalVariationUCI: ["f8c5", "c2c3"],
            principalVariationSAN: ["Bc5", "c3"],
            depth: 14
        )

        let nudgePrompt = HintPromptBuilder.buildPrompt(
            for: GroundedHintContext(analysis: analysis, features: features, sideToMove: .black, level: .nudge)
        )
        XCTAssertTrue(nudgePrompt.contains("C50 Italian Game"))
        XCTAssertTrue(nudgePrompt.contains("DO NOT reveal the move Bc5"))
        XCTAssertTrue(nudgePrompt.contains("Principal variation (SAN): Bc5 c3"))

        let revealPrompt = HintPromptBuilder.buildPrompt(
            for: GroundedHintContext(analysis: analysis, features: features, sideToMove: .black, level: .reveal)
        )
        XCTAssertTrue(revealPrompt.contains("Level 3 Full Explanation"))
        XCTAssertTrue(revealPrompt.contains("state that Bc5 is the engine's recommended move"))
    }
}
