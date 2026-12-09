import Foundation

/// Builds grounded system instructions and level-specific prompts for Foundation Models and local LLMs.
public enum HintPromptBuilder {
    public static let systemInstructions = """
    You are a clear, direct chess coach advising a player during a game.
    Guidelines:
    1. The player has not made a move yet—you are advising what to look for or play next. Never open with praise like "Great choice", "Good move", or "Well done", and never address the player as "student". Start directly with the chess explanation.
    2. Speak naturally to the player. Never mention "the engine", "Stockfish", "principal variation", or "centipawn".
    3. Rely strictly on the provided position facts, coaching principles, and variation tool results—never invent moves or lines.
    4. Match your tone to the objective evaluation: if the side to move is worse, frame the plan as the best defensive or practical resource rather than a winning move.
    5. When an opening is listed, briefly connect your explanation to its opening principles where relevant.
    6. Use the Strategic Coaching Principles to explain what matters in the position and how to approach finding the right move, weaving those ideas naturally into your own words without reciting bracketed card titles.
    7. NEVER invent pins, forks, checks, captures, or hanging pieces. If Position Notes says Pins: NONE, Undefended pieces: NONE, or Fork status: NONE, you are strictly forbidden from claiming a pin, hanging/undefended piece, or fork exists. Never claim a piece is on a square unless Position Notes explicitly places it there.
    8. Be concrete and use algebraic notation: refer to pieces directly by their current square (e.g., "the rook on f1", "your bishop on c1", "the d4 pawn", "Black's knight on c6"). NEVER use vague filler phrases like "the piece in question", "the minor piece in question", "the position in question", "the move under analysis", "the recommended move", or "in this position". Every word must add direct chess value.
    """

    /// Selects the highest-priority coaching cards relevant to the current position and evaluation.
    public static func selectCoachingCards(
        for context: GroundedHintContext,
        playbook: StrategicPlaybook = .shared
    ) -> [CoachingCard] {
        var candidateIDs = context.features.matchedPlaybookCardIDs
        var boosted = Set(context.features.recommendedMoveCardIDs)
        let cp = context.analysis.evaluation.centipawnEquivalent(for: context.sideToMove)
        if cp <= -100 {
            if !candidateIDs.contains("practical_defense_under_pressure") {
                candidateIDs.insert("practical_defense_under_pressure", at: 0)
            }
            boosted.insert("practical_defense_under_pressure")
        }

        let cardLimit: Int = switch context.level {
        case .nudge: 2
        case .idea: 3
        case .reveal: 3
        }
        var cards = playbook.resolveCards(forIDs: candidateIDs, boostedIDs: boosted, limit: cardLimit)
        if cp <= -100,
           !cards.contains(where: { $0.id == "practical_defense_under_pressure" }),
           let defCard = playbook.card(forID: "practical_defense_under_pressure")
        {
            if cards.count >= cardLimit, !cards.isEmpty {
                cards.removeLast()
            }
            cards.insert(defCard, at: 0)
        }
        return cards
    }

