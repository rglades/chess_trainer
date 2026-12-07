import ChessKit
import Foundation

public struct HintAuditReport: Sendable, Codable, Equatable {
    public let factualViolations: [String]
    public let cohesionViolations: [String]
    public let wasOverriddenByGuard: Bool
    public let bestMoveSAN: String

    public init(
        factualViolations: [String],
        cohesionViolations: [String],
        wasOverriddenByGuard: Bool,
        bestMoveSAN: String
    ) {
        self.factualViolations = factualViolations
        self.cohesionViolations = cohesionViolations
        self.wasOverriddenByGuard = wasOverriddenByGuard
        self.bestMoveSAN = bestMoveSAN
    }
}

/// Deterministic guard that prevents the on-device model from contradicting Stockfish's evaluation,
/// inventing non-existent tactics/piece locations, or leaking the exact move on graduated hint levels 1 and 2.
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
                text: cohesiveGroundedFallback(
                    for: context,
                    evalNote: "This position is challenging (\(evalDisplay)) for \(context.features.sideToMove)."
                ),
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
                text: cohesiveGroundedFallback(
                    for: context,
                    evalNote: "This position is favorable (\(evalDisplay)) for \(context.features.sideToMove)."
                ),
                engineEvalDisplay: evalDisplay,
                bestMoveSAN: context.level == .reveal ? context.analysis.bestMoveSAN : nil,
                wasOverriddenByGuard: true,
                openingName: context.features.opening?.displayTitle,
                fallbackNotice: fallbackNotice
            )
        }

        // 3. Prevent move leak or destination-square leak on Level 1 and Level 2.
        if context.level < .reveal, containsMoveOrDestinationLeak(text: trimmed, context: context) {
            return GraduatedHint(
                level: context.level,
                text: cohesiveGroundedFallback(for: context),
                engineEvalDisplay: evalDisplay,
                bestMoveSAN: nil,
                wasOverriddenByGuard: true,
                openingName: context.features.opening?.displayTitle,
                fallbackNotice: fallbackNotice
            )
        }

        // 4. Verify board-level factual accuracy and Level 3 move presence.
        let factualIssues = auditFactualAccuracy(explanation: trimmed, context: context)
        let cohesionIssues = auditCohesion(explanation: trimmed, context: context)
        if !factualIssues.isEmpty || !cohesionIssues.isEmpty {
            return GraduatedHint(
                level: context.level,
                text: cohesiveGroundedFallback(for: context),
                engineEvalDisplay: evalDisplay,
                bestMoveSAN: context.level == .reveal ? context.analysis.bestMoveSAN : nil,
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

    /// Checks a draft hint for any factual, eval, leak, or cohesion issue that warrants a single LLM self-correction pass.
    public static func detectRetryableIssues(explanation: String, context: GroundedHintContext) -> [String] {
        let trimmed = explanation.trimmingCharacters(in: .whitespacesAndNewlines)
        var issues = auditFactualAccuracy(explanation: trimmed, context: context)
        issues.append(contentsOf: auditCohesion(explanation: trimmed, context: context))

        let cp = context.analysis.evaluation.centipawnEquivalent(for: context.sideToMove)
        let lower = trimmed.lowercased()
        if cp <= -100, positiveClaims.contains(where: { lower.contains($0) }) {
            issues.append("Tone claims advantage even though evaluation is negative")
        }
        if cp >= 150, negativeClaims.contains(where: { lower.contains($0) }) {
            issues.append("Tone claims disadvantage even though evaluation is clearly positive")
        }
        if context.level < .reveal, containsMoveOrDestinationLeak(text: trimmed, context: context) {
            issues.append("Revealed the move or destination square on Level \(context.level.rawValue)")
        }
        return issues
    }

    /// Deterministically verifies that a hint does not invent tactics or false piece locations for this board.
    public static func auditFactualAccuracy(explanation: String, context: GroundedHintContext) -> [String] {
        var violations: [String] = []
        let features = context.features
        let clauses = explanation
            .components(separatedBy: CharacterSet(charactersIn: ".!?;—\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let hasAnyPin = !features.pins.isEmpty || features.recommendedMoveCreatesPin != nil || features.recommendedMoveBreaksPin
        let hasFork = !features.recommendedMoveForkTargets.isEmpty
        let hasHanging = !features.hangingPieces.isEmpty

        for clause in clauses {
            let lower = clause.lowercased()
            let negated = isNegated(lower)

            if !hasAnyPin, !negated, matchesRegex(#"\b(pin|pins|pinned|pinning)\b"#, in: lower) {
                violations.append("Hallucinated pin in clause: '\(clause)'")
            }

            if !hasFork, !negated, matchesRegex(#"\b(fork|forks|forking)\b"#, in: lower) {
                violations.append("Hallucinated fork in clause: '\(clause)'")
            }

            if !features.recommendedMoveGivesCheck, !negated,
               matchesRegex(#"\b(delivers check|gives check|with check|checkmate|mates)\b"#, in: lower)
            {
                violations.append("Hallucinated check/checkmate in clause: '\(clause)'")
            }

            if !hasHanging, !negated,
               !lower.contains("avoid leaving"),
               !lower.contains("without leaving"),
               matchesRegex(#"\b(hanging|undefended|unprotected)\b"#, in: lower)
            {
                violations.append("Hallucinated hanging/undefended piece in clause: '\(clause)'")
            }

            if context.level == .reveal,
               features.recommendedMoveCaptures == nil,
               !negated,
               !lower.contains("non-capturing"),
               !lower.hasPrefix("if "),
               !lower.contains(" if "),
               !lower.contains("after "),
               matchesRegex(#"\b(captures|capturing)\b"#, in: lower)
            {
                violations.append("Hallucinated capture on quiet move in clause: '\(clause)'")
            }

            if features.enemyDevelopedMinors == 0,
               !negated,
               matchesRegex(#"\b(opponent's pieces dominate|black's pieces dominate|white's pieces dominate|dominate the board)\b"#, in: lower)
            {
                violations.append("False claim of opponent piece dominance when opponent has 0 developed minor pieces")
            }
        }

        // Verify any explicit "<piece> on <square>" claims against pre-move, post-move, and PV squares.
        if !features.validPieceSquares.isEmpty {
            let allowedSquares = validPieceSquaresWithPV(context: context)
            if let regex = try? NSRegularExpression(pattern: #"\b(pawn|knight|bishop|rook|queen|king)\s+on\s+([a-h][1-8])\b"#, options: [.caseInsensitive]) {
                let range = NSRange(explanation.startIndex..., in: explanation)
                let matches = regex.matches(in: explanation, range: range)
                for match in matches {
                    guard let kindRange = Range(match.range(at: 1), in: explanation),
                          let sqRange = Range(match.range(at: 2), in: explanation)
                    else { continue }
                    let kind = explanation[kindRange].lowercased()
                    let sq = explanation[sqRange].lowercased()
                    let key = "\(kind) on \(sq)"
                    if !allowedSquares.contains(key) {
                        violations.append("Hallucinated piece location '\(key)'")
                    }
                }
            }
        }

        return violations
    }

    /// Verifies progression cohesion across Levels 1 -> 2 -> 3.
    public static func auditCohesion(explanation: String, context: GroundedHintContext) -> [String] {
        var violations: [String] = []
        let normalized = explanation.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        for prior in context.priorHints {
            if prior.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == normalized {
                violations.append("Level \(context.level.rawValue) repeated Level \(prior.level.rawValue) verbatim")
            }
        }

        if context.level == .reveal, !containsMoveLeak(text: explanation, bestMoveSAN: context.analysis.bestMoveSAN) {
            violations.append("Level 3 hint did not name recommended move \(context.analysis.bestMoveSAN)")
        }

        if context.level < .reveal, let movedKind = context.features.recommendedMovePieceKind {
            if movedKind == "bishop",
               !normalized.contains("bishop"),
               matchesRegex(#"\b(your knight|a knight|develop\w*\s+[^.!?]*knight|bring\w*\s+[^.!?]*knight|move\w*\s+[^.!?]*knight|get\w*\s+[^.!?]*knight)\b"#, in: normalized)
            {
                violations.append("Level \(context.level.rawValue) suggested moving a knight when the best move develops a bishop")
            } else if movedKind == "knight",
                      !normalized.contains("knight"),
                      matchesRegex(#"\b(your bishop|a bishop|develop\w*\s+[^.!?]*bishop|bring\w*\s+[^.!?]*bishop|move\w*\s+[^.!?]*bishop|get\w*\s+[^.!?]*bishop)\b"#, in: normalized)
            {
                violations.append("Level \(context.level.rawValue) suggested moving a bishop when the best move develops a knight")
            }
        }

        return violations
    }

    /// Cohesive, 100% truthful grounded explanation used for fallbacks and guard rescues.
    public static func cohesiveGroundedFallback(
        for context: GroundedHintContext,
        evalNote: String? = nil
    ) -> String {
        let features = context.features
        let side = features.sideToMove
        let topCard = HintPromptBuilder.selectCoachingCards(for: context).first
        let cue = features.nudgeFocusCue ?? "improving \(side)'s piece coordination and central influence"

        switch context.level {
        case .nudge:
            if let evalNote {
                return "\(evalNote) Focus on \(cue)."
            }
            return "Look at \(cue) in this position."

        case .idea:
            var sentences: [String] = []
            if let evalNote {
                sentences.append(evalNote)
            }
            if let topCard {
                sentences.append(topCard.positionalInsight)
            }
            sentences.append("Aim for a move that focuses on \(cue) while keeping your pieces coordinated and your king safe.")
            return sentences.joined(separator: " ")

        case .reveal:
            let san = context.analysis.bestMoveSAN
            var sentences: [String] = []
            if let evalNote {
                sentences.append(evalNote)
            }
            if let summary = features.recommendedMoveSummary {
                sentences.append("\(san) is the best move: \(summary).")
            } else {
                sentences.append("\(san) is the best move here.")
            }

            var detailParts: [String] = []
            if !features.imbalances.recommendedMoveStrategicEffects.isEmpty {
                detailParts.append("It \(features.imbalances.recommendedMoveStrategicEffects.joined(separator: " and "))")
            }
            if !features.recommendedMoveControlledCentralSquares.isEmpty {
                detailParts.append("controlling \(features.recommendedMoveControlledCentralSquares.joined(separator: " and "))")
            }
            if !detailParts.isEmpty {
                sentences.append(detailParts.joined(separator: ", ") + ".")
            } else if let topCard {
                sentences.append(topCard.positionalInsight)
            }

            if features.recommendedMoveGivesCheck {
                sentences.append("It also delivers check, forcing an immediate response.")
            } else if let newPin = features.recommendedMoveCreatesPin {
                sentences.append("It pins the opponent's \(newPin.pinnedPiece) on \(newPin.pinnedSquare) to the \(newPin.targetPiece) on \(newPin.targetSquare).")
            }
            return sentences.joined(separator: " ")
        }
    }

    // MARK: - Helpers

    private static func containsMoveOrDestinationLeak(text: String, context: GroundedHintContext) -> Bool {
        if containsMoveLeak(text: text, bestMoveSAN: context.analysis.bestMoveSAN) {
            return true
        }
        if let dest = context.features.recommendedMoveDestinationSquare {
            let escapedDest = NSRegularExpression.escapedPattern(for: dest)
            if matchesRegex(#"\b(to|on|square)\s+"# + escapedDest + #"\b"#, in: text.lowercased()) {
                return true
            }
        }
        return false
    }

    private static func containsMoveLeak(text: String, bestMoveSAN: String) -> Bool {
        let cleanMove = bestMoveSAN.trimmingCharacters(in: CharacterSet(charactersIn: "+#"))
        guard !cleanMove.isEmpty else { return false }
        let escaped = NSRegularExpression.escapedPattern(for: cleanMove)
        let pattern = "(?<![A-Za-z0-9])\(escaped)(?![A-Za-z0-9])"
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    private static func isNegated(_ lowerClause: String) -> Bool {
        matchesRegex(#"\b(no|not|none|without|neither|never|avoid|prevent|aren't|isn't|doesn't|don't|cannot|can't)\b"#, in: lowerClause)
    }

    private static func matchesRegex(_ pattern: String, in text: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    private static func validPieceSquaresWithPV(context: GroundedHintContext) -> Set<String> {
        var allowed = context.features.validPieceSquares
        guard let startPos = Position(fen: context.analysis.fen) else {
            return allowed
        }
        var board = Board(position: startPos)
        for uci in context.analysis.principalVariationUCI.prefix(4) {
            guard let parsed = EngineLANParser.parse(move: uci, for: board.position.sideToMove, in: board.position),
                  let executed = board.move(pieceAt: parsed.start, to: parsed.end)
            else {
                break
            }
            if case .promotion = board.state, let promoted = parsed.promotedPiece {
                _ = board.completePromotion(of: executed, to: promoted.kind)
            }
            for piece in board.position.pieces {
                allowed.insert("\(piece.kind.description.lowercased()) on \(piece.square.notation)")
            }
        }
        return allowed
    }
}
