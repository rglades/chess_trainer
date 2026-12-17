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

    private static let vagueFillerPhrases = [
        "in question",
        "under analysis",
        "the recommended move",
        "the suggested move",
        "threatened element",
        "structural integrity",
        "positional equilibrium",
        "overall positional structure",
        "overall harmony",
        "collapse under pressure",
        "tactical collapse",
        "across the battlefield",
        "core battlefield",
        "reassert control",
        "reassert influence",
        "shield the threatened",
        "undefends"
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

        let overlay = FeatureExtractor.buildBoardOverlay(
            for: context.level,
            features: context.features,
            opponentThreat: context.opponentThreat,
            pvUCI: context.analysis.principalVariationUCI
        )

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
                fallbackNotice: fallbackNotice,
                boardOverlay: overlay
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
                fallbackNotice: fallbackNotice,
                boardOverlay: overlay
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
                fallbackNotice: fallbackNotice,
                boardOverlay: overlay
            )
        }

        // 4. Verify board-level factual accuracy, Level 3 move presence, and absence of vague meta-filler.
        let factualIssues = auditFactualAccuracy(explanation: trimmed, context: context)
        let cohesionIssues = auditCohesion(explanation: trimmed, context: context)
        let hasVagueFiller = vagueFillerPhrases.contains(where: { lower.contains($0) })
        if !factualIssues.isEmpty || !cohesionIssues.isEmpty || hasVagueFiller {
            return GraduatedHint(
                level: context.level,
                text: cohesiveGroundedFallback(for: context),
                engineEvalDisplay: evalDisplay,
                bestMoveSAN: context.level == .reveal ? context.analysis.bestMoveSAN : nil,
                wasOverriddenByGuard: true,
                openingName: context.features.opening?.displayTitle,
                fallbackNotice: fallbackNotice,
                boardOverlay: overlay
            )
        }

        return GraduatedHint(
            level: context.level,
            text: trimmed,
            engineEvalDisplay: evalDisplay,
            bestMoveSAN: context.level == .reveal ? context.analysis.bestMoveSAN : nil,
            wasOverriddenByGuard: false,
            openingName: context.features.opening?.displayTitle,
            fallbackNotice: fallbackNotice,
            boardOverlay: overlay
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
        if let filler = vagueFillerPhrases.first(where: { lower.contains($0) }) {
            issues.append("Contains vague meta-filler ('\(filler)'); name the specific piece and square directly (e.g., 'your rook on f1') instead")
        }
        if context.level == .idea, !trimmed.contains("?") {
            issues.append("Level 1 Positional hint must end with a critical-thinking teaching question ('?')")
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

            if matchesRegex(#"\b[a-h][1-8]\s+file\b"#, in: lower) {
                violations.append("Invalid chess geometry ('<square> file' does not exist) in clause: '\(clause)'")
            }
            if matchesRegex(#"\bknight\b[^.!?]*\bblocked by\b"#, in: lower) {
                violations.append("Invalid chess geometry (knights jump and cannot be blocked) in clause: '\(clause)'")
            }
            if matchesRegex(#"\bknight\b[^.!?]*\bdiagonals?\b"#, in: lower) {
                violations.append("Invalid chess geometry (knights do not move along diagonals) in clause: '\(clause)'")
            }
            if !negated,
               !lower.contains("unmask"),
               !lower.contains("discovered pin"),
               !lower.contains("discovers a pin"),
               matchesRegex(#"\bknight\b[^.!?]*\b(?:pin|pins|pinning|creates a (?:new )?pin)\b"#, in: lower)
            {
                violations.append("Invalid chess geometry (knights cannot pin pieces) in clause: '\(clause)'")
            }
            if (lower.contains("a1-h8") || lower.contains("a1–h8")),
               let regex = try? NSRegularExpression(pattern: #"\b(?:pawn|knight|bishop|rook|queen|king)\s+on\s+([a-h][1-8])\b"#, options: [.caseInsensitive])
            {
                let clauseRange = NSRange(clause.startIndex..., in: clause)
                for match in regex.matches(in: clause, range: clauseRange) {
                    guard let sqRange = Range(match.range(at: 1), in: clause) else { continue }
                    let sq = clause[sqRange].lowercased()
                    let chars = Array(sq)
                    if chars.count == 2,
                       let f = chars[0].asciiValue, let r = chars[1].asciiValue,
                       (f - Character("a").asciiValue!) != (r - Character("1").asciiValue!)
                    {
                        violations.append("Invalid chess geometry ('\(sq)' is not on the a1-h8 diagonal) in clause: '\(clause)'")
                    }
                }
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

            // Verify color ownership when the hint says "your <piece> on <sq>", "opponent's <piece> on <sq>", or "<color> <piece> on <sq>".
            let owned = ownedPieceSquaresWithPV(context: context)
            if !owned.white.isEmpty || !owned.black.isEmpty {
                let friendly = (context.sideToMove == .white) ? owned.white : owned.black
                let enemy = (context.sideToMove == .white) ? owned.black : owned.white
                let fullRange = NSRange(explanation.startIndex..., in: explanation)

                if let yourRegex = try? NSRegularExpression(pattern: #"\b(your)\s+(pawn|knight|bishop|rook|queen|king)\s+on\s+([a-h][1-8])\b"#, options: [.caseInsensitive]) {
                    for match in yourRegex.matches(in: explanation, range: fullRange) {
                        guard let kindRange = Range(match.range(at: 2), in: explanation),
                              let sqRange = Range(match.range(at: 3), in: explanation)
                        else { continue }
                        let key = "\(explanation[kindRange].lowercased()) on \(explanation[sqRange].lowercased())"
                        if !friendly.contains(key) {
                            violations.append("Wrong piece ownership: claimed 'your \(key)'")
                        }
                    }
                }

                if let oppRegex = try? NSRegularExpression(pattern: #"\b(?:opponent['’]s|enemy)\s+(pawn|knight|bishop|rook|queen|king)\s+on\s+([a-h][1-8])\b"#, options: [.caseInsensitive]) {
                    for match in oppRegex.matches(in: explanation, range: fullRange) {
                        guard let kindRange = Range(match.range(at: 1), in: explanation),
                              let sqRange = Range(match.range(at: 2), in: explanation)
                        else { continue }
                        let key = "\(explanation[kindRange].lowercased()) on \(explanation[sqRange].lowercased())"
                        if !enemy.contains(key) {
                            violations.append("Wrong piece ownership: claimed opponent's '\(key)'")
                        }
                    }
                }

                if let colorRegex = try? NSRegularExpression(pattern: #"\b(white|black)(?:['’]s)?\s+(pawn|knight|bishop|rook|queen|king)\s+on\s+([a-h][1-8])\b"#, options: [.caseInsensitive]) {
                    for match in colorRegex.matches(in: explanation, range: fullRange) {
                        guard let colorRange = Range(match.range(at: 1), in: explanation),
                              let kindRange = Range(match.range(at: 2), in: explanation),
                              let sqRange = Range(match.range(at: 3), in: explanation)
                        else { continue }
                        let color = explanation[colorRange].lowercased()
                        let key = "\(explanation[kindRange].lowercased()) on \(explanation[sqRange].lowercased())"
                        let expectedSet = (color == "white") ? owned.white : owned.black
                        if !expectedSet.contains(key) {
                            violations.append("Wrong piece color: claimed '\(color) \(key)'")
                        }
                    }
                }
            }
        }

        // Strict Active-Square Allowlist: every square mentioned in prose must be one of the active squares for this turn.
        let allowlist = allowedSquares(for: context)
        if !allowlist.isEmpty {
            if let sqRegex = try? NSRegularExpression(pattern: #"\b([a-h][1-8])\b"#, options: [.caseInsensitive]) {
                let fullRange = NSRange(explanation.startIndex..., in: explanation)
                var flagged = Set<String>()
                for match in sqRegex.matches(in: explanation, range: fullRange) {
                    guard let sqRange = Range(match.range(at: 1), in: explanation) else { continue }
                    let sq = explanation[sqRange].lowercased()
                    if !allowlist.contains(sq), flagged.insert(sq).inserted {
                        violations.append("Unverified square '\(sq)' outside active-square allowlist")
                    }
                }
            }
        }

        // Catch impossible long-range "from X to Y" line-pressure claims by pawns or knights.
        for clause in clauses {
            let lower = clause.lowercased()
            if !isNegated(lower),
               matchesRegex(#"\b(pawn|knight)\b[^.!?;]*?\bfrom\s+[a-h][1-8]\s+to\s+[a-h][1-8]\b"#, in: lower),
               !matchesRegex(#"\b(move|moves|moving|jump|jumps|jumping|advance|advances|advancing|relocat\w+|step\w*)(?:\s+\w+){0,3}\s+from\s+[a-h][1-8]\s+to\s+[a-h][1-8]\b"#, in: lower)
            {
                violations.append("Invalid chess geometry (pawns and knights do not exert long-range line pressure) in clause: '\(clause)'")
            }
        }

        // Real Attack-Map Verification: verify explicit "<piece> on <orig> attacks/defends/pins <dest>" claims against ChessKit geometry.
        if let startPos = Position(fen: context.analysis.fen) {
            var postPos: Position?
            if context.level == .reveal, let bestMove = Move(san: context.analysis.bestMoveSAN, position: startPos) {
                var afterBoard = Board(position: startPos)
                if let executed = afterBoard.move(pieceAt: bestMove.start, to: bestMove.end) {
                    if case .promotion = afterBoard.state, let promoted = bestMove.promotedPiece {
                        _ = afterBoard.completePromotion(of: executed, to: promoted.kind)
                    }
                    postPos = afterBoard.position
                }
            }

            let attackClaimPattern = #"\b(pawn|knight|bishop|rook|queen|king)\s+on\s+([a-h][1-8])\b[^.!?;,]*?\b(attacks|attacking|threatens|threatening|defends|defending|guards|guarding|pins|pinning)\b[^.!?;,]*?\b([a-h][1-8])\b"#
            if let attackRegex = try? NSRegularExpression(pattern: attackClaimPattern, options: [.caseInsensitive]) {
                for clause in clauses {
                    let lower = clause.lowercased()
                    guard !isNegated(lower), !lower.hasPrefix("if "), !lower.hasPrefix("after ") else { continue }
                    let clauseRange = NSRange(clause.startIndex..., in: clause)
                    for match in attackRegex.matches(in: clause, range: clauseRange) {
                        guard let kindRange = Range(match.range(at: 1), in: clause),
                              let origRange = Range(match.range(at: 2), in: clause),
                              let destRange = Range(match.range(at: 4), in: clause)
                        else { continue }
                        let kind = clause[kindRange].lowercased()
                        let orig = clause[origRange].lowercased()
                        let dest = clause[destRange].lowercased()
                        guard orig != dest else { continue }

                        let preTargets = FeatureExtractor.squaresAttackedByPiece(at: orig, in: startPos)
                        let postTargets = postPos.map { FeatureExtractor.squaresAttackedByPiece(at: orig, in: $0) } ?? []
                        if !preTargets.contains(dest) && !postTargets.contains(dest) {
                            violations.append("False attack/defense claim: \(kind) on \(orig) does not attack or guard \(dest)")
                        }
                    }
                }
            }
        }

        // 2D Legal Piece-Movement & Target Geometry Check: catch impossible moves like "pawn on c7 ... toward e6".
        if let startPos = Position(fen: context.analysis.fen) {
            let geomPattern = #"\b(pawn|knight|bishop|rook|queen|king)\s+on\s+([a-h][1-8])\b[^.!?;,]*?\b(advance|advances|advancing|move|moves|moving|push|pushes|pushing|retreat|retreats|heading|head|go|goes|toward|towards|to|into|onto|reach|reaches|attack|attacks|attacking|challenge|challenges|strike|strikes|eye|eyes|control|controls|pin|pins)\b[^.!?;,]*?\b([a-h][1-8])\b"#
            if let geomRegex = try? NSRegularExpression(pattern: geomPattern, options: [.caseInsensitive]) {
                for clause in clauses {
                    let lowerClause = clause.lowercased()
                    guard !lowerClause.contains("attacked by"),
                          !lowerClause.contains("attack by"),
                          !lowerClause.contains("threatened by"),
                          !lowerClause.contains("pressure from")
                    else { continue }
                    let clauseRange = NSRange(clause.startIndex..., in: clause)
                    for match in geomRegex.matches(in: clause, range: clauseRange) {
                        guard let kindRange = Range(match.range(at: 1), in: clause),
                              let origRange = Range(match.range(at: 2), in: clause),
                              let verbRange = Range(match.range(at: 3), in: clause),
                              let destRange = Range(match.range(at: 4), in: clause)
                        else { continue }
                        let kind = clause[kindRange].lowercased()
                        let orig = clause[origRange].lowercased()
                        let verb = clause[verbRange].lowercased()
                        let dest = clause[destRange].lowercased()
                        guard orig != dest else { continue }
                        let origSq = Square(orig)
                        let destSq = Square(dest)

                        let f1 = origSq.file.number
                        let r1 = origSq.rank.value
                        let f2 = destSq.file.number
                        let r2 = destSq.rank.value
                        let df = abs(f2 - f1)
                        let dr = abs(r2 - r1)

                        switch kind {
                        case "pawn":
                            let pieceColor = startPos.piece(at: origSq)?.color ?? context.sideToMove
                            let dir = (pieceColor == .white) ? 1 : -1
                            if (r2 - r1) * dir <= 0 {
                                violations.append("Invalid pawn geometry: \(orig) cannot move/attack backward toward \(dest)")
                            } else if ["advance", "advances", "advancing", "push", "pushes", "pushing", "move", "moves", "moving"].contains(verb), df != 0 {
                                if !clause.lowercased().contains("captur") && !clause.lowercased().contains("take") {
                                    violations.append("Invalid pawn geometry: pawn on \(orig) cannot advance along a different file to \(dest)")
                                }
                            } else if df > 1 {
                                violations.append("Invalid pawn geometry: pawn on \(orig) cannot reach or challenge \(dest)")
                            }
                        case "bishop":
                            let isDark1 = (f1 + r1) % 2 == 0
                            let isDark2 = (f2 + r2) % 2 == 0
                            if isDark1 != isDark2 {
                                violations.append("Invalid bishop geometry: bishop on \(orig) cannot reach or control opposite-color square \(dest)")
                            } else if ["attack", "attacks", "attacking", "control", "controls", "eye", "eyes", "pin", "pins"].contains(verb),
                                      df != dr
                            {
                                violations.append("Invalid bishop geometry: bishop on \(orig) is not on the same diagonal as \(dest)")
                            }
                        case "knight":
                            if ["jump", "jumps", "land", "lands", "attack", "attacks", "attacking", "control", "controls"].contains(verb),
                               context.level < .reveal,
                               !((df == 1 && dr == 2) || (df == 2 && dr == 1))
                            {
                                violations.append("Invalid knight geometry: knight on \(orig) does not reach \(dest) in one move")
                            }
                        default:
                            break
                        }
                    }
                }
            }

            // Friendly-vs-enemy verb polarity check:
            // Side to move cannot "attack/target/threaten/capture" its own pieces,
            // and does not "defend/protect/guard" the opponent's pieces.
            let enemyColorWord = (context.sideToMove == .white) ? "black" : "white"
            let attackPolarityPattern = #"\b(attack|attacks|attacking|target|targets|targeting|threaten|threatens|threatening|capture|captures|capturing)\s+(?:the\s+|your\s+|white'?s\s+|black'?s\s+)?(?:(?:pawn|knight|bishop|rook|queen|king)\s+on\s+([a-h][1-8])\b|([a-h][1-8])\s+(?:pawn|knight|bishop|rook|queen|king)\b|([a-h][1-8])\b(?!\s+square))"#
            let defendPolarityPattern = #"\b(defend|defends|defending|protect|protects|protecting|guard|guards|guarding)\s+(?:the\s+|your\s+|white'?s\s+|black'?s\s+|opponent'?s\s+)?(?:(?:pawn|knight|bishop|rook|queen|king)\s+on\s+([a-h][1-8])\b|([a-h][1-8])\s+(?:pawn|knight|bishop|rook|queen|king)\b)"#

            if let attackRegex = try? NSRegularExpression(pattern: attackPolarityPattern, options: [.caseInsensitive]),
               let defendRegex = try? NSRegularExpression(pattern: defendPolarityPattern, options: [.caseInsensitive])
            {
                for clause in clauses {
                    let lowerClause = clause.lowercased()
                    guard !lowerClause.contains("attacked by"),
                          !lowerClause.contains("attack by"),
                          !lowerClause.contains("threatened by"),
                          !lowerClause.contains("pressure from")
                    else { continue }

                    let clauseRange = NSRange(clause.startIndex..., in: clause)

                    for match in attackRegex.matches(in: clause, range: clauseRange) {
                        guard let verbRange = Range(match.range(at: 1), in: clause) else { continue }
                        let prefixBeforeVerb = clause[..<verbRange.lowerBound].lowercased()
                        if prefixBeforeVerb.contains(enemyColorWord)
                            || prefixBeforeVerb.contains("opponent")
                            || prefixBeforeVerb.contains("enemy")
                        {
                            continue
                        }
                        let sqRange = Range(match.range(at: 2), in: clause)
                            ?? Range(match.range(at: 3), in: clause)
                            ?? Range(match.range(at: 4), in: clause)
                        guard let sqRange else { continue }
                        let targetSq = clause[sqRange].lowercased()
                        if targetSq == features.recommendedMoveOriginSquare { continue }
                        if let piece = startPos.piece(at: Square(targetSq)),
                           piece.color == context.sideToMove
                        {
                            violations.append("Friendly-fire claim: \(features.sideToMove) cannot attack its own \(piece.kind) on \(targetSq)")
                        }
                    }

                    for match in defendRegex.matches(in: clause, range: clauseRange) {
                        guard let verbRange = Range(match.range(at: 1), in: clause) else { continue }
                        let prefixBeforeVerb = clause[..<verbRange.lowerBound].lowercased()
                        if prefixBeforeVerb.contains(enemyColorWord)
                            || prefixBeforeVerb.contains("opponent")
                            || prefixBeforeVerb.contains("enemy")
                        {
                            continue
                        }
                        let sqRange = Range(match.range(at: 2), in: clause)
                            ?? Range(match.range(at: 3), in: clause)
                        guard let sqRange else { continue }
                        let targetSq = clause[sqRange].lowercased()
                        if let piece = startPos.piece(at: Square(targetSq)),
                           piece.color != context.sideToMove
                        {
                            violations.append("Wrong-color defense claim: \(features.sideToMove) does not defend the opponent's \(piece.kind) on \(targetSq)")
                        }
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
        let topCard = HintPromptBuilder.selectCoachingCards(for: context).first

        switch context.level {
        case .idea:
            var sentences: [String] = []
            if let evalNote {
                sentences.append(evalNote)
            }
            sentences.append(HintPromptBuilder.verifiedLevel2BoardLead(for: context))
            if let delta = features.move2DDelta, delta.isDefensiveRetreat {
                sentences.append("Capablanca: When a piece is attacked, look for a safe square that keeps it active instead of retreating passively.")
                sentences.append(HintPromptBuilder.verifiedTeachingQuestion(for: context))
                return sentences.joined(separator: " ")
            }
            if let topCard {
                let master = HintPromptBuilder.classicalMasterName(for: topCard)
                sentences.append("\(master): \(topCard.positionalInsight)")
            }
            sentences.append(HintPromptBuilder.verifiedTeachingQuestion(for: context))
            return sentences.joined(separator: " ")

        case .reveal:
            var sentences: [String] = []
            if let evalNote {
                sentences.append(evalNote)
            }
            sentences.append(HintPromptBuilder.verifiedLevel3MoveLead(for: context))

            if let alt = context.alternativeComparison {
                sentences.append("\(alt.summary).")
            }

            if let delta = features.move2DDelta {
                var deltaParts: [String] = []
                if !delta.newlyAttackedEnemies.isEmpty {
                    deltaParts.append("It targets \(delta.newlyAttackedEnemies.joined(separator: " and "))")
                }
                if !delta.newlyDefendedFriendlies.isEmpty {
                    deltaParts.append("defends \(delta.newlyDefendedFriendlies.joined(separator: " and "))")
                }
                if !delta.openedFiles.isEmpty {
                    deltaParts.append("opens the \(delta.openedFiles.joined(separator: "/")) file")
                }
                if !deltaParts.isEmpty {
                    let joined = deltaParts.joined(separator: ", ")
                    let sentence = joined.hasPrefix("It ") ? joined : "It \(joined)"
                    sentences.append(sentence + ".")
                } else if let topCard {
                    let master = HintPromptBuilder.classicalMasterName(for: topCard)
                    sentences.append("\(master): \(topCard.positionalInsight)")
                }
            } else if let topCard {
                let master = HintPromptBuilder.classicalMasterName(for: topCard)
                sentences.append("\(master): \(topCard.positionalInsight)")
            }

            if features.recommendedMoveGivesCheck {
                sentences.append("It also delivers check, forcing an immediate response.")
            } else if let newPin = features.recommendedMoveCreatesPin {
                if newPin.pinnerSquare != features.recommendedMoveDestinationSquare,
                   let origin = features.recommendedMoveOriginSquare
                {
                    sentences.append("Leaving \(origin) unmasks your \(newPin.pinnerPiece) on \(newPin.pinnerSquare), pinning the opponent's \(newPin.pinnedPiece) on \(newPin.pinnedSquare) to the \(newPin.targetPiece) on \(newPin.targetSquare).")
                } else {
                    sentences.append("Your \(newPin.pinnerPiece) on \(newPin.pinnerSquare) pins the opponent's \(newPin.pinnedPiece) on \(newPin.pinnedSquare) to the \(newPin.targetPiece) on \(newPin.targetSquare).")
                }
            }
            return sentences.joined(separator: " ")
        }
    }

    // MARK: - Helpers

    private static func splitSentences(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        for ch in text {
            current.append(ch)
            if ch == "." || ch == "!" || ch == "?" {
                let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    result.append(trimmed)
                }
                current = ""
            }
        }
        let remainder = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !remainder.isEmpty {
            result.append(remainder)
        }
        return result
    }

    private static func containsMoveOrDestinationLeak(text: String, context: GroundedHintContext) -> Bool {
        if containsMoveLeak(text: text, bestMoveSAN: context.analysis.bestMoveSAN) {
            return true
        }
        let uci = context.analysis.bestMoveUCI.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if uci.count >= 4, text.lowercased().contains(uci) {
            return true
        }

        if let dest = context.features.recommendedMoveDestinationSquare,
           dest != context.features.recommendedMoveOriginSquare
        {
            let lowerText = text.lowercased()
            let escapedDest = NSRegularExpression.escapedPattern(for: dest)
            let directActionPattern = #"\b(to|on|onto|into|at|square|capture|captures|capturing|take|takes|taking|exchange|exchanging|push|pushing|advance|advancing|play|playing|move|moving|land|landing|occupy|occupying|grab|win|winning|trade|trading)\s+(?:the\s+)?(?:opponent's\s+|enemy\s+|black's\s+|white's\s+)?(?:(?:pawn|knight|bishop|rook|queen)\s+(?:on\s+|at\s+)?)?"# + escapedDest + #"\b"#
            if matchesRegex(directActionPattern, in: lowerText) {
                return true
            }

            let actionVerbs = #"\b(capture|captures|capturing|take|takes|taking|exchange|exchanging|trade|trading|push|pushing|advance|advancing|play|playing|move to|resolve)\b"#
            for sentence in splitSentences(lowerText) {
                if matchesRegex(#"\b"# + escapedDest + #"\b"#, in: sentence),
                   matchesRegex(actionVerbs, in: sentence)
                {
                    return true
                }
            }
        }

        if let position = Position(fen: context.analysis.fen) {
            let punctuation = CharacterSet(charactersIn: ".,?!:;\"'()[]")
            let rawTokens = text.split(whereSeparator: { $0.isWhitespace })
            let bareSquareVerbs: Set<String> = ["play", "push", "advance", "try", "consider", "with", "like"]
            for index in rawTokens.indices {
                let token = String(rawTokens[index]).trimmingCharacters(in: punctuation)
                guard token.count >= 2, token.count <= 7 else { continue }
                if token.count == 2 {
                    let isLowerSquare = token.allSatisfy { $0.isLowercase || $0.isNumber }
                    if isLowerSquare {
                        let prev = index > 0
                            ? String(rawTokens[index - 1]).trimmingCharacters(in: punctuation).lowercased()
                            : ""
                        guard bareSquareVerbs.contains(prev) else { continue }
                    }
                }
                if Move(san: token, position: position) != nil {
                    return true
                }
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

    private static func ownedPieceSquaresWithPV(context: GroundedHintContext) -> (white: Set<String>, black: Set<String>) {
        var white: Set<String> = []
        var black: Set<String> = []
        guard let startPos = Position(fen: context.analysis.fen) else {
            return (white, black)
        }

        func record(_ position: Position) {
            for piece in position.pieces {
                let key = "\(piece.kind.description.lowercased()) on \(piece.square.notation)"
                if piece.color == .white {
                    white.insert(key)
                } else {
                    black.insert(key)
                }
            }
        }

        record(startPos)

        if let bestMove = Move(san: context.analysis.bestMoveSAN, position: startPos) {
            var afterBest = Board(position: startPos)
            if let executed = afterBest.move(pieceAt: bestMove.start, to: bestMove.end) {
                if case .promotion = afterBest.state, let promoted = bestMove.promotedPiece {
                    _ = afterBest.completePromotion(of: executed, to: promoted.kind)
                }
                record(afterBest.position)
            }
        }

        var pvBoard = Board(position: startPos)
        for uci in context.analysis.principalVariationUCI.prefix(4) {
            guard let parsed = EngineLANParser.parse(move: uci, for: pvBoard.position.sideToMove, in: pvBoard.position),
                  let executed = pvBoard.move(pieceAt: parsed.start, to: parsed.end)
            else {
                break
            }
            if case .promotion = pvBoard.state, let promoted = parsed.promotedPiece {
                _ = pvBoard.completePromotion(of: executed, to: promoted.kind)
            }
            record(pvBoard.position)
        }

        return (white, black)
    }

    /// Returns ONLY the 2–6 active squares grounded for the given hint level (bystander squares like a1/h8 are excluded).
    public static func allowedSquares(for context: GroundedHintContext) -> Set<String> {
        guard let startPos = Position(fen: context.analysis.fen) else {
            return []
        }
        var allowed = Set<String>()

        func insertSquares(from strings: [String]) {
            guard let sqRegex = try? NSRegularExpression(pattern: #"\b([a-h][1-8])\b"#, options: [.caseInsensitive]) else {
                return
            }
            for str in strings {
                let range = NSRange(str.startIndex..., in: str)
                for match in sqRegex.matches(in: str, range: range) {
                    if let sqRange = Range(match.range(at: 1), in: str) {
                        allowed.insert(str[sqRange].lowercased())
                    }
                }
            }
        }

        // 1. Focus piece origin
        if let origin = context.features.recommendedMoveOriginSquare {
            allowed.insert(origin)
        }

        // 2. Active threats & tactics
        if let attackers = context.features.move2DDelta?.movingPieceUnderAttackBy {
            insertSquares(from: attackers)
        }
        if let threat = context.opponentThreat {
            allowed.insert(threat.fromSquare)
            allowed.insert(threat.toSquare)
        }
        for pin in context.features.pins {
            allowed.insert(pin.pinnerSquare)
            allowed.insert(pin.pinnedSquare)
            allowed.insert(pin.targetSquare)
        }
        for hp in context.features.hangingPieces {
            allowed.insert(hp.square)
            insertSquares(from: hp.attackedBy)
        }

        // 3. Structural targets (central pawns & pawn breaks)
        for central in ["d4", "e4", "d5", "e5"] {
            if let piece = startPos.piece(at: Square(central)), piece.kind == .pawn {
                allowed.insert(central)
            }
        }
        if let plan = context.features.positionalPlan {
            for brk in plan.friendlyPawnBreaks.prefix(2) {
                allowed.insert(brk.pawnSquare)
                allowed.formUnion(brk.targetEnemyPawns)
            }
        }
        if context.sideToMove == .white {
            allowed.formUnion(context.features.imbalances.whiteBadBishops)
        } else {
            allowed.formUnion(context.features.imbalances.blackBadBishops)
        }

        // 4. Level 3 only: destination, targets, and alternative comparison squares
        if context.level == .reveal {
            if let dest = context.features.recommendedMoveDestinationSquare {
                allowed.insert(dest)
            }
            allowed.formUnion(context.features.recommendedMoveControlledCentralSquares)
            if let delta = context.features.move2DDelta {
                allowed.formUnion(delta.newlyAttackedEnemySquares)
                insertSquares(from: delta.newlyDefendedFriendlies)
            }
            if let newPin = context.features.recommendedMoveCreatesPin {
                allowed.insert(newPin.pinnerSquare)
                allowed.insert(newPin.pinnedSquare)
                allowed.insert(newPin.targetSquare)
            }
            insertSquares(from: context.features.recommendedMoveForkTargets)
            if let alt = context.alternativeComparison {
                var altStrings = [alt.summary, alt.alternativeSAN]
                if let reply = alt.opponentReplySAN { altStrings.append(reply) }
                insertSquares(from: altStrings)
            }
        } else if let dest = context.features.recommendedMoveDestinationSquare,
                  dest != context.features.recommendedMoveOriginSquare,
                  startPos.piece(at: Square(dest)) == nil
        {
            allowed.remove(dest)
        }

        return allowed
    }

    /// Scores a candidate LLM hint for Best-of-N selection (negative if any guard/retryable issue exists).
    public static func scoreCandidate(_ explanation: String, context: GroundedHintContext) -> Int {
        let trimmed = explanation.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return -500 }

        let issues = detectRetryableIssues(explanation: trimmed, context: context)
        if !issues.isEmpty {
            return -100 * issues.count
        }

        let lower = trimmed.lowercased()
        var score = 20 // Base score for passing all guard checks

        if let origin = context.features.recommendedMoveOriginSquare,
           matchesRegex(#"\b"# + NSRegularExpression.escapedPattern(for: origin) + #"\b"#, in: lower)
        {
            score += 25
        } else if let kind = context.features.recommendedMovePieceKind, lower.contains(kind) {
            score += 15
        }

        if let plan = context.features.positionalPlan {
            let hits = plan.planKeywords.filter { !$0.isEmpty && lower.contains($0.lowercased()) }.count
            score += min(hits * 10, 30)
        }

        let sentences = splitSentences(trimmed).count
        switch context.level {
        case .idea:
            if (2...3).contains(sentences) && trimmed.hasSuffix("?") {
                score += 25
            } else if trimmed.contains("?") {
                score += 15
            }
        case .reveal:
            if sentences >= 2 && containsMoveLeak(text: trimmed, bestMoveSAN: context.analysis.bestMoveSAN) {
                score += 25
            }
        }

        return score
    }
}
