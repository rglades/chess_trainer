import ChessKit
import Foundation

/// Visual board color themes.
public enum BoardTheme: String, Codable, Sendable, CaseIterable, Identifiable {
    case classicGreen
    case walnutWood
    case slateBlue
    case midnight
    case marble
    case royalPurple
    case cherryWood
    case oceanTeal
    case desertSand
    case obsidian

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .classicGreen: "Classic Green"
        case .walnutWood: "Walnut Wood"
        case .slateBlue: "Slate Blue"
        case .midnight: "Midnight"
        case .marble: "Marble"
        case .royalPurple: "Royal Purple"
        case .cherryWood: "Cherry Wood"
        case .oceanTeal: "Ocean Teal"
        case .desertSand: "Desert Sand"
        case .obsidian: "Obsidian"
        }
    }

    public var lightColorRGB: (red: Double, green: Double, blue: Double) {
        switch self {
        case .classicGreen: (0.93, 0.93, 0.84)
        case .walnutWood: (0.94, 0.85, 0.71)
        case .slateBlue: (0.87, 0.91, 0.94)
        case .midnight: (0.44, 0.49, 0.56)
        case .marble: (0.95, 0.95, 0.96)
        case .royalPurple: (0.93, 0.90, 0.96)
        case .cherryWood: (0.95, 0.87, 0.78)
        case .oceanTeal: (0.87, 0.94, 0.94)
        case .desertSand: (0.96, 0.92, 0.83)
        case .obsidian: (0.36, 0.38, 0.42)
        }
    }

    public var darkColorRGB: (red: Double, green: Double, blue: Double) {
        switch self {
        case .classicGreen: (0.46, 0.59, 0.34)
        case .walnutWood: (0.71, 0.53, 0.39)
        case .slateBlue: (0.49, 0.61, 0.71)
        case .midnight: (0.20, 0.24, 0.30)
        case .marble: (0.58, 0.62, 0.66)
        case .royalPurple: (0.48, 0.36, 0.62)
        case .cherryWood: (0.62, 0.27, 0.22)
        case .oceanTeal: (0.21, 0.50, 0.55)
        case .desertSand: (0.76, 0.56, 0.36)
        case .obsidian: (0.15, 0.16, 0.19)
        }
    }
}

/// Visual rendering styles for chess pieces.
public enum PieceStyle: String, Codable, Sendable, CaseIterable, Identifiable {
    case classic
    case outlined
    case modernBadge
    case minimalist
    case ivoryAndEbony
    case royalGold
    case neonGlow
    case woodenTokens
    case boldHighContrast

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .classic: "Classic Solid"
        case .outlined: "Traditional Outlined"
        case .modernBadge: "Modern Token"
        case .minimalist: "Minimalist Letters"
        case .ivoryAndEbony: "Ivory & Ebony"
        case .royalGold: "Royal Gold"
        case .neonGlow: "Neon Glow"
        case .woodenTokens: "Wooden Tiles"
        case .boldHighContrast: "High Contrast"
        }
    }
}

/// App-wide light/dark appearance preference.
public enum ColorSchemePreference: String, Codable, Sendable, CaseIterable, Identifiable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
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
    public var colorScheme: ColorSchemePreference

    public init(
        boardTheme: BoardTheme = .classicGreen,
        pieceStyle: PieceStyle = .classic,
        preferredColorChoice: PlayerColorChoice = .white,
        colorScheme: ColorSchemePreference = .dark
    ) {
        self.boardTheme = boardTheme
        self.pieceStyle = pieceStyle
        self.preferredColorChoice = preferredColorChoice
        self.colorScheme = colorScheme
    }

    private enum CodingKeys: String, CodingKey {
        case boardTheme, pieceStyle, preferredColorChoice, colorScheme
    }

    // Tolerant decoding so settings saved by older builds (without `colorScheme`) still load.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        boardTheme = try container.decodeIfPresent(BoardTheme.self, forKey: .boardTheme) ?? .classicGreen
        pieceStyle = try container.decodeIfPresent(PieceStyle.self, forKey: .pieceStyle) ?? .classic
        preferredColorChoice = try container.decodeIfPresent(PlayerColorChoice.self, forKey: .preferredColorChoice) ?? .white
        colorScheme = try container.decodeIfPresent(ColorSchemePreference.self, forKey: .colorScheme) ?? .dark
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
