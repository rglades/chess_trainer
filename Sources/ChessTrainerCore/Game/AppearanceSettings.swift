import ChessKit
import Foundation

/// Visual board color themes.
public enum BoardTheme: String, Codable, Sendable, CaseIterable, Identifiable {
    case classicGreen
    case walnutWood
    case slateBlue
    case midnight
    case marble

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .classicGreen: "Classic Green"
        case .walnutWood: "Walnut Wood"
        case .slateBlue: "Slate Blue"
        case .midnight: "Midnight"
        case .marble: "Marble"
        }
    }

    public var lightColorRGB: (red: Double, green: Double, blue: Double) {
        switch self {
        case .classicGreen: (0.93, 0.93, 0.84)
        case .walnutWood: (0.94, 0.85, 0.71)
        case .slateBlue: (0.87, 0.91, 0.94)
        case .midnight: (0.44, 0.49, 0.56)
        case .marble: (0.95, 0.95, 0.96)
        }
    }

    public var darkColorRGB: (red: Double, green: Double, blue: Double) {
        switch self {
        case .classicGreen: (0.46, 0.59, 0.34)
        case .walnutWood: (0.71, 0.53, 0.39)
        case .slateBlue: (0.49, 0.61, 0.71)
        case .midnight: (0.20, 0.24, 0.30)
        case .marble: (0.58, 0.62, 0.66)
        }
    }
}

/// Visual rendering styles for chess pieces.
public enum PieceStyle: String, Codable, Sendable, CaseIterable, Identifiable {
    case classic
    case outlined
    case modernBadge
    case minimalist

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .classic: "Classic Solid"
        case .outlined: "Traditional Outlined"
        case .modernBadge: "Modern Token"
        case .minimalist: "Minimalist Letters"
        }
    }
}

/// Player side selection for New Game (supports Random).
public enum PlayerColorChoice: String, Codable, Sendable, CaseIterable, Identifiable {
    case white
    case random
    case black

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .white: "White"
        case .random: "Random"
        case .black: "Black"
        }
    }

    public func resolve() -> Piece.Color {
        switch self {
        case .white: .white
        case .black: .black
        case .random: Bool.random() ? .white : .black
        }
    }
}

/// Persisted board/piece appearance and preferred New Game color.
public struct AppearanceSettings: Codable, Sendable, Equatable {
    private static let defaultsKey = "ChessTrainer.AppearanceSettings"

    public var boardTheme: BoardTheme
    public var pieceStyle: PieceStyle
    public var preferredColorChoice: PlayerColorChoice

    public init(
        boardTheme: BoardTheme = .classicGreen,
        pieceStyle: PieceStyle = .classic,
        preferredColorChoice: PlayerColorChoice = .white
    ) {
        self.boardTheme = boardTheme
        self.pieceStyle = pieceStyle
        self.preferredColorChoice = preferredColorChoice
    }

    public static func load(from defaults: UserDefaults = .standard) -> AppearanceSettings {
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode(AppearanceSettings.self, from: data)
        else {
            return AppearanceSettings()
        }
        return decoded
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }
}
