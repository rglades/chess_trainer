import XCTest

@MainActor
final class ChessTrainerUITests: XCTestCase {
    private struct HintAuditPayload: Decodable {
        let factualViolations: [String]
        let cohesionViolations: [String]
        let wasOverriddenByGuard: Bool
        let bestMoveSAN: String
    }

    private struct HintGrade {
        let score: Int
        let letter: String
        let flags: [String]
        let isFallback: Bool
        let wasRescuedByGuard: Bool
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - Launch & Helpers

    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting"]
        app.launch()
        return app
    }

    private func waitForTurnOrGameOver(
        _ status: XCUIElement,
        playerColor: String,
        timeout: TimeInterval = 15.0
    ) -> String? {
        let turnLabel = "\(playerColor) to move"
        let checkLabel = "\(playerColor) is in check"
        let predicate = NSPredicate(
            format: "label == %@ OR label == %@ OR label CONTAINS 'Checkmate' OR label CONTAINS 'Stalemate' OR label CONTAINS 'Draw' OR label CONTAINS 'resigned'",
            turnLabel,
            checkLabel
        )
        let exp = XCTNSPredicateExpectation(predicate: predicate, object: status)
        guard XCTWaiter.wait(for: [exp], timeout: timeout) == .completed else {
            return nil
        }
        return status.label
    }

    private func isGameOverStatus(_ label: String) -> Bool {
        label.contains("Checkmate") || label.contains("Stalemate") || label.contains("Draw") || label.contains("resigned")
    }

    private func startNewGame(app: XCUIApplication, level: Int, color: String) {
        app.buttons["newGameButton"].tap()
        XCTAssertTrue(app.navigationBars["New Game"].waitForExistence(timeout: 4), "New Game sheet did not appear")
        app.buttons[color].tap()
        app.buttons["levelButton_\(level)"].tap()
        app.buttons["Start Game"].tap()

        let status = app.staticTexts["statusMessageLabel"]
        let result = waitForTurnOrGameOver(status, playerColor: color, timeout: 15.0)
        XCTAssertNotNil(result, "Timed out waiting for \(color) to move at Level \(level)")
    }

    /// Reads live legal moves exposed under `-UITesting` and taps a non-repeating legal move on the board.
    /// Returns `true` if a move was played, or `false` if the game is already over.
    @discardableResult
    private func playLegalMove(
        app: XCUIApplication,
        playerColor: String,
        moveIndex: Int,
        recentMoves: inout [String]
    ) -> Bool {
        let status = app.staticTexts["statusMessageLabel"]
        if isGameOverStatus(status.label) {
            return false
        }

        let rawMoves = (status.value as? String) ?? ""
        let legalMoves = rawMoves.split(separator: ",").map(String.init).filter { $0.count == 4 }
        guard !legalMoves.isEmpty else {
            return false
        }

        // Prefer non-repeating moves; vary deterministically by moveIndex so games progress naturally.
        let freshMoves = legalMoves.filter { !recentMoves.suffix(4).contains($0) }
        let pool = freshMoves.isEmpty ? legalMoves : freshMoves
        let chosen = pool[moveIndex % pool.count]
        recentMoves.append(chosen)

        let from = String(chosen.prefix(2))
        let to = String(chosen.suffix(2))

        app.otherElements["square_\(from)"].tap()
        app.otherElements["square_\(to)"].tap()

        // Complete pawn promotion if the overlay appears.
        let promoteQueen = app.buttons["promote_queen"]
        if promoteQueen.waitForExistence(timeout: 0.4) {
            promoteQueen.tap()
        }

        let nextStatus = waitForTurnOrGameOver(status, playerColor: playerColor, timeout: 15.0)
        XCTAssertNotNil(nextStatus, "Stockfish hung after move \(moveIndex + 1) (\(chosen))")
        return !isGameOverStatus(nextStatus ?? "")
    }

    // MARK: - Hint Grader (A+ -> F; flag anything < B-)

