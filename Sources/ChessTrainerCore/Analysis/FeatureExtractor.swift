import ChessKit
import Foundation

/// Pure-Swift chess feature and strategic imbalance extractor operating on `ChessKit.Position`.
public enum FeatureExtractor {
    private static let fileLetters = ["a", "b", "c", "d", "e", "f", "g", "h"]

    public static func extract(
        position: Position,
        recommendedMoveSAN: String? = nil,
        opening: OpeningMatch? = nil,
        candidateLines: [EnginePVLine] = []
    ) -> PositionFeatures {
        let board = Board(position: position)
        let isInCheck: Bool = if case .check = board.state { true } else { false }
        let sideColor = position.sideToMove
        let sideLabel = sideColor == .white ? "White" : "Black"
        let enemyColor = sideColor.opposite
        let enemyLabel = enemyColor == .white ? "White" : "Black"

        let materialBalance = computeMaterialBalanceWhite(position: position)
        let materialSummary = formatMaterialSummary(balanceWhite: materialBalance)

        let whiteAttacks = computeAttackMap(for: .white, in: position)
        let blackAttacks = computeAttackMap(for: .black, in: position)

        let hanging = detectHangingPieces(
            in: position,
            whiteAttacks: whiteAttacks,
            blackAttacks: blackAttacks
        )
        let pins = detectPins(
            in: position,
            whiteAttacks: whiteAttacks,
            blackAttacks: blackAttacks
        )
        let kingSafety = computeKingSafety(
            in: position,
            whiteAttacks: whiteAttacks,
            blackAttacks: blackAttacks
        )
        let pawnStructure = computePawnStructure(in: position)

        let phase = detectGamePhase(in: position)
        let fileAnalysis = analyzeFiles(in: position)
        let minorAnalysis = analyzeMinorPiecesAndOutposts(in: position)
        let closedCenter = detectClosedCenter(in: position)
        let spaceAdvantage = detectSpaceAdvantage(in: position)
        let whiteSeventh = seventhRankPieces(for: .white, in: position)
        let blackSeventh = seventhRankPieces(for: .black, in: position)
        let oppCastling = detectOppositeSideCastling(in: position)
        let whiteBackRankWeak = detectBackRankWeakness(for: .white, in: position)
        let blackBackRankWeak = detectBackRankWeakness(for: .black, in: position)
        let leastActive = findLeastActivePiece(for: sideColor, in: position, phase: phase)
        let friendlyDev = developedMinorCount(for: sideColor, in: position)
        let enemyDev = developedMinorCount(for: enemyColor, in: position)
        let friendlyBreaks = detectPawnBreaks(in: position, for: sideColor)
        let enemyBreaks = detectPawnBreaks(in: position, for: enemyColor)

        // Inspect recommended move effects on a copy of the board.
        var recGivesCheck = false
        var recIsCheckmate = false
        var recCaptures: String?
        var recIsCastling = false
        var recSummary: String?
        var recCreatesPin: PinInfo?
        var recBreaksPin = false
        var recForkTargets: [String] = []
        var recAttackedPieces: [String] = []
        var recControlledCentral: [String] = []
        var recOriginSquare: String?
        var recDestSquare: String?
        var recPieceKind: String?
        var nudgeFocusCue: String?
        var motifs: [String] = []
        var strategicMoveEffects: [String] = []
        var moveTriggeredCards: [String] = []
        var move2DDelta: Move2DDelta?

        var postMoveBoard: Board?
        var parsedMove: Move?

        if let san = recommendedMoveSAN, let move = Move(san: san, position: position) {
            parsedMove = move
            recOriginSquare = move.start.notation
            recDestSquare = move.end.notation
            let pieceLabel = move.piece.kind.description.lowercased()
            recPieceKind = pieceLabel
            switch move.result {
            case let .capture(captured):
                recCaptures = "captures \(captured.kind.description.lowercased()) on \(captured.square.notation)"
                recSummary = "\(sideLabel) \(pieceLabel) moves from \(move.start.notation) to \(move.end.notation), capturing the opponent's \(captured.kind.description.lowercased()) on \(captured.square.notation)"
                motifs.append("winning capture")
            case .castle:
                recIsCastling = true
                recSummary = "\(sideLabel) castles the king to safety (\(san))"
                motifs.append("king safety")
                strategicMoveEffects.append("tucks king to safety and activates rook")
                moveTriggeredCards.append("opening_king_castling_urgency")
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
                postMoveBoard = nextBoard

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

                let movedPieceKind = move.promotedPiece?.kind ?? move.piece.kind
                let postAttacks = attacksFromSquare(
                    move.end,
                    pieceKind: movedPieceKind,
                    color: sideColor,
                    in: nextBoard.position
                )
                let attackedEnemies = postAttacks.compactMap { sq -> Piece? in
                    guard let target = nextBoard.position.piece(at: sq), target.color == enemyColor else { return nil }
                    return target
                }
                let valuableTargets = attackedEnemies.filter { $0.kind != .pawn }
                if valuableTargets.count >= 2 {
                    motifs.append("fork")
                    moveTriggeredCards.append("tactical_fork_double_attack")
                    recForkTargets = valuableTargets.map { "\($0.kind.description.lowercased()) on \($0.square.notation)" }
                }

                recAttackedPieces = attackedEnemies.map { "\(enemyLabel) \($0.kind.description.lowercased()) on \($0.square.notation)" }
                recControlledCentral = postAttacks.map(\.notation).filter { ["d4", "e4", "d5", "e5"].contains($0) }.sorted()

                // Detect discovered attack uncovered by moving piece
                if detectsDiscoveredAttack(
                    move: move,
                    sideColor: sideColor,
                    before: position,
                    after: nextBoard.position
                ) {
                    motifs.append("discovered attack")
                    strategicMoveEffects.append("uncovers a discovered line attack")
                    moveTriggeredCards.append("tactical_discovered_attack_and_xray")
                }

                // Detect new pin created by the move or enemy pin broken by the move
                let postWhiteAttacks = computeAttackMap(for: .white, in: nextBoard.position)
                let postBlackAttacks = computeAttackMap(for: .black, in: nextBoard.position)
                let postPins = detectPins(
                    in: nextBoard.position,
                    whiteAttacks: postWhiteAttacks,
                    blackAttacks: postBlackAttacks
                )
                let prePinSet = Set(pins.map { "\($0.pinnerSquare)-\($0.pinnedSquare)-\($0.targetSquare)" })
                if let newPin = postPins.first(where: {
                    $0.pinnerColor == sideLabel && !prePinSet.contains("\($0.pinnerSquare)-\($0.pinnedSquare)-\($0.targetSquare)")
                }) {
                    recCreatesPin = newPin
                    motifs.append("pin")
                    if newPin.pinnerSquare == move.end.notation {
                        strategicMoveEffects.append("pins the opponent's \(newPin.pinnedPiece) on \(newPin.pinnedSquare) to the \(newPin.targetPiece) on \(newPin.targetSquare) with your \(newPin.pinnerPiece)")
                    } else {
                        strategicMoveEffects.append("unmasks your \(newPin.pinnerPiece) on \(newPin.pinnerSquare) to pin the opponent's \(newPin.pinnedPiece) on \(newPin.pinnedSquare) to the \(newPin.targetPiece) on \(newPin.targetSquare)")
                    }
                    moveTriggeredCards.append("tactical_absolute_or_relative_pin")
                }

                let preEnemyPinsCount = pins.filter { $0.pinnerColor == enemyLabel }.count
                let postEnemyPinsCount = postPins.filter { $0.pinnerColor == enemyLabel }.count
                if preEnemyPinsCount > 0 && postEnemyPinsCount < preEnemyPinsCount {
                    recBreaksPin = true
                    strategicMoveEffects.append("relieves an enemy pin")
                    moveTriggeredCards.append("tactical_breaking_enemy_pin")
                }

                // Outpost occupation
                let ownOutpostHoles = sideColor == .white ? minorAnalysis.whiteHoles : minorAnalysis.blackHoles
                if [.knight, .bishop].contains(movedPieceKind), ownOutpostHoles.contains(move.end.notation) {
                    motifs.append("outpost")
                    strategicMoveEffects.append("anchors \(movedPieceKind.description.lowercased()) on outpost \(move.end.notation)")
                    moveTriggeredCards.append("knight_outpost")
                }

                // Open / half-open file occupation by rook
                if movedPieceKind == .rook {
                    let destFile = fileLetters[move.end.file.number - 1]
                    let ownSemi = sideColor == .white ? fileAnalysis.whiteSemiOpen : fileAnalysis.blackSemiOpen
                    if fileAnalysis.openFiles.contains(destFile) {
                        strategicMoveEffects.append("claims open \(destFile)-file with rook")
                        moveTriggeredCards.append("rook_open_file")
                    } else if ownSemi.contains(destFile) {
                        strategicMoveEffects.append("places rook on half-open \(destFile)-file")
                        moveTriggeredCards.append("rook_semi_open_file")
                    }
                    let targetSeventhRank = sideColor == .white ? 7 : 2
                    if move.end.rank.value == targetSeventhRank {
                        strategicMoveEffects.append("infiltrates the \(targetSeventhRank == 7 ? "7th" : "2nd") rank")
                        moveTriggeredCards.append("rook_seventh_rank")
                    }
                }

                // Passed pawn push
                let ownPassers = sideColor == .white ? pawnStructure.whitePassed : pawnStructure.blackPassed
                if move.piece.kind == .pawn, ownPassers.contains(move.start.notation) {
                    strategicMoveEffects.append("advances passed pawn to \(move.end.notation)")
                    moveTriggeredCards.append("passed_pawn_advance")
                }

                // Endgame king centralization
                if phase == .endgame, move.piece.kind == .king {
                    let preDist = centerDistance(of: move.start)
                    let postDist = centerDistance(of: move.end)
                    if postDist < preDist {
                        strategicMoveEffects.append("activates king closer to the center")
                        moveTriggeredCards.append("endgame_king_activation")
                    }
                }

                // Exact 2D Move Delta (before vs after the move)
                let preAttackSet = Set(attacksFromSquare(move.start, pieceKind: move.piece.kind, color: sideColor, in: position))
                let postAttackSet = Set(postAttacks)

                var newlyAttackedEnemies: [String] = []
                var newlyAttackedEnemySquares: [String] = []
                var newlyDefendedFriendlies: [String] = []
                for sq in postAttacks where !preAttackSet.contains(sq) {
                    if let target = nextBoard.position.piece(at: sq) {
                        if target.color == enemyColor {
                            newlyAttackedEnemies.append("\(enemyLabel) \(target.kind.description.lowercased()) on \(sq.notation)")
                            newlyAttackedEnemySquares.append(sq.notation)
                        } else if target.kind != .king {
                            newlyDefendedFriendlies.append("\(sideLabel) \(target.kind.description.lowercased()) on \(sq.notation)")
                        }
                    }
                }

                let postFileAnalysis = analyzeFiles(in: nextBoard.position)
                let preOpenAndSemi = Set(fileAnalysis.openFiles + (sideColor == .white ? fileAnalysis.whiteSemiOpen : fileAnalysis.blackSemiOpen))
                let postOpenAndSemi = Set(postFileAnalysis.openFiles + (sideColor == .white ? postFileAnalysis.whiteSemiOpen : postFileAnalysis.blackSemiOpen))
                let openedFiles = Array(postOpenAndSemi.subtracting(preOpenAndSemi)).sorted()

                // Detect whether the moving piece is currently under threat on its origin square.
                let enemyAttackMap = (sideColor == .white) ? blackAttacks : whiteAttacks
                let friendlyAttackMap = (sideColor == .white) ? whiteAttacks : blackAttacks
                let attackers = enemyAttackMap[move.start] ?? []
                let defendersCount = friendlyAttackMap[move.start]?.count ?? 0
                let movingValue = pieceValue(move.piece.kind)
                let isUnderThreat = !attackers.isEmpty && (
                    attackers.contains(where: { pieceValue($0.kind) < movingValue })
                        || defendersCount == 0
                        || attackers.count > defendersCount
                )
                let movingPieceUnderAttackBy: [String] = isUnderThreat
                    ? attackers.map { "\(enemyLabel) \($0.kind.description.lowercased()) on \($0.square.notation)" }
                    : []
                let isDefensiveRetreat = !movingPieceUnderAttackBy.isEmpty && recCaptures == nil

                var concepts: [String] = []
                if isDefensiveRetreat {
                    let attackerText = movingPieceUnderAttackBy.joined(separator: ", ")
                    if !newlyAttackedEnemies.isEmpty || postAttackSet.count >= 6 {
                        concepts.append("Safety with activity: your \(pieceLabel) on \(move.start.notation) is attacked by \(attackerText)—retreat to a safe square that keeps pressure active")
                    } else {
                        concepts.append("Calm retreat to safety: your \(pieceLabel) on \(move.start.notation) is attacked by \(attackerText)—step out of danger without walking into further harassment")
                    }
                }
                if recIsCheckmate {
                    concepts.append("Forcing checkmate")
                } else if recIsCastling {
                    concepts.append("King safety & rook activation via castling")
                }
                if !recForkTargets.isEmpty {
                    concepts.append("Double attack / fork")
                }
                if let newPin = recCreatesPin {
                    if newPin.pinnerSquare == move.end.notation {
                        concepts.append("Direct pin by \(newPin.pinnerPiece) on \(newPin.pinnedPiece) (\(newPin.pinnedSquare)) against \(newPin.targetPiece) (\(newPin.targetSquare))")
                    } else {
                        concepts.append("Discovered pin: moving \(pieceLabel) off \(move.start.notation) unmasks your \(newPin.pinnerPiece) on \(newPin.pinnerSquare) to pin \(newPin.pinnedPiece) on \(newPin.pinnedSquare) to \(newPin.targetPiece) on \(newPin.targetSquare)")
                    }
                }
                if recBreaksPin {
                    concepts.append("Breaking an opponent's pin")
                }
                if !openedFiles.isEmpty {
                    concepts.append("Opening the \(openedFiles.joined(separator: "/")) file for heavy pieces")
                }
                if recCaptures != nil, move.piece.kind == .pawn {
                    concepts.append("Resolving central pawn tension and opening lines")
                }
                if let primaryNonPawnTarget = newlyAttackedEnemies.first(where: { !$0.contains("pawn") }) {
                    concepts.append("Challenging an active opposing piece (\(primaryNonPawnTarget))")
                }
                if postAttackSet.count >= preAttackSet.count + 2 {
                    concepts.append("Rerouting \(pieceLabel) from \(move.start.notation) to expand scope (\(preAttackSet.count) -> \(postAttackSet.count) squares)")
                }
                for effect in strategicMoveEffects {
                    concepts.append(effect)
                }
                var seenConcepts = Set<String>()
                let uniqueConcepts = concepts.filter { seenConcepts.insert($0).inserted }

                move2DDelta = Move2DDelta(
                    pieceKind: pieceLabel,
                    originSquare: move.start.notation,
                    destinationSquare: move.end.notation,
                    newlyAttackedEnemies: newlyAttackedEnemies,
                    newlyAttackedEnemySquares: newlyAttackedEnemySquares,
                    newlyDefendedFriendlies: newlyDefendedFriendlies,
                    mobilityBefore: preAttackSet.count,
                    mobilityAfter: postAttackSet.count,
                    openedFiles: openedFiles,
                    moveVerifiedConcepts: uniqueConcepts,
                    movingPieceUnderAttackBy: movingPieceUnderAttackBy,
                    isDefensiveRetreat: isDefensiveRetreat
                )
            }

            if ["d4", "d5", "e4", "e5"].contains(move.end.notation) && !recIsCastling {
                motifs.append("central control")
                if phase == .opening {
                    moveTriggeredCards.append("opening_central_occupation")
                }
            }
            if [.knight, .bishop].contains(move.piece.kind) && (move.start.rank.value == 1 || move.start.rank.value == 8) {
                motifs.append("piece development")
                if phase == .opening {
                    moveTriggeredCards.append("opening_rapid_development")
                }
            }

            // Build a move-free coaching focus cue using concrete piece + origin square notation so L1 -> L2 -> L3 share one cohesive thread.
            let pieceRef = "your \(pieceLabel) on \(move.start.notation)"
            if recIsCheckmate {
                nudgeFocusCue = "delivering a mating attack with \(pieceRef)"
            } else if recIsCastling {
                nudgeFocusCue = "castling your king on \(move.start.notation) to safety"
            } else if !recForkTargets.isEmpty {
                nudgeFocusCue = "using \(pieceRef) to create a double attack"
            } else if let newPin = recCreatesPin {
                if newPin.pinnerSquare == move.end.notation {
                    nudgeFocusCue = "using \(pieceRef) to pin the opponent's \(newPin.pinnedPiece) on \(newPin.pinnedSquare)"
                } else {
                    nudgeFocusCue = "moving \(pieceRef) to unmask your \(newPin.pinnerPiece) on \(newPin.pinnerSquare)"
                }
            } else if recBreaksPin {
                nudgeFocusCue = "relieving the pin by moving \(pieceRef)"
            } else if recCaptures != nil {
                nudgeFocusCue = "resolving tension with \(pieceRef)"
            } else if move2DDelta?.isDefensiveRetreat == true {
                nudgeFocusCue = "moving your attacked \(pieceLabel) on \(move.start.notation) to safety"
            } else if [.knight, .bishop].contains(move.piece.kind) && (move.start.rank.value == 1 || move.start.rank.value == 8) {
                nudgeFocusCue = "developing \(pieceRef) to an active square"
            } else if ["d4", "d5", "e4", "e5"].contains(move.end.notation) && move.piece.kind == .pawn {
                nudgeFocusCue = "advancing \(pieceRef) to claim central space"
            } else if move.piece.kind == .rook && strategicMoveEffects.contains(where: { $0.contains("file") || $0.contains("rank") }) {
                nudgeFocusCue = "activating \(pieceRef) onto an open line"
            } else if phase == .endgame && move.piece.kind == .king {
                nudgeFocusCue = "activating \(pieceRef) toward the center"
            } else {
                nudgeFocusCue = "improving \(pieceRef) to a more active square"
            }
        }

        if !pins.isEmpty {
            motifs.append("pin")
        }
        if !hanging.isEmpty {
            motifs.append("hanging piece")
        }

        var seenMotifs = Set<String>()
        let uniqueMotifs = motifs.filter { seenMotifs.insert($0).inserted }

        let imbalances = StrategicImbalances(
            gamePhase: phase,
            bishopPairHolder: minorAnalysis.bishopPairHolder,
            oppositeColoredBishops: minorAnalysis.oppositeColoredBishops,
            closedCenter: closedCenter,
            spaceAdvantage: spaceAdvantage,
            whiteOutposts: minorAnalysis.whiteOutposts,
            blackOutposts: minorAnalysis.blackOutposts,
            whiteAvailableOutpostSquares: minorAnalysis.whiteHoles,
            blackAvailableOutpostSquares: minorAnalysis.blackHoles,
            whiteBadBishops: minorAnalysis.whiteBadBishops,
            blackBadBishops: minorAnalysis.blackBadBishops,
            openFiles: fileAnalysis.openFiles,
            whiteSemiOpenFiles: fileAnalysis.whiteSemiOpen,
            blackSemiOpenFiles: fileAnalysis.blackSemiOpen,
            whiteSeventhRankPieces: whiteSeventh,
            blackSeventhRankPieces: blackSeventh,
            oppositeSideCastling: oppCastling,
            whiteBackRankWeak: whiteBackRankWeak,
            blackBackRankWeak: blackBackRankWeak,
            leastActiveFriendlyPiece: leastActive,
            recommendedMoveStrategicEffects: strategicMoveEffects
        )

        let matchedCardIDs = matchPlaybookCards(
            position: position,
            postPosition: postMoveBoard?.position,
            parsedMove: parsedMove,
            sideColor: sideColor,
            sideLabel: sideLabel,
            enemyColor: enemyColor,
            enemyLabel: enemyLabel,
            materialBalanceWhite: materialBalance,
            isInCheck: isInCheck,
            hanging: hanging,
            pins: pins,
            kingSafety: kingSafety,
            pawnStructure: pawnStructure,
            imbalances: imbalances,
            whiteAttacks: whiteAttacks,
            blackAttacks: blackAttacks,
            moveTriggeredCards: moveTriggeredCards
        )

        var enrichedMoveCards = moveTriggeredCards
        var enrichedMatchedCards = matchedCardIDs
        if let parsedMove,
           parsedMove.piece.kind == .pawn,
           let matchedBreak = friendlyBreaks.first(where: {
               $0.pawnSquare == parsedMove.start.notation && $0.breakSquare == parsedMove.end.notation
           })
        {
            enrichedMoveCards.append("minority_and_flank_pawn_breaks")
            enrichedMatchedCards.append("minority_and_flank_pawn_breaks")
            if !matchedBreak.targetEnemyPawns.isEmpty {
                enrichedMoveCards.append("pawn_chain_base_attack")
                enrichedMatchedCards.append("pawn_chain_base_attack")
            }
        }

        var seenMoveCards = Set<String>()
        let uniqueMoveCards = enrichedMoveCards.filter { seenMoveCards.insert($0).inserted }

        var seenMatchedCards = Set<String>()
        let uniqueMatchedCards = enrichedMatchedCards.filter { seenMatchedCards.insert($0).inserted }

        let positionalPlan = buildPositionalPlan(
            position: position,
            sideColor: sideColor,
            sideLabel: sideLabel,
            enemyLabel: enemyLabel,
            isInCheck: isInCheck,
            friendlyDev: friendlyDev,
            enemyDev: enemyDev,
            kingSafety: kingSafety,
            pawnStructure: pawnStructure,
            imbalances: imbalances,
            parsedMove: parsedMove,
            move2DDelta: move2DDelta,
            recIsCastling: recIsCastling,
            recCreatesPin: recCreatesPin,
            recForkTargets: recForkTargets,
            friendlyBreaks: friendlyBreaks,
            enemyBreaks: enemyBreaks,
            candidateLines: candidateLines
        )

        var validSquares = Set<String>()
        for piece in position.pieces {
            validSquares.insert("\(piece.kind.description.lowercased()) on \(piece.square.notation)")
        }
        if let postPos = postMoveBoard?.position {
            for piece in postPos.pieces {
                validSquares.insert("\(piece.kind.description.lowercased()) on \(piece.square.notation)")
            }
        }

        return PositionFeatures(
            sideToMove: sideLabel,
            materialBalanceWhite: materialBalance,
            materialSummary: materialSummary,
            isInCheck: isInCheck,
            recommendedMoveGivesCheck: recGivesCheck,
            recommendedMoveIsCheckmate: recIsCheckmate,
            recommendedMoveCaptures: recCaptures,
            recommendedMoveIsCastling: recIsCastling,
            recommendedMoveSummary: recSummary,
            recommendedMoveCreatesPin: recCreatesPin,
            recommendedMoveBreaksPin: recBreaksPin,
            recommendedMoveForkTargets: recForkTargets,
            recommendedMoveAttackedPieces: recAttackedPieces,
            recommendedMoveControlledCentralSquares: recControlledCentral,
            recommendedMoveOriginSquare: recOriginSquare,
            recommendedMoveDestinationSquare: recDestSquare,
            recommendedMovePieceKind: recPieceKind,
            nudgeFocusCue: nudgeFocusCue,
            friendlyDevelopedMinors: friendlyDev,
            enemyDevelopedMinors: enemyDev,
            validPieceSquares: validSquares,
            hangingPieces: hanging,
            pins: pins,
            kingSafety: kingSafety,
            pawnStructure: pawnStructure,
            opening: opening,
            tacticalMotifs: uniqueMotifs,
            imbalances: imbalances,
            matchedPlaybookCardIDs: uniqueMatchedCards,
            recommendedMoveCardIDs: uniqueMoveCards,
            move2DDelta: move2DDelta,
            positionalPlan: positionalPlan
        )
    }

