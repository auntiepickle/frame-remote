import XCTest
@testable import FrameRemote

final class FrameRecordTests: XCTestCase {
    private let suite = "FrameRecordTests"
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    private func makeRecord(_ name: String) -> FrameRecord {
        FrameRecord(name: name, home: FrameAddress(host: name + ".local"))
    }

    func testNothingKnownYet() {
        let book = FrameBook(defaults)
        XCTAssertEqual(book.frames, [])
        XCTAssertNil(book.currentID)
        XCTAssertNil(book.current)
    }

    func testTwoFramesStayApart() {
        var one = makeRecord("one")
        one.away = FrameAddress(host: "10.0.0.9")
        one.frameID = "eo2-1a2b"
        one.lastAddress = one.away
        one.formerWall = []
        let two = makeRecord("two")
        FrameBook(defaults).frames = [one, two]

        let book = FrameBook(defaults)
        XCTAssertEqual(book.frames, [one, two])
        XCTAssertEqual(book.current, one)
        book.currentID = two.id
        XCTAssertEqual(book.current, two)
        XCTAssertNil(book.current?.formerWall)
    }

    func testAForgottenFrameIsNoLongerTheCurrentOne() {
        let one = makeRecord("one"), two = makeRecord("two")
        let book = FrameBook(defaults)
        book.frames = [one, two]
        book.currentID = two.id
        book.frames = [one]
        XCTAssertNil(book.currentID)
        XCTAssertEqual(book.current, one)
    }

    func testTheSameIdIsKeptOnce() {
        let one = makeRecord("one")
        var again = one
        again.name = "again"
        let book = FrameBook(defaults)
        book.frames = [one, again]
        XCTAssertEqual(book.frames, [one])
    }

    func testARecordThatCannotBeReadDoesNotCostTheOthers() throws {
        let one = makeRecord("one")
        let good = String(decoding: try JSONEncoder().encode(one), as: UTF8.self)
        defaults.set(Data("[{\"name\":\"odd\"},\(good)]".utf8), forKey: "frames")
        XCTAssertEqual(FrameBook(defaults).frames, [one])
    }
}
