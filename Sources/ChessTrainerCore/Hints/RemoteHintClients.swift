import Foundation

public enum RemoteLLMError: Error, LocalizedError, Sendable {
    case invalidURL(String)
    case missingAPIKey(AIProviderKind)
    case httpError(statusCode: Int, message: String)
    case emptyResponse

    public var errorDescription: String? {
        switch self {
        case let .invalidURL(url): "Invalid server URL: \(url)"
        case let .missingAPIKey(kind): "No API key saved for \(kind.displayName). Add one in Settings."
        case let .httpError(code, msg): "Provider returned HTTP \(code): \(msg)"
        case .emptyResponse: "Provider returned an empty response."
        }
    }
}

/// Lightweight URLSession clients for OpenAI-compatible (Ollama/LM Studio/OpenAI), Anthropic, and Gemini APIs.
public enum RemoteHintClients {
    public static func openAICompatibleComplete(
        baseURL: String,
        apiKey: String?,
        model: String,
        system: String,
        prompt: String,
        session: URLSession = .shared
    ) async throws -> String {
        let trimmedBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(trimmedBase)/chat/completions") else {
            throw RemoteLLMError.invalidURL(baseURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let apiKey, !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        let payload: [String: Any] = [
            "model": model,
            "temperature": 0.4,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": prompt]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: request)
        try validateHTTP(response: response, data: data)

        struct OpenAIResponse: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String? }
                let message: Message
            }
            let choices: [Choice]
        }

        let decoded = try JSONDecoder().decode(OpenAIResponse.self, from: data)
        guard let text = decoded.choices.first?.message.content?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty
        else {
            throw RemoteLLMError.emptyResponse
        }
        return text
    }

    public static func fetchOpenAICompatibleModels(
        baseURL: String,
        apiKey: String? = nil,
        session: URLSession = .shared
    ) async throws -> [String] {
        let trimmedBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(trimmedBase)/models") else {
            throw RemoteLLMError.invalidURL(baseURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 8
        if let apiKey, !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        let (data, response) = try await session.data(for: request)
        try validateHTTP(response: response, data: data)

        struct ModelsResponse: Decodable {
            struct ModelItem: Decodable { let id: String }
            let data: [ModelItem]
        }
        let decoded = try JSONDecoder().decode(ModelsResponse.self, from: data)
        return decoded.data.map(\.id).sorted()
    }

    public static func anthropicComplete(
        apiKey: String,
        model: String,
        system: String,
        prompt: String,
        session: URLSession = .shared
    ) async throws -> String {
        guard let url = URL(string: "https://api.anthropic.com/v1/messages") else {
            throw RemoteLLMError.invalidURL("https://api.anthropic.com/v1/messages")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

        let payload: [String: Any] = [
            "model": model,
            "max_tokens": 350,
            "system": system,
            "messages": [
                ["role": "user", "content": prompt]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: request)
        try validateHTTP(response: response, data: data)

        struct AnthropicResponse: Decodable {
            struct ContentBlock: Decodable {
                let type: String
                let text: String?
            }
            let content: [ContentBlock]
        }

        let decoded = try JSONDecoder().decode(AnthropicResponse.self, from: data)
        let text = decoded.content.compactMap(\.text).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw RemoteLLMError.emptyResponse
        }
        return text
    }

    public static func geminiComplete(
        apiKey: String,
        model: String,
        system: String,
        prompt: String,
        session: URLSession = .shared
    ) async throws -> String {
        let encodedModel = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? model
        let urlString = "https://generativelanguage.googleapis.com/v1beta/models/\(encodedModel):generateContent"
        guard let url = URL(string: urlString) else {
            throw RemoteLLMError.invalidURL(urlString)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")

        let payload: [String: Any] = [
            "systemInstruction": [
                "parts": [["text": system]]
            ],
            "contents": [
                ["parts": [["text": prompt]]]
            ],
            "generationConfig": [
                "temperature": 0.4,
                "maxOutputTokens": 350
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: request)
        try validateHTTP(response: response, data: data)

        struct GeminiResponse: Decodable {
            struct Candidate: Decodable {
                struct Content: Decodable {
                    struct Part: Decodable { let text: String? }
                    let parts: [Part]
                }
                let content: Content
            }
            let candidates: [Candidate]?
        }

        let decoded = try JSONDecoder().decode(GeminiResponse.self, from: data)
        let text = decoded.candidates?.first?.content.parts.compactMap(\.text).joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else {
            throw RemoteLLMError.emptyResponse
        }
        return text
    }

    public static func fetchGeminiModels(
        apiKey: String,
        session: URLSession = .shared
    ) async throws -> [String] {
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models") else {
            throw RemoteLLMError.invalidURL("https://generativelanguage.googleapis.com/v1beta/models")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 10
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")

        let (data, response) = try await session.data(for: request)
        try validateHTTP(response: response, data: data)

        struct GeminiModelsResponse: Decodable {
            struct ModelItem: Decodable {
                let name: String
                let supportedGenerationMethods: [String]?
            }
            let models: [ModelItem]?
        }

        let decoded = try JSONDecoder().decode(GeminiModelsResponse.self, from: data)
        let models = (decoded.models ?? [])
            .filter { ($0.supportedGenerationMethods ?? []).contains("generateContent") }
            .map { $0.name.replacingOccurrences(of: "models/", with: "") }
            .sorted()
        return models
    }

    public static func fetchAnthropicModels(
        apiKey: String,
        session: URLSession = .shared
    ) async throws -> [String] {
        guard let url = URL(string: "https://api.anthropic.com/v1/models") else {
            throw RemoteLLMError.invalidURL("https://api.anthropic.com/v1/models")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 10
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

        let (data, response) = try await session.data(for: request)
        try validateHTTP(response: response, data: data)

        struct AnthropicModelsResponse: Decodable {
            struct ModelItem: Decodable { let id: String }
            let data: [ModelItem]
        }

        let decoded = try JSONDecoder().decode(AnthropicModelsResponse.self, from: data)
        return decoded.data.map(\.id).sorted()
    }

    private static func validateHTTP(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? "Unknown error"
            let snippet = String(body.prefix(240))
            throw RemoteLLMError.httpError(statusCode: http.statusCode, message: snippet)
        }
    }
}
