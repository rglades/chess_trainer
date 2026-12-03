import Foundation

/// Supported local AI coach backends for graduated hints.
public enum AIProviderKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case appleOnDevice
    case localOpenAICompatible

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .appleOnDevice: "Apple On-Device (Foundation Models)"
        case .localOpenAICompatible: "Local LLM (Ollama / LM Studio)"
        }
    }

    public var defaultModel: String {
        switch self {
        case .appleOnDevice: "apple-intelligence"
        case .localOpenAICompatible: "llama3.2"
        }
    }

    public var presetModels: [String] {
        switch self {
        case .appleOnDevice: ["apple-intelligence"]
        case .localOpenAICompatible: ["llama3.2", "qwen2.5:14b", "gemma3:12b", "mistral"]
        }
    }
}

/// Persisted configuration for the active local AI coach provider.
public struct AIProviderConfig: Codable, Sendable, Equatable {
    private static let defaultsKey = "ChessTrainer.AIProviderConfig"

    public var kind: AIProviderKind
    public var localBaseURL: String
    public var localModel: String

    public init(
        kind: AIProviderKind = .appleOnDevice,
        localBaseURL: String = "http://localhost:11434/v1",
        localModel: String = "llama3.2"
    ) {
        self.kind = kind
        self.localBaseURL = localBaseURL
        self.localModel = localModel
    }

    public var activeModelName: String {
        switch kind {
        case .appleOnDevice: kind.defaultModel
        case .localOpenAICompatible: localModel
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
