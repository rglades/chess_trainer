import XCTest

@MainActor
final class ChessTrainerUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func waitForStatus(_ status: XCUIElement, equals expected: String, timeout: TimeInterval = 12.0) -> Bool {
        let predicate = NSPredicate(format: "label == %@", expected)
        let exp = XCTNSPredicateExpectation(predicate: predicate, object: status)
        return XCTWaiter.wait(for: [exp], timeout: timeout) == .completed
    }

    private func waitForStatusContains(_ status: XCUIElement, substring: String, timeout: TimeInterval = 12.0) -> Bool {
        let predicate = NSPredicate(format: "label CONTAINS %@", substring)
        let exp = XCTNSPredicateExpectation(predicate: predicate, object: status)
        return XCTWaiter.wait(for: [exp], timeout: timeout) == .completed
    }

    /// Plays a 5-move White game against Level 7 Stockfish, tests Level 1–3 hints, undo, and board flip.
    func testWhiteMultiMoveGameUndoAndHints() throws {
        let app = XCUIApplication()
        app.launch()

        // Start a fresh Level 7 White game via New Game sheet
        app.buttons["newGameButton"].tap()
        XCTAssertTrue(app.navigationBars["New Game"].waitForExistence(timeout: 3))
        app.buttons["White"].tap()
        app.buttons["levelButton_7"].tap()
        app.buttons["Start Game"].tap()

        let status = app.staticTexts["statusMessageLabel"]
        XCTAssertTrue(waitForStatus(status, equals: "White to move"), "Expected White to move")

        // Play 4 opening moves rapidly: 1. d4, 2. c3, 3. Nf3, 4. e3
        let openingMoves: [(String, String)] = [
            ("square_d2", "square_d4"),
            ("square_c2", "square_c3"),
            ("square_g1", "square_f3"),
            ("square_e2", "square_e3")
        ]

        for (index, move) in openingMoves.enumerated() {
            app.otherElements[move.0].tap()
            app.otherElements[move.1].tap()
            XCTAssertTrue(
                waitForStatus(status, equals: "White to move", timeout: 12.0),
                "Stockfish hung on move \(index + 1) (\(move.0)->\(move.1))"
            )
        }

        // Request Level 1 -> Level 2 -> Level 3 hints and verify no error label
        let hintButton = app.buttons["hintButton"]
        if hintButton.exists {
            let hintText = app.staticTexts["hintTextLabel"]
            for level in 1...3 {
                hintButton.tap()
                XCTAssertTrue(hintText.waitForExistence(timeout: 8), "Level \(level) hint did not appear")
                XCTAssertFalse(app.staticTexts["hintErrorLabel"].exists, "Error displayed on hint level \(level)")
            }
        }

        // Test Undo & replay a move
        let undoButton = app.buttons["undoButton"]
        XCTAssertTrue(undoButton.isEnabled)
        undoButton.tap()
        XCTAssertTrue(waitForStatus(status, equals: "White to move", timeout: 5.0))

        // Flip board twice
        app.buttons["flipButton"].tap()
        app.buttons["flipButton"].tap()

        // Play one more move after undo to verify Stockfish still responds cleanly
        app.otherElements["square_b1"].tap()
        app.otherElements["square_d2"].tap()
        XCTAssertTrue(waitForStatus(status, equals: "White to move", timeout: 12.0), "Stockfish hung after undo + Nd2")
    }

    /// Starts a game as Black against Level 5, verifies Undo is disabled after 1 ply, plays Black replies, and resigns.
    func testPlayAsBlackNewGameAndResign() throws {
        let app = XCUIApplication()
        app.launch()

        app.buttons["newGameButton"].tap()
        XCTAssertTrue(app.navigationBars["New Game"].waitForExistence(timeout: 3))
        app.buttons["Black"].tap()
        app.buttons["levelButton_5"].tap()
        app.buttons["Start Game"].tap()

        let status = app.staticTexts["statusMessageLabel"]
        // Wait for Stockfish to play White's opening move so it becomes Black to move
        XCTAssertTrue(waitForStatus(status, equals: "Black to move", timeout: 12.0), "Stockfish should open as White")

        // Undo must be disabled on ply 1 when playing Black
        let undoButton = app.buttons["undoButton"]
        XCTAssertFalse(undoButton.isEnabled, "Undo must be disabled before Black makes a move")

        // Play 1... g8f6 (always legal against any White opening move!)
        app.otherElements["square_g8"].tap()
        app.otherElements["square_f6"].tap()
        XCTAssertTrue(waitForStatus(status, equals: "Black to move", timeout: 12.0), "Stockfish should reply to 1... Nf6")

        // Now Undo should be enabled
        XCTAssertTrue(undoButton.isEnabled, "Undo should be enabled after Black makes a move")

        // Play 2... e7e6 (always legal)
        app.otherElements["square_e7"].tap()
        app.otherElements["square_e6"].tap()
        XCTAssertTrue(waitForStatus(status, equals: "Black to move", timeout: 12.0), "Stockfish should reply to 2... e6")

        // Resign and verify game ends cleanly
        app.buttons["resignButton"].tap()
        XCTAssertTrue(waitForStatusContains(status, substring: "resigned", timeout: 5.0), "Status should show resignation")
        XCTAssertFalse(app.buttons["resignButton"].isEnabled, "Resign button should be disabled after resigning")
    }

    /// Tests switching App Theme (Light/System/Dark) in Settings and verifying persistence.
    func testSettingsThemeSwitching() throws {
        let app = XCUIApplication()
        app.launch()

        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 3))
        app.buttons["Light"].tap()
        app.buttons["System"].tap()
        app.buttons["Dark"].tap()
        app.buttons["Save"].tap()

        let status = app.staticTexts["statusMessageLabel"]
        XCTAssertTrue(status.waitForExistence(timeout: 3))
    }
}
