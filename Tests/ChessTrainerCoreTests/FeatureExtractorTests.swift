import ChessKit
import ChessTrainerCore
import XCTest

final class FeatureExtractorTests: XCTestCase {
    func testMaterialBalance() {
        let fen = "4k3/8/8/8/8/8/8/R3K3 w - - 0 1"
        let position = Position(fen: fen)!
        let features = FeatureExtractor.extract(position: position)
        XCTAssertEqual(features.materialBalanceWhite, 5)
        XCTAssertTrue(features.materialSummary.contains("White is up +5"))
    }

    func testAbsolutePinDetection() {
        // White bishop on b5 pins Black knight on c6 to Black king on d7.
        let fen = "8/3k4/2n5/1B6/8/8/8/4K3 w - - 0 1"
        let position = Position(fen: fen)!
        let features = FeatureExtractor.extract(position: position)

        XCTAssertEqual(features.pins.count, 1)
        let pin = features.pins[0]
        XCTAssertEqual(pin.pinnerPiece, "bishop")
        XCTAssertEqual(pin.pinnedPiece, "knight")
        XCTAssertEqual(pin.pinnedSquare, "c6")
        XCTAssertEqual(pin.targetPiece, "king")
        XCTAssertTrue(pin.isAbsolute)
        XCTAssertEqual(pin.lineDirection, "diagonal")
    }

    func testHangingPieceDetection() {
        // Black knight on e5 is attacked by White rook on e1 and undefended.
        let fen = "4k3/8/8/4n3/8/8/8/4R1K1 w - - 0 1"
        let position = Position(fen: fen)!
        let features = FeatureExtractor.extract(position: position, recommendedMoveSAN: "Rxe5+")

        XCTAssertTrue(features.hangingPieces.contains { $0.square == "e5" && $0.pieceName == "knight" })
        XCTAssertTrue(features.recommendedMoveGivesCheck)
        XCTAssertEqual(features.recommendedMoveCaptures, "captures knight on e5")
    }

    func testCheckmateDetection() {
        let mateFen = "r1bqkb1r/pppp1ppp/2n2n2/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR w KQkq - 4 4"
        let matePos = Position(fen: mateFen)!
        let mateFeatures = FeatureExtractor.extract(position: matePos, recommendedMoveSAN: "Qxf7#")

        XCTAssertTrue(mateFeatures.recommendedMoveIsCheckmate)
        XCTAssertTrue(mateFeatures.recommendedMoveGivesCheck)
        XCTAssertTrue(mateFeatures.tacticalMotifs.contains("checkmate"))
    }

    func testPawnStructureDetection() {
        let fen = "4k3/8/8/7P/8/2P5/2P5/4K3 w - - 0 1"
        let position = Position(fen: fen)!
        let features = FeatureExtractor.extract(position: position)

        XCTAssertEqual(features.pawnStructure.whiteDoubledFiles, ["c"])
        XCTAssertTrue(features.pawnStructure.whiteIsolated.contains("c2"))
        XCTAssertTrue(features.pawnStructure.whiteIsolated.contains("h5"))
        XCTAssertTrue(features.pawnStructure.whitePassed.contains("h5"))
    }

    func testRecommendedMoveSummaryAndFactSheetMoveDetailSuppression() {
        // Quiet move
        let quiet = FeatureExtractor.extract(position: .standard, recommendedMoveSAN: "e4")
        XCTAssertEqual(quiet.recommendedMoveSummary, "White pawn moves quietly from e2 to e4 (non-capturing move)")
        XCTAssertTrue(quiet.formattedFactSheet(includeMoveDetails: true).contains("Recommended move action:"))
        XCTAssertFalse(quiet.formattedFactSheet(includeMoveDetails: false).contains("Recommended move action:"))

        // Castling
        let castlePos = Position(fen: "r3k2r/pppppppp/8/8/8/8/PPPPPPPP/R3K2R w KQkq - 0 1")!
        let castle = FeatureExtractor.extract(position: castlePos, recommendedMoveSAN: "O-O")
        XCTAssertTrue(castle.recommendedMoveIsCastling)
        XCTAssertEqual(castle.recommendedMoveSummary, "White castles the king to safety (O-O)")

        // Quiet promotion
        let promoPos = Position(fen: "4k3/P7/8/8/8/8/8/4K3 w - - 0 1")!
        let promo = FeatureExtractor.extract(position: promoPos, recommendedMoveSAN: "a8=Q+")
        XCTAssertEqual(promo.recommendedMoveSummary, "White pawn moves from a7 to a8 and promotes to a queen")
        XCTAssertTrue(promo.tacticalMotifs.contains("pawn promotion"))
    }

