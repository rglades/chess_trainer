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

/// Actor wrapping `ChessKitEngine.Engine(type: .stockfish)` with:
/// 1. An explicit FIFO exclusive queue so overlapping callers never interleave UCI commands.
/// 2. A single uncancellable background `readerTask` over `engine.responseStream`, so cancelling
///    a caller's `Task` never terminates the underlying `AsyncStream`.
public actor StockfishService: ChessEngineProtocol {
    private struct SearchResult: Sendable {
        let bestUCI: String
        let depth: Int
        let score: EngineResponse.Info.Score?
        let pv: [String]
    }

    private struct ActiveSearchState {
        var bestDepth: Int = 0
        var latestScore: EngineResponse.Info.Score?
        var latestPV: [String] = []
        let continuation: CheckedContinuation<SearchResult, Error>
    }

    private let engine: Engine
    private var isStarted = false
    private var lastAppliedDifficulty: DifficultyConfig?
    private var readerTask: Task<Void, Never>?

    private var readyWaiter: CheckedContinuation<Void, Error>?
    private var activeSearch: ActiveSearchState?

    // Non-reentrant FIFO mutex state
    private var isBusy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init(loggingEnabled: Bool = false) {
        self.engine = Engine(type: .stockfish, loggingEnabled: loggingEnabled)
    }

    private func withExclusiveAccess<T>(_ operation: () async throws -> T) async throws -> T {
        if isBusy {
            await withCheckedContinuation { continuation in
                waiters.append(continuation)
            }
        }
        isBusy = true
        defer {
            if !waiters.isEmpty {
                let next = waiters.removeFirst()
                next.resume()
            } else {
                isBusy = false
            }
        }
        return try await operation()
    }

    public func start() async throws {
        try await withExclusiveAccess {
            try await startLocked()
        }
    }

    public func stop() async {
        if isBusy {
            await withCheckedContinuation { continuation in
                waiters.append(continuation)
            }
        }
        isBusy = true
        defer {
            if !waiters.isEmpty {
                let next = waiters.removeFirst()
                next.resume()
            } else {
                isBusy = false
            }
        }
        readerTask?.cancel()
        readerTask = nil
        handleStreamEnded()
        await engine.stop()
        isStarted = false
        lastAppliedDifficulty = nil
    }

    public func bestMove(fen: String, difficulty: DifficultyConfig) async throws -> EngineAnalysis {
        try await withExclusiveAccess {
            try await startLocked()
            try await applyDifficultyLocked(difficulty)
            return try await runSearchLocked(
                fen: fen,
                depth: difficulty.mode == .skillLevel ? difficulty.depthCap : nil,
                moveTimeMs: difficulty.moveTimeMs
            )
        }
    }

    public func analyze(fen: String, depth: Int = 14, moveTimeMs: Int = 800) async throws -> EngineAnalysis {
        try await withExclusiveAccess {
            try await analyzeLocked(fen: fen, depth: depth, moveTimeMs: moveTimeMs)
        }
    }

    public func evaluateVariation(fen: String, moveSAN: String, depth: Int = 10) async throws -> VariationEvaluation {
        try await withExclusiveAccess {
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
            let analysis = try await analyzeLocked(fen: nextFEN, depth: depth, moveTimeMs: 450)

            return VariationEvaluation(
                candidateMoveSAN: moveSAN,
                evaluation: analysis.evaluation,
                opponentBestReplySAN: analysis.bestMoveSAN.isEmpty ? nil : analysis.bestMoveSAN,
                continuationSAN: analysis.principalVariationSAN,
                depth: analysis.depth
            )
        }
    }

    // MARK: - Single Uncancellable Stream Reader

    private func handleResponse(_ response: EngineResponse) {
        switch response {
        case .readyok:
            if let waiter = readyWaiter {
                readyWaiter = nil
                waiter.resume()
            }
        case let .info(info):
            guard var search = activeSearch else { return }
            if let infoDepth = info.depth, infoDepth >= search.bestDepth {
                search.bestDepth = infoDepth
                if let score = info.score {
                    search.latestScore = score
                }
                if let pv = info.pv, !pv.isEmpty {
                    search.latestPV = pv
                }
            } else {
                if search.latestScore == nil, let score = info.score {
                    search.latestScore = score
                }
                if search.latestPV.isEmpty, let pv = info.pv, !pv.isEmpty {
                    search.latestPV = pv
                }
            }
            activeSearch = search
        case let .bestmove(bestUCI, _):
            if let search = activeSearch {
                activeSearch = nil
                search.continuation.resume(
                    returning: SearchResult(
                        bestUCI: bestUCI,
                        depth: search.bestDepth,
                        score: search.latestScore,
                        pv: search.latestPV
                    )
                )
            }
        default:
            break
        }
    }

    private func handleStreamEnded() {
        if let waiter = readyWaiter {
            readyWaiter = nil
            waiter.resume(throwing: EngineError.engineStopped)
        }
        if let search = activeSearch {
            activeSearch = nil
            search.continuation.resume(throwing: EngineError.engineStopped)
        }
    }

    private func waitForReadyLocked() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            readyWaiter = continuation
        }
    }

    // MARK: - Locked UCI Helpers (must only be called inside `withExclusiveAccess`)

    private func startLocked() async throws {
        if isStarted, await engine.isRunning, readerTask != nil {
            return
        }

        readerTask?.cancel()
        readerTask = nil

        await engine.start()
        guard let stream = await engine.responseStream else {
            throw EngineError.engineStopped
        }

        // Launch a single detached reader task that outlives individual cancelled searches.
        let task = Task { [weak self] in
            for await response in stream {
                await self?.handleResponse(response)
            }
            await self?.handleStreamEnded()
        }
        readerTask = task

        // Wait for ChessKitEngine's initial `.uci` -> `.isready` -> `.readyok` handshake.
        try await waitForReadyLocked()
        while await !engine.isRunning {
            try await Task.sleep(for: .milliseconds(5))
        }
        await configureNNUELocked()
        isStarted = true
    }

    private func analyzeLocked(fen: String, depth: Int, moveTimeMs: Int) async throws -> EngineAnalysis {
        try await startLocked()
        let fullStrength = DifficultyPreset.maximum.config
        try await applyDifficultyLocked(fullStrength)
        return try await runSearchLocked(fen: fen, depth: depth, moveTimeMs: moveTimeMs)
    }

    private func configureNNUELocked() async {
        if let evalFile = Self.findNNUEURL(named: "nn-1111cefa1111") {
            await engine.send(command: .setoption(id: "EvalFile", value: evalFile.path))
        }
        if let evalSmall = Self.findNNUEURL(named: "nn-37f18f62d772") {
            await engine.send(command: .setoption(id: "EvalFileSmall", value: evalSmall.path))
        }
        await engine.send(command: .isready)
        try? await waitForReadyLocked()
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

    private func applyDifficultyLocked(_ config: DifficultyConfig) async throws {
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
        try await waitForReadyLocked()
        lastAppliedDifficulty = config
    }

    private func runSearchLocked(fen: String, depth: Int?, moveTimeMs: Int?) async throws -> EngineAnalysis {
        guard let position = Position(fen: fen) else {
            throw EngineError.invalidFEN(fen)
        }

        try Task.checkCancellation()

        await engine.send(command: .position(.fen(fen)))
        await engine.send(command: .go(depth: depth, movetime: moveTimeMs))

        let engineRef = engine
        let result: SearchResult = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                activeSearch = ActiveSearchState(continuation: continuation)
            }
        } onCancel: {
            Task {
                await engineRef.send(command: .stop)
            }
        }

        try Task.checkCancellation()
        guard result.bestUCI != "(none)" else {
            throw EngineError.noBestMoveReturned
        }

        let pvUCI = result.pv.isEmpty ? [result.bestUCI] : result.pv
        let pvSAN = Self.convertUCILineToSAN(uciMoves: pvUCI, startingPosition: position)
        let bestSAN = Self.convertUCIMoveToSAN(uciMove: result.bestUCI, in: position) ?? pvSAN.first ?? result.bestUCI

        let cpInt = result.score?.cp.map { Int($0.rounded()) }
        let evaluation = EngineEvaluation.fromSideToMove(
            centipawns: cpInt,
            mate: result.score?.mate,
            sideToMove: position.sideToMove
        )

        return EngineAnalysis(
            fen: fen,
            bestMoveUCI: result.bestUCI,
            bestMoveSAN: bestSAN,
            evaluation: evaluation,
            principalVariationUCI: pvUCI,
            principalVariationSAN: pvSAN,
            depth: max(result.depth, 1)
        )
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