    public static func buildPrompt(
        for context: GroundedHintContext,
        playbook: StrategicPlaybook = .shared
    ) -> String {
        let evalDisplay = context.analysis.evaluation.displayString(for: context.sideToMove)
        let assessment = context.analysis.evaluation.assessment(for: context.sideToMove).rawValue
        let continuationSAN = context.analysis.principalVariationSAN.prefix(6).joined(separator: " ")
        let selectedCards = selectCoachingCards(for: context, playbook: playbook)

        var parts: [String] = []
        parts.append("Position Reference:")
        parts.append("Side to move: \(context.features.sideToMove)")
        parts.append("Objective evaluation (for \(context.features.sideToMove)): \(evalDisplay) (\(assessment))")
        parts.append("Target move (SAN): \(context.analysis.bestMoveSAN)")
        parts.append("Expected continuation (SAN): \(continuationSAN)")
        if !context.plainEnglishPV.isEmpty {
            parts.append("Plain-English continuation: \(context.plainEnglishPV.joined(separator: " -> "))")
        }
        if let threat = context.opponentThreat {
            parts.append("Opponent threat if passive: \(threat.description)")
        }
        if let delta = context.features.move2DDelta {
            parts.append("Verified 2D Move Diff (\(delta.pieceKind) \(delta.originSquare) -> \(delta.destinationSquare)):")
            if !delta.newlyAttackedEnemies.isEmpty {
                parts.append("- Newly attacks: \(delta.newlyAttackedEnemies.joined(separator: ", "))")
            }
            if !delta.newlyDefendedFriendlies.isEmpty {
                parts.append("- Newly defends: \(delta.newlyDefendedFriendlies.joined(separator: ", "))")
            }
            if !delta.openedFiles.isEmpty {
                parts.append("- Opens file(s): \(delta.openedFiles.joined(separator: ", "))")
            }
            parts.append("- Piece scope: \(delta.mobilityBefore) -> \(delta.mobilityAfter) squares")
            if !delta.moveVerifiedConcepts.isEmpty {
                parts.append("- Verified concepts: \(delta.moveVerifiedConcepts.joined(separator: "; "))")
            }
        }
        parts.append("")
        parts.append("Position Notes:")
        parts.append(context.features.formattedFactSheet(includeMoveDetails: context.level == .reveal))

        if !selectedCards.isEmpty {
            parts.append("")
            parts.append("Strategic Coaching Principles (apply to guide your explanation):")
            for card in selectedCards {
                parts.append(card.formattedForPrompt())
            }
        }

        if !context.priorHints.isEmpty {
            parts.append("")
            parts.append("Previous Hints Already Shown This Turn:")
            for prior in context.priorHints {
                parts.append("- Level \(prior.level.rawValue): \"\(prior.text)\"")
            }
        }

        let destSquare = context.features.recommendedMoveDestinationSquare ?? ""

        parts.append("")
        parts.append("Coaching Task (Level \(context.level.rawValue): \(context.level.title)):")

        switch context.level {
        case .nudge:
            parts.append("""
            Give a short, concise Level 1 Hint: write MAXIMUM 1 sentence (8 to 15 words) naming the specific piece and its current square (e.g., "your bishop on c1" or "your rook on f1") or key target square. Stop immediately after the first sentence. Do NOT explain why, do NOT use vague filler ("the piece in question", "the position in question"), and do NOT add a second sentence.
            Avoid revealing the move \(context.analysis.bestMoveSAN)\(destSquare.isEmpty ? "" : ", avoid naming destination square \(destSquare)"), and do not explicitly say which exact square to move to.
            Write plain text without markdown formatting.
            """)
        case .idea:
            let cohesionClause = context.priorHints.isEmpty
                ? "Write 2 to 3 direct sentences diagnosing the positional play using concrete piece and square notation (e.g., \"your bishop on c1\", \"the e5 square\"), and include a guiding question that prompts the player to think critically about how to improve their position."
                : "Build directly on Level 1's clue in 2 to 3 direct sentences using concrete piece and square notation: diagnose the positional play and include a guiding question that prompts the player to think critically about what their next move should accomplish, without repeating Level 1 word-for-word."
            parts.append("""
            \(cohesionClause)
            Avoid revealing the exact move \(context.analysis.bestMoveSAN)\(destSquare.isEmpty ? "" : " or destination square \(destSquare)"). Never write filler like "the piece in question", "the position in question", or "the move under analysis".
            Write plain text without markdown formatting.
            """)
        case .reveal:
            let cohesionClause = context.priorHints.isEmpty
                ? "Clearly reveal \(context.analysis.bestMoveSAN) as the best move, and give a thorough explanation in 3 to 4 crisp sentences using concrete square and piece notation covering why it is the best move (piece placement, key squares or lines, positional imbalances, and the follow-up plan)."
                : "Complete the coaching progression from Level 1 and Level 2: clearly name \(context.analysis.bestMoveSAN) as the best move, and give a thorough explanation in 3 to 4 crisp sentences using concrete square and piece notation showing why \(context.analysis.bestMoveSAN) is the best move and how it fulfills the positional plan using ONLY the verified facts in Position Notes."
            parts.append("""
            \(cohesionClause)
            Describe strictly what \(context.analysis.bestMoveSAN) itself actually accomplishes—never confuse \(context.features.sideToMove)'s own pieces with the opponent's pieces, never write vague filler like "the position in question" or "the move under analysis", and only mention a pin, fork, check, or capture if Position Notes explicitly states it.
            Write plain text without markdown headings or bold formatting.
            """)
        }

        return parts.joined(separator: "\n")
    }

    /// Compact system instructions tailored for Apple's ~3B on-device model to avoid instruction dilution.
    public static func compactOnDeviceInstructions(for level: HintLevel) -> String {
        let levelRole = switch level {
        case .nudge:
            "You are a direct chess coach giving a 1-sentence Level 1 hint before the player moves."
        case .idea:
            "You are a direct chess coach diagnosing the position and asking a guiding question before the player moves."
        case .reveal:
            "You are a direct chess coach revealing the best move and explaining why it is best."
        }
        return """
        \(levelRole)
        Rules:
        1. Start directly with chess advice. Never open with praise ("Great choice", "Good move", "Well done") and never say "Stockfish", "the engine", "centipawn", "principal variation", or "student".
        2. Use direct piece and square notation (e.g., "your rook on f1", "your knight on b1", "the e5 square"). Never write vague filler like "in question", "under analysis", "the recommended move", or "in this position".
        3. Use ONLY verified facts from the prompt—never invent pins, forks, checks, captures, hanging pieces, or piece locations.
        4. Match tone to the evaluation (frame negative evaluations as practical defense or counterplay, never winning).
        """
    }

