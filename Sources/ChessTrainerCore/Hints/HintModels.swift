import ChessKit
import Foundation

/// Graduated hint progression:
/// 1. Idea (Positional): names the tactical or strategic idea without revealing the exact move.
/// 2. Reveal: reveals the engine's best move and explains why it works.
public enum HintLevel: Int, Sendable, CaseIterable, Comparable, Codable {
    case idea = 1
    case reveal = 2

    public static func < (lhs: HintLevel, rhs: HintLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(Int.self)
        self = raw >= 2 ? .reveal : .idea
    }

    public var title: String {
        switch self {
        case .idea: "Positional"
        case .reveal: "Reveal"
        }
    }

    public var buttonTitle: String {
        switch self {
        case .idea: "Level 1: Positional"
        case .reveal: "Level 2: Reveal"
        }
    }

    public var next: HintLevel? {
        switch self {
        case .idea: .reveal
        case .reveal: nil
        }
    }
}

public struct BoardSquareHighlight: Sendable, Equatable {
    public enum Role: String, Sendable, Equatable {
        case focusPiece
        case imbalanceTarget
        case threat
    }

    public let square: String
    public let role: Role

    public init(square: String, role: Role) {
        self.square = square
        self.role = role
    }
}

public struct BoardArrowOverlay: Sendable, Equatable {
    public enum Role: String, Sendable, Equatable {
        case primaryMove
        case followUp
    }

    public let fromSquare: String
    public let toSquare: String
    public let role: Role

    public init(fromSquare: String, toSquare: String, role: Role) {
        self.fromSquare = fromSquare
        self.toSquare = toSquare
        self.role = role
    }
}

public struct HintBoardOverlay: Sendable, Equatable {
    public let highlights: [BoardSquareHighlight]
    public let arrows: [BoardArrowOverlay]

    public var isEmpty: Bool {
        highlights.isEmpty && arrows.isEmpty
    }

    public init(highlights: [BoardSquareHighlight] = [], arrows: [BoardArrowOverlay] = []) {
        self.highlights = highlights
        self.arrows = arrows
    }
}

public struct OpponentThreat: Sendable, Equatable {
    public let san: String
    public let fromSquare: String
    public let toSquare: String
    public let description: String

    public init(san: String, fromSquare: String, toSquare: String, description: String) {
        self.san = san
        self.fromSquare = fromSquare
        self.toSquare = toSquare
        self.description = description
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
    public let boardOverlay: HintBoardOverlay?

    public init(
        level: HintLevel,
        text: String,
        engineEvalDisplay: String,
        bestMoveSAN: String?,
        wasOverriddenByGuard: Bool,
        openingName: String?,
        fallbackNotice: String? = nil,
        boardOverlay: HintBoardOverlay? = nil
    ) {
        self.level = level
        self.text = text
        self.engineEvalDisplay = engineEvalDisplay
        self.bestMoveSAN = bestMoveSAN
        self.wasOverriddenByGuard = wasOverriddenByGuard
        self.openingName = openingName
        self.fallbackNotice = fallbackNotice
        self.boardOverlay = boardOverlay
    }
}

public struct AlternativeComparison: Sendable, Equatable {
    public let alternativeSAN: String
    public let opponentReplySAN: String?
    public let evalDropCP: Int
    public let summary: String

    public init(alternativeSAN: String, opponentReplySAN: String?, evalDropCP: Int, summary: String) {
        self.alternativeSAN = alternativeSAN
        self.opponentReplySAN = opponentReplySAN
        self.evalDropCP = evalDropCP
        self.summary = summary
    }
}

public struct GroundedHintContext: Sendable {
    public let analysis: EngineAnalysis
    public let features: PositionFeatures
    public let sideToMove: Piece.Color
    public let level: HintLevel
    public let priorHints: [GraduatedHint]
    public let opponentThreat: OpponentThreat?
    public let plainEnglishPV: [String]
    public let alternativeComparison: AlternativeComparison?

    public init(
        analysis: EngineAnalysis,
        features: PositionFeatures,
        sideToMove: Piece.Color,
        level: HintLevel,
        priorHints: [GraduatedHint] = [],
        opponentThreat: OpponentThreat? = nil,
        plainEnglishPV: [String] = [],
        alternativeComparison: AlternativeComparison? = nil
    ) {
        self.analysis = analysis
        self.features = features
        self.sideToMove = sideToMove
        self.level = level
        self.priorHints = priorHints
        self.opponentThreat = opponentThreat
        self.plainEnglishPV = plainEnglishPV
        self.alternativeComparison = alternativeComparison
    }
}
