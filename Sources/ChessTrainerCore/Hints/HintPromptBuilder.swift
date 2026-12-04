import Foundation

/// Builds grounded system instructions and level-specific prompts for Foundation Models.
public enum HintPromptBuilder {
    public static let systemInstructions = """
    You are a clear, direct chess coach advising a player during a game.
    Guidelines:
    1. The player has not made a move yet—you are advising what to look for or play next. Never open with praise like "Great choice", "Good move", or "Well done", and never address the player as "student". Start directly with the chess explanation.
    2. Speak naturally to the player. Never mention "the engine", "Stockfish", "principal variation", or "centipawn".
    3. Rely strictly on the provided position facts and variation tool results—never invent moves or lines.
    4. Match your tone to the objective evaluation: if the side to move is worse, frame the plan as the best defensive or practical resource rather than a winning move.
    5. When an opening is listed, briefly connect your explanation to its opening principles where relevant.
    """

    public static func buildPrompt(for context: GroundedHintContext) -> String {
        let evalDisplay = context.analysis.evaluation.displayString(for: context.sideToMove)
        let assessment = context.analysis.evaluation.assessment(for: context.sideToMove).rawValue
        let continuationSAN = context.analysis.principalVariationSAN.prefix(6).joined(separator: " ")

        var parts: [String] = []
        parts.append("Position Reference:")
        parts.append("Side to move: \(context.features.sideToMove)")
        parts.append("Objective evaluation (for \(context.features.sideToMove)): \(evalDisplay) (\(assessment))")
        parts.append("Target move (SAN): \(context.analysis.bestMoveSAN)")
        parts.append("Expected continuation (SAN): \(continuationSAN)")
        parts.append("")
        parts.append("Position Notes:")
        parts.append(context.features.formattedFactSheet(includeMoveDetails: context.level == .reveal))
        parts.append("")
        parts.append("Coaching Task (Level \(context.level.rawValue): \(context.level.title)):")

        switch context.level {
        case .nudge:
            parts.append("""
            Give a gentle Level 1 Hint: write exactly ONE clear sentence pointing the player toward the relevant area of the board or clue.
            Avoid revealing the move \(context.analysis.bestMoveSAN), avoid naming its destination square, and do not explicitly say which piece to move or capture.
            Write plain text without markdown formatting.
            """)
        case .idea:
            parts.append("""
            Write 2 to 3 clear sentences describing the current position and what the player should focus on improving (such as piece activity, king safety, pawn structure, pins, or undefended pieces).
            Avoid revealing the exact move \(context.analysis.bestMoveSAN).
            Write plain text without markdown formatting.
            """)
        case .reveal:
            parts.append("""
            Clearly reveal \(context.analysis.bestMoveSAN) as the best move, and explain in 2 to 4 clear sentences why it is the best move from a positional perspective and overall strategy (piece placement, key squares or lines, king safety, pawn structure, and the broader plan).
            Describe strictly what \(context.analysis.bestMoveSAN) itself actually accomplishes—never confuse \(context.features.sideToMove)'s own pieces with the opponent's pieces, and only mention a pin or capture if \(context.analysis.bestMoveSAN) directly creates, exploits, or responds to it.
            Write plain text without markdown headings or bold formatting.
            """)
        }

        return parts.joined(separator: "\n")
    }
}
