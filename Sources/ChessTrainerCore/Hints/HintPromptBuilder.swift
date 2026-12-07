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
            Give a gentle Level 1 Hint: write exactly ONE clear sentence pointing the player toward the coaching focus (the relevant piece, sector, or tactical clue).
            Avoid revealing the move \(context.analysis.bestMoveSAN)\(destSquare.isEmpty ? "" : ", avoid naming destination square \(destSquare)"), and do not explicitly say which exact square to move to.
            Write plain text without markdown formatting.
            """)
        case .idea:
            let cohesionClause = context.priorHints.isEmpty
                ? "Diagnose what matters most in the current position and how the player should approach finding the best move."
                : "Build directly on Level 1's clue so the coaching feels like one cohesive conversation: explain in 2 to 3 clear sentences why that piece, sector, or positional idea matters right now and what goal the move should achieve, without repeating Level 1 word-for-word."
            parts.append("""
            \(cohesionClause)
            Avoid revealing the exact move \(context.analysis.bestMoveSAN)\(destSquare.isEmpty ? "" : " or destination square \(destSquare)").
            Write plain text without markdown formatting.
            """)
        case .reveal:
            let cohesionClause = context.priorHints.isEmpty
                ? "Clearly reveal \(context.analysis.bestMoveSAN) as the best move, and explain in 2 to 3 clear sentences why it works best in terms of the position's strategic imbalances and concrete tactics."
                : "Complete the coaching progression from Level 1 and Level 2: clearly name \(context.analysis.bestMoveSAN) as the best move, and explain in 2 to 3 clear sentences how \(context.analysis.bestMoveSAN) carries out that exact plan using ONLY the verified facts in Position Notes."
            parts.append("""
            \(cohesionClause)
            Describe strictly what \(context.analysis.bestMoveSAN) itself actually accomplishes—never confuse \(context.features.sideToMove)'s own pieces with the opponent's pieces, and only mention a pin, fork, check, or capture if Position Notes explicitly states it.
            Write plain text without markdown headings or bold formatting.
            """)
        }

        return parts.joined(separator: "\n")
    }
}