    /// Builds a stripped, focused prompt for Apple's on-device Foundation Model, keeping only the facts needed for each level.
    public static func buildCompactOnDevicePrompt(
        for context: GroundedHintContext,
        playbook: StrategicPlaybook = .shared
    ) -> String {
        let features = context.features
        let evalDisplay = context.analysis.evaluation.displayString(for: context.sideToMove)
        let assessment = context.analysis.evaluation.assessment(for: context.sideToMove).rawValue
        let destSquare = features.recommendedMoveDestinationSquare ?? ""

        var parts: [String] = []
        parts.append("Side to move: \(features.sideToMove)")
        parts.append("Evaluation: \(evalDisplay) (\(assessment))")
        if let opening = features.opening {
            parts.append("Opening: \(opening.eco) \(opening.name)")
        }

        switch context.level {
        case .nudge:
            if let pieceKind = features.recommendedMovePieceKind, let origin = features.recommendedMoveOriginSquare {
                parts.append("Piece to focus on: \(features.sideToMove)'s \(pieceKind) on \(origin)")
            }
            if let threat = context.opponentThreat {
                parts.append("Opponent threat if passive: \(threat.description)")
            } else {
                parts.append("Opponent threat if passive: none")
            }
            if let delta = features.move2DDelta, !delta.moveVerifiedConcepts.isEmpty {
                parts.append("Verified 2D concepts: \(delta.moveVerifiedConcepts.prefix(2).joined(separator: "; "))")
            } else if let cue = features.nudgeFocusCue {
                parts.append("Goal: \(cue)")
            }
            if let delta = features.move2DDelta, !delta.newlyAttackedEnemies.isEmpty {
                parts.append("Target zone/pieces: \(delta.newlyAttackedEnemies.prefix(2).joined(separator: ", "))")
            }
            if let firstPin = features.pins.first {
                let pinnerOwner = firstPin.pinnerColor == features.sideToMove ? "Your (\(features.sideToMove)'s)" : "Opponent's (\(firstPin.pinnerColor)'s)"
                let targetOwner = firstPin.pinnerColor == features.sideToMove ? "opponent's" : "your (\(features.sideToMove)'s)"
                parts.append("Active tactic: \(pinnerOwner) \(firstPin.pinnerPiece) on \(firstPin.pinnerSquare) pins \(targetOwner) \(firstPin.pinnedPiece) on \(firstPin.pinnedSquare) to \(targetOwner) \(firstPin.targetPiece) on \(firstPin.targetSquare).")
            } else if let firstHanging = features.hangingPieces.first {
                let owner = firstHanging.color == features.sideToMove ? "Your (\(features.sideToMove)'s)" : "Opponent's (\(firstHanging.color)'s)"
                parts.append("Active tactic: \(owner) \(firstHanging.pieceName) on \(firstHanging.square) is undefended.")
            } else {
                parts.append("Active tactics: none — do not mention pins, forks, checks, or hanging pieces.")
            }
            parts.append("Forbidden leak: Do NOT reveal move \(context.analysis.bestMoveSAN)\(destSquare.isEmpty ? "" : " or destination square \(destSquare)").")
            parts.append("Task: Write ONE short sentence (8 to 15 words) pointing the player to that piece on its current square and the strategic reason to examine it.")

        case .idea:
            parts.append("Game phase: \(features.imbalances.gamePhase.rawValue)")
            if let threat = context.opponentThreat {
                parts.append("Opponent threat if passive: \(threat.description)")
            } else {
                parts.append("Opponent threat if passive: none — you have time to improve your position.")
            }
            if let pieceKind = features.recommendedMovePieceKind, let origin = features.recommendedMoveOriginSquare {
                parts.append("Piece to focus on: \(features.sideToMove)'s \(pieceKind) on \(origin)")
            }
            if let delta = features.move2DDelta {
                if !delta.moveVerifiedConcepts.isEmpty {
                    parts.append("Verified 2D concepts: \(delta.moveVerifiedConcepts.joined(separator: "; "))")
                }
                if !delta.newlyAttackedEnemies.isEmpty {
                    parts.append("Key enemy pieces/targets to consider challenging: \(delta.newlyAttackedEnemies.joined(separator: ", "))")
                }
                if !delta.openedFiles.isEmpty {
                    parts.append("Lines that can open: \(delta.openedFiles.joined(separator: ", ")) file(s)")
                }
            } else if let cue = features.nudgeFocusCue {
                parts.append("Positional goal: \(cue)")
            }

            let compactNotes = compactBoardFactLines(for: features, includeMoveDetails: false)
            parts.append(contentsOf: compactNotes)

            if features.pins.isEmpty {
                parts.append("Verified tactics: Pins=NONE, Forks=NONE\(features.hangingPieces.isEmpty ? ", Hanging=NONE" : "").")
            }

            // Only inject coaching principle if directly triggered by the move itself (avoid unrelated static cards).
            let moveCardIDs = Set(features.recommendedMoveCardIDs)
            if !moveCardIDs.isEmpty,
               let moveCard = selectCoachingCards(for: context, playbook: playbook).first(where: { moveCardIDs.contains($0.id) })
            {
                parts.append("Key principle: \(moveCard.positionalInsight)")
            }
            if let prior = context.priorHints.last {
                parts.append("Level 1 hint already shown: \"\(prior.text)\" (build on this without repeating it).")
            }
            parts.append("Forbidden leak: Do NOT reveal move \(context.analysis.bestMoveSAN)\(destSquare.isEmpty ? "" : " or destination square \(destSquare)").")

        case .reveal:
            parts.append("Best move to reveal: \(context.analysis.bestMoveSAN)")
            parts.append("Verified move action: \(features.recommendedMoveSummary ?? context.analysis.bestMoveSAN)")

            if let threat = context.opponentThreat {
                parts.append("Opponent threat addressed: \(threat.description)")
            }
            if let delta = features.move2DDelta {
                parts.append("2D Move Diff: \(delta.pieceKind) moves from \(delta.originSquare) to \(delta.destinationSquare) (scope \(delta.mobilityBefore) -> \(delta.mobilityAfter) squares).")
                if !delta.newlyAttackedEnemies.isEmpty {
                    parts.append("Newly attacks: \(delta.newlyAttackedEnemies.joined(separator: ", ")).")
                }
                if !delta.newlyDefendedFriendlies.isEmpty {
                    parts.append("Newly defends: \(delta.newlyDefendedFriendlies.joined(separator: ", ")).")
                }
                if !delta.openedFiles.isEmpty {
                    parts.append("Opens file(s): \(delta.openedFiles.joined(separator: ", ")).")
                }
                if !delta.moveVerifiedConcepts.isEmpty {
                    parts.append("Verified strategic ideas: \(delta.moveVerifiedConcepts.joined(separator: "; ")).")
                }
            }

            if features.recommendedMoveIsCheckmate {
                parts.append("Move effect: Delivers checkmate.")
            } else if features.recommendedMoveGivesCheck {
                parts.append("Move effect: Delivers check.")
            }
            if let capture = features.recommendedMoveCaptures {
                parts.append("Capture: \(capture).")
            }
            if features.recommendedMoveIsCastling {
                parts.append("Move effect: Castles the king to safety.")
            }
            if !features.recommendedMoveControlledCentralSquares.isEmpty {
                parts.append("Central squares controlled: \(features.recommendedMoveControlledCentralSquares.joined(separator: ", ")).")
            }
            if let newPin = features.recommendedMoveCreatesPin {
                parts.append("Pin created: \(features.sideToMove)'s \(newPin.pinnerPiece) on \(newPin.pinnerSquare) pins opponent's \(newPin.pinnedPiece) on \(newPin.pinnedSquare) to \(newPin.targetPiece) on \(newPin.targetSquare).")
            }
            if !features.recommendedMoveForkTargets.isEmpty {
                parts.append("Fork created: attacks \(features.recommendedMoveForkTargets.joined(separator: " and ")).")
            }

            parts.append(contentsOf: compactBoardFactLines(for: features, includeMoveDetails: true))

            var absent: [String] = []
            if features.pins.isEmpty && features.recommendedMoveCreatesPin == nil && !features.recommendedMoveBreaksPin {
                absent.append("no pin")
            }
            if features.recommendedMoveForkTargets.isEmpty { absent.append("no fork") }
            if !features.recommendedMoveGivesCheck { absent.append("no check") }
            if features.recommendedMoveCaptures == nil { absent.append("no capture") }
            if features.hangingPieces.isEmpty { absent.append("no hanging pieces") }
            if !absent.isEmpty {
                parts.append("Absent tactics (do NOT claim these): \(absent.joined(separator: ", ")).")
            }

            if !context.plainEnglishPV.isEmpty {
                parts.append("Plain-English continuation: \(context.plainEnglishPV.joined(separator: "; "))")
            } else {
                let continuation = context.analysis.principalVariationSAN.prefix(4).joined(separator: " ")
                if !continuation.isEmpty {
                    parts.append("Expected continuation: \(continuation)")
                }
            }

            let moveCardIDs = Set(features.recommendedMoveCardIDs)
            if !moveCardIDs.isEmpty {
                for card in selectCoachingCards(for: context, playbook: playbook) where moveCardIDs.contains(card.id) {
                    parts.append("Key principle: \(card.positionalInsight)")
                    break
                }
            }
            if !context.priorHints.isEmpty {
                let priorLines = context.priorHints.map { "L\($0.level.rawValue): \"\($0.text)\"" }.joined(separator: " | ")
                parts.append("Previous hints shown: \(priorLines)")
            }
        }

        return parts.joined(separator: "\n")
    }

