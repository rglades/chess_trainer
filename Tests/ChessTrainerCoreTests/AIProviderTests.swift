import ChessTrainerCore
import XCTest

final class AIProviderTests: XCTestCase {
    func testConfigPersistenceAndAvailability() throws {
        let suiteName = "ChessTrainer.AIProviderTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = InMemorySecretStore()
        let service = MultiProviderHintService(
            engine: StockfishService(),
            config: AIProviderConfig(kind: .openAI),
            secretStore: store,
            defaults: defaults
        )

        XCTAssertFalse(service.isModelAvailable)

        try service.saveAPIKey("sk-test-123", for: .openAI)
        XCTAssertTrue(service.hasAPIKey(for: .openAI))
        XCTAssertTrue(service.isModelAvailable)

        let localConfig = AIProviderConfig(
            kind: .localOpenAICompatible,
            localBaseURL: "http://localhost:11434/v1",
            localModel: "llama3.2"
        )
        service.updateConfig(localConfig)
        XCTAssertTrue(service.isModelAvailable)
        XCTAssertEqual(AIProviderConfig.load(from: defaults), localConfig)
    }
}
