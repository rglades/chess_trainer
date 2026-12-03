import Foundation

/// Routes hint requests to Apple Foundation Models, a local OpenAI-compatible LLM (Ollama/LM Studio),
/// or OpenAI / Anthropic / Gemini using Keychain-stored API keys.
public final class MultiProviderHintService: HintExplaining, @unchecked Sendable {
    private let lock = NSLock()
    private var _config: AIProviderConfig
    private let secretStore: any SecretStoring
    private let appleService: FoundationModelsHintService
    private let defaults: UserDefaults

    public init(
        engine: any ChessEngineProtocol,
        config: AIProviderConfig? = nil,
        secretStore: any SecretStoring = KeychainStore(),
        defaults: UserDefaults = .standard
    ) {
        self.defaults = defaults
        self._config = config ?? AIProviderConfig.load(from: defaults)
        self.secretStore = secretStore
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
        case .openAI, .anthropic, .gemini:
            return hasAPIKey(for: cfg.kind)
        }
    }

    public func updateConfig(_ newConfig: AIProviderConfig) {
        lock.lock()
        _config = newConfig
        lock.unlock()
        newConfig.save(to: defaults)
    }

    public func saveAPIKey(_ key: String, for kind: AIProviderKind) throws {
        try secretStore.save(secret: key, for: kind.keychainAccountKey)
    }

    public func hasAPIKey(for kind: AIProviderKind) -> Bool {
        guard let key = secretStore.load(for: kind.keychainAccountKey) else { return false }
        return !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func deleteAPIKey(for kind: AIProviderKind) {
        secretStore.delete(for: kind.keychainAccountKey)
    }

    public func fetchLocalModels(baseURL: String) async throws -> [String] {
        try await RemoteHintClients.fetchOpenAICompatibleModels(baseURL: baseURL)
    }

    public func fetchModels(for kind: AIProviderKind, apiKey: String? = nil, baseURL: String? = nil) async throws -> [String] {
        let resolvedKey: String? = {
            if let apiKey, !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return secretStore.load(for: kind.keychainAccountKey)
        }()

        switch kind {
        case .appleOnDevice:
            return kind.presetModels
        case .localOpenAICompatible:
            let url = baseURL ?? config.localBaseURL
            return try await RemoteHintClients.fetchOpenAICompatibleModels(baseURL: url)
        case .openAI:
            guard let key = resolvedKey, !key.isEmpty else {
                throw RemoteLLMError.missingAPIKey(.openAI)
            }
            let all = try await RemoteHintClients.fetchOpenAICompatibleModels(
                baseURL: "https://api.openai.com/v1",
                apiKey: key
            )
            let filtered = all.filter { id in
                !id.contains("embedding") && !id.contains("tts") && !id.contains("whisper") && !id.contains("dall-e")
            }
            return filtered.isEmpty ? all : filtered
        case .anthropic:
            guard let key = resolvedKey, !key.isEmpty else {
                throw RemoteLLMError.missingAPIKey(.anthropic)
            }
            return try await RemoteHintClients.fetchAnthropicModels(apiKey: key)
        case .gemini:
            guard let key = resolvedKey, !key.isEmpty else {
                throw RemoteLLMError.missingAPIKey(.gemini)
            }
            return try await RemoteHintClients.fetchGeminiModels(apiKey: key)
        }
    }

    public func testConnection() async -> Result<String, Error> {
        let cfg = config
        do {
            let reply = try await complete(
                config: cfg,
                system: "You are a helpful chess coach.",
                prompt: "Reply with exactly: Connected!"
            )
            return .success("\(cfg.kind.displayName) (\(cfg.activeModelName)): \(reply)")
        } catch {
            return .failure(error)
        }
    }

    public func generateHint(context: GroundedHintContext) async throws -> GraduatedHint {
        let cfg = config
        if cfg.kind == .appleOnDevice {
            return try await appleService.generateHint(context: context)
        }

        let prompt = HintPromptBuilder.buildPrompt(for: context)
        let rawText = try await complete(
            config: cfg,
            system: HintPromptBuilder.systemInstructions,
            prompt: prompt
        )
        return EvaluationConflictGuard.validate(explanation: rawText, context: context)
    }

    private func complete(config cfg: AIProviderConfig, system: String, prompt: String) async throws -> String {
        switch cfg.kind {
        case .appleOnDevice:
            throw RemoteLLMError.emptyResponse
        case .localOpenAICompatible:
            return try await RemoteHintClients.openAICompatibleComplete(
                baseURL: cfg.localBaseURL,
                apiKey: nil,
                model: cfg.localModel,
                system: system,
                prompt: prompt
            )
        case .openAI:
            guard let key = secretStore.load(for: AIProviderKind.openAI.keychainAccountKey), !key.isEmpty else {
                throw RemoteLLMError.missingAPIKey(.openAI)
            }
            return try await RemoteHintClients.openAICompatibleComplete(
                baseURL: "https://api.openai.com/v1",
                apiKey: key,
                model: cfg.openAIModel,
                system: system,
                prompt: prompt
            )
        case .anthropic:
            guard let key = secretStore.load(for: AIProviderKind.anthropic.keychainAccountKey), !key.isEmpty else {
                throw RemoteLLMError.missingAPIKey(.anthropic)
            }
            return try await RemoteHintClients.anthropicComplete(
                apiKey: key,
                model: cfg.anthropicModel,
                system: system,
                prompt: prompt
            )
        case .gemini:
            guard let key = secretStore.load(for: AIProviderKind.gemini.keychainAccountKey), !key.isEmpty else {
                throw RemoteLLMError.missingAPIKey(.gemini)
            }
            return try await RemoteHintClients.geminiComplete(
                apiKey: key,
                model: cfg.geminiModel,
                system: system,
                prompt: prompt
            )
        }
    }
}
