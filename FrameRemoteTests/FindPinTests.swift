import UIKit
import XCTest
@testable import FrameRemote

final class FindPinTests: XCTestCase {
    private func typed(_ digits: String) -> PinEntry {
        var entry = PinEntry()
        for digit in digits { entry.press(digit) }
        return entry
    }

    func testFourToTwelveDigits() {
        XCTAssertFalse(typed("123").isEnough)
        XCTAssertTrue(typed("1234").isEnough)
        XCTAssertEqual(typed("1234567890123").digits, "123456789012", "One more than there can be does nothing")
        XCTAssertEqual(typed("1a2٣").digits, "12", "Only the digits that the frame knows")

        var entry = typed("123")
        entry.unlock()
        XCTAssertNil(entry.asked)
        entry.press("4")
        entry.unlock()
        XCTAssertEqual(entry.asked, PinEntry.Try(digits: "1234", count: 1))
    }

    func testAWrongPIN() {
        var entry = typed("1234")
        entry.unlock()
        entry.failed(.pinNeeded)
        XCTAssertEqual(entry.digits, "")
        XCTAssertEqual(entry.misses, 1)
        XCTAssertNil(entry.asked)
        XCTAssertEqual(FindWords.line(entry), "That PIN isn't right. Try again.")
        entry.press("9")
        XCTAssertNil(FindWords.line(entry))
    }

    func testNoAnswerIsNotAWrongPIN() {
        let errors: [FrameError] = [.noAnswer, .busy, .starting(phase: nil), .networkRefused, .refused(status: 429, message: "Wait.")]
        for error in errors {
            var entry = typed("1234")
            entry.unlock()
            entry.failed(error)
            XCTAssertEqual(entry.digits, "1234")
            XCTAssertEqual(entry.misses, 0)
            XCTAssertNotEqual(FindWords.line(entry), "That PIN isn't right. Try again.")
            XCTAssertNotNil(FindWords.line(entry))
            entry.unlock()
            XCTAssertEqual(entry.asked?.count, 2, "The same digits once more are another try")
        }
    }

    func testTypingOnWhileItAsks() {
        var entry = typed("1234")
        entry.unlock()
        XCTAssertEqual(FindWords.line(entry), "Asking the frame…")
        entry.delete()
        XCTAssertNil(entry.asked)
        entry.failed(.pinNeeded)
        XCTAssertEqual(entry.digits, "123", "The answer was about other digits")
    }

    func testPasting() {
        var entry = typed("12")
        entry.paste(" 4711\n")
        XCTAssertEqual(entry.digits, "4711")
        entry.paste("The PIN is 12")
        XCTAssertEqual(entry.digits, "4711")
        XCTAssertNotNil(FindWords.line(entry))
        entry.delete()
        XCTAssertNil(FindWords.line(entry))
    }

    func testOnlyTheNumberIsSpoken() {
        XCTAssertEqual(FindWords.typed(0), "No digits typed")
        XCTAssertEqual(FindWords.typed(1), "1 digit typed")
        XCTAssertEqual(FindWords.typed(4), "4 digits typed")
    }

    func testTheSymbolForPastingIsThere() {
        XCTAssertNotNil(UIImage(systemName: "doc.on.clipboard"))
    }
}
