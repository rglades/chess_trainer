import Foundation

/// Supported AI coach backends for graduated hints.
public enum AIProviderKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case appleOnDevice
    case localOpenAICompatible
    case openAI
    case anthropic
    case gemini

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .appleOnDevice: "Apple On-Device (Foundation Models)"
        case .localOpenAICompatible: "Local LLM (Ollama / LM Studio)"
        case .openAI: "OpenAI (GPT)"
        case .anthropic: "Anthropic (Claude)"
        case .gemini: "Google (Gemini)"
        }
    }

    public var defaultModel: String {
        switch self {
        case .appleOnDevice: "apple-intelligence"
        case .localOpenAICompatible: "llama3.2"
        case .openAI: "gpt-4o-mini"
        case .anthropic: "claude-sonnet-4-20250514"
        case .gemini: "gemini-2.5-flash"
        }
    }

    public var presetModels: [String] {
        switch self {
        case .appleOnDevice: ["apple-intelligence"]
        case .localOpenAICompatible: ["llama3.2", "qwen2.5:14b", "gemma3:12b", "mistral"]
        case .openAI: ["gpt-4o-mini", "gpt-4o", "gpt-4.1-mini", "gpt-4.1"]
        case .anthropic: ["claude-sonnet-4-20250514", "claude-3-7-sonnet-latest", "claude-3-5-haiku-latest"]
        case .gemini: ["gemini-2.5-flash", "gemini-2.5-pro", "gemini-2.0-flash"]
        }
    }

    public var requiresAPIKey: Bool {
        switch self {
        case .openAI, .anthropic, .gemini: true
        case .appleOnDevice, .localOpenAICompatible: false
        }
    }

    public var consoleURL: URL? {
        switch self {
        case .openAI: URL(string: "https://platform.openai.com/api-keys")
        case .anthropic: URL(string: "https://console.anthropic.com/settings/keys")
        case .gemini: URL(string: "https://aistudio.google.com/apikey")
        case .appleOnDevice, .localOpenAICompatible: nil
        }
    }

    public var keychainAccountKey: String {
        "api_key_\(rawValue)"
    }
}

/// Persisted configuration for the active AI coach provider.
public struct AIProviderConfig: Codable, Sendable, Equatable {
    private static let defaultsKey = "ChessTrainer.AIProviderConfig"

    public var kind: AIProviderKind
    public var localBaseURL: String
    public var localModel: String
    public var openAIModel: String
    public var anthropicModel: String
    public var geminiModel: String

    public init(
        kind: AIProviderKind = .appleOnDevice,
        localBaseURL: String = "http://localhost:11434/v1",
        localModel: String = "llama3.2",
        openAIModel: String = "gpt-4o-mini",
        anthropicModel: String = "claude-sonnet-4-20250514",
        geminiModel: String = "gemini-2.5-flash"
    ) {
        self.kind = kind
        self.localBaseURL = localBaseURL
        self.localModel = localModel
        self.openAIModel = openAIModel
        self.anthropicModel = anthropicModel
        self.geminiModel = geminiModel
    }

    public var activeModelName: String {
        switch kind {
        case .appleOnDevice: kind.defaultModel
        case .localOpenAICompatible: localModel
        case .openAI: openAIModel
        case .anthropic: anthropicModel
        case .gemini: geminiModel
        }
    }

    public static func load(from defaults: UserDefaults = .standard) -> AIProviderConfig {
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode(AIProviderConfig.self, from: data)
        else {
            return AIProviderConfig()
        }
        return decoded
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }
}
