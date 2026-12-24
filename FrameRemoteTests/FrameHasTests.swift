import XCTest
@testable import FrameRemote

final class FrameHasTests: XCTestCase {
    private func read(_ json: String) throws -> FrameHas {
        FrameHas(try JSONDecoder().decode(FrameState.self, from: Data(json.utf8)))
    }

    private func recorded(_ name: String) throws -> FrameHas {
        let folder = try XCTUnwrap(Bundle(for: FrameHasTests.self).url(forResource: "fixtures", withExtension: nil))
        return FrameHas(try JSONDecoder().decode(FrameState.self, from: Data(contentsOf: folder.appendingPathComponent(name + ".json"))))
    }

    // MARK: What there is

    func testAFrameWithEverything() throws {
        let all = try recorded("state")
        XCTAssertEqual(all.isScreenOn, true)
        XCTAssertNotNil(all.brightness)
        XCTAssertNotNil(all.isAutomatic)
    }

    func testAFrameWithoutASensor() throws {
        let has = try read("""
            {"media": {"screenOn": false}, "capabilities": {"brightnessButton": true, "lightSensor": false},
             "ambient": {"panelBrightness": 0, "settings": {"autoBrightness": true}}}
            """)
        XCTAssertEqual(has.isScreenOn, false)
        XCTAssertEqual(has.brightness, 1)
        XCTAssertNil(has.isAutomatic)
    }

    func testAScreenWithoutBrightness() throws {
        XCTAssertNil(try read(#"{"capabilities": {"brightnessButton": true}, "ambient": {"panelBrightness": -1}}"#).brightness)
        XCTAssertNil(try read(#"{"capabilities": {"brightnessButton": false}, "ambient": {"panelBrightness": 60}}"#).brightness)
        XCTAssertNil(try read(#"{"ambient": {"panelBrightness": 60}}"#).brightness, "An older frame does not say so")
    }

    func testAFrameThatStartsHasSaidNothingYet() throws {
        let nothing = try recorded("state-starting")
        XCTAssertEqual(nothing, FrameHas(nil))
        XCTAssertNil(nothing.isScreenOn, "Its state says yes all the same")
    }

    // MARK: The track

    func testTheKnobStaysOnTheTrack() {
        XCTAssertEqual(FrameLevel.place(1, in: 260), 20)
        XCTAssertEqual(FrameLevel.place(100, in: 260), 240)
        XCTAssertEqual(FrameLevel.at(-50, in: 260), 1)
        XCTAssertEqual(FrameLevel.at(900, in: 260), 100)
        XCTAssertEqual(FrameLevel.at(10, in: 0), 1)
        for level in 1...100 { XCTAssertEqual(FrameLevel.at(FrameLevel.place(level, in: 260), in: 260), level) }
    }

    func testTheKeysGoToTheNextTen() {
        XCTAssertEqual([1, 9, 10, 45, 50, 95, 100].map { FrameLevel.next($0, isUp: true) }, [10, 10, 20, 50, 60, 100, 100])
        XCTAssertEqual([1, 9, 10, 45, 50, 95, 100].map { FrameLevel.next($0, isUp: false) }, [1, 1, 1, 40, 40, 90, 90])
    }

    // MARK: What was not sent

    /// The line on the wall and in a panel cuts the store's words at these places.
    func testTheWordsAreTheStores() {
        XCTAssertEqual(FrameTrouble.text("Off at night", .noAnswer), "“Off at night” wasn't sent. Can't reach the frame.")
        let failure = FrameTrouble.text("Off at night", .noAnswer)
        let since = Date(timeIntervalSince1970: 0)
        let line = WallWords.line(WallNow(link: .silent(since: since), failure: failure, failureButton: "Try again"))
        XCTAssertEqual(line?.short, "“Off at night” wasn't sent.")
        XCTAssertEqual(line?.act, .failure)

        XCTAssertEqual(FrameTrouble.text("Off at night", .refused(status: 400, message: "Not like this.")), "Not like this.")
        XCTAssertEqual(FrameTrouble.text("Off at night", .refused(status: 400, message: "")), "The frame did not do it.")
    }

    func testWhatIsKnownBeforeAnythingIsSent() {
        XCTAssertNil(FrameTrouble.of(.fresh))
        XCTAssertNil(FrameTrouble.of(.asking))
        XCTAssertNil(FrameTrouble.of(.starting(phase: nil)))
        XCTAssertEqual(FrameTrouble.of(.silent(since: Date())), .noAnswer)
        XCTAssertEqual(FrameTrouble.of(.pinNeeded), .pinNeeded)
        XCTAssertFalse(FrameTrouble.canTryAgain(.refused(status: 400, message: "")))
        XCTAssertTrue(FrameTrouble.canTryAgain(.noAnswer))
    }
}
