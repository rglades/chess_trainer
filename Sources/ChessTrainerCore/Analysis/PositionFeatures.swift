import Foundation

public struct HangingPiece: Sendable, Equatable {
    public let pieceName: String
    public let square: String
    public let color: String
    public let attackedBy: [String]
    public let defendedByCount: Int

    public init(pieceName: String, square: String, color: String, attackedBy: [String], defendedByCount: Int) {
        self.pieceName = pieceName
        self.square = square
        self.color = color
        self.attackedBy = attackedBy
        self.defendedByCount = defendedByCount
    }
}

public struct PinInfo: Sendable, Equatable {
    public let pinnerPiece: String
    public let pinnerSquare: String
    public let pinnerColor: String
    public let pinnedPiece: String
    public let pinnedSquare: String
    public let targetPiece: String
    public let targetSquare: String
    public let isAbsolute: Bool
    public let lineDirection: String

    public init(
        pinnerPiece: String,
        pinnerSquare: String,
        pinnerColor: String,
        pinnedPiece: String,
        pinnedSquare: String,
        targetPiece: String,
        targetSquare: String,
        isAbsolute: Bool,
        lineDirection: String
    ) {
        self.pinnerPiece = pinnerPiece
        self.pinnerSquare = pinnerSquare
        self.pinnerColor = pinnerColor
        self.pinnedPiece = pinnedPiece
        self.pinnedSquare = pinnedSquare
        self.targetPiece = targetPiece
        self.targetSquare = targetSquare
        self.isAbsolute = isAbsolute
        self.lineDirection = lineDirection
    }
}

public struct KingSafetySummary: Sendable, Equatable {
    public let whiteStatus: String
    public let blackStatus: String
    public let whitePawnShieldCount: Int
    public let blackPawnShieldCount: Int
    public let whiteNearbyAttackers: Int
    public let blackNearbyAttackers: Int

    public init(
        whiteStatus: String,
        blackStatus: String,
        whitePawnShieldCount: Int,
        blackPawnShieldCount: Int,
        whiteNearbyAttackers: Int,
        blackNearbyAttackers: Int
    ) {
        self.whiteStatus = whiteStatus
        self.blackStatus = blackStatus
        self.whitePawnShieldCount = whitePawnShieldCount
        self.blackPawnShieldCount = blackPawnShieldCount
        self.whiteNearbyAttackers = whiteNearbyAttackers
        self.blackNearbyAttackers = blackNearbyAttackers
    }
}

public struct PawnStructureSummary: Sendable, Equatable {
    public let whiteIsolated: [String]
    public let blackIsolated: [String]
    public let whiteDoubledFiles: [String]
    public let blackDoubledFiles: [String]
    public let whitePassed: [String]
    public let blackPassed: [String]

    public init(
        whiteIsolated: [String],
        blackIsolated: [String],
        whiteDoubledFiles: [String],
        blackDoubledFiles: [String],
        whitePassed: [String],
        blackPassed: [String]
    ) {
        self.whiteIsolated = whiteIsolated
        self.blackIsolated = blackIsolated
        self.whiteDoubledFiles = whiteDoubledFiles
        self.blackDoubledFiles = blackDoubledFiles
        self.whitePassed = whitePassed
        self.blackPassed = blackPassed
    }
}

/// Grounded, deterministic summary of chess features extracted from a position and engine move.
public struct PositionFeatures: Sendable, Equatable {
    public let sideToMove: String
    public let materialBalanceWhite: Int
    public let materialSummary: String
    public let isInCheck: Bool
    public let recommendedMoveGivesCheck: Bool
    public let recommendedMoveIsCheckmate: Bool
    public let recommendedMoveCaptures: String?
    public let recommendedMoveIsCastling: Bool
    public let recommendedMoveSummary: String?
    public let hangingPieces: [HangingPiece]
    public let pins: [PinInfo]
    public let kingSafety: KingSafetySummary
    public let pawnStructure: PawnStructureSummary
    public let opening: OpeningMatch?
    public let tacticalMotifs: [String]

    public init(
        sideToMove: String,
        materialBalanceWhite: Int,
        materialSummary: String,
        isInCheck: Bool,
        recommendedMoveGivesCheck: Bool,
        recommendedMoveIsCheckmate: Bool,
        recommendedMoveCaptures: String?,
        recommendedMoveIsCastling: Bool,
        recommendedMoveSummary: String? = nil,
        hangingPieces: [HangingPiece],
        pins: [PinInfo],
        kingSafety: KingSafetySummary,
        pawnStructure: PawnStructureSummary,
        opening: OpeningMatch?,
        tacticalMotifs: [String]
    ) {
        self.sideToMove = sideToMove
        self.materialBalanceWhite = materialBalanceWhite
        self.materialSummary = materialSummary
        self.isInCheck = isInCheck
        self.recommendedMoveGivesCheck = recommendedMoveGivesCheck
        self.recommendedMoveIsCheckmate = recommendedMoveIsCheckmate
        self.recommendedMoveCaptures = recommendedMoveCaptures
        self.recommendedMoveIsCastling = recommendedMoveIsCastling
        self.recommendedMoveSummary = recommendedMoveSummary
        self.hangingPieces = hangingPieces
        self.pins = pins
        self.kingSafety = kingSafety
        self.pawnStructure = pawnStructure
        self.opening = opening
        self.tacticalMotifs = tacticalMotifs
    }

