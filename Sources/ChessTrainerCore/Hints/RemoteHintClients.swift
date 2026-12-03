import Foundation

public enum RemoteLLMError: Error, LocalizedError, Sendable {
    case invalidURL(String)
    case nonLocalPlaintextURL(String)
    case httpError(statusCode: Int, message: String)
    case emptyResponse

    public var errorDescription: String? {
        switch self {
        case let .invalidURL(url): "Invalid server URL: \(url)"
        case let .nonLocalPlaintextURL(url): "Plaintext http:// is only allowed for localhost/127.0.0.1. Use https:// for remote hosts (\(url))."
        case let .httpError(code, msg): "Local server returned HTTP \(code): \(msg)"
        case .emptyResponse: "Local model returned an empty response."
        }
    }
}

/// Lightweight URLSession client for local OpenAI-compatible LLM servers (Ollama, LM Studio, llama.cpp, etc.).
public enum RemoteHintClients {
    private static let loopbackHosts: Set<String> = ["localhost", "127.0.0.1", "::1", "[::1]"]

    /// Validates that `baseURL` uses `http` (loopback only) or `https`, and appends `path`.
    public static func validatedEndpointURL(baseURL: String, path: String) throws -> URL {
        let trimmedBase = baseURL
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        guard let components = URLComponents(string: "\(trimmedBase)\(path)"),
              let scheme = components.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              let host = components.host?.lowercased(),
              !host.isEmpty,
              let url = components.url
        else {
            throw RemoteLLMError.invalidURL(baseURL)
        }

        if scheme == "http" && !loopbackHosts.contains(host) {
            throw RemoteLLMError.nonLocalPlaintextURL(baseURL)
        }

        return url
    }

    public static func openAICompatibleComplete(
        baseURL: String,
        model: String,
        system: String,
        prompt: String,
        session: URLSession = .shared
    ) async throws -> String {
        let url = try validatedEndpointURL(baseURL: baseURL, path: "/chat/completions")

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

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
        session: URLSession = .shared
    ) async throws -> [String] {
        let url = try validatedEndpointURL(baseURL: baseURL, path: "/models")

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 8

        let (data, response) = try await session.data(for: request)
        try validateHTTP(response: response, data: data)

        struct ModelsResponse: Decodable {
            struct ModelItem: Decodable { let id: String }
            let data: [ModelItem]
        }
        let decoded = try JSONDecoder().decode(ModelsResponse.self, from: data)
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
