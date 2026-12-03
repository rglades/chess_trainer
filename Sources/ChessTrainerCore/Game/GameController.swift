import ChessKit
import Foundation
import Observation

@MainActor
@Observable
public final class GameController {
    private struct MoveSnapshot {
        let board: Board
        let san: String
        let from: Square
        let to: Square
    }

    // MARK: - Dependencies

    private let engine: any ChessEngineProtocol
    private let hintService: any HintExplaining
    private let openingBook: OpeningBook

    // MARK: - Board & Game State

    public private(set) var board: Board
    public private(set) var playerColor: Piece.Color = .white
    public var difficulty: DifficultyConfig
    public var isFlipped: Bool = false

    public private(set) var selectedSquare: Square?
    public private(set) var legalDestinations: Set<Square> = []
    public private(set) var pendingPromotion: (from: Square, to: Square, move: Move)?
    public private(set) var lastMove: (from: Square, to: Square)?

    public private(set) var sanHistory: [String] = []
    public private(set) var currentOpening: OpeningMatch?
    public private(set) var statusMessage: String = "White to move"
    public private(set) var isGameOver: Bool = false
    public private(set) var isResigned: Bool = false
    public private(set) var isEngineThinking: Bool = false

    // MARK: - Hint State

    public private(set) var isHintAvailable: Bool
    public private(set) var currentHintLevel: HintLevel?
    public private(set) var currentHint: GraduatedHint?
    public private(set) var isGeneratingHint: Bool = false
    public private(set) var hintError: String?

    private let multiProviderHintService: MultiProviderHintService?
    private var snapshots: [MoveSnapshot] = []
    private var cachedAnalysisFEN: String?
    private var cachedAnalysis: EngineAnalysis?
    private var cachedFeatures: PositionFeatures?
    private var engineTask: Task<Void, Never>?

    public init(
        engine: any ChessEngineProtocol = StockfishService(),
        hintService: (any HintExplaining)? = nil,
        openingBook: OpeningBook = .shared,
        difficulty: DifficultyConfig = DifficultyPreset.intermediate.config
    ) {
        self.engine = engine
        let resolvedHintService = hintService ?? MultiProviderHintService(engine: engine)
        self.hintService = resolvedHintService
        self.multiProviderHintService = resolvedHintService as? MultiProviderHintService
        self.openingBook = openingBook
        self.difficulty = difficulty
        self.board = Board(position: .standard)
        self.isHintAvailable = resolvedHintService.isModelAvailable
        updateDerivedState()
    }

    public var currentPosition: Position {
        board.position
    }

    public var currentFEN: String {
        FENParser.convert(position: board.position)
    }

    public var isPlayerTurn: Bool {
        !isGameOver && board.position.sideToMove == playerColor
    }

    public var canUndo: Bool {
        !snapshots.isEmpty && !isEngineThinking
    }

    public var nextHintButtonTitle: String {
        if let current = currentHintLevel {
            return current.next?.buttonTitle ?? "All Hints Shown"
        }
        return HintLevel.nudge.buttonTitle
    }

    public var hasMoreHints: Bool {
        currentHintLevel != .reveal
    }

    // MARK: - AI Provider Configuration

    public var aiProviderConfig: AIProviderConfig {
        multiProviderHintService?.config ?? AIProviderConfig()
    }

    public func hasSavedAPIKey(for kind: AIProviderKind) -> Bool {
        multiProviderHintService?.hasAPIKey(for: kind) ?? false
    }

