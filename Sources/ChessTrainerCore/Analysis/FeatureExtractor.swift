import ChessKit
import Foundation

/// Pure-Swift chess feature extractor operating on `ChessKit.Position`.
public enum FeatureExtractor {
    private static let fileLetters = ["a", "b", "c", "d", "e", "f", "g", "h"]

    public static func extract(
        position: Position,
        recommendedMoveSAN: String? = nil,
        opening: OpeningMatch? = nil
    ) -> PositionFeatures {
        let board = Board(position: position)
        let isInCheck: Bool = if case .check = board.state { true } else { false }

        let materialBalance = computeMaterialBalanceWhite(position: position)
        let materialSummary = formatMaterialSummary(balanceWhite: materialBalance)

        let whiteAttacks = computeAttackMap(for: .white, in: position)
        let blackAttacks = computeAttackMap(for: .black, in: position)

        let hanging = detectHangingPieces(
            in: position,
            whiteAttacks: whiteAttacks,
            blackAttacks: blackAttacks
        )
        let pins = detectPins(in: position)
        let kingSafety = computeKingSafety(
            in: position,
            whiteAttacks: whiteAttacks,
            blackAttacks: blackAttacks
        )
        let pawnStructure = computePawnStructure(in: position)

        // Inspect recommended move effects on a copy of the board.
        var recGivesCheck = false
        var recIsCheckmate = false
        var recCaptures: String?
        var recIsCastling = false
        var recSummary: String?
        var motifs: [String] = []

        if let san = recommendedMoveSAN, let move = Move(san: san, position: position) {
            let sideLabel = position.sideToMove == .white ? "White" : "Black"
            let pieceLabel = move.piece.kind.description.lowercased()
            switch move.result {
            case let .capture(captured):
                recCaptures = "captures \(captured.kind.description.lowercased()) on \(captured.square.notation)"
                recSummary = "\(sideLabel) \(pieceLabel) moves from \(move.start.notation) to \(move.end.notation), capturing the opponent's \(captured.kind.description.lowercased()) on \(captured.square.notation)"
                motifs.append("winning capture")
            case .castle:
                recIsCastling = true
                recSummary = "\(sideLabel) castles the king to safety (\(san))"
                motifs.append("king safety")
            case .move:
                recSummary = "\(sideLabel) \(pieceLabel) moves quietly from \(move.start.notation) to \(move.end.notation) (non-capturing move)"
            }

            var nextBoard = Board(position: position)
            if let executed = nextBoard.move(pieceAt: move.start, to: move.end) {
                if case .promotion = nextBoard.state, let promoted = move.promotedPiece {
                    _ = nextBoard.completePromotion(of: executed, to: promoted.kind)
                    let promotedName = promoted.kind.description.lowercased()
                    if recCaptures != nil, let existing = recSummary {
                        recSummary = "\(existing), promoting to a \(promotedName)"
                    } else {
                        recSummary = "\(sideLabel) pawn moves from \(move.start.notation) to \(move.end.notation) and promotes to a \(promotedName)"
                    }
                    motifs.append("pawn promotion")
                }
                switch nextBoard.state {
                case .checkmate:
                    recIsCheckmate = true
                    recGivesCheck = true
                    motifs.append("checkmate")
                case .check:
                    recGivesCheck = true
                    motifs.append("check")
                default:
                    break
                }

                // Check for fork: moved piece now attacks >= 2 enemy non-pawn pieces (or undefended pieces).
                let movedPieceColor = move.piece.color
                let enemyColor = movedPieceColor.opposite
                let postAttacks = attacksFromSquare(move.end, pieceKind: move.promotedPiece?.kind ?? move.piece.kind, color: movedPieceColor, in: nextBoard.position)
                let attackedEnemies = postAttacks.compactMap { sq -> Piece? in
                    guard let target = nextBoard.position.piece(at: sq), target.color == enemyColor else { return nil }
                    return target
                }
                let valuableTargets = attackedEnemies.filter { $0.kind != .pawn }
                if valuableTargets.count >= 2 {
                    motifs.append("fork")
                }
            }

            if ["d4", "d5", "e4", "e5"].contains(move.end.notation) && !recIsCastling {
                motifs.append("central control")
            }
            if [.knight, .bishop].contains(move.piece.kind) && (move.start.rank.value == 1 || move.start.rank.value == 8) {
                motifs.append("piece development")
            }
        }

        if !pins.isEmpty {
            motifs.append("pin")
        }
        if !hanging.isEmpty {
            motifs.append("hanging piece")
        }

        // Deduplicate preserving order.
        var seen = Set<String>()
        let uniqueMotifs = motifs.filter { seen.insert($0).inserted }

        return PositionFeatures(
            sideToMove: position.sideToMove == .white ? "White" : "Black",
            materialBalanceWhite: materialBalance,
            materialSummary: materialSummary,
            isInCheck: isInCheck,
            recommendedMoveGivesCheck: recGivesCheck,
            recommendedMoveIsCheckmate: recIsCheckmate,
            recommendedMoveCaptures: recCaptures,
            recommendedMoveIsCastling: recIsCastling,
            recommendedMoveSummary: recSummary,
            hangingPieces: hanging,
            pins: pins,
            kingSafety: kingSafety,
            pawnStructure: pawnStructure,
            opening: opening,
            tacticalMotifs: uniqueMotifs
        )
    }

