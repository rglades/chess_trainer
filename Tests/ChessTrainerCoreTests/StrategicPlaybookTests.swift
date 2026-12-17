import ChessKit
import ChessTrainerCore
import XCTest

final class StrategicPlaybookTests: XCTestCase {
    func testBundledPlaybookLoadsUniqueWellFormedCardsWithoutGuardConflicts() {
        let playbook = StrategicPlaybook.shared
        XCTAssertGreaterThanOrEqual(playbook.cards.count, 50, "Expected comprehensive distilled playbook")

        let ids = playbook.cards.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "Every coaching card ID must be unique")

        let titles = playbook.cards.map(\.title)
        XCTAssertEqual(Set(titles).count, titles.count, "Every coaching card title must be unique")

        let forbiddenPhrases = [
            "winning move", "winning advantage", "decisive advantage", "crushing",
            "dominating", "clear advantage", "easily wins", "wins on the spot",
            "losing move", "blunder", "desperate", "lost position",
            "completely lost", "gives away the game"
        ]

        for card in playbook.cards {
            XCTAssertFalse(card.positionalInsight.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty insight on \(card.id)")
            XCTAssertFalse(card.moveGuidance.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty guidance on \(card.id)")
            XCTAssertFalse(card.sources.isEmpty, "Expected classical/open-source attribution on \(card.id)")

            let allowedAuthors = ["capablanca", "nimzowitsch", "emanuel lasker", "edward lasker", "steinitz"]
            for source in card.sources {
                let lowerSource = source.lowercased()
                XCTAssertFalse(lowerSource.contains("wikibooks"), "Unexpected Wikibooks source on \(card.id): \(source)")
                XCTAssertFalse(lowerSource.contains("chessprogramming"), "Unexpected Chessprogramming source on \(card.id): \(source)")
                XCTAssertFalse(lowerSource.contains("lichess"), "Unexpected Lichess source on \(card.id): \(source)")
                XCTAssertTrue(
                    allowedAuthors.contains(where: { lowerSource.contains($0) }),
                    "Source '\(source)' on \(card.id) is outside the 5 approved classics"
                )
            }

            let combined = (card.positionalInsight + " " + card.moveGuidance).lowercased()
            for phrase in forbiddenPhrases {
                XCTAssertFalse(combined.contains(phrase), "Card \(card.id) contains guard-conflicting phrase '\(phrase)'")
            }
        }
    }

    func testOutpostOpenFileAndMoveImpactDetection() {
        // Boleslavsky-style hole on d5: White pawn on e4 supports d5, Black pawn on d6 (no Black c- or e-pawn to challenge d5); c-file is open.
        let fen = "2r3k1/pp3ppp/3p4/8/4P3/2N5/PP3PPP/2R3K1 w - - 0 1"
        let position = Position(fen: fen)!
        let features = FeatureExtractor.extract(position: position, recommendedMoveSAN: "Nd5")

        XCTAssertTrue(features.imbalances.openFiles.contains("c"))
        XCTAssertTrue(features.imbalances.whiteAvailableOutpostSquares.contains("d5"))
        XCTAssertTrue(features.tacticalMotifs.contains("outpost"))
        XCTAssertTrue(features.matchedPlaybookCardIDs.contains("knight_outpost"))
        XCTAssertTrue(features.matchedPlaybookCardIDs.contains("rook_open_file"))

        // Move-specific strategic impact must only appear when includeMoveDetails == true (Level 3).
        let level2Sheet = features.formattedFactSheet(includeMoveDetails: false)
        let level3Sheet = features.formattedFactSheet(includeMoveDetails: true)
        XCTAssertFalse(level2Sheet.contains("Recommended move strategic impact:"))
        XCTAssertTrue(level3Sheet.contains("anchors knight on outpost d5"))
    }

    func testBishopPairBadBishopAndBackwardPawnDetection() {
        // White has bishop pair; Black has a hemmed-in light-squared bishop on c8 behind blocked central pawns d7/e6,
        // and Black d6 pawn is backward behind c5/e5? Let's test backward d6 + hemmed bishop separately.
        let fen = "2b3k1/pp4pp/2p1p3/3pP3/3P4/2B2B2/PP4PP/6K1 b - - 0 1"
        let pos = Position(fen: fen)!
        let blackFeatures = FeatureExtractor.extract(position: pos)

        XCTAssertEqual(blackFeatures.imbalances.bishopPairHolder, "White")
        XCTAssertTrue(blackFeatures.imbalances.blackBadBishops.contains("c8"))
        XCTAssertTrue(blackFeatures.matchedPlaybookCardIDs.contains("bad_bishop_rehabilitation"))

        // Backward pawn on d6: Black pawns on c5 and d6, White pawn on e5 controls d6's stop square d5.
        let backwardFen = "6k1/pp4pp/3p4/2p1P3/2P5/8/PP4PP/6K1 w - - 0 1"
        let backwardPos = Position(fen: backwardFen)!
        let whiteFeat = FeatureExtractor.extract(position: backwardPos)
        XCTAssertTrue(whiteFeat.pawnStructure.blackBackward.contains("d6"))
        XCTAssertTrue(whiteFeat.matchedPlaybookCardIDs.contains("backward_pawn_and_hole"))
    }

    func testSeventhRankBackRankAndEndgamePlaybookMatching() {
        // White rook infiltrates d7 against Black king trapped behind f7/g7/h7.
        let seventhFen = "3r2k1/pp3ppp/8/8/8/8/PP3PPP/3R2K1 w - - 0 1"
        let seventhPos = Position(fen: seventhFen)!
        let seventhFeat = FeatureExtractor.extract(position: seventhPos, recommendedMoveSAN: "Rd7")

        XCTAssertTrue(seventhFeat.imbalances.blackBackRankWeak)
        XCTAssertTrue(seventhFeat.matchedPlaybookCardIDs.contains("rook_seventh_rank"))
        XCTAssertTrue(seventhFeat.matchedPlaybookCardIDs.contains("tactical_back_rank_weakness"))
        XCTAssertTrue(seventhFeat.matchedPlaybookCardIDs.contains("endgame_cutting_off_enemy_king"))

        // Pure King + Pawn endgame triggers opposition & king activation cards.
        let kpFen = "4k3/8/8/8/4P3/8/8/4K3 w - - 0 1"
        let kpPos = Position(fen: kpFen)!
        let kpFeat = FeatureExtractor.extract(position: kpPos, recommendedMoveSAN: "Ke2")

        XCTAssertEqual(kpFeat.imbalances.gamePhase, .endgame)
        XCTAssertTrue(kpFeat.matchedPlaybookCardIDs.contains("endgame_opposition_and_key_squares"))
        XCTAssertTrue(kpFeat.matchedPlaybookCardIDs.contains("endgame_king_activation"))
    }

    func testHintPromptBuilderInjectsRankedCardsAndDefensiveCardWhenWorse() {
        let fen = "2r3k1/pp3ppp/3p4/8/4P3/2N5/PP3PPP/2R3K1 w - - 0 1"
        let position = Position(fen: fen)!
        let features = FeatureExtractor.extract(position: position, recommendedMoveSAN: "Nd5")

        let equalAnalysis = EngineAnalysis(
            fen: fen,
            bestMoveUCI: "c3d5",
            bestMoveSAN: "Nd5",
            evaluation: .centipawns(65),
            principalVariationUCI: ["c3d5", "c8c1"],
            principalVariationSAN: ["Nd5", "Rxc1+"],
            depth: 14
        )

        let ideaContext = GroundedHintContext(analysis: equalAnalysis, features: features, sideToMove: .white, level: .idea)
        let revealContext = GroundedHintContext(analysis: equalAnalysis, features: features, sideToMove: .white, level: .reveal)

        XCTAssertLessThanOrEqual(HintPromptBuilder.selectCoachingCards(for: ideaContext).count, 2)
        XCTAssertLessThanOrEqual(HintPromptBuilder.selectCoachingCards(for: revealContext).count, 1)

        let ideaPrompt = HintPromptBuilder.buildPrompt(for: ideaContext)
        XCTAssertTrue(ideaPrompt.contains("Strategic Coaching Principles"))
        XCTAssertTrue(ideaPrompt.contains("Establishing a Knight Outpost"))
        XCTAssertTrue(ideaPrompt.contains("How to approach the move:"))

        // Worse evaluation (-160 cp) should automatically inject Resilient Defense card.
        let worseAnalysis = EngineAnalysis(
            fen: fen,
            bestMoveUCI: "c3d5",
            bestMoveSAN: "Nd5",
            evaluation: .centipawns(-160),
            principalVariationUCI: ["c3d5"],
            principalVariationSAN: ["Nd5"],
            depth: 14
        )
        let worseContext = GroundedHintContext(analysis: worseAnalysis, features: features, sideToMove: .white, level: .idea)
        let worseCards = HintPromptBuilder.selectCoachingCards(for: worseContext)
        XCTAssertTrue(worseCards.contains { $0.id == "practical_defense_under_pressure" })
    }
}
