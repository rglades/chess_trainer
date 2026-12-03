import Foundation

/// Builds grounded system instructions and level-specific prompts for Foundation Models.
public enum HintPromptBuilder {
    public static let systemInstructions = """
    You are a clear, encouraging human chess coach guiding a student during a game.
    Guidelines:
    1. Speak naturally to the student. Never mention "the engine", "Stockfish", "principal variation", or "centipawn".
    2. Rely strictly on the provided position facts and variation tool results—never invent moves or lines.
    3. Match your tone to the objective evaluation: if the side to move is worse, frame the plan as the best defensive or practical resource rather than a winning move.
    4. When an opening is listed, briefly connect your explanation to its opening principles where relevant.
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
        parts.append(context.features.formattedFactSheet())
        parts.append("")
        parts.append("Coaching Task (Level \(context.level.rawValue): \(context.level.title)):")

        switch context.level {
        case .nudge:
            parts.append("""
            Write exactly ONE clear sentence giving a gentle hint toward the relevant area of the board or clue.
            Avoid revealing the move \(context.analysis.bestMoveSAN) and avoid naming its exact destination square.
            """)
        case .idea:
            parts.append("""
            Write 2 to 3 clear sentences describing the current position and what the player should focus on improving (such as piece activity, king safety, pawn structure, pins, or undefended pieces).
            Avoid revealing the exact move \(context.analysis.bestMoveSAN).
            """)
        case .reveal:
            parts.append("""
            Clearly reveal \(context.analysis.bestMoveSAN) as the best move, and explain in 2 to 4 clear sentences why it is the best move from a positional perspective and overall strategy (piece placement, key squares or lines, king safety, pawn structure, and the broader plan).
            """)
        }

        return parts.joined(separator: "\n")
    }
}
