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

    /// Compact system instructions tailored for Apple's ~3B on-device model to focus on coaching mindset.
    public static func compactOnDeviceInstructions(for level: HintLevel) -> String {
        let levelRole: String
        let styleExample: String
        switch level {
        case .nudge:
            levelRole = "You are an insightful chess coach giving a crisp 1-sentence Level 1 hint before the player moves."
            styleExample = "Style example (different board — NEVER copy its squares): \"Your pawn on b7 can help challenge the opponent's central control.\""
        case .idea:
            levelRole = "You are an insightful chess coach teaching the overarching strategic plan (pawn structure, central tension, king safety, or piece harmony) and asking a guiding question."
            styleExample = "Style example (different board — NEVER copy its squares): \"White holds a broad pawn center on e4 and d4. Challenging a strong pawn center with a timely pawn break prevents your pieces from getting cramped. Which pawn on your queenside can strike at that center?\""
        case .reveal:
            levelRole = "You are an insightful chess coach revealing the best move and explaining the strategic why behind it."
            styleExample = "Style example (different board — NEVER copy its squares): \"Play c5 to strike White's d4 pawn directly. Challenging the center immediately gains space for your pieces and prevents White from consolidating unopposed. Expect White to defend d4 or advance, opening lines for your queen and bishop.\""
        }
        let noLeakRule = level < .reveal
            ? "\n6. NEVER name or suggest any specific move (SAN like Nf3 or dxe5), capture target, pawn push, or destination square — save the exact move for Level 3."
            : ""
        return """
        \(levelRole)
        Rules:
        1. Coach the player's thinking (threat, principle, trade-off)—never open with praise ("Great choice", "Well done") and never say "Stockfish", "the engine", "centipawn", "principal variation", or "student".
        2. ONLY mention squares that appear in "Allowed squares" in the brief below. NEVER invent or extrapolate other squares, diagonals (like a1-h8), or files not listed.
        3. Never claim a piece moves or attacks in an impossible direction (pawns only move forward along their own file or capture diagonally 1 file over).
        4. Never write vague filler like "in question", "under analysis", "the recommended move", or "in this position".
        5. Match tone to the evaluation (frame negative evaluations as practical defense or counterplay, never winning).\(noLeakRule)
        \(styleExample)
        """
    }

    /// Builds a stripped, focused Coaching Brief for Apple's on-device Foundation Model.
    public static func buildCompactOnDevicePrompt(
        for context: GroundedHintContext,
        playbook: StrategicPlaybook = .shared
    ) -> String {
        let features = context.features
        let evalDisplay = context.analysis.evaluation.displayString(for: context.sideToMove)
        let assessment = context.analysis.evaluation.assessment(for: context.sideToMove).rawValue
        let allowedSquaresList = EvaluationConflictGuard.allowedSquares(for: context).sorted().joined(separator: ", ")

        var parts: [String] = []
        parts.append("Side to move: \(features.sideToMove)")
        parts.append("Evaluation: \(evalDisplay) (\(assessment))")
        if let opening = features.opening {
            parts.append("Opening: \(opening.eco) \(opening.name)")
        }
        if !allowedSquaresList.isEmpty {
            parts.append("Allowed squares (ONLY cite squares from this list): \(allowedSquaresList)")
        }

        switch context.level {
        case .nudge:
            if let pieceKind = features.recommendedMovePieceKind, let origin = features.recommendedMoveOriginSquare {
                parts.append("Piece to focus on: \(features.sideToMove)'s \(pieceKind) on \(origin)")
            }
            if let delta = features.move2DDelta, !delta.movingPieceUnderAttackBy.isEmpty {
                parts.append("Immediate threat: \(features.sideToMove)'s \(delta.pieceKind) on \(delta.originSquare) is under attack by \(delta.movingPieceUnderAttackBy.joined(separator: ", ")).")
            } else if let threat = context.opponentThreat {
                parts.append("Immediate threat: \(threat.description)")
            } else {
                parts.append("Immediate threat: none — you have time to improve your position.")
            }
            if let delta = features.move2DDelta {
                let filteredConcepts = Self.conceptsWithoutDestinationLeak(delta.moveVerifiedConcepts, features: features)
                if !filteredConcepts.isEmpty {
                    parts.append("Coaching theme: \(filteredConcepts.prefix(2).joined(separator: "; "))")
                } else if let cue = features.nudgeFocusCue {
                    parts.append("Goal: \(cue)")
                }
            } else if let cue = features.nudgeFocusCue {
                parts.append("Goal: \(cue)")
            }
            if let firstPin = features.pins.first {
                let pinnerOwner = firstPin.pinnerColor == features.sideToMove ? "Your (\(features.sideToMove)'s)" : "Opponent's (\(firstPin.pinnerColor)'s)"
                let targetOwner = firstPin.pinnerColor == features.sideToMove ? "opponent's" : "your (\(features.sideToMove)'s)"
                parts.append("Active tactic: \(pinnerOwner) \(firstPin.pinnerPiece) on \(firstPin.pinnerSquare) pins \(targetOwner) \(firstPin.pinnedPiece) on \(firstPin.pinnedSquare) to \(targetOwner) \(firstPin.targetPiece) on \(firstPin.targetSquare).")
            } else if let firstHanging = features.hangingPieces.first {
                let owner = firstHanging.color == features.sideToMove ? "Your (\(features.sideToMove)'s)" : "Opponent's (\(firstHanging.color)'s)"
                parts.append("Active tactic: \(owner) \(firstHanging.pieceName) on \(firstHanging.square) is undefended.")
            }
            parts.append("Task: Write ONE short sentence (8 to 15 words) pointing the player to that piece on its current square and why it matters right now. Let the player discover the destination square.")

        case .idea:
            parts.append("Game phase: \(features.imbalances.gamePhase.rawValue)")
            if let pieceKind = features.recommendedMovePieceKind, let origin = features.recommendedMoveOriginSquare {
                parts.append("Piece to focus on: \(features.sideToMove)'s \(pieceKind) on \(origin)")
            }
            if let delta = features.move2DDelta, !delta.movingPieceUnderAttackBy.isEmpty {
                parts.append("URGENT situation: Your \(delta.pieceKind) on \(delta.originSquare) is under attack by \(delta.movingPieceUnderAttackBy.joined(separator: ", ")).")
            } else if let threat = context.opponentThreat {
                parts.append("Immediate opponent threat: \(threat.description)")
            } else {
                parts.append("Immediate opponent threat: none — you have time to improve your position.")
            }
            if let delta = features.move2DDelta {
                let filteredConcepts = Self.conceptsWithoutDestinationLeak(delta.moveVerifiedConcepts, features: features)
                if !filteredConcepts.isEmpty {
                    parts.append("Coaching theme: \(filteredConcepts.joined(separator: "; "))")
                }
                if !delta.openedFiles.isEmpty {
                    parts.append("Lines that can open: \(delta.openedFiles.joined(separator: ", ")) file(s)")
                }
            } else if let cue = features.nudgeFocusCue {
                parts.append("Coaching goal: \(cue)")
            }

            var relevantSquares = Set<String>()
            if let origin = features.recommendedMoveOriginSquare { relevantSquares.insert(origin) }
            for pin in features.pins {
                relevantSquares.insert(pin.pinnerSquare)
                relevantSquares.insert(pin.pinnedSquare)
                relevantSquares.insert(pin.targetSquare)
            }
            for hp in features.hangingPieces {
                relevantSquares.insert(hp.square)
            }
            let compactNotes = compactBoardFactLines(
                for: features,
                includeMoveDetails: false,
                includeStructuralImbalances: true,
                excludedDestinationSquare: features.recommendedMoveDestinationSquare,
                relevantSquares: relevantSquares
            )
            parts.append(contentsOf: compactNotes)

            if features.pins.isEmpty {
                parts.append("Verified tactics: Pins=NONE, Forks=NONE\(features.hangingPieces.isEmpty ? ", Hanging=NONE" : "").")
            }

            if let plan = features.positionalPlan {
                parts.append("Center & structure: \(plan.centerControlSummary)")
                parts.append("Positional comparison: \(plan.comparisonSummary)")
                parts.append("The plan: \(plan.strategicPlanLine)")
                let decisionNote: String = switch plan.sharpness {
                case .forcingOnlyMove: "Only one move holds the position cleanly."
                case .clearBestPlan: "One clear strategic plan stands out."
                case .flexiblePlans: "Several playable plans exist; focus on the core positional theme."
                }
                parts.append("Decision type: \(decisionNote)")
            }

            if let topCard = selectCoachingCards(for: context, playbook: playbook).first {
                parts.append("Overarching theme (\(topCard.title)): \(topCard.positionalInsight)")
                parts.append("How to think about the move: \(topCard.moveGuidance)")
            }
            if let prior = context.priorHints.last {
                parts.append("Level 1 hint already shown: \"\(prior.text)\" (build on this without repeating it).")
            }
            parts.append("Task: Teach the overarching strategic plan (such as pawn structure, central tension, king safety, or piece harmony) in 2 to 3 sentences and ask one guiding question so the player can discover the move themselves. Do NOT suggest any specific move, capture, or destination square.")

        case .reveal:
            parts.append("Best move to reveal: \(context.analysis.bestMoveSAN)")
            parts.append("Verified move action: \(features.recommendedMoveSummary ?? context.analysis.bestMoveSAN)")

            if let delta = features.move2DDelta, !delta.movingPieceUnderAttackBy.isEmpty {
                parts.append("Immediate threat resolved: Your \(delta.pieceKind) on \(delta.originSquare) was under attack by \(delta.movingPieceUnderAttackBy.joined(separator: ", ")), and \(context.analysis.bestMoveSAN) moves it to safety on \(delta.destinationSquare).")
            } else if let threat = context.opponentThreat {
                parts.append("Opponent threat addressed: \(threat.description)")
            }
            if let alt = context.alternativeComparison {
                parts.append("Why tempting alternative falls short: \(alt.summary).")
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
                    parts.append("Coaching ideas: \(delta.moveVerifiedConcepts.joined(separator: "; ")).")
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