    private func gradeHint(
        text: String,
        level: Int,
        isFallback: Bool,
        auditJSON: String?
    ) -> HintGrade {
        var score = 100
        var flags: [String] = []
        var wasRescued = false
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()

        if trimmed.isEmpty {
            score -= 60
            flags.append("Empty hint text")
        }
        if lower.contains("unifiedassetframework") || lower.contains("error domain") || lower.contains("model catalog") {
            score -= 50
            flags.append("Raw internal error leaked to UI")
        }

        if let rawJSON = auditJSON,
           let data = rawJSON.data(using: .utf8),
           let audit = try? JSONDecoder().decode(HintAuditPayload.self, from: data)
        {
            if !audit.factualViolations.isEmpty {
                score -= 50 * audit.factualViolations.count
                flags.append("Factual error: \(audit.factualViolations.joined(separator: "; "))")
            }
            if !audit.cohesionViolations.isEmpty {
                score -= 30 * audit.cohesionViolations.count
                flags.append("Cohesion error: \(audit.cohesionViolations.joined(separator: "; "))")
            }
            if audit.wasOverriddenByGuard {
                wasRescued = true
                score -= 8
                flags.append("Rescued by truth guard")
            }
        }

        let forbiddenTerms = ["the engine", "stockfish", "principal variation", "centipawn", "great choice", "well done", "student"]
        for term in forbiddenTerms where lower.contains(term) {
            score -= 25
            flags.append("Forbidden jargon '\(term)'")
        }

        if trimmed.contains("**") || trimmed.contains("###") {
            score -= 10
            flags.append("Unformatted markdown in hint")
        }

        if level == 1 {
            let sentences = trimmed.split(whereSeparator: { $0 == "." || $0 == "!" || $0 == "?" }).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            if sentences.count > 2 {
                score -= 15
                flags.append("Level 1 too verbose (\(sentences.count) sentences)")
            }
        }

        if level == 3 && trimmed.count < 25 {
            score -= 25
            flags.append("Level 3 explanation too short")
        }

        if isFallback {
            // Disconnected-model fallback is clearly disclosed to the user; note minor deduction (-10 -> A- max).
            score -= 10
            flags.append("Disconnected fallback used")
        }

        let clamped = max(0, min(100, score))
        let letter: String
        switch clamped {
        case 97...100: letter = "A+"
        case 93...96: letter = "A"
        case 90...92: letter = "A-"
        case 87...89: letter = "B+"
        case 83...86: letter = "B"
        case 80...82: letter = "B-"
        case 77...79: letter = "C+"
        case 73...76: letter = "C"
        case 70...72: letter = "C-"
        case 60...69: letter = "D"
        default: letter = "F"
        }

        return HintGrade(score: clamped, letter: letter, flags: flags, isFallback: isFallback, wasRescuedByGuard: wasRescued)
    }

    private func exerciseHintsAndGrade(
        app: XCUIApplication,
        eloLevel: Int,
        moveNumber: Int,
        maxHintLevel: Int,
        testMinimizeToggle: Bool = false
    ) {
        let hintButton = app.buttons["hintButton"]
        guard hintButton.exists && hintButton.isEnabled else { return }

        let hintText = app.staticTexts["hintTextLabel"]
        let hintLevelBadge = app.staticTexts["hintLevelBadge"]
        for level in 1...maxHintLevel {
            hintButton.tap()
            let levelPrefix = "Level \(level):"
            let badgePredicate = NSPredicate(format: "exists == true AND label BEGINSWITH %@", levelPrefix)
            let badgeExp = XCTNSPredicateExpectation(predicate: badgePredicate, object: hintLevelBadge)
            XCTAssertEqual(
                XCTWaiter.wait(for: [badgeExp], timeout: 15.0),
                .completed,
                "L\(eloLevel) move \(moveNumber) Hint \(level) did not finish generating"
            )
            XCTAssertTrue(hintText.waitForExistence(timeout: 5), "L\(eloLevel) move \(moveNumber) Hint \(level) text did not appear")
            XCTAssertFalse(app.staticTexts["hintErrorLabel"].exists, "Raw error shown on L\(eloLevel) move \(moveNumber) Hint \(level)")

            let text = hintText.label
            let isFallback = app.staticTexts["hintFallbackNoticeLabel"].exists
            let auditJSON = hintText.value as? String
            let grade = gradeHint(text: text, level: level, isFallback: isFallback, auditJSON: auditJSON)

            let preview = String(text.prefix(140)).replacingOccurrences(of: "\n", with: " ")
            let tag = grade.wasRescuedByGuard ? " [guard-rescued]" : ""
            XCTContext.runActivity(named: "[Matrix Elo L\(eloLevel) | Move \(moveNumber) | Hint L\(level)] Grade \(grade.letter) (\(grade.score)/100)\(tag) | \(preview)") { _ in
                XCTAssertGreaterThanOrEqual(
                    grade.score,
                    80,
                    "FLAGGED HINT (< B-): Grade \(grade.letter) (\(grade.score)) flags=\(grade.flags) text='\(text)'"
                )
            }

            if testMinimizeToggle {
                let toggle = app.buttons["hintToggleButton"]
                if toggle.exists {
                    toggle.tap() // Hide
                    let hiddenPredicate = NSPredicate(format: "exists == false")
                    let hiddenExp = XCTNSPredicateExpectation(predicate: hiddenPredicate, object: hintText)
                    XCTAssertEqual(XCTWaiter.wait(for: [hiddenExp], timeout: 2.0), .completed, "Hint text should hide when minimized")
                    // Allow the 0.2s collapse animation to finish moving the button into its collapsed position.
                    Thread.sleep(forTimeInterval: 0.35)
                    XCTAssertTrue(toggle.waitForExistence(timeout: 2.0), "Show button should remain visible when minimized")
                    toggle.tap() // Show
                    XCTAssertTrue(hintText.waitForExistence(timeout: 3.0), "Hint text should reappear when expanded")
                }
            }
        }

        // Collapse hint if expanded so board/move list stays clean
        let toggle = app.buttons["hintToggleButton"]
        if toggle.exists && hintText.exists {
            toggle.tap()
        }
    }