    func test2DMoveDeltaPlainEnglishPVAndBoardOverlays() {
        // Horwitz-style position: White knight on e2 -> Nf4 attacks Black knight on g6 and pawn on e6.
        let fen = "r2qk2r/pbppbppp/1p2pnn1/2B2pB1/3P4/2P1P3/PP1NNPPP/R2Q1RK1 w kq - 0 9"
        let position = Position(fen: fen)!
        let features = FeatureExtractor.extract(position: position, recommendedMoveSAN: "Nf4")

        XCTAssertNotNil(features.move2DDelta)
        XCTAssertEqual(features.move2DDelta?.originSquare, "e2")
        XCTAssertEqual(features.move2DDelta?.destinationSquare, "f4")
        XCTAssertTrue(features.move2DDelta?.newlyAttackedEnemies.contains("Black knight on g6") == true)
        XCTAssertTrue(features.move2DDelta?.newlyAttackedEnemies.contains("Black pawn on e6") == true)
        XCTAssertGreaterThan(features.move2DDelta?.mobilityAfter ?? 0, features.move2DDelta?.mobilityBefore ?? 0)

        let pvSteps = FeatureExtractor.describePrincipalVariation(fen: fen, pvUCI: ["e2f4", "g6f4"])
        XCTAssertEqual(pvSteps.count, 2)
        XCTAssertTrue(pvSteps[0].contains("White plays Nf4"))
        XCTAssertTrue(pvSteps[1].contains("captures knight on f4"))

        // Level 1 & Level 2 must NOT have arrows or destination square highlights.
        let l1Overlay = FeatureExtractor.buildBoardOverlay(for: .nudge, features: features, opponentThreat: nil, pvUCI: ["e2f4", "g6f4"])
        XCTAssertTrue(l1Overlay.arrows.isEmpty)
        XCTAssertEqual(l1Overlay.highlights.first?.square, "e2")

        let l2Overlay = FeatureExtractor.buildBoardOverlay(for: .idea, features: features, opponentThreat: nil, pvUCI: ["e2f4", "g6f4"])
        XCTAssertTrue(l2Overlay.arrows.isEmpty)
        XCTAssertFalse(l2Overlay.highlights.contains { $0.square == "f4" })
        XCTAssertTrue(l2Overlay.highlights.contains { $0.square == "g6" && $0.role == .imbalanceTarget })

        let l3Overlay = FeatureExtractor.buildBoardOverlay(for: .reveal, features: features, opponentThreat: nil, pvUCI: ["e2f4", "g6f4"])
        XCTAssertEqual(l3Overlay.arrows.first, BoardArrowOverlay(fromSquare: "e2", toSquare: "f4", role: .primaryMove))
    }

    func testAttackedPieceDefensiveRetreatDetection() {
        // Screenshot 1/2: White bishop on g5 attacked by Black knight on e4 -> Bf4
        let bf4Fen = "rnbqkb1r/ppp1pppp/8/3p2B1/3Pn3/2P5/PP2PPPP/RN1QKBNR w KQkq - 0 5"
        let bf4Pos = Position(fen: bf4Fen)!
        let bf4Feat = FeatureExtractor.extract(position: bf4Pos, recommendedMoveSAN: "Bf4")
        XCTAssertEqual(bf4Feat.move2DDelta?.isDefensiveRetreat, true)
        XCTAssertEqual(bf4Feat.move2DDelta?.movingPieceUnderAttackBy, ["Black knight on e4"])

        let bf4Overlay = FeatureExtractor.buildBoardOverlay(for: .nudge, features: bf4Feat, opponentThreat: nil, pvUCI: ["g5f4"])
        XCTAssertTrue(bf4Overlay.highlights.contains { $0.square == "g5" && $0.role == .threat })

        // Screenshot 3: White bishop on f4 attacked by Black pawn on g5 -> Bc1
        let bc1Fen = "rnbqkb1r/ppp1pp1p/8/3p2p1/3PnB2/2P5/PP2PPPP/RN1QKBNR w KQkq - 0 6"
        let bc1Pos = Position(fen: bc1Fen)!
        let bc1Feat = FeatureExtractor.extract(position: bc1Pos, recommendedMoveSAN: "Bc1")
        XCTAssertEqual(bc1Feat.move2DDelta?.isDefensiveRetreat, true)
        XCTAssertEqual(bc1Feat.move2DDelta?.movingPieceUnderAttackBy, ["Black pawn on g5"])
    }

    func testPawnBreakAndPositionalPlanDetection() {
        let alekhineFEN = "rnbq1rk1/ppp1ppbp/3p1np1/8/3PP3/3B1N2/PPPBQPPP/RN2K2R b KQ - 0 7"
        let pos = Position(fen: alekhineFEN)!
        let features = FeatureExtractor.extract(position: pos, recommendedMoveSAN: "c5")

        guard let plan = features.positionalPlan else {
            return XCTFail("Expected non-nil positionalPlan")
        }
        XCTAssertTrue(plan.friendlyPawnBreaks.contains(where: { $0.pawnSquare == "c7" && $0.targetEnemyPawns.contains("d4") }))
        XCTAssertTrue(plan.centerControlSummary.contains("d4"))
        XCTAssertTrue(plan.strategicPlanLine.contains("c7"))
        XCTAssertFalse(plan.strategicPlanLine.contains("c5"), "strategicPlanLine must not leak destination square c5")
    }
}
