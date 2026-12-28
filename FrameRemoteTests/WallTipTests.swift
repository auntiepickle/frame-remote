import XCTest
@testable import FrameRemote

/// The hint for somebody's first wall.
@MainActor
final class WallTipTests: XCTestCase {
    func testItGoesWhenSomethingOpensAndComesBackOnce() {
        let screen = WallScreen()
        XCTAssertFalse(screen.opensOverTip(), "Nothing was said")
        screen.say(.tip)
        XCTAssertTrue(screen.opensOverTip(), "Hardly seen")
        XCTAssertNil(screen.answer)
        screen.say(.tip)
        XCTAssertFalse(screen.opensOverTip(), "Once is enough")
        XCTAssertNil(screen.answer)
    }

    func testOneThatWasReadDoesNotComeBack() {
        let screen = WallScreen()
        screen.say(.tip)
        XCTAssertFalse(screen.opensOverTip(at: Date().addingTimeInterval(5)))
        XCTAssertNil(screen.answer)
    }

    func testAnythingElseStays() {
        let screen = WallScreen()
        screen.say(.more)
        XCTAssertFalse(screen.opensOverTip())
        XCTAssertEqual(screen.answer?.kind, .more)
    }
}
