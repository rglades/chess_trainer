import ChessKit
import Foundation

/// Deterministic guard that prevents the on-device model from contradicting Stockfish's evaluation
/// or leaking the exact move on graduated hint levels 1 and 2.
public enum EvaluationConflictGuard {
    private static let positiveClaims = [
        "winning move",
        "winning advantage",
        "decisive advantage",
        "crushing",
        "dominating",
        "clear advantage",
        "easily wins",
        "wins on the spot"
    ]

    private static let negativeClaims = [
        "losing move",
        "blunder",
        "desperate",
        "lost position",
        "completely lost",
        "gives away the game"
    ]

    public static func validate(
        explanation: String,
        context: GroundedHintContext,
        fallbackNotice: String? = nil
    ) -> GraduatedHint {
        let trimmed = explanation.trimmingCharacters(in: .whitespacesAndNewlines)
        let evalDisplay = context.analysis.evaluation.displayString(for: context.sideToMove)
        let cp = context.analysis.evaluation.centipawnEquivalent(for: context.sideToMove)
        let lower = trimmed.lowercased()

        // 1. Check evaluation conflict: negative engine eval vs overly optimistic explanation.
        if cp <= -100, positiveClaims.contains(where: { lower.contains($0) }) {
            return GraduatedHint(
                level: context.level,
                text: engineFallback(for: context, evalDisplay: evalDisplay, note: "This position is challenging (\(evalDisplay)) for \(context.features.sideToMove)."),
                engineEvalDisplay: evalDisplay,
                bestMoveSAN: context.level == .reveal ? context.analysis.bestMoveSAN : nil,
                wasOverriddenByGuard: true,
                openingName: context.features.opening?.displayTitle,
                fallbackNotice: fallbackNotice
            )
        }

        // 2. Check evaluation conflict: strongly positive engine eval vs defeatist explanation.
        if cp >= 150, negativeClaims.contains(where: { lower.contains($0) }) {
            return GraduatedHint(
                level: context.level,
                text: engineFallback(for: context, evalDisplay: evalDisplay, note: "This position is favorable (\(evalDisplay)) for \(context.features.sideToMove)."),
                engineEvalDisplay: evalDisplay,
                bestMoveSAN: context.level == .reveal ? context.analysis.bestMoveSAN : nil,
                wasOverriddenByGuard: true,
                openingName: context.features.opening?.displayTitle,
                fallbackNotice: fallbackNotice
            )
        }

        // 3. Prevent move leak on Level 1 (nudge) and Level 2 (idea).
        if context.level < .reveal, containsMoveLeak(text: trimmed, bestMoveSAN: context.analysis.bestMoveSAN) {
            return GraduatedHint(
                level: context.level,
                text: levelAppropriateFallback(for: context, evalDisplay: evalDisplay),
                engineEvalDisplay: evalDisplay,
                bestMoveSAN: nil,
                wasOverriddenByGuard: true,
                openingName: context.features.opening?.displayTitle,
                fallbackNotice: fallbackNotice
            )
        }

        return GraduatedHint(
            level: context.level,
            text: trimmed,
            engineEvalDisplay: evalDisplay,
            bestMoveSAN: context.level == .reveal ? context.analysis.bestMoveSAN : nil,
            wasOverriddenByGuard: false,
            openingName: context.features.opening?.displayTitle,
            fallbackNotice: fallbackNotice
        )
    }

    private static func containsMoveLeak(text: String, bestMoveSAN: String) -> Bool {
        let cleanMove = bestMoveSAN.trimmingCharacters(in: CharacterSet(charactersIn: "+#"))
        guard !cleanMove.isEmpty else { return false }
        let escaped = NSRegularExpression.escapedPattern(for: cleanMove)
        let pattern = "(?<![A-Za-z0-9])\(escaped)(?![A-Za-z0-9])"
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    private static func engineFallback(for context: GroundedHintContext, evalDisplay: String, note: String) -> String {
        let motifs = context.features.tacticalMotifs.isEmpty
            ? "solid piece coordination"
            : context.features.tacticalMotifs.joined(separator: ", ")

        switch context.level {
        case .nudge:
            return "\(note) Focus on \(motifs) in the current position."
        case .idea:
            return "\(note) Look for the best practical resource involving \(motifs)."
        case .reveal:
            let pv = context.analysis.principalVariationSAN.prefix(4).joined(separator: " ")
            return "\(note) The best move is \(context.analysis.bestMoveSAN) (line: \(pv)), focusing on \(motifs)."
        }
    }

    private static func levelAppropriateFallback(for context: GroundedHintContext, evalDisplay: String) -> String {
        if let pin = context.features.pins.first {
            if context.level == .nudge {
                return "Look closely at the \(pin.lineDirection) involving the \(pin.pinnedPiece) on \(pin.pinnedSquare)."
            }
            return "You can take advantage of the \(pin.isAbsolute ? "absolute " : "")pin on the \(pin.pinnedPiece) along the \(pin.lineDirection)."
        }
        if let hanging = context.features.hangingPieces.first {
            if context.level == .nudge {
                return "Check the \(hanging.color.lowercased()) pieces around \(hanging.square) for loose defenders."
            }
            return "There is a vulnerable \(hanging.pieceName) on \(hanging.square) you can target or defend."
        }
        if context.level == .nudge {
            return "Look at piece activity and king safety in the current position (eval \(evalDisplay))."
        }
        let motifs = context.features.tacticalMotifs.isEmpty ? "improving piece activity" : context.features.tacticalMotifs.joined(separator: ", ")
        return "Look for a move centered on \(motifs) (eval \(evalDisplay))."
    }
}
