import ChessKit
import ChessKitEngine
import Foundation

public enum EngineError: Error, LocalizedError, Sendable {
    case invalidFEN(String)
    case illegalMove(String)
    case engineStopped
    case noBestMoveReturned

    public var errorDescription: String? {
        switch self {
        case let .invalidFEN(fen): "Invalid FEN: \(fen)"
        case let .illegalMove(move): "Illegal move: \(move)"
        case .engineStopped: "Chess engine is not running."
        case .noBestMoveReturned: "Engine did not return a best move."
        }
    }
}

/// Abstraction over Stockfish for testability and clean actor isolation.
public protocol ChessEngineProtocol: Sendable {
    func start() async throws
    func stop() async
    func bestMove(fen: String, difficulty: DifficultyConfig) async throws -> EngineAnalysis
    func analyze(fen: String, depth: Int, moveTimeMs: Int) async throws -> EngineAnalysis
    func evaluateVariation(fen: String, moveSAN: String, depth: Int) async throws -> VariationEvaluation
}

/// Actor wrapping `ChessKitEngine.Engine(type: .stockfish)` to serialize UCI commands and responses.
public actor StockfishService: ChessEngineProtocol {
    private let engine: Engine
    private var isStarted = false
    private var lastAppliedDifficulty: DifficultyConfig?

    public init(loggingEnabled: Bool = false) {
        self.engine = Engine(type: .stockfish, loggingEnabled: loggingEnabled)
    }

    public func start() async throws {
        if isStarted, await engine.isRunning {
            return
        }

        await engine.start()
        guard let stream = await engine.responseStream else {
            throw EngineError.engineStopped
        }

        // ChessKitEngine sends `.uci` and `.isready` automatically during start().
        // Wait for `.readyok` and initial setup completion.
        for await response in stream {
            if case .readyok = response {
                while await !engine.isRunning {
                    try await Task.sleep(for: .milliseconds(5))
                }
                await configureNNUE()
                isStarted = true
                return
            }
        }
        throw EngineError.engineStopped
    }

    public func stop() async {
        await engine.stop()
        isStarted = false
        lastAppliedDifficulty = nil
    }

    public func bestMove(fen: String, difficulty: DifficultyConfig) async throws -> EngineAnalysis {
        try await start()
        try await applyDifficulty(difficulty)
        return try await runSearch(
            fen: fen,
            depth: difficulty.mode == .skillLevel ? difficulty.depthCap : nil,
            moveTimeMs: difficulty.moveTimeMs
        )
    }

    public func analyze(fen: String, depth: Int = 14, moveTimeMs: Int = 800) async throws -> EngineAnalysis {
        try await start()
        // Always analyze at full strength for objective hints/explanations.
        let fullStrength = DifficultyPreset.maximum.config
        try await applyDifficulty(fullStrength)
        return try await runSearch(fen: fen, depth: depth, moveTimeMs: moveTimeMs)
    }

    public func evaluateVariation(fen: String, moveSAN: String, depth: Int = 10) async throws -> VariationEvaluation {
        guard let position = Position(fen: fen) else {
            throw EngineError.invalidFEN(fen)
        }
        guard let move = Move(san: moveSAN, position: position) else {
            throw EngineError.illegalMove(moveSAN)
        }

        var board = Board(position: position)
        guard let executedMove = board.move(pieceAt: move.start, to: move.end) else {
            throw EngineError.illegalMove(moveSAN)
        }
        if case .promotion = board.state, let promoted = move.promotedPiece {
            _ = board.completePromotion(of: executedMove, to: promoted.kind)
        }

        let nextFEN = FENParser.convert(position: board.position)
        let analysis = try await analyze(fen: nextFEN, depth: depth, moveTimeMs: 450)

        return VariationEvaluation(
            candidateMoveSAN: moveSAN,
            evaluation: analysis.evaluation,
            opponentBestReplySAN: analysis.bestMoveSAN.isEmpty ? nil : analysis.bestMoveSAN,
            continuationSAN: analysis.principalVariationSAN,
            depth: analysis.depth
        )
    }

    // MARK: - Private UCI Helpers

    private func configureNNUE() async {
        if let evalFile = Self.findNNUEURL(named: "nn-1111cefa1111") {
            await engine.send(command: .setoption(id: "EvalFile", value: evalFile.path))
        }
        if let evalSmall = Self.findNNUEURL(named: "nn-37f18f62d772") {
            await engine.send(command: .setoption(id: "EvalFileSmall", value: evalSmall.path))
        }
    }

    private static func findNNUEURL(named name: String) -> URL? {
        if let url = Bundle.module.url(forResource: name, withExtension: "nnue", subdirectory: "NNUE") {
            return url
        }
        if let url = Bundle.module.url(forResource: name, withExtension: "nnue") {
            return url
        }
        return Bundle.main.url(forResource: name, withExtension: "nnue")
    }

    private func applyDifficulty(_ config: DifficultyConfig) async throws {
        if lastAppliedDifficulty == config { return }

        switch config.mode {
        case .elo:
            await engine.send(command: .setoption(id: "UCI_LimitStrength", value: "true"))
            await engine.send(command: .setoption(id: "UCI_Elo", value: "\(config.elo)"))
        case .skillLevel:
            await engine.send(command: .setoption(id: "UCI_LimitStrength", value: "false"))
            await engine.send(command: .setoption(id: "Skill Level", value: "\(config.skillLevel)"))
        }

        await engine.send(command: .isready)
        guard let stream = await engine.responseStream else {
            throw EngineError.engineStopped
        }
        for await response in stream {
            if case .readyok = response {
                lastAppliedDifficulty = config
                return
            }
        }
        throw EngineError.engineStopped
    }

    private func runSearch(fen: String, depth: Int?, moveTimeMs: Int?) async throws -> EngineAnalysis {
        guard let position = Position(fen: fen) else {
            throw EngineError.invalidFEN(fen)
        }
        guard let stream = await engine.responseStream else {
            throw EngineError.engineStopped
        }

        await engine.send(command: .position(.fen(fen)))
        await engine.send(command: .go(depth: depth, movetime: moveTimeMs))

        var bestDepth = 0
        var latestScore: EngineResponse.Info.Score?
        var latestPV: [String] = []

        for await response in stream {
            switch response {
            case let .info(info):
                if let infoDepth = info.depth, infoDepth >= bestDepth {
                    bestDepth = infoDepth
                    if let score = info.score {
                        latestScore = score
                    }
                    if let pv = info.pv, !pv.isEmpty {
                        latestPV = pv
                    }
                } else {
                    if latestScore == nil, let score = info.score {
                        latestScore = score
                    }
                    if latestPV.isEmpty, let pv = info.pv, !pv.isEmpty {
                        latestPV = pv
                    }
                }
            case let .bestmove(bestUCI, _):
                guard bestUCI != "(none)" else {
                    throw EngineError.noBestMoveReturned
                }
                let pvUCI = latestPV.isEmpty ? [bestUCI] : latestPV
                let pvSAN = Self.convertUCILineToSAN(uciMoves: pvUCI, startingPosition: position)
                let bestSAN = Self.convertUCIMoveToSAN(uciMove: bestUCI, in: position) ?? pvSAN.first ?? bestUCI

                let cpInt = latestScore?.cp.map { Int($0.rounded()) }
                let evaluation = EngineEvaluation.fromSideToMove(
                    centipawns: cpInt,
                    mate: latestScore?.mate,
                    sideToMove: position.sideToMove
                )

                return EngineAnalysis(
                    fen: fen,
                    bestMoveUCI: bestUCI,
                    bestMoveSAN: bestSAN,
                    evaluation: evaluation,
                    principalVariationUCI: pvUCI,
                    principalVariationSAN: pvSAN,
                    depth: max(bestDepth, 1)
                )
            default:
                break
            }
        }

        throw EngineError.engineStopped
    }

    // MARK: - UCI <-> SAN Conversion

    /// Converts a single UCI move string (e.g. "e2e4", "e7e8q") into SAN using ChessKit.
    public static func convertUCIMoveToSAN(uciMove: String, in position: Position) -> String? {
        guard let move = EngineLANParser.parse(move: uciMove, for: position.sideToMove, in: position) else {
            return nil
        }
        var board = Board(position: position)
        guard let executed = board.move(pieceAt: move.start, to: move.end) else {
            return nil
        }
        if case .promotion = board.state, let promoted = move.promotedPiece {
            return board.completePromotion(of: executed, to: promoted.kind).san
        }
        return executed.san
    }

    /// Converts a sequence of UCI moves into SAN moves starting from `startingPosition`.
    public static func convertUCILineToSAN(uciMoves: [String], startingPosition: Position) -> [String] {
        var board = Board(position: startingPosition)
        var result: [String] = []
        result.reserveCapacity(uciMoves.count)

        for uci in uciMoves {
            let color = board.position.sideToMove
            guard let move = EngineLANParser.parse(move: uci, for: color, in: board.position),
                  let executed = board.move(pieceAt: move.start, to: move.end)
            else {
                break
            }
            if case .promotion = board.state, let promoted = move.promotedPiece {
                let completed = board.completePromotion(of: executed, to: promoted.kind)
                result.append(completed.san)
            } else {
                result.append(executed.san)
            }
        }

        return result
    }
}