    private func exerciseAllSettingsAndSave(app: XCUIApplication, targetBoardTheme: String, targetPieceStyle: String) {
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 4), "Settings sheet did not open")

        // 1. App Theme (Light -> System -> Dark)
        app.buttons["Light"].tap()
        app.buttons["System"].tap()
        app.buttons["Dark"].tap()

        // 2. Board Theme picker
        let boardPicker = app.buttons["boardThemePicker"]
        if boardPicker.waitForExistence(timeout: 2) {
            boardPicker.tap()
            let themeOption = app.buttons[targetBoardTheme]
            if themeOption.waitForExistence(timeout: 2) {
                themeOption.tap()
            }
        }

        // 3. Piece Style picker
        let piecePicker = app.buttons["pieceStylePicker"]
        if piecePicker.waitForExistence(timeout: 2) {
            piecePicker.tap()
            let styleOption = app.buttons[targetPieceStyle]
            if styleOption.waitForExistence(timeout: 2) {
                styleOption.tap()
            }
        }

        // 4. Custom UCI Settings toggle on & back off
        let customToggle = app.switches["customUCIToggle"]
        if customToggle.waitForExistence(timeout: 2) {
            customToggle.tap()
            customToggle.tap()
        }

        // 5. Save
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["statusMessageLabel"].waitForExistence(timeout: 4), "Did not return to board after Save")
    }

    private func runMidGameRestartScenario(level: Int, color: String) {
        let app = launchApp()
        startNewGame(app: app, level: level, color: color)

        var recentMoves: [String] = []
        // First half: play 6 moves with rotating hints on move 3 and move 6
        for moveNum in 1...6 {
            if moveNum % 3 == 0 {
                let targetHintDepth = (moveNum == 3) ? ((level % 2 == 0) ? 2 : 1) : 3
                exerciseHintsAndGrade(
                    app: app,
                    eloLevel: level,
                    moveNumber: moveNum,
                    maxHintLevel: targetHintDepth,
                    testMinimizeToggle: moveNum == 3
                )
            }
            if !playLegalMove(app: app, playerColor: color, moveIndex: moveNum, recentMoves: &recentMoves) {
                break
            }
        }

        // Halfway through: start a New Game at the same level
        startNewGame(app: app, level: level, color: color)
        recentMoves = []

        // Continue 3 moves in the fresh game with a Hint 1->2->3 check on move 3
        for moveNum in 1...3 {
            if moveNum == 3 {
                exerciseHintsAndGrade(app: app, eloLevel: level, moveNumber: moveNum, maxHintLevel: 3)
            }
            if !playLegalMove(app: app, playerColor: color, moveIndex: moveNum + 10, recentMoves: &recentMoves) {
                break
            }
        }
    }

    // MARK: - 8-Level Simulator Test Matrix (iPhone 17e)

    /// Game 1 — Level 1 (~800 Elo): Test all settings & Save + full game with hints every 3rd move.
    func testMatrix_Level1_FullGameAndAllSettings() throws {
        let app = launchApp()
        exerciseAllSettingsAndSave(app: app, targetBoardTheme: "Ocean Teal", targetPieceStyle: "Royal Gold")
        startNewGame(app: app, level: 1, color: "White")

        var recentMoves: [String] = []
        for moveNum in 1...18 {
            if moveNum % 3 == 0 {
                let depth = ((moveNum / 3 - 1) % 3) + 1 // rotates 1, 2, 3
                exerciseHintsAndGrade(
                    app: app,
                    eloLevel: 1,
                    moveNumber: moveNum,
                    maxHintLevel: depth,
                    testMinimizeToggle: moveNum == 3
                )
            }
            if !playLegalMove(app: app, playerColor: "White", moveIndex: moveNum, recentMoves: &recentMoves) {
                break
            }
        }
    }

    /// Game 2 — Level 2 (~1100 Elo): Mid-game New Game restart (#1 of 5).
    func testMatrix_Level2_MidGameNewGame() throws {
        runMidGameRestartScenario(level: 2, color: "Black")
    }

    /// Game 3 — Level 3 (~1400 Elo): Mid-game New Game restart (#2 of 5).
    func testMatrix_Level3_MidGameNewGame() throws {
        runMidGameRestartScenario(level: 3, color: "White")
    }

    /// Game 4 — Level 4 (~1700 Elo): Mid-game New Game restart (#3 of 5).
    func testMatrix_Level4_MidGameNewGame() throws {
        runMidGameRestartScenario(level: 4, color: "Black")
    }

    /// Game 5 — Level 5 (~2000 Elo): Play with hints every 3rd move, then Resign (1 of 8).
    func testMatrix_Level5_HintsAndResign() throws {
        let app = launchApp()
        startNewGame(app: app, level: 5, color: "White")

        var recentMoves: [String] = []
        for moveNum in 1...6 {
            if moveNum % 3 == 0 {
                exerciseHintsAndGrade(
                    app: app,
                    eloLevel: 5,
                    moveNumber: moveNum,
                    maxHintLevel: moveNum == 3 ? 2 : 3,
                    testMinimizeToggle: true
                )
            }
            if !playLegalMove(app: app, playerColor: "White", moveIndex: moveNum, recentMoves: &recentMoves) {
                break
            }
        }

        let resignButton = app.buttons["resignButton"]
        if resignButton.isEnabled {
            resignButton.tap()
            let status = app.staticTexts["statusMessageLabel"]
            let predicate = NSPredicate(format: "label CONTAINS 'resigned'")
            let exp = XCTNSPredicateExpectation(predicate: predicate, object: status)
            XCTAssertEqual(XCTWaiter.wait(for: [exp], timeout: 5.0), .completed, "Status should show resignation")
            XCTAssertFalse(resignButton.isEnabled, "Resign button should be disabled after resigning")
        }
    }

    /// Game 6 — Level 6 (~2300 Elo): Mid-game New Game restart (#4 of 5).
    func testMatrix_Level6_MidGameNewGame() throws {
        runMidGameRestartScenario(level: 6, color: "Black")
    }

    /// Game 7 — Level 7 (~2700 Elo): Mid-game New Game restart (#5 of 5).
    func testMatrix_Level7_MidGameNewGame() throws {
        runMidGameRestartScenario(level: 7, color: "White")
    }

    /// Game 8 — Level 8 (~3000 Elo): Test all settings & Save + full game to completion with hints every 3rd move.
    func testMatrix_Level8_FullGameAndAllSettings() throws {
        let app = launchApp()
        exerciseAllSettingsAndSave(app: app, targetBoardTheme: "Obsidian", targetPieceStyle: "Neon Glow")
        startNewGame(app: app, level: 8, color: "White")

        var recentMoves: [String] = []
        for moveNum in 1...25 {
            if moveNum % 3 == 0 {
                let depth = ((moveNum / 3 - 1) % 3) + 1 // rotates 1, 2, 3
                exerciseHintsAndGrade(
                    app: app,
                    eloLevel: 8,
                    moveNumber: moveNum,
                    maxHintLevel: depth,
                    testMinimizeToggle: moveNum == 9
                )
            }
            if !playLegalMove(app: app, playerColor: "White", moveIndex: moveNum, recentMoves: &recentMoves) {
                break
            }
        }

        // Restore classic defaults at the end so the app is left clean.
        exerciseAllSettingsAndSave(app: app, targetBoardTheme: "Classic Green", targetPieceStyle: "Classic Solid")
    }
}
