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
}
