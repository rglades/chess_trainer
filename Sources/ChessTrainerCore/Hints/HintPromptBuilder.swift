import Foundation

/// Builds grounded system instructions and level-specific prompts for Foundation Models.
public enum HintPromptBuilder {
    public static let systemInstructions = """
    You are a concise, accurate chess coach.
    CRITICAL RULES:
    1. NEVER invent moves, squares, or variations. Rely ONLY on the Stockfish analysis, extracted position facts, and tool outputs.
    2. Match your tone strictly to Stockfish's evaluation. If the evaluation is negative for the side to move, frame the move as the best defensive or practical resource—never call a negative-eval position "winning".
    3. Keep your response to 2-3 clear sentences in plain language.
    4. If an opening is listed, briefly reference relevant opening principles when helpful.
    """

    public static func buildPrompt(for context: GroundedHintContext) -> String {
        let evalDisplay = context.analysis.evaluation.displayString(for: context.sideToMove)
        let assessment = context.analysis.evaluation.assessment(for: context.sideToMove).rawValue
        let pvSAN = context.analysis.principalVariationSAN.prefix(6).joined(separator: " ")

        var parts: [String] = []
        parts.append("=== STOCKFISH ANALYSIS ===")
        parts.append("FEN: \(context.analysis.fen)")
        parts.append("Side to move: \(context.features.sideToMove)")
        parts.append("Evaluation (for \(context.features.sideToMove)): \(evalDisplay) (\(assessment))")
        parts.append("Engine best move (SAN): \(context.analysis.bestMoveSAN)")
        parts.append("Principal variation (SAN): \(pvSAN)")
        parts.append("")
        parts.append("=== POSITION FACTS ===")
        parts.append(context.features.formattedFactSheet())
        parts.append("")
        parts.append("=== HINT TASK (Level \(context.level.rawValue): \(context.level.title)) ===")

        switch context.level {
        case .nudge:
            parts.append("""
            Give a gentle Level 1 Area Hint: point the player toward the relevant area of the board or theme (e.g., a pin on a diagonal, king safety, a loose piece, or central control).
            DO NOT reveal the move \(context.analysis.bestMoveSAN) and DO NOT name the exact destination square of the move.
            """)
        case .idea:
            parts.append("""
            Give a Level 2 Strategic Idea hint: name the tactical or strategic idea behind the engine's move (for example, winning material by attacking a pinned piece, creating a fork, or improving king safety).
            DO NOT reveal the exact move \(context.analysis.bestMoveSAN).
            """)
        case .reveal:
            parts.append("""
            Give a Level 3 Full Explanation: state that \(context.analysis.bestMoveSAN) is the engine's recommended move, explain why it works using the position facts and principal variation, and cite opening principles if an opening is active.
            """)
        }

        return parts.joined(separator: "\n")
    }
}