    // MARK: - Material

    public static func pieceValue(_ kind: Piece.Kind) -> Int {
        switch kind {
        case .pawn: 1
        case .knight: 3
        case .bishop: 3
        case .rook: 5
        case .queen: 9
        case .king: 100
        }
    }

    private static func computeMaterialBalanceWhite(position: Position) -> Int {
        var total = 0
        for piece in position.pieces where piece.kind != .king {
            let value = pieceValue(piece.kind)
            total += (piece.color == .white) ? value : -value
        }
        return total
    }

    private static func formatMaterialSummary(balanceWhite: Int) -> String {
        if balanceWhite == 0 {
            return "Equal material"
        }
        let side = balanceWhite > 0 ? "White" : "Black"
        let diff = abs(balanceWhite)
        let unit = diff == 1 ? "pawn" : "pawns"
        return "\(side) is up +\(diff) \(unit)"
    }

    // MARK: - Attack Maps

    private static func computeAttackMap(for color: Piece.Color, in position: Position) -> [Square: [Piece]] {
        var map: [Square: [Piece]] = [:]
        for piece in position.pieces where piece.color == color {
            let targets = attacksFromSquare(piece.square, pieceKind: piece.kind, color: color, in: position)
            for sq in targets {
                map[sq, default: []].append(piece)
            }
        }
        return map
    }

    private static func attacksFromSquare(
        _ square: Square,
        pieceKind: Piece.Kind,
        color: Piece.Color,
        in position: Position
    ) -> [Square] {
        let f = square.file.number - 1 // 0...7
        let r = square.rank.value - 1  // 0...7
        var result: [Square] = []

        switch pieceKind {
        case .pawn:
            let dr = (color == .white) ? 1 : -1
            for df in [-1, 1] {
                if let sq = squareAt(fileIndex: f + df, rankIndex: r + dr) {
                    result.append(sq)
                }
            }
        case .knight:
            let jumps = [(-2, -1), (-2, 1), (-1, -2), (-1, 2), (1, -2), (1, 2), (2, -1), (2, 1)]
            for (df, dr) in jumps {
                if let sq = squareAt(fileIndex: f + df, rankIndex: r + dr) {
                    result.append(sq)
                }
            }
        case .king:
            for df in -1...1 {
                for dr in -1...1 where !(df == 0 && dr == 0) {
                    if let sq = squareAt(fileIndex: f + df, rankIndex: r + dr) {
                        result.append(sq)
                    }
                }
            }
        case .bishop:
            let dirs = [(-1, -1), (-1, 1), (1, -1), (1, 1)]
            result.append(contentsOf: rayAttacks(fromFile: f, rank: r, directions: dirs, in: position))
        case .rook:
            let dirs = [(-1, 0), (1, 0), (0, -1), (0, 1)]
            result.append(contentsOf: rayAttacks(fromFile: f, rank: r, directions: dirs, in: position))
        case .queen:
            let dirs = [(-1, -1), (-1, 1), (1, -1), (1, 1), (-1, 0), (1, 0), (0, -1), (0, 1)]
            result.append(contentsOf: rayAttacks(fromFile: f, rank: r, directions: dirs, in: position))
        }

        return result
    }

