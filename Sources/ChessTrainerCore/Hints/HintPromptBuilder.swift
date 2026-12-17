import ChessKit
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
        case .idea: 2
        case .reveal: 1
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
        if let alt = context.alternativeComparison {
            parts.append("Why tempting alternative falls short: \(alt.summary)")
        }
        if let delta = context.features.move2DDelta {
            parts.append("Verified 2D Move Diff (\(delta.pieceKind) \(delta.originSquare) -> \(delta.destinationSquare)):")
            if !delta.movingPieceUnderAttackBy.isEmpty {
                parts.append("- Moving piece is currently under attack by: \(delta.movingPieceUnderAttackBy.joined(separator: ", "))")
            }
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
        case .idea:
            parts.append("""
            Write 2 to 3 direct sentences diagnosing the positional play using concrete piece and square notation (e.g., "your bishop on c1", "the e5 square"), and include a guiding question that prompts the player to think critically about how to improve their position.
            Avoid revealing the exact move \(context.analysis.bestMoveSAN)\(destSquare.isEmpty ? "" : " or destination square \(destSquare)"). Never write filler like "the piece in question", "the position in question", or "the move under analysis".
            Write plain text without markdown formatting.
            """)
        case .reveal:
            let cohesionClause = context.priorHints.isEmpty
                ? "Clearly reveal \(context.analysis.bestMoveSAN) as the best move, and give a thorough explanation in 3 to 4 crisp sentences using concrete square and piece notation covering why it is the best move (piece placement, key squares or lines, positional imbalances, and the follow-up plan)."
                : "Complete the coaching progression from Level 1: clearly name \(context.analysis.bestMoveSAN) as the best move, and give a thorough explanation in 3 to 4 crisp sentences using concrete square and piece notation showing why \(context.analysis.bestMoveSAN) is the best move and how it fulfills the positional plan using ONLY the verified facts in Position Notes."
            parts.append("""
            \(cohesionClause)
            Describe strictly what \(context.analysis.bestMoveSAN) itself actually accomplishes—never confuse \(context.features.sideToMove)'s own pieces with the opponent's pieces, never write vague filler like "the position in question" or "the move under analysis", and only mention a pin, fork, check, or capture if Position Notes explicitly states it.
            Write plain text without markdown headings or bold formatting.
            """)
        }

        return parts.joined(separator: "\n")
    }

    public static func classicalMasterName(for card: CoachingCard) -> String {
        let joined = card.sources.joined(separator: " ").lowercased()
        if joined.contains("nimzowitsch") { return "Nimzowitsch" }
        if joined.contains("capablanca") { return "Capablanca" }
        if joined.contains("emanuel lasker") { return "Emanuel Lasker" }
        if joined.contains("edward lasker") { return "Edward Lasker" }
        if joined.contains("steinitz") { return "Steinitz" }
        return "Classical theory"
    }

    /// Verified 1-sentence board diagnosis shown as Sentence 1 of every Level 1 (Positional) hint (never leaks destination).
    public static func verifiedLevel2BoardLead(for context: GroundedHintContext) -> String {
        let features = context.features
        let pieceKind = features.recommendedMovePieceKind ?? "piece"
        let origin = features.recommendedMoveOriginSquare

        if let delta = features.move2DDelta, delta.isDefensiveRetreat, !delta.movingPieceUnderAttackBy.isEmpty {
            let attackers = delta.movingPieceUnderAttackBy.joined(separator: " and ")
            if let threat = context.opponentThreat, threat.toSquare != delta.originSquare {
                return "Your \(delta.pieceKind) on \(delta.originSquare) is attacked by \(attackers), while \(threat.description.lowercased())."
            }
            return "Your \(delta.pieceKind) on \(delta.originSquare) is under direct attack by \(attackers)."
        }

        if let threat = context.opponentThreat {
            if let origin {
                return "\(threat.description), and your \(pieceKind) on \(origin) can help answer it."
            }
            return "\(threat.description)."
        }

        if let origin,
           let plan = features.positionalPlan,
           let dest = features.recommendedMoveDestinationSquare,
           plan.friendlyPawnBreaks.contains(where: { $0.pawnSquare == origin && $0.breakSquare == dest })
        {
            return "\(plan.centerControlSummary) Your pawn on \(origin) is poised to challenge it."
        }

        if features.recommendedMoveIsCastling, let origin {
            return "Your king remains uncastled on \(origin) while central tension builds."
        }

        if let firstPin = features.pins.first {
            let pinnerOwner = firstPin.pinnerColor == features.sideToMove ? "Your" : "The opponent's"
            return "\(pinnerOwner) \(firstPin.pinnerPiece) on \(firstPin.pinnerSquare) pins the \(firstPin.pinnedPiece) on \(firstPin.pinnedSquare) to the \(firstPin.targetPiece) on \(firstPin.targetSquare)."
        }

        if let ownHanging = features.hangingPieces.first(where: { $0.color == features.sideToMove }) {
            return "Your \(ownHanging.pieceName) on \(ownHanging.square) is currently undefended."
        }

        if let enemyHanging = features.hangingPieces.first(where: { $0.color != features.sideToMove }) {
            return "The opponent's \(enemyHanging.pieceName) on \(enemyHanging.square) is undefended."
        }

        if let origin, let plan = features.positionalPlan {
            let destPattern = features.recommendedMoveDestinationSquare.map {
                #"\b"# + NSRegularExpression.escapedPattern(for: $0.lowercased()) + #"\b"#
            }
            let centerHasDest = destPattern.map {
                plan.centerControlSummary.lowercased().range(of: $0, options: .regularExpression) != nil
            } ?? false
            if !centerHasDest {
                return "\(plan.centerControlSummary) Focus on your \(pieceKind) on \(origin)."
            }
            return "Your \(pieceKind) on \(origin) is key to the next positional step."
        }

        if let origin {
            return "Your \(pieceKind) on \(origin) needs a better square to coordinate with your army."
        }
        return "Look at how your pieces coordinate around the center."
    }

    /// Verified 1-sentence move reveal shown as Sentence 1 of every Level 2 (Reveal) hint.
    public static func verifiedLevel3MoveLead(for context: GroundedHintContext) -> String {
        let san = context.analysis.bestMoveSAN
        let features = context.features

        if let delta = features.move2DDelta {
            if delta.isDefensiveRetreat, !delta.movingPieceUnderAttackBy.isEmpty {
                let attackers = delta.movingPieceUnderAttackBy.joined(separator: " and ")
                return "Play \(san) to move your \(delta.pieceKind) from \(delta.originSquare) to \(delta.destinationSquare), stepping away from \(attackers)."
            }
            if features.recommendedMoveIsCastling {
                return "Play \(san) to castle your king to safety and connect your rooks."
            }
            if let capture = features.recommendedMoveCaptures {
                return "Play \(san), moving your \(delta.pieceKind) from \(delta.originSquare) to \(delta.destinationSquare) (\(capture))."
            }
            return "Play \(san), moving your \(delta.pieceKind) from \(delta.originSquare) to \(delta.destinationSquare)."
        }

        if let summary = features.recommendedMoveSummary {
            return "Play \(san): \(summary)."
        }
        return "Play \(san) as the strongest move here."
    }

    /// Position-specific Socratic thinking question grounded in the real trade-off on the board.
    public static func verifiedTeachingQuestion(for context: GroundedHintContext) -> String {
        let features = context.features
        let pieceKind = features.recommendedMovePieceKind ?? "piece"
        let origin = features.recommendedMoveOriginSquare

        if let delta = features.move2DDelta, delta.isDefensiveRetreat, !delta.movingPieceUnderAttackBy.isEmpty {
            if let threat = context.opponentThreat, threat.toSquare != delta.originSquare {
                return "Which square gets your \(delta.pieceKind) on \(delta.originSquare) out of danger while also helping answer the threat on \(threat.toSquare)?"
            }
            return "Which safe square lets your \(delta.pieceKind) on \(delta.originSquare) escape the attack while staying active?"
        }

        if let threat = context.opponentThreat {
            if let origin {
                return "How can your \(pieceKind) on \(origin) neutralize the threat on \(threat.toSquare) without creating a new weakness?"
            }
            return "What is the cleanest way to answer the threat on \(threat.toSquare) while keeping your pieces coordinated?"
        }

        if let origin,
           let plan = features.positionalPlan,
           let dest = features.recommendedMoveDestinationSquare,
           plan.friendlyPawnBreaks.contains(where: { $0.pawnSquare == origin && $0.breakSquare == dest })
        {
            return "How can your pawn on \(origin) strike at the opponent's center before their pieces consolidate?"
        }

        if features.recommendedMoveIsCastling, let origin {
            return "Before central lines open up, how should you shelter your king on \(origin) and bring your rook into play?"
        }

        if let firstPin = features.pins.first {
            if firstPin.pinnerColor == features.sideToMove {
                return "Since the \(firstPin.pinnedPiece) on \(firstPin.pinnedSquare) is tied down by your pin, how can you add pressure or exploit it?"
            }
            return "How can you break or neutralize the pin on your \(firstPin.pinnedPiece) on \(firstPin.pinnedSquare)?"
        }

        if let enemyHanging = features.hangingPieces.first(where: { $0.color != features.sideToMove }) {
            return "The opponent's \(enemyHanging.pieceName) on \(enemyHanging.square) is undefended—which piece can target or win it right now?"
        }

        if let ownHanging = features.hangingPieces.first(where: { $0.color == features.sideToMove }) {
            if let origin, origin != ownHanging.square {
                return "Your \(ownHanging.pieceName) on \(ownHanging.square) is undefended—how can your \(pieceKind) on \(origin) help defend or counter-attack?"
            }
            return "Your \(ownHanging.pieceName) on \(ownHanging.square) is undefended—how can you protect it without losing piece activity?"
        }

        if let origin, (origin.hasSuffix("1") || origin.hasSuffix("8")), pieceKind != "king", pieceKind != "rook" {
            return "Your \(pieceKind) on \(origin) is still on its starting square—which central squares should it fight for next?"
        }

        if let origin {
            return "Look at your \(pieceKind) on \(origin)—where can it exert more pressure on the center or enemy targets?"
        }
        return "Which of your pieces is doing the least right now, and how can you improve it?"
    }

    /// Compact system instructions tailored for Apple's ~3B on-device model to focus on coaching mindset.
    public static func compactOnDeviceInstructions(for level: HintLevel) -> String {
        switch level {
        case .idea:
            return """
            You are a practical chess coach teaching the player HOW to think in plain chess English (referencing Capablanca, Nimzowitsch, Lasker, or Steinitz when relevant).
            The verified board situation is ALREADY written as Sentence 1—do NOT repeat it or invent new squares.
            Your ONLY job: write 1 short sentence (10 to 18 words) giving a concrete chess principle, followed by 1 specific question (10 to 18 words, ending with '?') that trains candidate-move thinking.
            Example voice: "Nimzowitsch warns against letting an enemy pawn center go unchallenged. Which pawn break can undermine their central pawns without weakening your king?"
            Rules:
            1. Use concrete chess words (center, pawn break, open file, diagonal, king safety, piece activity, safe square, counter-attack).
            2. NEVER use vague corporate filler like "threatened element", "structural integrity", "positional equilibrium", "overall harmony", "battlefield", or "collapse under pressure".
            3. ONLY mention squares that appear in "Active squares" below—or use zero squares.
            4. NEVER name or suggest any specific move, capture, or destination square, and never mention "Stockfish", "engine", "centipawn", or "student".
            """
        case .reveal:
            return """
            You are a practical chess coach explaining in plain chess English WHY the revealed best move works.
            The move-reveal sentence is ALREADY written as Sentence 1—do NOT repeat it.
            Your ONLY job: write 1 to 2 crisp sentences (16 to 35 words total) explaining the concrete chess purpose of the move using ONLY verified facts from the brief.
            Rules:
            1. Focus on real chess ideas (escaping attack, defending your own piece, attacking an enemy target, opening a file, controlling central squares, or why a tempting alternative fails).
            2. NEVER confuse attacking an enemy piece with defending your own piece. NEVER use vague filler like "structural integrity", "positional equilibrium", "battlefield", or "tactical collapse".
            3. Do NOT list future follow-up moves or multi-move continuations.
            4. ONLY mention squares listed under "Active squares" in the brief, and never mention "Stockfish", "engine", "centipawn", or "student".
            """
        }
    }

    /// Builds a stripped, focused Coaching Brief for Apple's on-device Foundation Model.
    public static func buildCompactOnDevicePrompt(
        for context: GroundedHintContext,
        playbook: StrategicPlaybook = .shared
    ) -> String {
        let features = context.features
        let evalDisplay = context.analysis.evaluation.displayString(for: context.sideToMove)
        let assessment = context.analysis.evaluation.assessment(for: context.sideToMove).rawValue
        let activeSquaresList = EvaluationConflictGuard.allowedSquares(for: context).sorted().joined(separator: ", ")

        var parts: [String] = []
        parts.append("Side to move: \(features.sideToMove)")
        parts.append("Evaluation: \(evalDisplay) (\(assessment))")
        if let opening = features.opening {
            parts.append("Opening: \(opening.eco) \(opening.name)")
        }
        if !activeSquaresList.isEmpty {
            parts.append("Active squares (ONLY mention squares from this list): \(activeSquaresList)")
        }

        switch context.level {
        case .idea:
            parts.append("Verified board lead (already shown to player as Sentence 1 — do NOT repeat it): \"\(verifiedLevel2BoardLead(for: context))\"")
            if let pieceKind = features.recommendedMovePieceKind, let origin = features.recommendedMoveOriginSquare {
                parts.append("Piece to focus on: \(features.sideToMove)'s \(pieceKind) on \(origin)")
            }
            if let plan = features.positionalPlan {
                parts.append("Strategic goal (do NOT reveal move): \(plan.strategicPlanLine)")
            }
            if let topCard = selectCoachingCards(for: context, playbook: playbook).first {
                let master = classicalMasterName(for: topCard)
                parts.append("Classical teaching card (\(master) — \(topCard.title)): \(topCard.positionalInsight)")
                parts.append("How to think about the move: \(topCard.moveGuidance)")
            }
            parts.append("Candidate-move thinking question angle: \(verifiedTeachingQuestion(for: context))")
            parts.append("Task: Write 1 short plain-English classical principle sentence + 1 concrete thinking question ending in '?' based on the angle above, without naming any move or destination square.")

        case .reveal:
            parts.append("Best move to reveal: \(context.analysis.bestMoveSAN)")
            parts.append("Verified move lead (already shown to player as Sentence 1 — do NOT repeat it): \"\(verifiedLevel3MoveLead(for: context))\"")

            if let delta = features.move2DDelta, !delta.movingPieceUnderAttackBy.isEmpty {
                parts.append("Immediate threat resolved: Your \(delta.pieceKind) on \(delta.originSquare) was under attack by \(delta.movingPieceUnderAttackBy.joined(separator: ", ")), and \(context.analysis.bestMoveSAN) moves it to safety on \(delta.destinationSquare).")
            } else if let threat = context.opponentThreat {
                parts.append("Opponent threat addressed: \(threat.description)")
            }
            if let alt = context.alternativeComparison {
                parts.append("Why tempting alternative falls short: \(alt.summary).")
            }
            if let delta = features.move2DDelta {
                if !delta.newlyAttackedEnemies.isEmpty {
                    parts.append("Attacks ENEMY pieces: \(delta.newlyAttackedEnemies.joined(separator: ", ")).")
                }
                if !delta.newlyDefendedFriendlies.isEmpty {
                    parts.append("Defends YOUR OWN pieces (do NOT say it attacks these): \(delta.newlyDefendedFriendlies.joined(separator: ", ")).")
                }
                if !delta.openedFiles.isEmpty {
                    parts.append("Opens file(s): \(delta.openedFiles.joined(separator: ", ")).")
                }
                if !delta.moveVerifiedConcepts.isEmpty {
                    parts.append("Concrete move purpose: \(delta.moveVerifiedConcepts.joined(separator: "; ")).")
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
                if newPin.pinnerSquare == features.recommendedMoveDestinationSquare {
                    parts.append("Pin created: your \(newPin.pinnerPiece) on \(newPin.pinnerSquare) pins opponent's \(newPin.pinnedPiece) on \(newPin.pinnedSquare) to \(newPin.targetPiece) on \(newPin.targetSquare).")
                } else {
                    let origin = features.recommendedMoveOriginSquare ?? ""
                    let piece = features.recommendedMovePieceKind ?? "piece"
                    parts.append("Discovered pin created: moving your \(piece) off \(origin) unmasks your \(newPin.pinnerPiece) on \(newPin.pinnerSquare) to pin opponent's \(newPin.pinnedPiece) on \(newPin.pinnedSquare) to \(newPin.targetPiece) on \(newPin.targetSquare).")
                }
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

            let moveCardIDs = Set(features.recommendedMoveCardIDs)
            if let card = selectCoachingCards(for: context, playbook: playbook).first(where: { moveCardIDs.contains($0.id) })
                ?? selectCoachingCards(for: context, playbook: playbook).first
            {
                let master = classicalMasterName(for: card)
                parts.append("Classical principle (\(master)): \(card.positionalInsight)")
            }
            if !context.priorHints.isEmpty {
                let priorLines = context.priorHints.map { "L\($0.level.rawValue): \"\($0.text)\"" }.joined(separator: " | ")
                parts.append("Previous hints shown: \(priorLines)")
            }
            parts.append("Task: Write 1 to 2 crisp sentences explaining WHY \(context.analysis.bestMoveSAN) works strategically or tactically. Do NOT list future follow-up moves.")
        }

        return parts.joined(separator: "\n")
    }

    private static func conceptsWithoutDestinationLeak(
        _ concepts: [String],
        features: PositionFeatures
    ) -> [String] {
        guard let dest = features.recommendedMoveDestinationSquare,
              dest != features.recommendedMoveOriginSquare
        else {
            return concepts
        }
        let pattern = #"\b"# + NSRegularExpression.escapedPattern(for: dest.lowercased()) + #"\b"#
        return concepts.filter { concept in
            concept.lowercased().range(of: pattern, options: .regularExpression) == nil
        }
    }

    private static func compactBoardFactLines(
        for features: PositionFeatures,
        includeMoveDetails: Bool,
        includeStructuralImbalances: Bool = false,
        excludedDestinationSquare: String? = nil,
        relevantSquares: Set<String>? = nil
    ) -> [String] {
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
        if includeMoveDetails || includeStructuralImbalances, let pair = features.imbalances.bishopPairHolder {
            imbalanceNotes.append("\(pair) bishop pair")
        }
        if !features.imbalances.openFiles.isEmpty { imbalanceNotes.append("open file(s) \(features.imbalances.openFiles.joined(separator: ", "))") }
        let relevantBadWhite = features.imbalances.whiteBadBishops.filter { relevantSquares?.contains($0) ?? (includeMoveDetails || includeStructuralImbalances) }
        let relevantBadBlack = features.imbalances.blackBadBishops.filter { relevantSquares?.contains($0) ?? (includeMoveDetails || includeStructuralImbalances) }
        if !relevantBadWhite.isEmpty { imbalanceNotes.append("White hemmed-in bishop on \(relevantBadWhite.joined(separator: ", "))") }
        if !relevantBadBlack.isEmpty { imbalanceNotes.append("Black hemmed-in bishop on \(relevantBadBlack.joined(separator: ", "))") }
        if includeMoveDetails || includeStructuralImbalances {
            let whiteOutposts = features.imbalances.whiteOutposts.filter { $0 != excludedDestinationSquare }
            let blackOutposts = features.imbalances.blackOutposts.filter { $0 != excludedDestinationSquare }
            if !whiteOutposts.isEmpty {
                imbalanceNotes.append("White outpost(s): \(whiteOutposts.joined(separator: ", "))")
            }
            if !blackOutposts.isEmpty {
                imbalanceNotes.append("Black outpost(s): \(blackOutposts.joined(separator: ", "))")
            }
        }
        if !imbalanceNotes.isEmpty {
            lines.append("Imbalances: \(imbalanceNotes.joined(separator: "; ")).")
        }

        return lines
    }

    // MARK: - External AI Coach Prompt

    public static func buildExternalAICoachPrompt(
        fen: String,
        sanHistory: [String],
        sideToMove: Piece.Color,
        analysis: EngineAnalysis,
        features: PositionFeatures,
        opponentThreat: OpponentThreat?,
        plainEnglishPV: [String],
        question: String?
    ) -> String {
        let evalDisplay = analysis.evaluation.displayString(for: sideToMove)
        let assessment = analysis.evaluation.assessment(for: sideToMove).rawValue

        var parts: [String] = []
        parts.append("Act as my chess coach. Teach me how to think through this position—explain the strategic plan, key threats, and why the best move works better than tempting alternatives.")
        parts.append("")
        parts.append("Position (FEN): \(fen)")
        if !sanHistory.isEmpty {
            var movePairs: [String] = []
            var idx = 0
            while idx < sanHistory.count {
                let num = (idx / 2) + 1
                let whiteMove = sanHistory[idx]
                if idx + 1 < sanHistory.count {
                    movePairs.append("\(num). \(whiteMove) \(sanHistory[idx + 1])")
                } else {
                    movePairs.append("\(num). \(whiteMove)")
                }
                idx += 2
            }
            parts.append("Moves played: \(movePairs.joined(separator: " "))")
        }
        if let opening = features.opening {
            parts.append("Opening: \(opening.eco) \(opening.name)")
        }
        parts.append("Side to move: \(features.sideToMove)")
        parts.append("Engine Evaluation (for \(features.sideToMove)): \(evalDisplay) (\(assessment))")
        parts.append("Top Move & Line: \(analysis.bestMoveSAN) | \(analysis.principalVariationSAN.prefix(6).joined(separator: " "))")

        if let delta = features.move2DDelta, !delta.movingPieceUnderAttackBy.isEmpty {
            parts.append("Attacked piece: \(features.sideToMove)'s \(delta.pieceKind) on \(delta.originSquare) is attacked by \(delta.movingPieceUnderAttackBy.joined(separator: ", ")).")
        } else if let threat = opponentThreat {
            parts.append("Opponent threat: \(threat.description)")
        }
        if !plainEnglishPV.isEmpty {
            parts.append("Continuation breakdown: \(plainEnglishPV.joined(separator: "; "))")
        }
        if let q = question?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty {
            parts.append("")
            parts.append("My specific question: \(q)")
        }
        return parts.joined(separator: "\n")
    }
}
