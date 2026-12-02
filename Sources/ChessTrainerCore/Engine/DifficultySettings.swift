import Foundation

/// How Stockfish strength is constrained.
public enum DifficultyMode: String, Codable, Sendable, CaseIterable {
    /// Uses UCI_LimitStrength + UCI_Elo (1320...3190).
    case elo
    /// Uses Skill Level (0...20) with optional depth and move-time caps.
    case skillLevel
}

/// Curated presets spanning beginner to maximum strength.
public enum DifficultyPreset: String, Codable, Sendable, CaseIterable, Identifiable {
    case beginner
    case casual
    case intermediate
    case club
    case master
    case maximum

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .beginner: "Beginner"
        case .casual: "Casual"
        case .intermediate: "Intermediate (~1500 Elo)"
        case .club: "Club (~1850 Elo)"
        case .master: "Master (~2300 Elo)"
        case .maximum: "Maximum"
        }
    }

    public var config: DifficultyConfig {
        switch self {
        case .beginner:
            DifficultyConfig(preset: .beginner, mode: .skillLevel, elo: 1320, skillLevel: 1, depthCap: 4, moveTimeMs: 200)
        case .casual:
            DifficultyConfig(preset: .casual, mode: .skillLevel, elo: 1350, skillLevel: 5, depthCap: 6, moveTimeMs: 350)
        case .intermediate:
            DifficultyConfig(preset: .intermediate, mode: .elo, elo: 1500, skillLevel: 10, depthCap: nil, moveTimeMs: 500)
        case .club:
            DifficultyConfig(preset: .club, mode: .elo, elo: 1850, skillLevel: 14, depthCap: nil, moveTimeMs: 750)
        case .master:
            DifficultyConfig(preset: .master, mode: .elo, elo: 2300, skillLevel: 18, depthCap: nil, moveTimeMs: 1000)
        case .maximum:
            DifficultyConfig(preset: .maximum, mode: .skillLevel, elo: 3190, skillLevel: 20, depthCap: 16, moveTimeMs: 1200)
        }
    }
}

/// Complete engine difficulty configuration sent via UCI options and search limits.
public struct DifficultyConfig: Codable, Sendable, Equatable {
    public static let eloRange: ClosedRange<Int> = 1320...3190
    public static let skillLevelRange: ClosedRange<Int> = 0...20

    public var preset: DifficultyPreset?
    public var mode: DifficultyMode
    public var elo: Int
    public var skillLevel: Int
    public var depthCap: Int?
    public var moveTimeMs: Int

    public init(
        preset: DifficultyPreset? = .intermediate,
        mode: DifficultyMode = .elo,
        elo: Int = 1500,
        skillLevel: Int = 10,
        depthCap: Int? = nil,
        moveTimeMs: Int = 500
    ) {
        self.preset = preset
        self.mode = mode
        self.elo = min(max(elo, Self.eloRange.lowerBound), Self.eloRange.upperBound)
        self.skillLevel = min(max(skillLevel, Self.skillLevelRange.lowerBound), Self.skillLevelRange.upperBound)
        self.depthCap = depthCap.map { max(1, $0) }
        self.moveTimeMs = max(50, moveTimeMs)
    }

    public var summary: String {
        switch mode {
        case .elo:
            "Elo \(elo)"
        case .skillLevel:
            if let depthCap {
                "Skill \(skillLevel) (d\(depthCap))"
            } else {
                "Skill \(skillLevel)"
            }
        }
    }
}
