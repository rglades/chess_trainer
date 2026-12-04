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
/// 2. A single uncancellable background `readerTask` over `engine.responseStream`.
/// 3. Pre-send state arming + watchdog recovery so fast `.readyok`/`.bestmove` replies arriving
///    during `await engine.send(...)` or `NSPipe` chunk boundaries in `ChessKitEngine` never hang.
public actor StockfishService: ChessEngineProtocol {
    private struct SearchResult: Sendable {
        let bestUCI: String
        let depth: Int
        let score: EngineResponse.Info.Score?
        let pv: [String]
    }

    private let engine: Engine
    private var isStarted = false
    private var lastAppliedDifficulty: DifficultyConfig?
    private var readerTask: Task<Void, Never>?
    private var streamGeneration: UInt64 = 0

    // Race-free `isready` tracking
    private var unconsumedReadyCount = 0
    private var readyWaiter: CheckedContinuation<Void, Error>?

    // Race-free `go` -> `bestmove` tracking
    private var isSearching = false
    private var searchWatchdogFired = false
    private var searchBestDepth = 0
    private var searchLatestScore: EngineResponse.Info.Score?
    private var searchLatestPV: [String] = []
    private var completedSearchResult: SearchResult?
    private var searchWaiter: CheckedContinuation<SearchResult, Error>?
    private var operationGeneration: UInt64 = 0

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
        streamGeneration &+= 1
        let stopGen = streamGeneration
        readerTask?.cancel()
        readerTask = nil
        handleStreamEnded(generation: stopGen)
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

    private func handleResponse(_ response: EngineResponse, generation: UInt64) {
        guard generation == streamGeneration else { return }
        switch response {
        case .readyok:
            if let waiter = readyWaiter {
                readyWaiter = nil
                waiter.resume()
            } else {
                unconsumedReadyCount += 1
            }

            // If this search's watchdog sent `.stop` + `.isready` because `ChessKitEngine` split
            // a `bestmove` across two pipe reads, Stockfish replying `.readyok` proves the search
            // has already finished. Only fire when `searchWatchdogFired` is true so a trailing
            // `.readyok` from a prior handshake can never end an active search early.
            if isSearching, searchWatchdogFired, let waiter = searchWaiter {
                isSearching = false
                searchWatchdogFired = false
                searchWaiter = nil
                if let fallbackMove = searchLatestPV.first {
                    let result = SearchResult(
                        bestUCI: fallbackMove,
                        depth: searchBestDepth,
                        score: searchLatestScore,
                        pv: searchLatestPV
                    )
                    waiter.resume(returning: result)
                } else {
                    waiter.resume(throwing: EngineError.noBestMoveReturned)
                }
            }

        case let .info(info):
            guard isSearching else { return }
            if let infoDepth = info.depth, infoDepth >= searchBestDepth {
                searchBestDepth = infoDepth
                if let score = info.score {
                    searchLatestScore = score
                }
                if let pv = info.pv, !pv.isEmpty {
                    searchLatestPV = pv
                }
            } else {
                if searchLatestScore == nil, let score = info.score {
                    searchLatestScore = score
                }
                if searchLatestPV.isEmpty, let pv = info.pv, !pv.isEmpty {
                    searchLatestPV = pv
                }
            }

        case let .bestmove(bestUCI, _):
            guard isSearching else { return }
            let result = SearchResult(
                bestUCI: bestUCI,
                depth: searchBestDepth,
                score: searchLatestScore,
                pv: searchLatestPV
            )
            isSearching = false
            if let waiter = searchWaiter {
                searchWaiter = nil
                waiter.resume(returning: result)
            } else {
                completedSearchResult = result
            }

        default:
            break
        }
    }

    private func handleStreamEnded(generation: UInt64) {
        guard generation == streamGeneration else { return }
        isSearching = false
        searchWatchdogFired = false
        operationGeneration &+= 1
        if let waiter = readyWaiter {
            readyWaiter = nil
            waiter.resume(throwing: EngineError.engineStopped)
        }
        if let waiter = searchWaiter {
            searchWaiter = nil
            waiter.resume(throwing: EngineError.engineStopped)
        }
    }

    /// Sends `.isready` (or awaits an in-flight handshake) without any suspension race,
    /// retrying `.isready` automatically if a pipe read ever splits `readyok\n`.
    private func sendAndWaitForReadyLocked(sendIsReady: Bool) async throws {
        if sendIsReady {
            unconsumedReadyCount = 0
            await engine.send(command: .isready)
        }

        if unconsumedReadyCount > 0 {
            unconsumedReadyCount -= 1
            return
        }

        operationGeneration &+= 1
        let generation = operationGeneration
        let watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(800))
                if Task.isCancelled { break }
                await self?.sendReadyWatchdogIfCurrent(generation: generation)
            }
        }
        defer {
            operationGeneration &+= 1
            watchdog.cancel()
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            if self.unconsumedReadyCount > 0 {
                self.unconsumedReadyCount -= 1
                continuation.resume()
            } else {
                self.readyWaiter = continuation
            }
        }
    }

    private func sendReadyWatchdogIfCurrent(generation: UInt64) async {
        guard !Task.isCancelled, operationGeneration == generation, readyWaiter != nil else { return }
        await engine.send(command: .isready)
    }

    private func triggerSearchWatchdogIfCurrent(generation: UInt64) async {
        guard !Task.isCancelled, operationGeneration == generation, isSearching else { return }
        searchWatchdogFired = true
        await engine.send(command: .stop)
        guard !Task.isCancelled, operationGeneration == generation, isSearching else { return }
        await engine.send(command: .isready)
    }

    // MARK: - Locked UCI Helpers (must only be called inside `withExclusiveAccess`)

    private func startLocked() async throws {
        if isStarted, await engine.isRunning, readerTask != nil {
            return
        }

        streamGeneration &+= 1
        let currentStreamGen = streamGeneration
        readerTask?.cancel()
        readerTask = nil
        unconsumedReadyCount = 0

        await engine.start()
        guard let stream = await engine.responseStream else {
            throw EngineError.engineStopped
        }

        // Launch a single background reader task that outlives individual cancelled searches.
        let task = Task { [weak self] in
            for await response in stream {
                await self?.handleResponse(response, generation: currentStreamGen)
            }
            await self?.handleStreamEnded(generation: currentStreamGen)
        }
        readerTask = task

        // Wait for ChessKitEngine's initial `.uci` -> `.isready` -> `.readyok` handshake.
        try await sendAndWaitForReadyLocked(sendIsReady: false)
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
        try? await sendAndWaitForReadyLocked(sendIsReady: true)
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

        try await sendAndWaitForReadyLocked(sendIsReady: true)
        lastAppliedDifficulty = config
    }

    private func runSearchLocked(fen: String, depth: Int?, moveTimeMs: Int?) async throws -> EngineAnalysis {
        guard let position = Position(fen: fen) else {
            throw EngineError.invalidFEN(fen)
        }

        try Task.checkCancellation()

        // Arm search state BEFORE `await engine.send(...)` so fast `.info`/`.bestmove` replies
        // arriving during the send suspension are never missed!
        operationGeneration &+= 1
        let generation = operationGeneration
        isSearching = true
        searchWatchdogFired = false
        searchBestDepth = 0
        searchLatestScore = nil
        searchLatestPV = []
        completedSearchResult = nil
        searchWaiter = nil

        await engine.send(command: .position(.fen(fen)))
        await engine.send(command: .go(depth: depth, movetime: moveTimeMs))

        let engineRef = engine
        let watchdogDelayMs = max(moveTimeMs ?? 1200, 400) + 1500
        let watchdog = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(watchdogDelayMs))
            guard !Task.isCancelled else { return }
            // Force Stockfish to finish & reply `.readyok` in case `EngineMessenger` split `bestmove\n`.
            await self?.triggerSearchWatchdogIfCurrent(generation: generation)
        }
        defer {
            operationGeneration &+= 1
            searchWatchdogFired = false
            watchdog.cancel()
        }

        let result: SearchResult = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if let alreadyDone = self.completedSearchResult {
                    self.completedSearchResult = nil
                    continuation.resume(returning: alreadyDone)
                } else {
                    self.searchWaiter = continuation
                }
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
