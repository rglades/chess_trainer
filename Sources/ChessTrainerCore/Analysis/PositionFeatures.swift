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
    public let whiteBackward: [String]
    public let blackBackward: [String]

    public init(
        whiteIsolated: [String],
        blackIsolated: [String],
        whiteDoubledFiles: [String],
        blackDoubledFiles: [String],
        whitePassed: [String],
        blackPassed: [String],
        whiteBackward: [String] = [],
        blackBackward: [String] = []
    ) {
        self.whiteIsolated = whiteIsolated
        self.blackIsolated = blackIsolated
        self.whiteDoubledFiles = whiteDoubledFiles
        self.blackDoubledFiles = blackDoubledFiles
        self.whitePassed = whitePassed
        self.blackPassed = blackPassed
        self.whiteBackward = whiteBackward
        self.blackBackward = blackBackward
    }
}

public enum GamePhase: String, Sendable, Equatable, Codable {
    case opening
    case middlegame
    case endgame
}

/// Higher-level positional imbalances (minor pieces, files, outposts, space, and back-rank status).
public struct StrategicImbalances: Sendable, Equatable {
    public let gamePhase: GamePhase
    public let bishopPairHolder: String?
    public let oppositeColoredBishops: Bool
    public let closedCenter: Bool
    public let spaceAdvantage: String?
    public let whiteOutposts: [String]
    public let blackOutposts: [String]
    public let whiteAvailableOutpostSquares: [String]
    public let blackAvailableOutpostSquares: [String]
    public let whiteBadBishops: [String]
    public let blackBadBishops: [String]
    public let openFiles: [String]
    public let whiteSemiOpenFiles: [String]
    public let blackSemiOpenFiles: [String]
    public let whiteSeventhRankPieces: [String]
    public let blackSeventhRankPieces: [String]
    public let oppositeSideCastling: Bool
    public let whiteBackRankWeak: Bool
    public let blackBackRankWeak: Bool
    public let leastActiveFriendlyPiece: String?
    public let recommendedMoveStrategicEffects: [String]

    public init(
        gamePhase: GamePhase = .middlegame,
        bishopPairHolder: String? = nil,
        oppositeColoredBishops: Bool = false,
        closedCenter: Bool = false,
        spaceAdvantage: String? = nil,
        whiteOutposts: [String] = [],
        blackOutposts: [String] = [],
        whiteAvailableOutpostSquares: [String] = [],
        blackAvailableOutpostSquares: [String] = [],
        whiteBadBishops: [String] = [],
        blackBadBishops: [String] = [],
        openFiles: [String] = [],
        whiteSemiOpenFiles: [String] = [],
        blackSemiOpenFiles: [String] = [],
        whiteSeventhRankPieces: [String] = [],
        blackSeventhRankPieces: [String] = [],
        oppositeSideCastling: Bool = false,
        whiteBackRankWeak: Bool = false,
        blackBackRankWeak: Bool = false,
        leastActiveFriendlyPiece: String? = nil,
        recommendedMoveStrategicEffects: [String] = []
    ) {
        self.gamePhase = gamePhase
        self.bishopPairHolder = bishopPairHolder
        self.oppositeColoredBishops = oppositeColoredBishops
        self.closedCenter = closedCenter
        self.spaceAdvantage = spaceAdvantage
        self.whiteOutposts = whiteOutposts
        self.blackOutposts = blackOutposts
        self.whiteAvailableOutpostSquares = whiteAvailableOutpostSquares
        self.blackAvailableOutpostSquares = blackAvailableOutpostSquares
        self.whiteBadBishops = whiteBadBishops
        self.blackBadBishops = blackBadBishops
        self.openFiles = openFiles
        self.whiteSemiOpenFiles = whiteSemiOpenFiles
        self.blackSemiOpenFiles = blackSemiOpenFiles
        self.whiteSeventhRankPieces = whiteSeventhRankPieces
        self.blackSeventhRankPieces = blackSeventhRankPieces
        self.oppositeSideCastling = oppositeSideCastling
        self.whiteBackRankWeak = whiteBackRankWeak
        self.blackBackRankWeak = blackBackRankWeak
        self.leastActiveFriendlyPiece = leastActiveFriendlyPiece
        self.recommendedMoveStrategicEffects = recommendedMoveStrategicEffects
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
    public let imbalances: StrategicImbalances
    public let matchedPlaybookCardIDs: [String]
    public let recommendedMoveCardIDs: [String]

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
        tacticalMotifs: [String],
        imbalances: StrategicImbalances = StrategicImbalances(),
        matchedPlaybookCardIDs: [String] = [],
        recommendedMoveCardIDs: [String] = []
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
        self.imbalances = imbalances
        self.matchedPlaybookCardIDs = matchedPlaybookCardIDs
        self.recommendedMoveCardIDs = recommendedMoveCardIDs
    }