    public func updateAIProvider(_ config: AIProviderConfig, apiKey: String? = nil) throws {
        guard let service = multiProviderHintService else { return }
        if let apiKey, !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            try service.saveAPIKey(apiKey, for: config.kind)
        }
        service.updateConfig(config)
        isHintAvailable = service.isModelAvailable
        clearHintState()
    }

    public func clearAPIKey(for kind: AIProviderKind) {
        guard let service = multiProviderHintService else { return }
        service.deleteAPIKey(for: kind)
        isHintAvailable = service.isModelAvailable
    }

    public func testAIProviderConnection(config: AIProviderConfig, apiKey: String? = nil) async -> Result<String, Error> {
        guard let service = multiProviderHintService else {
            return .failure(RemoteLLMError.emptyResponse)
        }
        do {
            try updateAIProvider(config, apiKey: apiKey)
        } catch {
            return .failure(error)
        }
        if config.kind == .appleOnDevice {
            return service.isModelAvailable
                ? .success("Apple On-Device Foundation Models is available and ready.")
                : .failure(RemoteLLMError.emptyResponse)
        }
        return await service.testConnection()
    }

    public func fetchLocalModels(baseURL: String) async throws -> [String] {
        guard let service = multiProviderHintService else { return [] }
        return try await service.fetchLocalModels(baseURL: baseURL)
    }

    public func fetchAIProviderModels(for kind: AIProviderKind, apiKey: String? = nil, baseURL: String? = nil) async throws -> [String] {
        guard let service = multiProviderHintService else { return kind.presetModels }
        return try await service.fetchModels(for: kind, apiKey: apiKey, baseURL: baseURL)
    }

    // MARK: - Game Actions

    public func startNewGame(as color: Piece.Color? = nil, difficulty: DifficultyConfig? = nil) {
        engineTask?.cancel()
        engineTask = nil

        if let color {
            playerColor = color
            isFlipped = (color == .black)
        }
        if let difficulty {
            self.difficulty = difficulty
        }

        board = Board(position: .standard)
        snapshots = []
        sanHistory = []
        selectedSquare = nil
        legalDestinations = []
        pendingPromotion = nil
        lastMove = nil
        isResigned = false
        isGameOver = false
        isEngineThinking = false
        clearHintState()
        updateDerivedState()

        if playerColor == .black {
            triggerEngineMove()
        }
    }

    public func flipBoard() {
        isFlipped.toggle()
    }

    public func resign() {
        guard !isGameOver else { return }
        engineTask?.cancel()
        engineTask = nil
        isEngineThinking = false
        isResigned = true
        isGameOver = true
        let winner = playerColor == .white ? "Black" : "White"
        statusMessage = "\(playerColor) resigned · \(winner) wins"
    }

    public func undoMove() {
        guard canUndo else { return }
        clearHintState()
        selectedSquare = nil
        legalDestinations = []
        pendingPromotion = nil

        // Undo back until it's the player's turn (or start of game).
        snapshots.removeLast()
        if let last = snapshots.last, last.board.position.sideToMove != playerColor {
            snapshots.removeLast()
        }

        if let previous = snapshots.last {
            board = previous.board
            lastMove = (previous.from, previous.to)
        } else {
            board = Board(position: .standard)
            lastMove = nil
        }

        sanHistory = snapshots.map(\.san)
        isResigned = false
        isGameOver = false
        updateDerivedState()
    }

    public func tapSquare(_ square: Square) {
        guard isPlayerTurn, !isEngineThinking, pendingPromotion == nil else { return }

        if let selected = selectedSquare {
            if selected == square {
                selectedSquare = nil
                legalDestinations = []
                return
            }

            if legalDestinations.contains(square) {
                performPlayerMove(from: selected, to: square)
                return
            }
        }

        // Select a friendly piece.
        if let piece = board.position.piece(at: square), piece.color == playerColor {
            selectedSquare = square
            legalDestinations = Set(board.legalMoves(forPieceAt: square))
        } else {
            selectedSquare = nil
            legalDestinations = []
        }
    }

    public func completePromotion(with kind: Piece.Kind) {
        guard let pending = pendingPromotion else { return }
        let completedMove = board.completePromotion(of: pending.move, to: kind)
        pendingPromotion = nil
        finalizePlayerMove(completedMove, from: pending.from, to: pending.to)
    }

    public func cancelPromotion() {
        guard pendingPromotion != nil else { return }
        pendingPromotion = nil
        // Restore board from last snapshot.
        if let previous = snapshots.last {
            board = previous.board
        } else {
            board = Board(position: .standard)
        }
        selectedSquare = nil
        legalDestinations = []
    }

    // MARK: - Graduated Hints

    public func requestNextHint() async {
        guard isHintAvailable, !isGameOver, !isGeneratingHint else { return }

        let targetLevel: HintLevel
        if let current = currentHintLevel {
            guard let next = current.next else { return }
            targetLevel = next
        } else {
            targetLevel = .nudge
        }

        isGeneratingHint = true
        hintError = nil
        defer { isGeneratingHint = false }

        do {
            let fen = currentFEN
            let analysis: EngineAnalysis
            let features: PositionFeatures

            if cachedAnalysisFEN == fen, let cachedA = cachedAnalysis, let cachedF = cachedFeatures {
                analysis = cachedA
                features = cachedF
            } else {
                analysis = try await engine.analyze(fen: fen, depth: 14, moveTimeMs: 800)
                features = FeatureExtractor.extract(
                    position: board.position,
                    recommendedMoveSAN: analysis.bestMoveSAN,
                    opening: currentOpening
                )
                cachedAnalysisFEN = fen
                cachedAnalysis = analysis
                cachedFeatures = features
            }

            let context = GroundedHintContext(
                analysis: analysis,
                features: features,
                sideToMove: board.position.sideToMove,
                level: targetLevel
            )
            let hint = try await hintService.generateHint(context: context)
            currentHintLevel = targetLevel
            currentHint = hint
        } catch {
            hintError = error.localizedDescription
        }
    }

    // MARK: - Private Move & Engine Execution

    private func performPlayerMove(from start: Square, to end: Square) {
        guard let move = board.move(pieceAt: start, to: end) else {
            selectedSquare = nil
            legalDestinations = []
            return
        }

        selectedSquare = nil
        legalDestinations = []

        if case .promotion = board.state {
            pendingPromotion = (start, end, move)
            return
        }

        finalizePlayerMove(move, from: start, to: end)
    }

    private func finalizePlayerMove(_ move: Move, from start: Square, to end: Square) {
        snapshots.append(MoveSnapshot(board: board, san: move.san, from: start, to: end))
        sanHistory = snapshots.map(\.san)
        lastMove = (start, end)
        clearHintState()
        updateDerivedState()

        if !isGameOver {
            triggerEngineMove()
        }
    }

    private func triggerEngineMove() {
        let fen = currentFEN
        let activeDifficulty = difficulty
        isEngineThinking = true

        engineTask = Task { [weak self] in
            guard let self else { return }
            do {
                let analysis = try await engine.bestMove(fen: fen, difficulty: activeDifficulty)
                if Task.isCancelled { return }
                await MainActor.run {
                    self.applyEngineMove(analysis)
                }
            } catch {
                if Task.isCancelled { return }
                await MainActor.run {
                    self.isEngineThinking = false
                    self.statusMessage = "Engine error: \(error.localizedDescription)"
                }
            }
        }
    }

    private func applyEngineMove(_ analysis: EngineAnalysis) {
        isEngineThinking = false
        guard !isGameOver else { return }

        guard let parsed = EngineLANParser.parse(
            move: analysis.bestMoveUCI,
            for: board.position.sideToMove,
            in: board.position
        ),
        var executed = board.move(pieceAt: parsed.start, to: parsed.end)
        else {
            statusMessage = "Engine returned invalid move: \(analysis.bestMoveUCI)"
            return
        }

        if case .promotion = board.state, let promoted = parsed.promotedPiece {
            executed = board.completePromotion(of: executed, to: promoted.kind)
        }

        snapshots.append(MoveSnapshot(board: board, san: executed.san, from: parsed.start, to: parsed.end))
        sanHistory = snapshots.map(\.san)
        lastMove = (parsed.start, parsed.end)
        clearHintState()
        updateDerivedState()
    }

    private func clearHintState() {
        currentHintLevel = nil
        currentHint = nil
        hintError = nil
        cachedAnalysisFEN = nil
        cachedAnalysis = nil
        cachedFeatures = nil
    }

    private func updateDerivedState() {
        currentOpening = openingBook.lookup(sanMoves: sanHistory)

        switch board.state {
        case .active:
            isGameOver = false
            statusMessage = "\(board.position.sideToMove) to move"
        case let .check(color):
            isGameOver = false
            statusMessage = "\(color) is in check"
        case let .checkmate(color):
            isGameOver = true
            let winner = color.opposite
            statusMessage = "Checkmate · \(winner) wins"
        case let .draw(reason):
            isGameOver = true
            statusMessage = "Draw (\(reason.rawValue))"
        case .promotion:
            isGameOver = false
            statusMessage = "Choose promotion piece"
        }
    }
}