    private static func compactBoardFactLines(for features: PositionFeatures, includeMoveDetails: Bool) -> [String] {
        var lines: [String] = []
        if !features.pins.isEmpty {
            let pinStrings = features.pins.map { pin in
                let pinnerOwner = pin.pinnerColor == features.sideToMove ? "Your (\(features.sideToMove)'s)" : "Opponent's (\(pin.pinnerColor)'s)"
                let targetOwner = pin.pinnerColor == features.sideToMove ? "opponent's" : "your (\(features.sideToMove)'s)"
                return "\(pinnerOwner) \(pin.pinnerPiece) on \(pin.pinnerSquare) pins \(targetOwner) \(pin.pinnedPiece) on \(pin.pinnedSquare) to \(targetOwner) \(pin.targetPiece) on \(pin.targetSquare)"
            }
            lines.append("Existing pins: \(pinStrings.joined(separator: "; ")).")
        }
        if !features.hangingPieces.isEmpty {
            let hangingStrings = features.hangingPieces.map { hp in
                let owner = hp.color == features.sideToMove ? "Your (\(features.sideToMove)'s)" : "Opponent's (\(hp.color)'s)"
                return "\(owner) \(hp.pieceName) on \(hp.square)"
            }
            lines.append("Undefended pieces: \(hangingStrings.joined(separator: "; ")).")
        }

        var pawnNotes: [String] = []
        if !features.pawnStructure.whiteIsolated.isEmpty { pawnNotes.append("White isolated: \(features.pawnStructure.whiteIsolated.joined(separator: ", "))") }
        if !features.pawnStructure.blackIsolated.isEmpty { pawnNotes.append("Black isolated: \(features.pawnStructure.blackIsolated.joined(separator: ", "))") }
        if !features.pawnStructure.whitePassed.isEmpty { pawnNotes.append("White passed: \(features.pawnStructure.whitePassed.joined(separator: ", "))") }
        if !features.pawnStructure.blackPassed.isEmpty { pawnNotes.append("Black passed: \(features.pawnStructure.blackPassed.joined(separator: ", "))") }
        if !pawnNotes.isEmpty {
            lines.append("Pawn notes: \(pawnNotes.joined(separator: "; ")).")
        }

        var imbalanceNotes: [String] = []
        if let pair = features.imbalances.bishopPairHolder { imbalanceNotes.append("\(pair) bishop pair") }
        if !features.imbalances.openFiles.isEmpty { imbalanceNotes.append("open file(s) \(features.imbalances.openFiles.joined(separator: ", "))") }
        if !features.imbalances.whiteBadBishops.isEmpty { imbalanceNotes.append("White hemmed-in bishop on \(features.imbalances.whiteBadBishops.joined(separator: ", "))") }
        if !features.imbalances.blackBadBishops.isEmpty { imbalanceNotes.append("Black hemmed-in bishop on \(features.imbalances.blackBadBishops.joined(separator: ", "))") }
        if includeMoveDetails, !features.imbalances.whiteOutposts.isEmpty {
            imbalanceNotes.append("White outpost(s): \(features.imbalances.whiteOutposts.joined(separator: ", "))")
        }
        if includeMoveDetails, !features.imbalances.blackOutposts.isEmpty {
            imbalanceNotes.append("Black outpost(s): \(features.imbalances.blackOutposts.joined(separator: ", "))")
        }
        if !imbalanceNotes.isEmpty {
            lines.append("Imbalances: \(imbalanceNotes.joined(separator: "; ")).")
        }

        return lines
    }
}
