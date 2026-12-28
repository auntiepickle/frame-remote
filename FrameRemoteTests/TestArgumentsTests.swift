import XCTest
@testable import FrameRemote

final class TestArgumentsTests: XCTestCase {
    func testAll() {
        let all = TestArguments(["app", "-testReset", "-testHost", "localhost:8080", "-testAway", "10.0.0.9:81", "-testPIN",
                                 "1234", "-testOpen", "games", "-testWindow", "400x834", "-testFind", "localhost:8081",
                                 "-testReady", "-testEmpty", "-testStill"])
        XCTAssertTrue(all.isReset)
        XCTAssertTrue(all.getsReady)
        XCTAssertTrue(all.countsEmpty)
        XCTAssertTrue(all.isStill)
        XCTAssertEqual(all.host, FrameAddress(host: "localhost"))
        XCTAssertEqual(all.away, FrameAddress(host: "10.0.0.9", port: 81))
        XCTAssertEqual(all.pin, "1234")
        XCTAssertEqual(all.find, FrameAddress(host: "localhost", port: 8081))
        XCTAssertEqual(all.open, .games)
        XCTAssertEqual(all.window, CGSize(width: 400, height: 834))
    }

    func testNone() {
        let none = TestArguments(["app", "-testOpen", "cellar", "-testWindow", "wide", "-testHost"])
        XCTAssertFalse(none.isReset)
        XCTAssertFalse(none.getsReady)
        XCTAssertFalse(none.countsEmpty)
        XCTAssertFalse(none.isStill)
        XCTAssertNil(none.host)
        XCTAssertNil(none.find)
        XCTAssertNil(none.open)
        XCTAssertNil(none.window)
    }
}
