import ChessKit
import Foundation

/// Graduated hint progression:
/// 1. Nudge: points to an area or theme without giving away the move.
/// 2. Idea: names the tactical or strategic idea without revealing the exact move.
/// 3. Reveal: reveals the engine's best move and explains why it works.
public enum HintLevel: Int, Sendable, CaseIterable, Comparable, Codable {
    case nudge = 1
    case idea = 2
    case reveal = 3

    public static func < (lhs: HintLevel, rhs: HintLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var title: String {
        switch self {
        case .nudge: "Hint"
        case .idea: "Positional"
        case .reveal: "Reveal"
        }
    }

    public var buttonTitle: String {
        switch self {
        case .nudge: "Level 1: Hint"
        case .idea: "Level 2: Positional"
        case .reveal: "Level 3: Reveal"
        }
    }

    public var next: HintLevel? {
        switch self {
        case .nudge: .idea
        case .idea: .reveal
        case .reveal: nil
        }
    }
}

public struct GraduatedHint: Sendable, Equatable {
    public let level: HintLevel
    public let text: String
    public let engineEvalDisplay: String
    public let bestMoveSAN: String?
    public let wasOverriddenByGuard: Bool
    public let openingName: String?
    public let fallbackNotice: String?

    public init(
        level: HintLevel,
        text: String,
        engineEvalDisplay: String,
        bestMoveSAN: String?,
        wasOverriddenByGuard: Bool,
        openingName: String?,
        fallbackNotice: String? = nil
    ) {
        self.level = level
        self.text = text
        self.engineEvalDisplay = engineEvalDisplay
        self.bestMoveSAN = bestMoveSAN
        self.wasOverriddenByGuard = wasOverriddenByGuard
        self.openingName = openingName
        self.fallbackNotice = fallbackNotice
    }
}

public struct GroundedHintContext: Sendable {
    public let analysis: EngineAnalysis
    public let features: PositionFeatures
    public let sideToMove: Piece.Color
    public let level: HintLevel
    public let priorHints: [GraduatedHint]

    public init(
        analysis: EngineAnalysis,
        features: PositionFeatures,
        sideToMove: Piece.Color,
        level: HintLevel,
        priorHints: [GraduatedHint] = []
    ) {
        self.analysis = analysis
        self.features = features
        self.sideToMove = sideToMove
        self.level = level
        self.priorHints = priorHints
    }
}