    /// Renders a crisp, deterministic plain-text fact sheet for the LLM prompt.
    public func formattedFactSheet(includeMoveDetails: Bool = true) -> String {
        var lines: [String] = []
        lines.append("Side to move: \(sideToMove)")
        if let opening {
            lines.append("Opening: \(opening.eco) \(opening.name)")
        }
        lines.append("Material: \(materialSummary)")
        if isInCheck {
            lines.append("Current status: \(sideToMove) king is currently in check.")
        }

        if includeMoveDetails {
            if let summary = recommendedMoveSummary {
                lines.append("Recommended move action: \(summary)")
            }
            if recommendedMoveIsCheckmate {
                lines.append("Recommended move effect: Delivers checkmate.")
            } else if recommendedMoveGivesCheck {
                lines.append("Recommended move effect: Delivers check.")
            }
            if let capture = recommendedMoveCaptures {
                lines.append("Recommended move capture: \(capture).")
            }
            if recommendedMoveIsCastling {
                lines.append("Recommended move effect: Castles the king to safety.")
            }
        }

        if !pins.isEmpty {
            let pinStrings = pins.map { pin in
                let kind = pin.isAbsolute ? "absolute pin" : "relative pin"
                if pin.pinnerColor == sideToMove {
                    return "\(sideToMove) (to move) is pinning the opponent's \(pin.pinnedPiece) on \(pin.pinnedSquare) to the opponent's \(pin.targetPiece) on \(pin.targetSquare) with \(sideToMove)'s \(pin.pinnerPiece) on \(pin.pinnerSquare) (\(kind), \(pin.lineDirection))"
                } else {
                    return "Opponent's \(pin.pinnerPiece) on \(pin.pinnerSquare) is pinning \(sideToMove)'s \(pin.pinnedPiece) on \(pin.pinnedSquare) to \(sideToMove)'s \(pin.targetPiece) on \(pin.targetSquare) (\(kind), \(pin.lineDirection))"
                }
            }
            lines.append("Pins on board: " + pinStrings.joined(separator: "; "))
        } else {
            lines.append("Pins on board: None")
        }

        if !hangingPieces.isEmpty {
            let hangingStrings = hangingPieces.map { hp in
                let owner = hp.color == sideToMove ? "\(sideToMove)'s own" : "Opponent's"
                return "\(owner) \(hp.pieceName) on \(hp.square) (targeted by \(hp.attackedBy.joined(separator: ", ")), defended \(hp.defendedByCount)x)"
            }
            lines.append("Undefended pieces: " + hangingStrings.joined(separator: "; "))
        } else {
            lines.append("Undefended pieces: None")
        }

        lines.append("King safety: White \(kingSafety.whiteStatus) (nearby opposing pieces: \(kingSafety.whiteNearbyAttackers)); Black \(kingSafety.blackStatus) (nearby opposing pieces: \(kingSafety.blackNearbyAttackers))")

        var pawnNotes: [String] = []
        if !pawnStructure.whiteIsolated.isEmpty { pawnNotes.append("White isolated on \(pawnStructure.whiteIsolated.joined(separator: ", "))") }
        if !pawnStructure.blackIsolated.isEmpty { pawnNotes.append("Black isolated on \(pawnStructure.blackIsolated.joined(separator: ", "))") }
        if !pawnStructure.whiteDoubledFiles.isEmpty { pawnNotes.append("White doubled on file(s) \(pawnStructure.whiteDoubledFiles.joined(separator: ", "))") }
        if !pawnStructure.blackDoubledFiles.isEmpty { pawnNotes.append("Black doubled on file(s) \(pawnStructure.blackDoubledFiles.joined(separator: ", "))") }
        if !pawnStructure.whitePassed.isEmpty { pawnNotes.append("White passed on \(pawnStructure.whitePassed.joined(separator: ", "))") }
        if !pawnStructure.blackPassed.isEmpty { pawnNotes.append("Black passed on \(pawnStructure.blackPassed.joined(separator: ", "))") }
        lines.append("Pawn structure: " + (pawnNotes.isEmpty ? "Balanced" : pawnNotes.joined(separator: "; ")))

        if !tacticalMotifs.isEmpty {
            lines.append("Key motifs: " + tacticalMotifs.joined(separator: ", "))
        }

        return lines.joined(separator: "\n")
    }
}
