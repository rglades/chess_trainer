import ChessKit
import ChessTrainerCore
import XCTest

final class StockfishServiceTests: XCTestCase {
    func testMateInOne() async throws {
        let service = StockfishService()
        defer { Task { await service.stop() } }

        let fen = "r1bqkb1r/pppp1ppp/2n2n2/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR w KQkq - 4 4"
        let analysis = try await service.analyze(fen: fen, depth: 8, moveTimeMs: 600)

        XCTAssertEqual(analysis.bestMoveSAN, "Qxf7#")
        XCTAssertEqual(analysis.evaluation, .mate(1))
        XCTAssertEqual(analysis.principalVariationSAN.first, "Qxf7#")
    }

    func testEloLimitedMove() async throws {
        let service = StockfishService()
        defer { Task { await service.stop() } }

        let fen = FENParser.convert(position: .standard)
        let analysis = try await service.bestMove(fen: fen, difficulty: DifficultyPreset.intermediate.config)

        XCTAssertFalse(analysis.bestMoveUCI.isEmpty)
        XCTAssertFalse(analysis.bestMoveSAN.isEmpty)
        XCTAssertNotNil(Move(san: analysis.bestMoveSAN, position: .standard))
    }

    func testEvaluateVariation() async throws {
        let service = StockfishService()
        defer { Task { await service.stop() } }

        let fen = FENParser.convert(position: .standard)
        let variation = try await service.evaluateVariation(fen: fen, moveSAN: "e4", depth: 8)
        XCTAssertEqual(variation.candidateMoveSAN, "e4")
        XCTAssertNotNil(variation.opponentBestReplySAN)

        do {
            _ = try await service.evaluateVariation(fen: fen, moveSAN: "Qh8", depth: 6)
            XCTFail("Expected illegal move error")
        } catch is EngineError {
            // Expected
        }
    }
}
