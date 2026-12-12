import Foundation

/// User-configurable toggles for graduated hints, individual hint levels, and board visual overlays.
public struct CoachingPreferences: Codable, Sendable, Equatable {
    private static let defaultsKey = "ChessTrainer.CoachingPreferences"

    public var hintsEnabled: Bool
    public var level1Enabled: Bool
    public var level2Enabled: Bool
    public var showBoardOverlays: Bool
    public var zenMode: Bool

    public init(
        hintsEnabled: Bool = true,
        level1Enabled: Bool = true,
        level2Enabled: Bool = true,
        showBoardOverlays: Bool = true,
        zenMode: Bool = false
    ) {
        self.hintsEnabled = hintsEnabled
        self.level1Enabled = level1Enabled
        self.level2Enabled = level2Enabled
        self.showBoardOverlays = showBoardOverlays
        self.zenMode = zenMode
    }

    private enum CodingKeys: String, CodingKey {
        case hintsEnabled, level1Enabled, level2Enabled, level3Enabled, showBoardOverlays, zenMode
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.hintsEnabled = try container.decodeIfPresent(Bool.self, forKey: .hintsEnabled) ?? true
        if let legacyL3 = try container.decodeIfPresent(Bool.self, forKey: .level3Enabled) {
            self.level1Enabled = try container.decodeIfPresent(Bool.self, forKey: .level2Enabled) ?? true
            self.level2Enabled = legacyL3
        } else {
            self.level1Enabled = try container.decodeIfPresent(Bool.self, forKey: .level1Enabled) ?? true
            self.level2Enabled = try container.decodeIfPresent(Bool.self, forKey: .level2Enabled) ?? true
        }
        self.showBoardOverlays = try container.decodeIfPresent(Bool.self, forKey: .showBoardOverlays) ?? true
        self.zenMode = try container.decodeIfPresent(Bool.self, forKey: .zenMode) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(hintsEnabled, forKey: .hintsEnabled)
        try container.encode(level1Enabled, forKey: .level1Enabled)
        try container.encode(level2Enabled, forKey: .level2Enabled)
        try container.encode(showBoardOverlays, forKey: .showBoardOverlays)
        try container.encode(zenMode, forKey: .zenMode)
    }

    public var enabledHintLevels: [HintLevel] {
        guard hintsEnabled, !zenMode else { return [] }
        var levels: [HintLevel] = []
        if level1Enabled { levels.append(.idea) }
        if level2Enabled { levels.append(.reveal) }
        return levels
    }

    public func isLevelEnabled(_ level: HintLevel) -> Bool {
        guard hintsEnabled, !zenMode else { return false }
        switch level {
        case .idea: return level1Enabled
        case .reveal: return level2Enabled
        }
    }

    public func nextEnabledLevel(after current: HintLevel?) -> HintLevel? {
        let enabled = enabledHintLevels
        guard !enabled.isEmpty else { return nil }
        guard let current else { return enabled.first }
        return enabled.first(where: { $0 > current })
    }

    public static func load(from defaults: UserDefaults = .standard) -> CoachingPreferences {
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode(CoachingPreferences.self, from: data)
        else {
            return CoachingPreferences()
        }
        return decoded
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }
}