    /// Translates a UCI principal variation into concrete plain-English steps so small LLMs never misread SAN.
    public static func describePrincipalVariation(
        fen: String,
        pvUCI: [String],
        maxPlies: Int = 4
    ) -> [String] {
        guard let startPos = Position(fen: fen) else { return [] }
        var board = Board(position: startPos)
        var steps: [String] = []

        for uci in pvUCI.prefix(maxPlies) {
            let mover = board.position.sideToMove
            let moverLabel = mover == .white ? "White" : "Black"
            guard let parsed = EngineLANParser.parse(move: uci, for: mover, in: board.position),
                  let movingPiece = board.position.piece(at: parsed.start)
            else {
                break
            }
            let captured = board.position.piece(at: parsed.end)
            guard var executed = board.move(pieceAt: parsed.start, to: parsed.end) else {
                break
            }
            if case .promotion = board.state, let promoted = parsed.promotedPiece {
                executed = board.completePromotion(of: executed, to: promoted.kind)
            }

            let kindName = movingPiece.kind.description.lowercased()
            if case .castle = executed.result {
                steps.append("\(moverLabel) plays \(executed.san) (castles king \(parsed.start.notation)->\(parsed.end.notation))")
            } else if let cap = captured {
                steps.append("\(moverLabel) plays \(executed.san) (\(kindName) \(parsed.start.notation) captures \(cap.kind.description.lowercased()) on \(parsed.end.notation))")
            } else {
                steps.append("\(moverLabel) plays \(executed.san) (\(kindName) \(parsed.start.notation)->\(parsed.end.notation))")
            }
        }
        return steps
    }

