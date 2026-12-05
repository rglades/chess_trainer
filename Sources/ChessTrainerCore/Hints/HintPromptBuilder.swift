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
        case .idea: 4
        case .reveal: 4
        }
        return playbook.resolveCards(forIDs: candidateIDs, boostedIDs: boosted, limit: cardLimit)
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

        parts.append("")
        parts.append("Coaching Task (Level \(context.level.rawValue): \(context.level.title)):")

        switch context.level {
        case .nudge:
            parts.append("""
            Give a gentle Level 1 Hint: write exactly ONE clear sentence pointing the player toward the relevant area of the board, positional imbalance, or tactical clue.
            Avoid revealing the move \(context.analysis.bestMoveSAN), avoid naming its destination square, and do not explicitly say which piece to move or capture.
            Write plain text without markdown formatting.
            """)
        case .idea:
            parts.append("""
            Write 2 to 3 clear sentences diagnosing what matters most in the current position and how the player should approach finding the best move (drawing on piece activity, imbalances, king safety, pawn structure, open lines, or tactical clues).
            Avoid revealing the exact move \(context.analysis.bestMoveSAN) or its destination square.
            Write plain text without markdown formatting.
            """)
        case .reveal:
            parts.append("""
            Clearly reveal \(context.analysis.bestMoveSAN) as the best move, and explain in 2 to 4 clear sentences why it works best in terms of the position's strategic imbalances and concrete tactics (piece placement, key squares or files, king safety, pawn structure, and the broader plan).
            Describe strictly what \(context.analysis.bestMoveSAN) itself actually accomplishes—never confuse \(context.features.sideToMove)'s own pieces with the opponent's pieces, and only mention a pin or capture if \(context.analysis.bestMoveSAN) directly creates, exploits, or responds to it.
            Write plain text without markdown headings or bold formatting.
            """)
        }

        return parts.joined(separator: "\n")
    }
}
