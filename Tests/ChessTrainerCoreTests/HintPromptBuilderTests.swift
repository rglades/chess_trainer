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
        XCTAssertTrue(nudgePrompt.contains("Avoid revealing the move Bc5"))
        XCTAssertTrue(nudgePrompt.contains("Expected continuation (SAN): Bc5 c3"))

        let revealPrompt = HintPromptBuilder.buildPrompt(
            for: GroundedHintContext(analysis: analysis, features: features, sideToMove: .black, level: .reveal)
        )
        XCTAssertTrue(revealPrompt.contains("Level 3: Reveal"))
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

        let nudgeCtx = GroundedHintContext(analysis: analysis, features: features, sideToMove: .black, level: .nudge)
        let fullNudge = HintPromptBuilder.buildPrompt(for: nudgeCtx)
        let compactNudge = HintPromptBuilder.buildCompactOnDevicePrompt(for: nudgeCtx)
        XCTAssertLessThan(compactNudge.count, fullNudge.count)
        XCTAssertTrue(compactNudge.contains("bishop on f8"))
        XCTAssertFalse(compactNudge.contains("Bc5"))

        let ideaCtx = GroundedHintContext(analysis: analysis, features: features, sideToMove: .black, level: .idea)
        let compactIdea = HintPromptBuilder.buildCompactOnDevicePrompt(for: ideaCtx)
        XCTAssertTrue(compactIdea.contains("Piece to focus on: Black's bishop on f8"))
        XCTAssertTrue(compactIdea.contains("Overarching theme ("))
        XCTAssertTrue(compactIdea.contains("How to think about the move:"))
        XCTAssertFalse(compactIdea.contains("Target enemy pieces/squares"))
        XCTAssertFalse(compactIdea.contains("Bc5"))
        XCTAssertFalse(compactIdea.contains("Do NOT reveal"))

        let revealCtx = GroundedHintContext(analysis: analysis, features: features, sideToMove: .black, level: .reveal)
        let compactReveal = HintPromptBuilder.buildCompactOnDevicePrompt(for: revealCtx)
        XCTAssertTrue(compactReveal.contains("Best move to reveal: Bc5"))
        XCTAssertTrue(compactReveal.contains("Expected continuation: Bc5 c3"))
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