    private static func rayAttacks(
        fromFile f: Int,
        rank r: Int,
        directions: [(Int, Int)],
        in position: Position
    ) -> [Square] {
        var result: [Square] = []
        for (df, dr) in directions {
            var cf = f + df
            var cr = r + dr
            while let sq = squareAt(fileIndex: cf, rankIndex: cr) {
                result.append(sq)
                if position.piece(at: sq) != nil {
                    break
                }
                cf += df
                cr += dr
            }
        }
        return result
    }

    // MARK: - Hanging Pieces

    private static func detectHangingPieces(
        in position: Position,
        whiteAttacks: [Square: [Piece]],
        blackAttacks: [Square: [Piece]]
    ) -> [HangingPiece] {
        var result: [HangingPiece] = []

        for piece in position.pieces where piece.kind != .king {
            let attackers = (piece.color == .white ? blackAttacks[piece.square] : whiteAttacks[piece.square]) ?? []
            guard !attackers.isEmpty else { continue }

            let defenders = (piece.color == .white ? whiteAttacks[piece.square] : blackAttacks[piece.square]) ?? []
            let minAttackerValue = attackers.map { pieceValue($0.kind) }.min() ?? 100
            let ownValue = pieceValue(piece.kind)

            let isUndefended = defenders.isEmpty
            let isAttackedByLowerValue = minAttackerValue < ownValue

            if isUndefended || isAttackedByLowerValue {
                result.append(
                    HangingPiece(
                        pieceName: piece.kind.description.lowercased(),
                        square: piece.square.notation,
                        color: piece.color == .white ? "White" : "Black",
                        attackedBy: attackers.map { "\($0.kind.description.lowercased()) on \($0.square.notation)" },
                        defendedByCount: defenders.count
                    )
                )
            }
        }

        return result.sorted { $0.square < $1.square }
    }

    // MARK: - Pins

    private static func detectPins(in position: Position) -> [PinInfo] {
        var pins: [PinInfo] = []
        let orthogonalDirs = [(-1, 0), (1, 0), (0, -1), (0, 1)]
        let diagonalDirs = [(-1, -1), (-1, 1), (1, -1), (1, 1)]

        for piece in position.pieces {
            let dirs: [(Int, Int)]
            switch piece.kind {
            case .bishop: dirs = diagonalDirs
            case .rook: dirs = orthogonalDirs
            case .queen: dirs = orthogonalDirs + diagonalDirs
            default: continue
            }

            let f = piece.square.file.number - 1
            let r = piece.square.rank.value - 1

            for (df, dr) in dirs {
                var cf = f + df
                var cr = r + dr
                var firstEnemy: Piece?

                while let sq = squareAt(fileIndex: cf, rankIndex: cr) {
                    if let occupant = position.piece(at: sq) {
                        if occupant.color == piece.color {
                            break // Friendly piece blocks ray.
                        }
                        if firstEnemy == nil {
                            firstEnemy = occupant
                        } else {
                            // Second enemy piece along the ray: check if it's a valid pin target.
                            let pinned = firstEnemy!
                            let isAbsolute = (occupant.kind == .king)
                            let isHigherValueTarget = pieceValue(occupant.kind) > pieceValue(pinned.kind)
                            if isAbsolute || isHigherValueTarget {
                                let directionLabel: String
                                if df != 0 && dr != 0 {
                                    directionLabel = "diagonal"
                                } else if df == 0 {
                                    directionLabel = "file"
                                } else {
                                    directionLabel = "rank"
                                }
                                pins.append(
                                    PinInfo(
                                        pinnerPiece: piece.kind.description.lowercased(),
                                        pinnerSquare: piece.square.notation,
                                        pinnerColor: piece.color == .white ? "White" : "Black",
                                        pinnedPiece: pinned.kind.description.lowercased(),
                                        pinnedSquare: pinned.square.notation,
                                        targetPiece: occupant.kind.description.lowercased(),
                                        targetSquare: occupant.square.notation,
                                        isAbsolute: isAbsolute,
                                        lineDirection: directionLabel
                                    )
                                )
                            }
                            break
                        }
                    }
                    cf += df
                    cr += dr
                }
            }
        }

        return pins
    }

    // MARK: - King Safety