    /// Builds visual board highlights and arrows matching each graduated hint level without spoiling higher levels.
    public static func buildBoardOverlay(
        for level: HintLevel,
        features: PositionFeatures,
        opponentThreat: OpponentThreat?,
        pvUCI: [String]
    ) -> HintBoardOverlay {
        var highlights: [BoardSquareHighlight] = []
        var arrows: [BoardArrowOverlay] = []

        if let threat = opponentThreat {
            highlights.append(BoardSquareHighlight(square: threat.toSquare, role: .threat))
        } else if features.move2DDelta?.isDefensiveRetreat == true,
                  let origin = features.recommendedMoveOriginSquare
        {
            highlights.append(BoardSquareHighlight(square: origin, role: .threat))
        }

        switch level {
        case .idea:
            if let origin = features.recommendedMoveOriginSquare {
                highlights.append(BoardSquareHighlight(square: origin, role: .focusPiece))
            }
            let dest = features.recommendedMoveDestinationSquare
            var targetSquares: [String] = []
            if let delta = features.move2DDelta {
                targetSquares.append(contentsOf: delta.newlyAttackedEnemySquares)
            }
            targetSquares.append(contentsOf: features.recommendedMoveControlledCentralSquares)

            var seen = Set<String>()
            for sq in targetSquares where sq != dest && seen.insert(sq).inserted {
                highlights.append(BoardSquareHighlight(square: sq, role: .imbalanceTarget))
                if seen.count >= 3 { break }
            }

        case .reveal:
            if let origin = features.recommendedMoveOriginSquare,
               let dest = features.recommendedMoveDestinationSquare
            {
                arrows.append(BoardArrowOverlay(fromSquare: origin, toSquare: dest, role: .primaryMove))
            }
            if let delta = features.move2DDelta {
                for sq in delta.newlyAttackedEnemySquares.prefix(3) {
                    highlights.append(BoardSquareHighlight(square: sq, role: .imbalanceTarget))
                }
            }
            if pvUCI.count >= 2 {
                let reply = pvUCI[1]
                if reply.count >= 4 {
                    let from = String(reply.prefix(2))
                    let to = String(reply.dropFirst(2).prefix(2))
                    if from != to {
                        arrows.append(BoardArrowOverlay(fromSquare: from, toSquare: to, role: .followUp))
                    }
                }
            }
        }

        return HintBoardOverlay(highlights: highlights, arrows: arrows)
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

    // MARK: - Game Phase & Strategic Detectors

    private static func detectGamePhase(in position: Position) -> GamePhase {
        let nonPawnPieces = position.pieces.filter { $0.kind != .pawn && $0.kind != .king }
        let nonPawnMaterial = nonPawnPieces.reduce(0) { $0 + pieceValue($1.kind) }
        let queensCount = nonPawnPieces.filter { $0.kind == .queen }.count

        if nonPawnMaterial <= 14 || (queensCount == 0 && nonPawnMaterial <= 20) {
            return .endgame
        }

        let homeMinors = nonPawnPieces.filter { piece in
            guard [.knight, .bishop].contains(piece.kind) else { return false }
            let homeRank = piece.color == .white ? 1 : 8
            return piece.square.rank.value == homeRank
        }.count

        if nonPawnMaterial >= 24 && homeMinors >= 3 {
            return .opening
        }
        return .middlegame
    }

    private static func analyzeFiles(in position: Position) -> (
        openFiles: [String],
        whiteSemiOpen: [String],
        blackSemiOpen: [String]
    ) {
        var whitePawnFiles = Array(repeating: 0, count: 8)
        var blackPawnFiles = Array(repeating: 0, count: 8)

        for piece in position.pieces where piece.kind == .pawn {
            let idx = piece.square.file.number - 1
            if piece.color == .white {
                whitePawnFiles[idx] += 1
            } else {
                blackPawnFiles[idx] += 1
            }
        }

        var open: [String] = []
        var whiteSemi: [String] = []
        var blackSemi: [String] = []

        for f in 0..<8 {
            let letter = fileLetters[f]
            if whitePawnFiles[f] == 0 && blackPawnFiles[f] == 0 {
                open.append(letter)
            } else if whitePawnFiles[f] == 0 && blackPawnFiles[f] > 0 {
                whiteSemi.append(letter)
            } else if blackPawnFiles[f] == 0 && whitePawnFiles[f] > 0 {
                blackSemi.append(letter)
            }
        }
        return (open, whiteSemi, blackSemi)
    }

    private static func isLightSquare(_ sq: Square) -> Bool {
        ((sq.file.number - 1) + (sq.rank.value - 1)) % 2 == 1
    }

    private static func analyzeMinorPiecesAndOutposts(in position: Position) -> (
        bishopPairHolder: String?,
        oppositeColoredBishops: Bool,
        whiteOutposts: [String],
        blackOutposts: [String],
        whiteHoles: [String],
        blackHoles: [String],
        whiteBadBishops: [String],
        blackBadBishops: [String]
    ) {
        let whiteBishops = position.pieces.filter { $0.color == .white && $0.kind == .bishop }
        let blackBishops = position.pieces.filter { $0.color == .black && $0.kind == .bishop }
        let whiteKnights = position.pieces.filter { $0.color == .white && $0.kind == .knight }
        let blackKnights = position.pieces.filter { $0.color == .black && $0.kind == .knight }

        let hasWhitePair = whiteBishops.count >= 2 && Set(whiteBishops.map { isLightSquare($0.square) }).count == 2
        let hasBlackPair = blackBishops.count >= 2 && Set(blackBishops.map { isLightSquare($0.square) }).count == 2
        let bishopPairHolder: String?
        if hasWhitePair && !hasBlackPair {
            bishopPairHolder = "White"
        } else if hasBlackPair && !hasWhitePair {
            bishopPairHolder = "Black"
        } else {
            bishopPairHolder = nil
        }

        let oppColored = whiteBishops.count == 1
            && blackBishops.count == 1
            && isLightSquare(whiteBishops[0].square) != isLightSquare(blackBishops[0].square)

        let whitePawns = position.pieces.filter { $0.color == .white && $0.kind == .pawn }
        let blackPawns = position.pieces.filter { $0.color == .black && $0.kind == .pawn }

        func findOutposts(for color: Piece.Color, ownPawns: [Piece], enemyPawns: [Piece], hasFriendlyMinor: Bool) -> (occupied: [String], holes: [String]) {
            var occupied: [String] = []
            var holes: [String] = []
            let targetRanks = color == .white ? [4, 5, 6] : [5, 4, 3]
            let pawnSupportOffset = color == .white ? -1 : 1

            for rVal in targetRanks {
                for fIdx in 2...5 { // files c..f
                    guard let sq = squareAt(fileIndex: fIdx, rankIndex: rVal - 1) else { continue }
                    let supportedByOwnPawn = ownPawns.contains { p in
                        abs((p.square.file.number - 1) - fIdx) == 1 && p.square.rank.value == rVal + pawnSupportOffset
                    }
                    guard supportedByOwnPawn else { continue }

                    let canEnemyPawnAttack = enemyPawns.contains { ep in
                        let ef = ep.square.file.number - 1
                        let er = ep.square.rank.value
                        guard abs(ef - fIdx) == 1 else { return false }
                        return color == .white ? (er > rVal) : (er < rVal)
                    }
                    guard !canEnemyPawnAttack else { continue }

                    if let occ = position.piece(at: sq), occ.color == color, [.knight, .bishop].contains(occ.kind) {
                        occupied.append("\(occ.kind.description.lowercased()) on \(sq.notation)")
                    } else if hasFriendlyMinor, position.piece(at: sq)?.color != color {
                        holes.append(sq.notation)
                    }
                }
            }
            return (occupied, holes)
        }

        let wOut = findOutposts(
            for: .white,
            ownPawns: whitePawns,
            enemyPawns: blackPawns,
            hasFriendlyMinor: !whiteKnights.isEmpty || !whiteBishops.isEmpty
        )
        let bOut = findOutposts(
            for: .black,
            ownPawns: blackPawns,
            enemyPawns: whitePawns,
            hasFriendlyMinor: !blackKnights.isEmpty || !blackBishops.isEmpty
        )

        func detectBadBishops(bishops: [Piece], ownPawns: [Piece], color: Piece.Color) -> [String] {
            let forward = color == .white ? 1 : -1
            return bishops.compactMap { bishop in
                let light = isLightSquare(bishop.square)
                let matchingPawns = ownPawns.filter { isLightSquare($0.square) == light }
                let centralMatching = matchingPawns.filter { (3...6).contains($0.square.file.number) }
                let blockedCentral = centralMatching.filter { p in
                    guard let ahead = squareAt(fileIndex: p.square.file.number - 1, rankIndex: p.square.rank.value - 1 + forward) else {
                        return false
                    }
                    return position.piece(at: ahead) != nil
                }
                let legalTargets = attacksFromSquare(bishop.square, pieceKind: .bishop, color: color, in: position)
                    .filter { position.piece(at: $0)?.color != color }
                    .count
                if legalTargets <= 2 && matchingPawns.count >= 4 && centralMatching.count >= 2 && !blockedCentral.isEmpty {
                    return bishop.square.notation
                }
                return nil
            }
        }

        let wBad = detectBadBishops(bishops: whiteBishops, ownPawns: whitePawns, color: .white)
        let bBad = detectBadBishops(bishops: blackBishops, ownPawns: blackPawns, color: .black)

        return (bishopPairHolder, oppColored, wOut.occupied, bOut.occupied, wOut.holes, bOut.holes, wBad, bBad)
    }

    private static func detectClosedCenter(in position: Position) -> Bool {
        var lockedCentralFiles = 0
        for fIdx in 2...5 { // c, d, e, f
            for rIdx in 2...5 {
                if let sq = squareAt(fileIndex: fIdx, rankIndex: rIdx),
                   let above = squareAt(fileIndex: fIdx, rankIndex: rIdx + 1),
                   let p1 = position.piece(at: sq),
                   let p2 = position.piece(at: above),
                   p1.kind == .pawn, p2.kind == .pawn,
                   p1.color == .white, p2.color == .black
                {
                    lockedCentralFiles += 1
                    break
                }
            }
        }
        return lockedCentralFiles >= 2
    }

    private static func detectSpaceAdvantage(in position: Position) -> String? {
        var whiteSpace = 0
        var blackSpace = 0

        for p in position.pieces where p.kind == .pawn {
            let f = p.square.file.number - 1
            let r = p.square.rank.value // 1..8
            if p.color == .white, r >= 4 {
                let weight = (2...5).contains(f) ? 2 : 1
                whiteSpace += (r - 3) * weight
            } else if p.color == .black, r <= 5 {
                let weight = (2...5).contains(f) ? 2 : 1
                blackSpace += (6 - r) * weight
            }
        }

        if whiteSpace - blackSpace >= 5 {
            return "White"
        } else if blackSpace - whiteSpace >= 5 {
            return "Black"
        }
        return nil
    }

    private static func seventhRankPieces(for color: Piece.Color, in position: Position) -> [String] {
        let targetRank = color == .white ? 7 : 2
        return position.pieces
            .filter { $0.color == color && [.rook, .queen].contains($0.kind) && $0.square.rank.value == targetRank }
            .map { "\($0.kind.description.lowercased()) on \($0.square.notation)" }
            .sorted()
    }

    private static func detectOppositeSideCastling(in position: Position) -> Bool {
        guard let wk = position.pieces.first(where: { $0.color == .white && $0.kind == .king }),
              let bk = position.pieces.first(where: { $0.color == .black && $0.kind == .king })
        else { return false }

        let wf = wk.square.file.number
        let bf = bk.square.file.number
        let whiteQueenside = wf <= 3 && wk.square.rank.value <= 2
        let whiteKingside = wf >= 6 && wk.square.rank.value <= 2
        let blackQueenside = bf <= 3 && bk.square.rank.value >= 7
        let blackKingside = bf >= 6 && bk.square.rank.value >= 7

        return (whiteQueenside && blackKingside) || (whiteKingside && blackQueenside)
    }

    private static func detectBackRankWeakness(for color: Piece.Color, in position: Position) -> Bool {
        let enemy = color.opposite
        let enemyHasHeavy = position.pieces.contains { $0.color == enemy && [.rook, .queen].contains($0.kind) }
        guard enemyHasHeavy,
              let king = position.pieces.first(where: { $0.color == color && $0.kind == .king })
        else { return false }

        let homeRankIdx = color == .white ? 0 : 7
        let shieldRankIdx = color == .white ? 1 : 6
        let kf = king.square.file.number - 1
        guard king.square.rank.value - 1 == homeRankIdx, (kf <= 2 || kf >= 5) else { return false }

        for df in -1...1 {
            let nf = kf + df
            guard (0...7).contains(nf) else { continue }
            guard let frontSq = squareAt(fileIndex: nf, rankIndex: shieldRankIdx),
                  let occ = position.piece(at: frontSq),
                  occ.color == color,
                  occ.kind == .pawn
            else {
                return false
            }
        }
        return true
    }

    private static func findLeastActivePiece(for color: Piece.Color, in position: Position, phase: GamePhase) -> String? {
        guard phase != .endgame else { return nil }
        let allowedKinds: [Piece.Kind] = phase == .opening ? [.knight, .bishop] : [.knight, .bishop, .rook]
        let candidates = position.pieces.filter {
            $0.color == color && allowedKinds.contains($0.kind)
        }
        guard !candidates.isEmpty else { return nil }

        var worst: (piece: Piece, mobility: Int)?
        for piece in candidates {
            let attacks = attacksFromSquare(piece.square, pieceKind: piece.kind, color: color, in: position)
            let legalTargets = attacks.filter { sq in
                position.piece(at: sq)?.color != color
            }.count
            if legalTargets <= 2 {
                if let currentWorst = worst {
                    if legalTargets < currentWorst.mobility {
                        worst = (piece, legalTargets)
                    }
                } else {
                    worst = (piece, legalTargets)
                }
            }
        }
        guard let found = worst else { return nil }
        return "\(found.piece.kind.description.lowercased()) on \(found.piece.square.notation)"
    }

    private static func detectsDiscoveredAttack(
        move: Move,
        sideColor: Piece.Color,
        before: Position,
        after: Position
    ) -> Bool {
        let enemyColor = sideColor.opposite
        let slidersBefore = before.pieces.filter {
            $0.color == sideColor && $0.square != move.start && [.rook, .bishop, .queen].contains($0.kind)
        }
        for slider in slidersBefore {
            let preTargets = Set(attacksFromSquare(slider.square, pieceKind: slider.kind, color: sideColor, in: before))
            let postTargets = Set(attacksFromSquare(slider.square, pieceKind: slider.kind, color: sideColor, in: after))
            let newlyReached = postTargets.subtracting(preTargets)
            for sq in newlyReached {
                if let enemyPiece = after.piece(at: sq), enemyPiece.color == enemyColor {
                    if enemyPiece.kind == .king || pieceValue(enemyPiece.kind) >= 3 {
                        return true
                    }
                }
            }
        }
        return false
    }

    private static func hasXRayAlignment(for sideColor: Piece.Color, in position: Position) -> Bool {
        let orthogonal = [(-1, 0), (1, 0), (0, -1), (0, 1)]
        let diagonal = [(-1, -1), (-1, 1), (1, -1), (1, 1)]

        for slider in position.pieces where slider.color == sideColor && [.rook, .bishop, .queen].contains(slider.kind) {
            let dirs: [(Int, Int)] = switch slider.kind {
            case .rook: orthogonal
            case .bishop: diagonal
            case .queen: orthogonal + diagonal
            default: []
            }
            let sf = slider.square.file.number - 1
            let sr = slider.square.rank.value - 1

            for (df, dr) in dirs {
                var cf = sf + df
                var cr = sr + dr
                var sawOwnBlocker = false
                while let sq = squareAt(fileIndex: cf, rankIndex: cr) {
                    if let occ = position.piece(at: sq) {
                        if occ.color == sideColor {
                            if sawOwnBlocker { break }
                            sawOwnBlocker = true
                        } else {
                            if sawOwnBlocker && [.king, .queen, .rook].contains(occ.kind) {
                                return true
                            }
                            break
                        }
                    }
                    cf += df
                    cr += dr
                }
            }
        }
        return false
    }

    private static func hasOverloadedEnemyDefender(
        sideColor: Piece.Color,
        in position: Position,
        ownAttacks: [Square: [Piece]],
        enemyAttacks: [Square: [Piece]]
    ) -> Bool {
        let enemyColor = sideColor.opposite
        var soleDefenseCounts: [Square: Int] = [:]

        for target in position.pieces where target.color == enemyColor && target.kind != .king {
            guard let attackers = ownAttacks[target.square], !attackers.isEmpty else { continue }
            let defenders = enemyAttacks[target.square] ?? []
            if defenders.count == 1 {
                soleDefenseCounts[defenders[0].square, default: 0] += 1
            }
        }
        return soleDefenseCounts.values.contains { $0 >= 2 }
    }

    private static func centerDistance(of sq: Square) -> Double {
        let fx = Double(sq.file.number) - 4.5
        let ry = Double(sq.rank.value) - 4.5
        return abs(fx) + abs(ry)
    }

    // MARK: - Playbook Card Matching

    private static func matchPlaybookCards(
        position: Position,
        postPosition: Position?,
        parsedMove: Move?,
        sideColor: Piece.Color,
        sideLabel: String,
        enemyColor: Piece.Color,
        enemyLabel: String,
        materialBalanceWhite: Int,
        isInCheck: Bool,
        hanging: [HangingPiece],
        pins: [PinInfo],
        kingSafety: KingSafetySummary,
        pawnStructure: PawnStructureSummary,
        imbalances: StrategicImbalances,
        whiteAttacks: [Square: [Piece]],
        blackAttacks: [Square: [Piece]],
        moveTriggeredCards: [String]
    ) -> [String] {
        var matched: [String] = []
        matched.append(contentsOf: moveTriggeredCards)

        let ownAttacks = sideColor == .white ? whiteAttacks : blackAttacks
        let enemyAttacks = sideColor == .white ? blackAttacks : whiteAttacks
        let friendlyMaterialDiff = sideColor == .white ? materialBalanceWhite : -materialBalanceWhite

        // 1. Tactical motifs
        let ownHanging = hanging.filter { $0.color == sideLabel }
        let enemyHanging = hanging.filter { $0.color == enemyLabel }
        if !ownHanging.isEmpty {
            matched.append("tactical_defend_own_hanging_piece")
        }
        if !enemyHanging.isEmpty {
            matched.append("tactical_undefended_loose_pieces")
        }
        if pins.contains(where: { $0.pinnerColor == sideLabel }) {
            matched.append("tactical_absolute_or_relative_pin")
        }
        if pins.contains(where: { $0.pinnerColor == enemyLabel }) {
            matched.append("tactical_breaking_enemy_pin")
        }
        if hasXRayAlignment(for: sideColor, in: position) {
            matched.append("tactical_discovered_attack_and_xray")
        }
        let ownBackRank = sideColor == .white ? imbalances.whiteBackRankWeak : imbalances.blackBackRankWeak
        let enemyBackRank = sideColor == .white ? imbalances.blackBackRankWeak : imbalances.whiteBackRankWeak
        if ownBackRank || enemyBackRank {
            matched.append("tactical_back_rank_weakness")
        }
        if hasOverloadedEnemyDefender(sideColor: sideColor, in: position, ownAttacks: ownAttacks, enemyAttacks: enemyAttacks) {
            matched.append("tactical_overloaded_defender")
        }

        // 2. King safety & attacking play
        let ownKingStatus = sideColor == .white ? kingSafety.whiteStatus : kingSafety.blackStatus
        let enemyKingStatus = sideColor == .white ? kingSafety.blackStatus : kingSafety.whiteStatus
        let ownNearbyAttackers = sideColor == .white ? kingSafety.whiteNearbyAttackers : kingSafety.blackNearbyAttackers
        let enemyNearbyAttackers = sideColor == .white ? kingSafety.blackNearbyAttackers : kingSafety.whiteNearbyAttackers
        let hasQueens = position.pieces.contains { $0.kind == .queen }

        if isInCheck || ((ownKingStatus == "exposed" || ownKingStatus.contains("weakened")) && ownNearbyAttackers >= 2) {
            matched.append("sheltering_own_exposed_king")
        }
        if imbalances.gamePhase != .endgame {
            if enemyKingStatus == "un-castled in center" && (ownKingStatus.contains("castled") || hasQueens) {
                let developedOwn = developedMinorCount(for: sideColor, in: position)
                if developedOwn >= 2 {
                    matched.append("uncastled_king_central_open")
                }
            }
            if enemyKingStatus.contains("weakened") || (enemyKingStatus == "exposed" && hasQueens) {
                matched.append("weakened_castled_shield")
            }
            if imbalances.oppositeSideCastling {
                matched.append("opposite_side_castling_storm")
            }
            if enemyNearbyAttackers >= 2 {
                matched.append("attacking_piece_ratio")
                if enemyHasCastledKingDefender(enemyColor: enemyColor, in: position) {
                    matched.append("eliminating_key_king_defender")
                }
            }
        }

        // 3. Opening principles
        if imbalances.gamePhase == .opening {
            let ownHomeMinors = undevelopedMinorCount(for: sideColor, in: position)
            let ownDev = developedMinorCount(for: sideColor, in: position)
            let enemyDev = developedMinorCount(for: enemyColor, in: position)

            if ownHomeMinors >= 2 {
                matched.append("opening_rapid_development")
            }
            if ownKingStatus == "un-castled in center" && ownDev >= 2 {
                matched.append("opening_king_castling_urgency")
            }
            if ownDev - enemyDev >= 2 {
                matched.append("opening_punish_delayed_development")
            }
            if hasCentralPawnTension(in: position) {
                matched.append("opening_central_tension")
            } else {
                matched.append("opening_central_occupation")
            }
            if hasFianchettoSetup(for: sideColor, in: position) {
                matched.append("opening_fianchetto_diagonal")
            }
        }

        // 4. Minor pieces & outposts
        let ownOutposts = sideColor == .white ? imbalances.whiteOutposts : imbalances.blackOutposts
        let enemyOutposts = sideColor == .white ? imbalances.blackOutposts : imbalances.whiteOutposts
        let ownHoles = sideColor == .white ? imbalances.whiteAvailableOutpostSquares : imbalances.blackAvailableOutpostSquares
        let ownBadBishops = sideColor == .white ? imbalances.whiteBadBishops : imbalances.blackBadBishops
        let ownHasKnight = position.pieces.contains { $0.color == sideColor && $0.kind == .knight }
        let enemyHasBishop = position.pieces.contains { $0.color == enemyColor && $0.kind == .bishop }

        if !ownOutposts.isEmpty || (!ownHoles.isEmpty && ownHasKnight) {
            matched.append("knight_outpost")
        }
        if !enemyOutposts.isEmpty {
            matched.append("enemy_outpost_challenge")
        }
        if imbalances.bishopPairHolder == sideLabel {
            matched.append("bishop_pair_advantage")
        }
        if imbalances.closedCenter && ownHasKnight && enemyHasBishop {
            matched.append("knight_vs_bishop_closed")
        }
        if !ownBadBishops.isEmpty {
            matched.append("bad_bishop_rehabilitation")
        }
        if imbalances.oppositeColoredBishops {
            matched.append("opposite_colored_bishops")
        }
        if imbalances.leastActiveFriendlyPiece != nil && !isInCheck {
            matched.append("improving_worst_placed_piece")
        }

        // 5. Rooks, files & batteries
        let ownRooks = position.pieces.filter { $0.color == sideColor && $0.kind == .rook }
        let ownSemiOpen = sideColor == .white ? imbalances.whiteSemiOpenFiles : imbalances.blackSemiOpenFiles
        let ownSeventh = sideColor == .white ? imbalances.whiteSeventhRankPieces : imbalances.blackSeventhRankPieces

        if !ownRooks.isEmpty {
            if !imbalances.openFiles.isEmpty {
                matched.append("rook_open_file")
                if ownRooks.count >= 2 && ownRooks.contains(where: { imbalances.openFiles.contains(fileLetters[$0.square.file.number - 1]) }) {
                    matched.append("rooks_doubled_battery")
                }
            }
            if !ownSemiOpen.isEmpty {
                matched.append("rook_semi_open_file")
            }
            if !ownSeventh.isEmpty {
                matched.append("rook_seventh_rank")
            }
            if imbalances.gamePhase == .middlegame && imbalances.openFiles.isEmpty && ownRooks.contains(where: { [1, 8].contains($0.square.file.number) }) {
                matched.append("rook_centralization_and_lift")
            }
        }
        if hasQueenBishopBattery(for: sideColor, in: postPosition ?? position) {
            matched.append("queen_and_bishop_battery")
        }

        // 6. Pawn structure
        let ownIsolated = sideColor == .white ? pawnStructure.whiteIsolated : pawnStructure.blackIsolated
        let enemyIsolated = sideColor == .white ? pawnStructure.blackIsolated : pawnStructure.whiteIsolated
        let ownPassed = sideColor == .white ? pawnStructure.whitePassed : pawnStructure.blackPassed
        let enemyPassed = sideColor == .white ? pawnStructure.blackPassed : pawnStructure.whitePassed
        let enemyBackward = sideColor == .white ? pawnStructure.blackBackward : pawnStructure.whiteBackward
        let ownDoubled = sideColor == .white ? pawnStructure.whiteDoubledFiles : pawnStructure.blackDoubledFiles
        let enemyDoubled = sideColor == .white ? pawnStructure.blackDoubledFiles : pawnStructure.whiteDoubledFiles

        if ownIsolated.contains(where: { ["c", "d", "e"].contains(String($0.prefix(1))) }) && imbalances.gamePhase != .endgame {
            matched.append("isolated_queens_pawn_play")
        }
        if !enemyIsolated.isEmpty {
            matched.append("playing_against_isolated_pawn")
        }
        if !ownPassed.isEmpty {
            matched.append("passed_pawn_advance")
        }
        if !enemyPassed.isEmpty {
            matched.append("blockading_enemy_passer")
        }
        if !ownDoubled.isEmpty || !enemyDoubled.isEmpty {
            matched.append("doubled_pawns_compensation")
        }
        if !enemyBackward.isEmpty {
            matched.append("backward_pawn_and_hole")
        }
        if hasEnemyPawnChain(enemyColor: enemyColor, in: position) && (imbalances.gamePhase != .opening || imbalances.closedCenter) {
            matched.append("pawn_chain_base_attack")
        }
        if hasMinorityAttackStructure(for: sideColor, in: position) {
            matched.append("minority_and_flank_pawn_breaks")
        }
        if hasWeakEnemyColorComplex(enemyColor: enemyColor, in: position) {
            matched.append("weak_color_complex")
        }

        // 7. Space, center & initiative
        if imbalances.spaceAdvantage == sideLabel {
            matched.append("space_advantage_squeeze")
        } else if imbalances.spaceAdvantage == enemyLabel {
            matched.append("cramped_position_relief")
        }
        if hasCentralStrongpoint(for: sideColor, in: position) {
            matched.append("overprotection_of_strongpoint")
        }
        if let move = parsedMove, let after = postPosition {
            if createsTempoThreat(move: move, sideColor: sideColor, after: after) {
                matched.append("seizing_the_initiative")
            }
        }
        let enemyWeaknessCount = enemyIsolated.count + enemyBackward.count + enemyDoubled.count
        if enemyWeaknessCount >= 2 {
            matched.append("principle_of_two_weaknesses")
        }

        // 8. Defense, prophylaxis & material balance
        if friendlyMaterialDiff >= 3 {
            matched.append("simplifying_when_ahead")
        } else if friendlyMaterialDiff <= -2 {
            matched.append("avoiding_trades_when_behind")
            matched.append("practical_defense_under_pressure")
        } else if imbalances.gamePhase == .middlegame && hanging.isEmpty && !isInCheck {
            matched.append("prophylaxis_and_restraint")
        }

        // 9. Endgame technique
        if imbalances.gamePhase == .endgame {
            if let ownKing = position.pieces.first(where: { $0.color == sideColor && $0.kind == .king }),
               centerDistance(of: ownKing.square) >= 3.0
            {
                matched.append("endgame_king_activation")
            }
            if !ownRooks.isEmpty {
                if !ownPassed.isEmpty || !enemyPassed.isEmpty {
                    matched.append("endgame_rooks_behind_passed_pawns")
                }
                matched.append("endgame_cutting_off_enemy_king")
            }
            if hasOutsidePassedPawn(passers: ownPassed, allPawns: position.pieces.filter { $0.kind == .pawn }) {
                matched.append("endgame_outside_passed_pawn")
            }
            let nonPawnKingCount = position.pieces.filter { $0.kind != .pawn && $0.kind != .king }.count
            if nonPawnKingCount == 0 {
                matched.append("endgame_opposition_and_key_squares")
            }
        }

        var seen = Set<String>()
        return matched.filter { seen.insert($0).inserted }
    }

    private static func undevelopedMinorCount(for color: Piece.Color, in position: Position) -> Int {
        let homeRank = color == .white ? 1 : 8
        return position.pieces.filter {
            $0.color == color && [.knight, .bishop].contains($0.kind) && $0.square.rank.value == homeRank
        }.count
    }

    private static func developedMinorCount(for color: Piece.Color, in position: Position) -> Int {
        let homeRank = color == .white ? 1 : 8
        return position.pieces.filter {
            $0.color == color && [.knight, .bishop].contains($0.kind) && $0.square.rank.value != homeRank
        }.count
    }

    private static func hasCentralPawnTension(in position: Position) -> Bool {
        let whiteCentral = position.pieces.filter {
            $0.color == .white && $0.kind == .pawn && (3...6).contains($0.square.file.number) && (3...5).contains($0.square.rank.value)
        }
        for wp in whiteCentral {
            let wf = wp.square.file.number - 1
            let wr = wp.square.rank.value - 1
            for df in [-1, 1] {
                if let sq = squareAt(fileIndex: wf + df, rankIndex: wr + 1),
                   let occ = position.piece(at: sq),
                   occ.color == .black, occ.kind == .pawn
                {
                    return true
                }
            }
        }
        return false
    }

    private static func hasFianchettoSetup(for color: Piece.Color, in position: Position) -> Bool {
        let fianchettoSquares = color == .white ? ["b2", "g2"] : ["b7", "g7"]
        if position.pieces.contains(where: { $0.color == color && $0.kind == .bishop && fianchettoSquares.contains($0.square.notation) }) {
            return true
        }
        let prepPawns = color == .white ? [("b3", "c1"), ("g3", "f1")] : [("b6", "c8"), ("g6", "f8")]
        for (pawnSq, bishopSq) in prepPawns {
            let hasPawn = position.pieces.contains { $0.color == color && $0.kind == .pawn && $0.square.notation == pawnSq }
            let hasHomeBishop = position.pieces.contains { $0.color == color && $0.kind == .bishop && $0.square.notation == bishopSq }
            if hasPawn && hasHomeBishop {
                return true
            }
        }
        return false
    }

    private static func enemyHasCastledKingDefender(enemyColor: Piece.Color, in position: Position) -> Bool {
        let defenderSquares = enemyColor == .white ? ["f3", "g2", "c3", "b2"] : ["f6", "g7", "c6", "b7"]
        return position.pieces.contains {
            $0.color == enemyColor && [.knight, .bishop].contains($0.kind) && defenderSquares.contains($0.square.notation)
        }
    }

    private static func hasQueenBishopBattery(for color: Piece.Color, in position: Position) -> Bool {
        guard let queen = position.pieces.first(where: { $0.color == color && $0.kind == .queen }) else { return false }
        let bishops = position.pieces.filter { $0.color == color && $0.kind == .bishop }
        let qf = queen.square.file.number
        let qr = queen.square.rank.value

        for bishop in bishops {
            let bf = bishop.square.file.number
            let br = bishop.square.rank.value
            let df = bf - qf
            let dr = br - qr
            guard abs(df) == abs(dr), df != 0 else { continue }
            let stepF = df > 0 ? 1 : -1
            let stepR = dr > 0 ? 1 : -1
            var cf = qf + stepF
            var cr = qr + stepR
            var clear = true
            while cf != bf {
                if let sq = squareAt(fileIndex: cf - 1, rankIndex: cr - 1), position.piece(at: sq) != nil {
                    clear = false
                    break
                }
                cf += stepF
                cr += stepR
            }
            if clear { return true }
        }
        return false
    }

    private static func hasEnemyPawnChain(enemyColor: Piece.Color, in position: Position) -> Bool {
        let enemyPawns = position.pieces.filter { $0.color == enemyColor && $0.kind == .pawn }
        let supportDr = enemyColor == .white ? -1 : 1
        var chainLinks = 0
        for p in enemyPawns {
            let pf = p.square.file.number
            let pr = p.square.rank.value
            let supported = enemyPawns.contains { other in
                abs(other.square.file.number - pf) == 1 && other.square.rank.value == pr + supportDr
            }
            if supported { chainLinks += 1 }
        }
        return chainLinks >= 2
    }

    private static func hasMinorityAttackStructure(for color: Piece.Color, in position: Position) -> Bool {
        let ownQueenside = position.pieces.filter { $0.color == color && $0.kind == .pawn && $0.square.file.number <= 3 }.count
        let enemyQueenside = position.pieces.filter { $0.color == color.opposite && $0.kind == .pawn && $0.square.file.number <= 3 }.count
        let hasRooks = position.pieces.contains { $0.color == color && $0.kind == .rook }
        return hasRooks && ownQueenside >= 1 && enemyQueenside > ownQueenside
    }

    private static func hasWeakEnemyColorComplex(enemyColor: Piece.Color, in position: Position) -> Bool {
        let enemyBishops = position.pieces.filter { $0.color == enemyColor && $0.kind == .bishop }
        guard enemyBishops.count == 1 else { return false }
        let remainingBishopLight = isLightSquare(enemyBishops[0].square)
        let pawnsMatchingRemaining = position.pieces.filter {
            $0.color == enemyColor && $0.kind == .pawn && isLightSquare($0.square) == remainingBishopLight
        }.count
        return pawnsMatchingRemaining >= 4
    }

    private static func hasCentralStrongpoint(for color: Piece.Color, in position: Position) -> Bool {
        let strongSquares = color == .white ? ["d4", "e4", "d5", "e5"] : ["d5", "e5", "d4", "e4"]
        let pawnSupportDr = color == .white ? -1 : 1
        return position.pieces.contains { p in
            guard p.color == color, p.kind == .pawn, strongSquares.contains(p.square.notation) else { return false }
            let pf = p.square.file.number
            let pr = p.square.rank.value
            return position.pieces.contains { sup in
                sup.color == color && sup.kind == .pawn && abs(sup.square.file.number - pf) == 1 && sup.square.rank.value == pr + pawnSupportDr
            }
        }
    }

    private static func createsTempoThreat(move: Move, sideColor: Piece.Color, after: Position) -> Bool {
        let movedKind = move.promotedPiece?.kind ?? move.piece.kind
        let ownVal = pieceValue(movedKind)
        let attacks = attacksFromSquare(move.end, pieceKind: movedKind, color: sideColor, in: after)
        for sq in attacks {
            if let target = after.piece(at: sq), target.color == sideColor.opposite {
                if pieceValue(target.kind) > ownVal {
                    return true
                }
            }
        }
        return false
    }

    private static func hasOutsidePassedPawn(passers: [String], allPawns: [Piece]) -> Bool {
        guard !passers.isEmpty, allPawns.count >= 3 else { return false }
        for notation in passers {
            let sq = Square(notation)
            let pf = sq.file.number
            guard pf <= 2 || pf >= 7 else { continue }
            let otherFiles = allPawns.filter { $0.square != sq }.map { $0.square.file.number }
            if let nearest = otherFiles.map({ abs($0 - pf) }).min(), nearest >= 3 {
                return true
            }
        }
        return false
    }

    // MARK: - Attack Maps

    /// Returns the set of square notations attacked or defended by the piece currently on `squareNotation`.
    public static func squaresAttackedByPiece(at squareNotation: String, in position: Position) -> Set<String> {
        let sq = Square(squareNotation.lowercased())
        guard let piece = position.piece(at: sq) else { return [] }
        return Set(attacksFromSquare(sq, pieceKind: piece.kind, color: piece.color, in: position).map(\.notation))
    }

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

    private static func detectPins(
        in position: Position,
        whiteAttacks: [Square: [Piece]],
        blackAttacks: [Square: [Piece]]
    ) -> [PinInfo] {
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
                        } else if let pinned = firstEnemy {
                            let isAbsolute = (occupant.kind == .king)
                            let targetDefenders = (occupant.color == .white ? whiteAttacks[occupant.square] : blackAttacks[occupant.square]) ?? []
                            let isTrueRelativePin = pieceValue(occupant.kind) > pieceValue(pinned.kind)
                                && (pieceValue(occupant.kind) > pieceValue(piece.kind) || targetDefenders.isEmpty)
                            if isAbsolute || isTrueRelativePin {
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

        func analyzeSide(own: [Piece], enemy: [Piece], isWhite: Bool) -> (
            isolated: [String],
            doubled: [String],
            passed: [String],
            backward: [String]
        ) {
            var fileCounts = Array(repeating: 0, count: 8)
            for p in own {
                fileCounts[p.square.file.number - 1] += 1
            }

            let doubled = fileCounts.enumerated().compactMap { idx, count in
                count > 1 ? fileLetters[idx] : nil
            }

            var isolated: [String] = []
            var passed: [String] = []
            var backward: [String] = []
            let forward = isWhite ? 1 : -1

            for pawn in own {
                let f = pawn.square.file.number - 1
                let r = pawn.square.rank.value

                let hasLeftNeighbor = f > 0 && fileCounts[f - 1] > 0
                let hasRightNeighbor = f < 7 && fileCounts[f + 1] > 0
                let isIso = !hasLeftNeighbor && !hasRightNeighbor
                if isIso {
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

                // Backward pawn: not isolated, no friendly adjacent pawn at or behind `r`,
                // and stop square `(f, r + forward)` is controlled by an enemy pawn.
                if !isIso {
                    let hasSupportAtOrBehind = own.contains { op in
                        let of = op.square.file.number - 1
                        let orank = op.square.rank.value
                        guard abs(of - f) == 1 else { return false }
                        return isWhite ? (orank <= r) : (orank >= r)
                    }
                    let stopRank = r + forward
                    let stopControlledByEnemyPawn = enemy.contains { ep in
                        let ef = ep.square.file.number - 1
                        let er = ep.square.rank.value
                        return abs(ef - f) == 1 && er == stopRank + forward
                    }
                    if !hasSupportAtOrBehind && stopControlledByEnemyPawn {
                        backward.append(pawn.square.notation)
                    }
                }
            }

            return (isolated.sorted(), doubled, passed.sorted(), backward.sorted())
        }

        let w = analyzeSide(own: whitePawns, enemy: blackPawns, isWhite: true)
        let b = analyzeSide(own: blackPawns, enemy: whitePawns, isWhite: false)

        return PawnStructureSummary(
            whiteIsolated: w.isolated,
            blackIsolated: b.isolated,
            whiteDoubledFiles: w.doubled,
            blackDoubledFiles: b.doubled,
            whitePassed: w.passed,
            blackPassed: b.passed,
            whiteBackward: w.backward,
            blackBackward: b.backward
        )
    }

    // MARK: - Plan & Pawn Break Detection

    public static func detectPawnBreaks(in position: Position, for color: Piece.Color) -> [PawnBreakCandidate] {
        let dir = (color == .white) ? 1 : -1
        let startRank = (color == .white) ? 2 : 7
        let enemy = color.opposite
        let centralSet: Set<String> = ["d4", "e4", "d5", "e5"]
        let pawns = position.pieces.filter { $0.color == color && $0.kind == .pawn }

        var results: [PawnBreakCandidate] = []
        for pawn in pawns {
            let f = pawn.square.file.number - 1
            let r = pawn.square.rank.value
            var candidateRanks = [r + dir]
            if r == startRank {
                candidateRanks.append(r + 2 * dir)
            }

            for targetRank in candidateRanks {
                guard (2...7).contains(targetRank),
                      let breakSq = squareAt(fileIndex: f, rankIndex: targetRank - 1)
                else { continue }

                var targets: [String] = []
                for df in [-1, 1] {
                    if let diagSq = squareAt(fileIndex: f + df, rankIndex: targetRank + dir - 1),
                       let ep = position.piece(at: diagSq),
                       ep.color == enemy,
                       ep.kind == .pawn
                    {
                        targets.append(diagSq.notation)
                    }
                }
                guard !targets.isEmpty else { continue }

                // Check if this pawn advance is legal right now (if it's this color's turn, use Move; otherwise check empty path).
                let isPlayableNow: Bool
                if position.sideToMove == color {
                    isPlayableNow = Move(san: breakSq.notation, position: position) != nil
                } else if targetRank == r + dir {
                    isPlayableNow = position.piece(at: breakSq) == nil
                } else {
                    let midSq = squareAt(fileIndex: f, rankIndex: r + dir - 1)
                    isPlayableNow = position.piece(at: breakSq) == nil && (midSq.map { position.piece(at: $0) == nil } ?? false)
                }

                let fileLetter = fileLetters[f]
                let targetsList = targets.sorted().joined(separator: " and ")
                let summary = "\(fileLetter)-file pawn break from \(pawn.square.notation) challenging enemy pawn on \(targetsList)"
                results.append(PawnBreakCandidate(
                    pawnSquare: pawn.square.notation,
                    breakSquare: breakSq.notation,
                    targetEnemyPawns: targets.sorted(),
                    isPlayableNow: isPlayableNow,
                    summary: summary
                ))
            }
        }

        return results.sorted { lhs, rhs in
            let lhsCentral = lhs.targetEnemyPawns.contains(where: { centralSet.contains($0) })
            let rhsCentral = rhs.targetEnemyPawns.contains(where: { centralSet.contains($0) })
            if lhsCentral != rhsCentral { return lhsCentral && !rhsCentral }
            if lhs.isPlayableNow != rhs.isPlayableNow { return lhs.isPlayableNow && !rhs.isPlayableNow }
            return lhs.pawnSquare < rhs.pawnSquare
        }
    }

    private static func buildPositionalPlan(
        position: Position,
        sideColor: Piece.Color,
        sideLabel: String,
        enemyLabel: String,
        isInCheck: Bool,
        friendlyDev: Int,
        enemyDev: Int,
        kingSafety: KingSafetySummary,
        pawnStructure: PawnStructureSummary,
        imbalances: StrategicImbalances,
        parsedMove: Move?,
        move2DDelta: Move2DDelta?,
        recIsCastling: Bool,
        recCreatesPin: PinInfo?,
        recForkTargets: [String],
        friendlyBreaks: [PawnBreakCandidate],
        enemyBreaks: [PawnBreakCandidate],
        candidateLines: [EnginePVLine]
    ) -> PositionalPlan {
        let sharpness: DecisionSharpness
        if isInCheck || move2DDelta?.isDefensiveRetreat == true {
            sharpness = .forcingOnlyMove
        } else if candidateLines.count >= 2 {
            let bestCP = candidateLines[0].evaluation.centipawnEquivalent(for: sideColor)
            let secondCP = candidateLines[1].evaluation.centipawnEquivalent(for: sideColor)
            let gap = bestCP - secondCP
            if gap >= 120 {
                sharpness = .forcingOnlyMove
            } else if gap >= 45 {
                sharpness = .clearBestPlan
            } else {
                sharpness = .flexiblePlans
            }
        } else {
            sharpness = .clearBestPlan
        }

        let centralSquares = ["d4", "e4", "d5", "e5"]
        let whiteCentralPawns = centralSquares.filter {
            guard let p = position.piece(at: Square($0)) else { return false }
            return p.color == .white && p.kind == .pawn
        }
        let blackCentralPawns = centralSquares.filter {
            guard let p = position.piece(at: Square($0)) else { return false }
            return p.color == .black && p.kind == .pawn
        }

        let centerControlSummary: String
        if imbalances.closedCenter {
            centerControlSummary = "Locked central pawn structure."
        } else if whiteCentralPawns.count >= 2 && blackCentralPawns.isEmpty {
            centerControlSummary = "White holds a broad pawn center on \(whiteCentralPawns.joined(separator: " and "))."
        } else if blackCentralPawns.count >= 2 && whiteCentralPawns.isEmpty {
            centerControlSummary = "Black holds a broad pawn center on \(blackCentralPawns.joined(separator: " and "))."
        } else if !whiteCentralPawns.isEmpty || !blackCentralPawns.isEmpty {
            var pieces: [String] = []
            if !whiteCentralPawns.isEmpty {
                let label = whiteCentralPawns.count == 1 ? "White pawn" : "White pawns"
                pieces.append("\(label) on \(whiteCentralPawns.joined(separator: " and "))")
            }
            if !blackCentralPawns.isEmpty {
                let label = blackCentralPawns.count == 1 ? "Black pawn" : "Black pawns"
                pieces.append("\(label) on \(blackCentralPawns.joined(separator: " and "))")
            }
            centerControlSummary = "Central pawn presence: \(pieces.joined(separator: "; "))."
        } else {
            centerControlSummary = "Open center with pieces contesting key squares."
        }

        var comparisonParts: [String] = []
        comparisonParts.append("Development: \(sideLabel) \(friendlyDev) vs \(enemyLabel) \(enemyDev) minor piece(s)")
        if let space = imbalances.spaceAdvantage {
            comparisonParts.append("\(space) holds a space edge")
        }
        let ownKingStatus = (sideColor == .white) ? kingSafety.whiteStatus : kingSafety.blackStatus
        let enemyKingStatus = (sideColor == .white) ? kingSafety.blackStatus : kingSafety.whiteStatus
        comparisonParts.append("Kings: \(sideLabel) \(ownKingStatus), \(enemyLabel) \(enemyKingStatus)")
        if let leastActive = imbalances.leastActiveFriendlyPiece {
            comparisonParts.append("Least active piece: \(leastActive)")
        }
        let comparisonSummary = comparisonParts.joined(separator: "; ") + "."

        var planKeywords: [String] = []
        let strategicPlanLine: String
        if isInCheck || move2DDelta?.isDefensiveRetreat == true, let delta = move2DDelta {
            planKeywords.append(contentsOf: ["safe", "safety", "attack", "retreat", "defend"])
            strategicPlanLine = "Your \(delta.pieceKind) on \(delta.originSquare) is under immediate threat—secure safety while keeping your pieces coordinated."
        } else if let parsedMove,
                  parsedMove.piece.kind == .pawn,
                  let matchedBreak = friendlyBreaks.first(where: {
                      $0.pawnSquare == parsedMove.start.notation && $0.breakSquare == parsedMove.end.notation
                  })
        {
            let fileLetter = String(matchedBreak.pawnSquare.prefix(1))
            let article = ["a", "e", "f", "h"].contains(fileLetter) ? "an" : "a"
            let targets = matchedBreak.targetEnemyPawns.joined(separator: " and ")
            planKeywords.append(contentsOf: ["pawn", "break", "center", "centre", "challenge", targets])
            strategicPlanLine = "Challenge \(enemyLabel)'s pawn on \(targets) with \(article) \(fileLetter)-file pawn break from \(matchedBreak.pawnSquare)."
        } else if recIsCastling {
            planKeywords.append(contentsOf: ["castle", "king", "safety", "rook"])
            strategicPlanLine = "Tuck your king to safety and connect your rooks toward the central files."
        } else if !recForkTargets.isEmpty {
            planKeywords.append(contentsOf: ["double attack", "fork", "tactic", "target"])
            strategicPlanLine = "Look for a tactical strike that creates two simultaneous threats."
        } else if recCreatesPin != nil {
            planKeywords.append(contentsOf: ["pin", "pressure", "line"])
            strategicPlanLine = "Exploit alignment along an open line to restrict an opposing defender."
        } else if let parsedMove,
                  [.knight, .bishop].contains(parsedMove.piece.kind),
                  let delta = move2DDelta,
                  delta.mobilityAfter > delta.mobilityBefore
        {
            let isBackRank = parsedMove.start.rank.value == 1 || parsedMove.start.rank.value == 8
            planKeywords.append(contentsOf: [delta.pieceKind, delta.originSquare, "develop", "active", "center", "harmony", "scope"])
            if isBackRank {
                strategicPlanLine = "Mobilize your undeveloped \(delta.pieceKind) on \(delta.originSquare) toward central influence and army harmony."
            } else {
                strategicPlanLine = "Reroute your \(delta.pieceKind) on \(delta.originSquare) to a more active square where it gains scope and central pressure."
            }
        } else if let delta = move2DDelta, delta.pieceKind == "rook", !delta.openedFiles.isEmpty {
            planKeywords.append(contentsOf: ["rook", "file", delta.originSquare, "open"])
            strategicPlanLine = "Activate your rook on \(delta.originSquare) to contest open lines and target enemy weaknesses."
        } else if imbalances.gamePhase == .endgame {
            planKeywords.append(contentsOf: ["endgame", "king", "passed", "active"])
            strategicPlanLine = "Activate your king and support passed pawns to press your endgame plan."
        } else if let topBreak = friendlyBreaks.first(where: \.isPlayableNow) {
            let fileLetter = String(topBreak.pawnSquare.prefix(1))
            planKeywords.append(contentsOf: ["pawn", "break", "center", "structure"])
            strategicPlanLine = "Look to challenge the opposing structure with a \(fileLetter)-file pawn break from \(topBreak.pawnSquare) or improve piece coordination."
        } else {
            planKeywords.append(contentsOf: ["coordination", "center", "improve", "piece"])
            strategicPlanLine = "Improve piece coordination and contest central squares while watching for \(enemyLabel)'s counterplay."
        }

        return PositionalPlan(
            sharpness: sharpness,
            friendlyPawnBreaks: friendlyBreaks,
            enemyPawnBreaks: enemyBreaks,
            centerControlSummary: centerControlSummary,
            comparisonSummary: comparisonSummary,
            strategicPlanLine: strategicPlanLine,
            planKeywords: planKeywords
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
