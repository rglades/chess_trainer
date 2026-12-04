import ChessTrainerCore
import XCTest

final class AIProviderTests: XCTestCase {
    func testLocalProviderPersistenceAndAvailability() {
        let suiteName = "ChessTrainer.AIProviderTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let emptyLocal = AIProviderConfig(
            kind: .localOpenAICompatible,
            localBaseURL: "",
            localModel: ""
        )
        let service = MultiProviderHintService(
            engine: StockfishService(),
            config: emptyLocal,
            defaults: defaults
        )
        XCTAssertFalse(service.isModelAvailable)

        let localConfig = AIProviderConfig(
            kind: .localOpenAICompatible,
            localBaseURL: "http://localhost:11434/v1",
            localModel: "llama3.2"
        )
        service.updateConfig(localConfig)
        XCTAssertTrue(service.isModelAvailable)
        XCTAssertEqual(AIProviderConfig.load(from: defaults), localConfig)
    }

    func testAppearanceAndDifficultyLevelPersistence() {
        let suiteName = "ChessTrainer.AppearanceTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let appearance = AppearanceSettings(
            boardTheme: .walnutWood,
            pieceStyle: .modernBadge,
            preferredColorChoice: .random,
            colorScheme: .dark
        )
        appearance.save(to: defaults)
        XCTAssertEqual(AppearanceSettings.load(from: defaults), appearance)

        let level5 = DifficultyPreset.level5.config
        level5.save(to: defaults)
        XCTAssertEqual(DifficultyConfig.load(from: defaults), level5)
        XCTAssertEqual(DifficultyPreset.allCases.count, 8)
        XCTAssertEqual(BoardTheme.allCases.count, 10)
        XCTAssertEqual(PieceStyle.allCases.count, 9)
    }

    func testLegacyAppearanceSettingsDecodingDefaultsToDark() throws {
        // Simulates persisted JSON from an older build that did not store `colorScheme`.
        let legacyJSON = #"{"boardTheme":"midnight","pieceStyle":"outlined","preferredColorChoice":"black"}"#
        let decoded = try JSONDecoder().decode(AppearanceSettings.self, from: Data(legacyJSON.utf8))

        XCTAssertEqual(decoded.boardTheme, .midnight)
        XCTAssertEqual(decoded.pieceStyle, .outlined)
        XCTAssertEqual(decoded.preferredColorChoice, .black)
        XCTAssertEqual(decoded.colorScheme, .dark)
    }
}