    private static func computeKingSafety(
        in position: Position,
        whiteAttacks: [Square: [Piece]],
        blackAttacks: [Square: [Piece]]
    ) -> KingSafetySummary {
        let whiteKing = position.pieces.first { $0.color == .white && $0.kind == .king }
        let blackKing = position.pieces.first { $0.color == .black && $0.kind == .king }

        let (whiteStatus, whiteShield, whiteAttackers) = evaluateKing(
            king: whiteKing,
            color: .white,
            enemyAttacks: blackAttacks,
            in: position
        )
        let (blackStatus, blackShield, blackAttackers) = evaluateKing(
            king: blackKing,
            color: .black,
            enemyAttacks: whiteAttacks,
            in: position
        )

        return KingSafetySummary(
            whiteStatus: whiteStatus,
            blackStatus: blackStatus,
            whitePawnShieldCount: whiteShield,
            blackPawnShieldCount: blackShield,
            whiteNearbyAttackers: whiteAttackers,
            blackNearbyAttackers: blackAttackers
        )
    }

    private static func evaluateKing(
        king: Piece?,
        color: Piece.Color,
        enemyAttacks: [Square: [Piece]],
        in position: Position
    ) -> (status: String, pawnShield: Int, nearbyAttackers: Int) {
        guard let king else { return ("missing", 0, 0) }
        let f = king.square.file.number - 1
        let r = king.square.rank.value - 1
        let homeRank = (color == .white) ? 0 : 7
        let forward = (color == .white) ? 1 : -1

        var shield = 0
        for df in -1...1 {
            if let sq = squareAt(fileIndex: f + df, rankIndex: r + forward),
               let p = position.piece(at: sq),
               p.color == color,
               p.kind == .pawn
            {
                shield += 1
            }
        }

        var attackers = 0
        for df in -1...1 {
            for dr in -1...1 {
                if let sq = squareAt(fileIndex: f + df, rankIndex: r + dr),
                   let att = enemyAttacks[sq]
                {
                    attackers += att.count
                }
            }
        }

        let status: String
        if r == homeRank && (f >= 6 || f <= 2) {
            status = shield >= 2 ? "castled and sheltered" : "castled with weakened shield"
        } else if r == homeRank && f == 4 {
            status = "un-castled in center"
        } else {
            status = "exposed"
        }

        return (status, shield, attackers)
    }

    // MARK: - Pawn Structure

    private static func computePawnStructure(in position: Position) -> PawnStructureSummary {
        let whitePawns = position.pieces.filter { $0.color == .white && $0.kind == .pawn }
        let blackPawns = position.pieces.filter { $0.color == .black && $0.kind == .pawn }

        func analyzeSide(own: [Piece], enemy: [Piece], isWhite: Bool) -> (isolated: [String], doubled: [String], passed: [String]) {
            var fileCounts = Array(repeating: 0, count: 8)
            for p in own {
                fileCounts[p.square.file.number - 1] += 1
            }

            let doubled = fileCounts.enumerated().compactMap { idx, count in
                count > 1 ? fileLetters[idx] : nil
            }

            var isolated: [String] = []
            var passed: [String] = []

            for pawn in own {
                let f = pawn.square.file.number - 1
                let r = pawn.square.rank.value

                let hasLeftNeighbor = f > 0 && fileCounts[f - 1] > 0
                let hasRightNeighbor = f < 7 && fileCounts[f + 1] > 0
                if !hasLeftNeighbor && !hasRightNeighbor {
                    isolated.append(pawn.square.notation)
                }

                let isBlockedOrAttackedAhead = enemy.contains { ep in
                    let ef = ep.square.file.number - 1
                    let er = ep.square.rank.value
                    guard abs(ef - f) <= 1 else { return false }
                    return isWhite ? (er > r) : (er < r)
                }
                if !isBlockedOrAttackedAhead {
                    passed.append(pawn.square.notation)
                }
            }

            return (isolated.sorted(), doubled, passed.sorted())
        }

        let w = analyzeSide(own: whitePawns, enemy: blackPawns, isWhite: true)
        let b = analyzeSide(own: blackPawns, enemy: whitePawns, isWhite: false)

        return PawnStructureSummary(
            whiteIsolated: w.isolated,
            blackIsolated: b.isolated,
            whiteDoubledFiles: w.doubled,
            blackDoubledFiles: b.doubled,
            whitePassed: w.passed,
            blackPassed: b.passed
        )
    }

    // MARK: - Coordinates

    private static func squareAt(fileIndex: Int, rankIndex: Int) -> Square? {
        guard (0...7).contains(fileIndex), (0...7).contains(rankIndex) else {
            return nil
        }
        let notation = "\(fileLetters[fileIndex])\(rankIndex + 1)"
        return Square(notation)
    }
}