    /// Renders a crisp, deterministic plain-text fact sheet for the LLM prompt.
    public func formattedFactSheet(includeMoveDetails: Bool = true) -> String {
        var lines: [String] = []
        lines.append("Side to move: \(sideToMove)")
        lines.append("Game phase: \(imbalances.gamePhase.rawValue)")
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
            if !imbalances.recommendedMoveStrategicEffects.isEmpty {
                lines.append("Recommended move strategic impact: " + imbalances.recommendedMoveStrategicEffects.joined(separator: "; "))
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

        var safetyDetails = "White \(kingSafety.whiteStatus) (nearby opposing pieces: \(kingSafety.whiteNearbyAttackers)); Black \(kingSafety.blackStatus) (nearby opposing pieces: \(kingSafety.blackNearbyAttackers))"
        if imbalances.oppositeSideCastling {
            safetyDetails += "; opposite-side castling"
        }
        if imbalances.whiteBackRankWeak {
            safetyDetails += "; White back rank lacks flight squares"
        }
        if imbalances.blackBackRankWeak {
            safetyDetails += "; Black back rank lacks flight squares"
        }
        lines.append("King safety: " + safetyDetails)

        var pawnNotes: [String] = []
        if !pawnStructure.whiteIsolated.isEmpty { pawnNotes.append("White isolated on \(pawnStructure.whiteIsolated.joined(separator: ", "))") }
        if !pawnStructure.blackIsolated.isEmpty { pawnNotes.append("Black isolated on \(pawnStructure.blackIsolated.joined(separator: ", "))") }
        if !pawnStructure.whiteBackward.isEmpty { pawnNotes.append("White backward on \(pawnStructure.whiteBackward.joined(separator: ", "))") }
        if !pawnStructure.blackBackward.isEmpty { pawnNotes.append("Black backward on \(pawnStructure.blackBackward.joined(separator: ", "))") }
        if !pawnStructure.whiteDoubledFiles.isEmpty { pawnNotes.append("White doubled on file(s) \(pawnStructure.whiteDoubledFiles.joined(separator: ", "))") }
        if !pawnStructure.blackDoubledFiles.isEmpty { pawnNotes.append("Black doubled on file(s) \(pawnStructure.blackDoubledFiles.joined(separator: ", "))") }
        if !pawnStructure.whitePassed.isEmpty { pawnNotes.append("White passed on \(pawnStructure.whitePassed.joined(separator: ", "))") }
        if !pawnStructure.blackPassed.isEmpty { pawnNotes.append("Black passed on \(pawnStructure.blackPassed.joined(separator: ", "))") }
        if imbalances.closedCenter { pawnNotes.append("locked central pawns") }
        lines.append("Pawn structure: " + (pawnNotes.isEmpty ? "Balanced" : pawnNotes.joined(separator: "; ")))

        var imbalanceNotes: [String] = []
        if let pair = imbalances.bishopPairHolder {
            imbalanceNotes.append("\(pair) holds the bishop pair")
        }
        if imbalances.oppositeColoredBishops {
            imbalanceNotes.append("opposite-colored bishops")
        }
        if let space = imbalances.spaceAdvantage {
            imbalanceNotes.append("\(space) space advantage")
        }
        if !imbalances.whiteOutposts.isEmpty {
            imbalanceNotes.append("White outpost(s): \(imbalances.whiteOutposts.joined(separator: ", "))")
        }
        if !imbalances.blackOutposts.isEmpty {
            imbalanceNotes.append("Black outpost(s): \(imbalances.blackOutposts.joined(separator: ", "))")
        }
        let ownOutpostHoles = sideToMove == "White" ? imbalances.whiteAvailableOutpostSquares : imbalances.blackAvailableOutpostSquares
        if !ownOutpostHoles.isEmpty {
            imbalanceNotes.append("\(sideToMove) potential outpost square(s): \(ownOutpostHoles.joined(separator: ", "))")
        }
        if !imbalances.whiteBadBishops.isEmpty {
            imbalanceNotes.append("White hemmed-in bishop on \(imbalances.whiteBadBishops.joined(separator: ", "))")
        }
        if !imbalances.blackBadBishops.isEmpty {
            imbalanceNotes.append("Black hemmed-in bishop on \(imbalances.blackBadBishops.joined(separator: ", "))")
        }
        if !imbalances.openFiles.isEmpty {
            imbalanceNotes.append("open file(s): \(imbalances.openFiles.joined(separator: ", "))")
        }
        let ownSemiOpen = sideToMove == "White" ? imbalances.whiteSemiOpenFiles : imbalances.blackSemiOpenFiles
        if !ownSemiOpen.isEmpty {
            imbalanceNotes.append("\(sideToMove) half-open file(s): \(ownSemiOpen.joined(separator: ", "))")
        }
        if !imbalances.whiteSeventhRankPieces.isEmpty {
            imbalanceNotes.append("White 7th-rank infiltration: \(imbalances.whiteSeventhRankPieces.joined(separator: ", "))")
        }
        if !imbalances.blackSeventhRankPieces.isEmpty {
            imbalanceNotes.append("Black 2nd-rank infiltration: \(imbalances.blackSeventhRankPieces.joined(separator: ", "))")
        }
        if let passive = imbalances.leastActiveFriendlyPiece {
            imbalanceNotes.append("\(sideToMove) least active piece: \(passive)")
        }
        if !imbalanceNotes.isEmpty {
            lines.append("Strategic imbalances: " + imbalanceNotes.joined(separator: "; "))
        }

        if !tacticalMotifs.isEmpty {
            lines.append("Key motifs: " + tacticalMotifs.joined(separator: ", "))
        }

        return lines.joined(separator: "\n")
    }
}
