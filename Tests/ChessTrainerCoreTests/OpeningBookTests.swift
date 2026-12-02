import ChessTrainerCore
import XCTest

final class OpeningBookTests: XCTestCase {
    func testItalianGameMatch() {
        let book = OpeningBook.shared
        XCTAssertGreaterThan(book.entryCount, 1000)

        let match = book.lookup(sanMoves: ["e4", "e5", "Nf3", "Nc6", "Bc4"])
        XCTAssertNotNil(match)
        XCTAssertEqual(match?.eco, "C50")
        XCTAssertTrue(match?.name.contains("Italian") == true)
    }

    func testSicilianMatch() {
        let match = OpeningBook.shared.lookup(sanMoves: ["e4", "c5"])
        XCTAssertNotNil(match)
        XCTAssertEqual(match?.eco, "B20")
        XCTAssertTrue(match?.name.contains("Sicilian") == true)
    }

    func testPrefixFallback() {
        let match = OpeningBook.shared.lookup(sanMoves: ["d4", "d5", "c4", "e6", "Nc3", "Nf6", "a3", "h6"])
        XCTAssertNotNil(match)
        XCTAssertTrue(match?.eco.hasPrefix("D") == true)
        XCTAssertLessThanOrEqual(match?.plyCount ?? 99, 6)
    }
}
