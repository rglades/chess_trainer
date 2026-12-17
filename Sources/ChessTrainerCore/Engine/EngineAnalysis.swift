import ChessKit
import Foundation

/// Qualitative assessment of a position from the side-to-move's perspective.
public enum EvalAssessment: String, Sendable, Equatable {
    case winning
    case advantage
    case equal
    case disadvantage
    case losing
}

/// Objective engine evaluation normalized to White's perspective.
/// Positive values favor White; negative values favor Black.
public enum EngineEvaluation: Sendable, Equatable {
    case centipawns(Int)
    case mate(Int)

    /// Creates a White-normalized evaluation from a raw Stockfish UCI score (which is always side-to-move relative).
    public static func fromSideToMove(centipawns: Int?, mate: Int?, sideToMove: Piece.Color) -> EngineEvaluation {
        let sign = (sideToMove == .white) ? 1 : -1
        if let mate {
            return .mate(mate * sign)
        }
        if let centipawns {
            return .centipawns(centipawns * sign)
        }
        return .centipawns(0)
    }

    /// Evaluation in centipawns from the given side-to-move's perspective (mate clamped to ±10_000).
    public func centipawnEquivalent(for sideToMove: Piece.Color) -> Int {
        let sign = (sideToMove == .white) ? 1 : -1
        switch self {
        case let .centipawns(cp):
            return cp * sign
        case let .mate(moves):
            if moves == 0 { return 0 }
            let whiteSign = moves > 0 ? 1 : -1
            return whiteSign * sign * 10_000
        }
    }

    /// Qualitative assessment from the given side-to-move's perspective.
    public func assessment(for sideToMove: Piece.Color) -> EvalAssessment {
        let cp = centipawnEquivalent(for: sideToMove)
        if cp >= 250 { return .winning }
        if cp >= 80 { return .advantage }
        if cp > -80 { return .equal }
        if cp > -250 { return .disadvantage }
        return .losing
    }

    /// Standard display string from White's perspective, e.g. "+1.45", "-0.80", "M3", "-M2".
    public var displayString: String {
        switch self {
        case let .centipawns(cp):
            let pawns = Double(cp) / 100.0
            return String(format: "%+.2f", pawns)
        case let .mate(moves):
            return moves >= 0 ? "M\(moves)" : "-M\(abs(moves))"
        }
    }

    /// Compact display string from White's perspective for move lists and eval bar, e.g. "+1.5", "-0.8", "0.0", "M3".
    public var shortDisplayString: String {
        switch self {
        case let .centipawns(cp):
            let pawns = Double(cp) / 100.0
            if abs(pawns) < 0.05 {
                return "0.0"
            }
            return String(format: "%+.1f", pawns)
        case let .mate(moves):
            return moves >= 0 ? "M\(moves)" : "-M\(abs(moves))"
        }
    }

    /// Smooth 0.0...1.0 fraction representing White's advantage for the vertical eval balance meter.
    public var whiteAdvantageFraction: Double {
        switch self {
        case let .centipawns(cp):
            let raw = 1.0 / (1.0 + exp(-0.004 * Double(cp)))
            return min(max(raw, 0.04), 0.96)
        case let .mate(moves):
            if moves == 0 { return 0.5 }
            return moves > 0 ? 1.0 : 0.0
        }
    }

    /// Display string from the side-to-move's perspective, e.g. "+1.45" or "-1.50".
    public func displayString(for sideToMove: Piece.Color) -> String {
        let sign = (sideToMove == .white) ? 1 : -1
        switch self {
        case let .centipawns(cp):
            let pawns = Double(cp * sign) / 100.0
            return String(format: "%+.2f", pawns)
        case let .mate(moves):
            let relative = moves * sign
            return relative >= 0 ? "M\(relative)" : "-M\(abs(relative))"
        }
    }
}

/// Single candidate line returned by Stockfish MultiPV analysis.
public struct EnginePVLine: Sendable, Equatable {
    public let rank: Int
    public let firstMoveUCI: String
    public let firstMoveSAN: String
    public let evaluation: EngineEvaluation
    public let pvUCI: [String]
    public let pvSAN: [String]

    public init(
        rank: Int,
        firstMoveUCI: String,
        firstMoveSAN: String,
        evaluation: EngineEvaluation,
        pvUCI: [String],
        pvSAN: [String]
    ) {
        self.rank = rank
        self.firstMoveUCI = firstMoveUCI
        self.firstMoveSAN = firstMoveSAN
        self.evaluation = evaluation
        self.pvUCI = pvUCI
        self.pvSAN = pvSAN
    }
}

/// Complete analysis output from Stockfish for a single position.
public struct EngineAnalysis: Sendable, Equatable {
    public let fen: String
    public let bestMoveUCI: String
    public let bestMoveSAN: String
    public let evaluation: EngineEvaluation
    public let principalVariationUCI: [String]
    public let principalVariationSAN: [String]
    public let depth: Int
    public let candidateLines: [EnginePVLine]

    public init(
        fen: String,
        bestMoveUCI: String,
        bestMoveSAN: String,
        evaluation: EngineEvaluation,
        principalVariationUCI: [String],
        principalVariationSAN: [String],
        depth: Int,
        candidateLines: [EnginePVLine] = []
    ) {
        self.fen = fen
        self.bestMoveUCI = bestMoveUCI
        self.bestMoveSAN = bestMoveSAN
        self.evaluation = evaluation
        self.principalVariationUCI = principalVariationUCI
        self.principalVariationSAN = principalVariationSAN
        self.depth = depth
        self.candidateLines = candidateLines
    }
}

/// Result of evaluating a candidate move (used by the Foundation Models variation tool).
public struct VariationEvaluation: Sendable, Equatable {
    public let candidateMoveSAN: String
    public let evaluation: EngineEvaluation
    public let opponentBestReplySAN: String?
    public let continuationSAN: [String]
    public let depth: Int

    public init(
        candidateMoveSAN: String,
        evaluation: EngineEvaluation,
        opponentBestReplySAN: String?,
        continuationSAN: [String],
        depth: Int
    ) {
        self.candidateMoveSAN = candidateMoveSAN
        self.evaluation = evaluation
        self.opponentBestReplySAN = opponentBestReplySAN
        self.continuationSAN = continuationSAN
        self.depth = depth
    }
}
