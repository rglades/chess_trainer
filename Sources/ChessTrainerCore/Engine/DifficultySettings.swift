import Foundation

/// How Stockfish strength is constrained.
public enum DifficultyMode: String, Codable, Sendable, CaseIterable {
    /// Uses UCI_LimitStrength + UCI_Elo (1320...3190).
    case elo
    /// Uses Skill Level (0...20) with optional depth and move-time caps.
    case skillLevel
}

/// Stockfish difficulty presets mirroring Lichess Levels 1–8.
public enum DifficultyPreset: String, Codable, Sendable, CaseIterable, Identifiable {
    case level1
    case level2
    case level3
    case level4
    case level5
    case level6
    case level7
    case level8

    public static let intermediate: DifficultyPreset = .level3
    public static let maximum: DifficultyPreset = .level8

    public var id: String { rawValue }

    public var levelNumber: Int {
        switch self {
        case .level1: 1
        case .level2: 2
        case .level3: 3
        case .level4: 4
        case .level5: 5
        case .level6: 6
        case .level7: 7
        case .level8: 8
        }
    }

    public var approximateElo: Int {
        switch self {
        case .level1: 800
        case .level2: 1100
        case .level3: 1400
        case .level4: 1700
        case .level5: 2000
        case .level6: 2300
        case .level7: 2700
        case .level8: 3000
        }
    }

    public var displayName: String {
        "Level \(levelNumber) (~\(approximateElo) Elo)"
    }

    public var config: DifficultyConfig {
        switch self {
        case .level1:
            DifficultyConfig(preset: .level1, mode: .skillLevel, elo: 1320, skillLevel: 0, depthCap: 1, moveTimeMs: 50)
        case .level2:
            DifficultyConfig(preset: .level2, mode: .skillLevel, elo: 1320, skillLevel: 3, depthCap: 2, moveTimeMs: 100)
        case .level3:
            DifficultyConfig(preset: .level3, mode: .skillLevel, elo: 1400, skillLevel: 6, depthCap: 3, moveTimeMs: 150)
        case .level4:
            DifficultyConfig(preset: .level4, mode: .skillLevel, elo: 1700, skillLevel: 10, depthCap: 4, moveTimeMs: 250)
        case .level5:
            DifficultyConfig(preset: .level5, mode: .skillLevel, elo: 2000, skillLevel: 13, depthCap: 6, moveTimeMs: 400)
        case .level6:
            DifficultyConfig(preset: .level6, mode: .skillLevel, elo: 2300, skillLevel: 16, depthCap: 8, moveTimeMs: 600)
        case .level7:
            DifficultyConfig(preset: .level7, mode: .skillLevel, elo: 2700, skillLevel: 18, depthCap: 12, moveTimeMs: 850)
        case .level8:
            DifficultyConfig(preset: .level8, mode: .skillLevel, elo: 3000, skillLevel: 20, depthCap: 16, moveTimeMs: 1200)
        }
    }
}

/// Complete engine difficulty configuration sent via UCI options and search limits.
public struct DifficultyConfig: Codable, Sendable, Equatable {
    private static let defaultsKey = "ChessTrainer.DifficultyConfig"
    public static let eloRange: ClosedRange<Int> = 1320...3190
    public static let skillLevelRange: ClosedRange<Int> = 0...20

    public var preset: DifficultyPreset?
    public var mode: DifficultyMode
    public var elo: Int
    public var skillLevel: Int
    public var depthCap: Int?
    public var moveTimeMs: Int

    public init(
        preset: DifficultyPreset? = .level3,
        mode: DifficultyMode = .skillLevel,
        elo: Int = 1400,
        skillLevel: Int = 6,
        depthCap: Int? = 3,
        moveTimeMs: Int = 150
    ) {
        self.preset = preset
        self.mode = mode
        self.elo = min(max(elo, Self.eloRange.lowerBound), Self.eloRange.upperBound)
        self.skillLevel = min(max(skillLevel, Self.skillLevelRange.lowerBound), Self.skillLevelRange.upperBound)
        self.depthCap = depthCap.map { max(1, $0) }
        self.moveTimeMs = max(50, moveTimeMs)
    }

    public var summary: String {
        if let preset {
            return "Level \(preset.levelNumber)"
        }
        switch mode {
        case .elo:
            return "Elo \(elo)"
        case .skillLevel:
            if let depthCap {
                return "Skill \(skillLevel) (d\(depthCap))"
            }
            return "Skill \(skillLevel)"
        }
    }

    public static func load(from defaults: UserDefaults = .standard) -> DifficultyConfig {
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode(DifficultyConfig.self, from: data)
        else {
            return DifficultyPreset.level3.config
        }
        return decoded
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }
}
