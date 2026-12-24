import XCTest
@testable import FrameRemote

final class NightTimesTests: XCTestCase {
    /// What the wheels are given and what they give back is the same minute, in any zone the phone may be in.
    func testEachMinuteOfTheDay() {
        for minute in 0..<1440 { XCTAssertEqual(NightClock.minute(NightClock.date(minute)), minute) }
    }

    /// Two times never look alike: whether the phone counts to 12 or to 24.
    func testTheWords() {
        XCTAssertNotEqual(NightClock.text(7 * 60), NightClock.text(19 * 60))
        XCTAssertNotEqual(NightClock.text(0), NightClock.text(12 * 60))
        XCTAssertTrue(NightClock.text(22 * 60 + 35).contains(35.formatted()))
    }
}
