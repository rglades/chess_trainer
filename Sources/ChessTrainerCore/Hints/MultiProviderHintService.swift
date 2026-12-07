import Foundation

/// Routes hint requests to Apple Foundation Models or a local OpenAI-compatible LLM (Ollama / LM Studio).
public final class MultiProviderHintService: HintExplaining, @unchecked Sendable {
    private let lock = NSLock()
    private var _config: AIProviderConfig
    private let appleService: FoundationModelsHintService
    private let defaults: UserDefaults

    public init(
        engine: any ChessEngineProtocol,
        config: AIProviderConfig? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.defaults = defaults
        self._config = config ?? AIProviderConfig.load(from: defaults)
        self.appleService = FoundationModelsHintService(engine: engine)
    }

    public var config: AIProviderConfig {
        lock.lock()
        defer { lock.unlock() }
        return _config
    }

    public var isModelAvailable: Bool {
        let cfg = config
        switch cfg.kind {
        case .appleOnDevice:
            return appleService.isModelAvailable
        case .localOpenAICompatible:
            return !cfg.localBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                   !cfg.localModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    public func updateConfig(_ newConfig: AIProviderConfig) {
        lock.lock()
        _config = newConfig
        lock.unlock()
        newConfig.save(to: defaults)
    }

    public func fetchLocalModels(baseURL: String) async throws -> [String] {
        try await RemoteHintClients.fetchOpenAICompatibleModels(baseURL: baseURL)
    }

    public func testConnection() async -> Result<String, Error> {
        let cfg = config
        switch cfg.kind {
        case .appleOnDevice:
            return await appleService.testConnection()
        case .localOpenAICompatible:
            do {
                let reply = try await RemoteHintClients.openAICompatibleComplete(
                    baseURL: cfg.localBaseURL,
                    model: cfg.localModel,
                    system: "You are a helpful chess coach.",
                    prompt: "Reply with exactly: Connected!"
                )
                return .success("\(cfg.kind.displayName) (\(cfg.activeModelName)): \(reply)")
            } catch {
                return .failure(error)
            }
        }
    }

    public func generateHint(context: GroundedHintContext) async throws -> GraduatedHint {
        let cfg = config
        switch cfg.kind {
        case .appleOnDevice:
            return try await appleService.generateHint(context: context)
        case .localOpenAICompatible:
            let prompt = HintPromptBuilder.buildPrompt(for: context)
            do {
                var rawText = try await RemoteHintClients.openAICompatibleComplete(
                    baseURL: cfg.localBaseURL,
                    model: cfg.localModel,
                    system: HintPromptBuilder.systemInstructions,
                    prompt: prompt
                )
                let issues = EvaluationConflictGuard.detectRetryableIssues(explanation: rawText, context: context)
                if !issues.isEmpty {
                    let correctionPrompt = """
                    \(prompt)

                    CORRECTION REQUIRED: Your previous draft (\(rawText)) had accuracy or coaching issues: \(issues.joined(separator: "; ")).
                    Rewrite the Level \(context.level.rawValue) hint in plain text using ONLY verified facts from Position Notes.
                    """
                    rawText = try await RemoteHintClients.openAICompatibleComplete(
                        baseURL: cfg.localBaseURL,
                        model: cfg.localModel,
                        system: HintPromptBuilder.systemInstructions,
                        prompt: correctionPrompt
                    )
                }
                return EvaluationConflictGuard.validate(explanation: rawText, context: context)
            } catch {
                return EvaluationConflictGuard.validate(
                    explanation: appleService.deterministicFallback(for: context),
                    context: context,
                    fallbackNotice: "Local LLM disconnected — showing basic board hint."
                )
            }
        }
    }
}
