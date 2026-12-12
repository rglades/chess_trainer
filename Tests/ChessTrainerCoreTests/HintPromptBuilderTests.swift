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

        let ideaPrompt = HintPromptBuilder.buildPrompt(
            for: GroundedHintContext(analysis: analysis, features: features, sideToMove: .black, level: .idea)
        )
        XCTAssertTrue(ideaPrompt.contains("C50 Italian Game"))
        XCTAssertTrue(ideaPrompt.contains("Avoid revealing the exact move Bc5"))
        XCTAssertTrue(ideaPrompt.contains("Expected continuation (SAN): Bc5 c3"))

        let revealPrompt = HintPromptBuilder.buildPrompt(
            for: GroundedHintContext(analysis: analysis, features: features, sideToMove: .black, level: .reveal)
        )
        XCTAssertTrue(revealPrompt.contains("Level 2: Reveal"))
        XCTAssertTrue(revealPrompt.contains("Clearly reveal Bc5 as the best move"))
    }

    func testCompactOnDevicePromptDietByLevel() {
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

        let ideaCtx = GroundedHintContext(analysis: analysis, features: features, sideToMove: .black, level: .idea)
        let fullIdea = HintPromptBuilder.buildPrompt(for: ideaCtx)
        let compactIdea = HintPromptBuilder.buildCompactOnDevicePrompt(for: ideaCtx)
        XCTAssertLessThan(compactIdea.count, fullIdea.count)
        XCTAssertTrue(compactIdea.contains("Piece to focus on: Black's bishop on f8"))
        XCTAssertTrue(compactIdea.contains("Classical teaching card ("))
        XCTAssertTrue(compactIdea.contains("How to think about the move:"))
        XCTAssertFalse(compactIdea.contains("Active squares (ONLY mention squares from this list): a1"))
        XCTAssertFalse(compactIdea.contains("Bc5"))
        XCTAssertFalse(compactIdea.contains("Do NOT reveal"))

        let revealCtx = GroundedHintContext(analysis: analysis, features: features, sideToMove: .black, level: .reveal)
        let compactReveal = HintPromptBuilder.buildCompactOnDevicePrompt(for: revealCtx)
        XCTAssertTrue(compactReveal.contains("Best move to reveal: Bc5"))
        XCTAssertFalse(compactReveal.contains("Expected continuation:"))
    }

    func testExternalAICoachPrompt() {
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

        let prompt = HintPromptBuilder.buildExternalAICoachPrompt(
            fen: fen,
            sanHistory: ["e4", "e5", "Nf3", "Nc6", "Bc4"],
            sideToMove: .black,
            analysis: analysis,
            features: features,
            opponentThreat: nil,
            plainEnglishPV: ["Black plays Bc5 (bishop f8->c5)"],
            question: "Why not Nf6?"
        )
        XCTAssertTrue(prompt.contains("Position (FEN): \(fen)"))
        XCTAssertTrue(prompt.contains("1. e4 e5 2. Nf3 Nc6 3. Bc4"))
        XCTAssertTrue(prompt.contains("Top Move & Line: Bc5 | Bc5 c3"))
        XCTAssertTrue(prompt.contains("My specific question: Why not Nf6?"))
    }
}
