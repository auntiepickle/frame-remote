import XCTest
@testable import FrameRemote

final class FindFlowTests: XCTestCase {
    private let usual = FrameAddress(host: "eo2.local")
    private let other = FrameAddress(host: "10.0.0.20")

    private func state(app: String = "", media: String = #""screenOn": true"#, rest: String = "") throws -> FrameState {
        let json = #"{"app": {"version": "1.4.0"\#(app)}, "media": {\#(media)}\#(rest)}"#
        return try JSONDecoder().decode(FrameState.self, from: Data(json.utf8))
    }

    private let lake = #""screenOn": true, "current": {"key": "a", "title": "The lake", "mtime": 7.5}"#

    private func page(_ flow: FindFlow, isFirst: Bool = true) -> FindPage {
        FindWords.page(flow, isFirst: isFirst, device: "iPhone")
    }

    // MARK: The steps

    func testStraightToAFrame() throws {
        var flow = FindFlow()
        XCTAssertNil(flow.search, "Nothing is asked before somebody taps")
        flow.look()
        XCTAssertEqual(flow.step, .looking)
        XCTAssertEqual(flow.search, FindFlow.Search(address: nil, count: 1))
        flow.answered(try state(media: lake), at: usual)
        guard case .found(let frame) = flow.step else { return XCTFail("It is found") }
        XCTAssertEqual(frame.shows, .piece("The lake"))
        XCTAssertEqual(frame.key, "a")
        XCTAssertEqual(frame.t, 7)
        XCTAssertFalse(flow.isAsking)
    }

    func testNotFoundAndAgain() {
        var flow = FindFlow()
        flow.look()
        flow.isSlow = true
        flow.failed(.noAnswer)
        XCTAssertEqual(flow.step, .nowhere(.noAnswer))
        XCTAssertNil(flow.search)
        flow.look()
        XCTAssertEqual(flow.search?.count, 2, "Another search is another task")
        XCTAssertFalse(flow.isSlow)
    }

    func testWhatIsTypedStays() throws {
        var flow = FindFlow()
        flow.type()
        flow.typed = "no address"
        flow.connect()
        XCTAssertEqual(flow.trouble, .noAddress)
        XCTAssertNil(flow.search)

        flow.typed = "10.0.0.20"
        XCTAssertNil(flow.trouble, "Whoever types on has read it")
        flow.connect()
        XCTAssertEqual(flow.search?.address, other)
        flow.failed(.noAnswer)
        XCTAssertEqual(flow.step, .typing)
        XCTAssertEqual(flow.trouble, .failed(.noAnswer))
        flow.look()
        flow.failed(.noAnswer)
        flow.type()
        XCTAssertEqual(flow.typed, "10.0.0.20")
        XCTAssertNil(flow.trouble)

        flow.connect()
        flow.answered(try state(media: lake), at: other)
        flow.type()
        XCTAssertEqual(flow.typed, "10.0.0.20", "Also after No")
    }

    func testTypingOnEndsAQuestion() {
        var flow = FindFlow()
        flow.type()
        flow.typed = "10.0.0.2"
        flow.connect()
        XCTAssertTrue(flow.isAsking)
        flow.typed = "10.0.0.20"
        XCTAssertFalse(flow.isAsking)
        flow.failed(.noAnswer)
        XCTAssertNil(flow.trouble, "This answer came too late")
    }

    func testRefusedGoesOnByItself() {
        var flow = FindFlow()
        flow.look()
        flow.failed(.networkRefused)
        XCTAssertEqual(flow.step, .refused)
        XCTAssertTrue(flow.isAsking, "Quietly")
        flow.goOn()
        XCTAssertEqual(flow.step, .looking)

        flow.type()
        flow.typed = "10.0.0.20"
        flow.connect()
        flow.failed(.networkRefused)
        flow.goOn()
        XCTAssertEqual(flow.step, .typing)
        XCTAssertEqual(flow.search?.address, other)
    }

    // MARK: The words

    func testEveryPageHasAWayOnAndFewWords() throws {
        var pages = [page(FindFlow()), page(FindFlow(), isFirst: false)]
        var flow = FindFlow()
        flow.look()
        pages.append(page(flow))
        let errors: [FrameError] = [.noAnswer, .networkRefused, .starting(phase: nil), .busy, .pinNeeded, .unknownName, .notAFrame,
                                    .refused(status: 500, message: ""), .unreadable]
        for error in errors {
            var failed = flow
            failed.failed(error)
            pages.append(page(failed))
        }
        var another = FindFlow()
        another.isAnother = true
        pages.append(page(another, isFirst: false))
        another.look()
        pages.append(page(another, isFirst: false))
        another.failed(.noAnswer)
        pages.append(page(another, isFirst: false))
        XCTAssertEqual(pages.suffix(3).map { $0.title }, ["Find another frame", "Looking for another frame", "No other frame found"])
        var found = flow
        found.answered(try state(media: lake), at: usual)
        pages.append(page(found))
        var typing = flow
        typing.type()
        pages.append(page(typing))

        for page in pages {
            XCTAssertTrue(page.main != nil || page.second != nil, page.title)
            XCTAssertLessThanOrEqual(page.points.count, 3, page.title)
            let all = ([page.title, page.text] + page.points).joined(separator: " ").lowercased()
            for word in ["host", "port", "server", "url"] {
                XCTAssertFalse(all.split { !$0.isLetter }.contains { $0 == word }, "\(word) in “\(all)”")
            }
            XCTAssertTrue(page.points.allSatisfy { $0.count <= 56 }, page.title)
        }
    }

    func testWhatTheFrameShows() throws {
        func text(_ state: FrameState) -> String {
            var flow = FindFlow()
            flow.look()
            flow.answered(state, at: usual)
            return page(flow).text
        }
        XCTAssertEqual(text(try state(media: lake)), "It shows “The lake”")
        XCTAssertEqual(text(try state(app: #", "name": "Hallway""#, media: lake)), "Hallway shows “The lake”")
        XCTAssertEqual(text(try state(media: #""screenOn": false, "current": {"key": "a"}"#)), "It is there, but its screen is off")
        XCTAssertEqual(text(try state(media: lake, rest: #", "pixel": {"active": true}"#)), "It shows a note")
        XCTAssertEqual(text(try state()), "It has nothing on the wall yet")
        XCTAssertEqual(text(try state(app: #", "starting": true"#)), "It is just starting")
    }

    func testTheLineBelowTheField() {
        var flow = FindFlow()
        XCTAssertNil(FindWords.line(flow))
        flow.type()
        XCTAssertNil(FindWords.line(flow))
        flow.connect()
        XCTAssertEqual(FindWords.line(flow), "That can’t be it. Type it just as the frame shows it.")
        flow.typed = "10.0.0.20"
        flow.connect()
        XCTAssertEqual(FindWords.line(flow), "Asking the frame…")
        flow.failed(.notAFrame)
        XCTAssertEqual(FindWords.line(flow), "Something answers there, but it is not a frame.")
    }

    // MARK: What the answer says

    func testTheSharpPicture() throws {
        let can = #", "can": ["sharp"]"#
        XCTAssertTrue(FoundFrame(try state(app: can, media: lake), at: usual).isSharp)
        XCTAssertFalse(FoundFrame(try state(media: lake), at: usual).isSharp)
        XCTAssertFalse(FoundFrame(try state(app: can + #", "pinSet": true"#, media: lake), at: usual).isSharp, "It would ask for the PIN")
        let notice = lake + #", "notice": {"text": "eo2.local"}"#
        XCTAssertFalse(FoundFrame(try state(app: can, media: notice), at: usual).isSharp, "The address lies over it")
    }

    func testANewRecord() throws {
        let named = FoundFrame(try state(app: #", "name": "Hallway", "id": "f1""#), at: usual).record([])
        XCTAssertEqual(named.name, "Hallway")
        XCTAssertEqual(named.home, usual)
        XCTAssertNil(named.away)
        XCTAssertEqual(FoundFrame(try state(), at: usual).record([]).name, FrameRecord.unnamed)
    }

    func testAKnownFrameKeepsItsRecord() throws {
        let known = FrameRecord(name: "Hallway", home: usual, frameID: "f1", lastAddress: usual)
        let found = FoundFrame(try state(app: #", "name": "Kitchen", "id": "f1""#), at: other)
        let record = found.record([FrameRecord(name: "Kitchen", home: other, frameID: "f2"), known])
        XCTAssertEqual(record.id, known.id)
        XCTAssertEqual(record.home, usual)
        XCTAssertEqual(record.away, other, "The one that answered last stays")

        XCTAssertEqual(found.same([known])?.id, known.id)

        let stranger = FoundFrame(try state(app: #", "name": "Hallway", "id": "f3""#), at: usual)
        XCTAssertNotEqual(stranger.record([known]).id, known.id, "The same name and address, but another frame")

        // By its number: nothing that was known is lost.
        let away = FrameAddress(host: "10.0.0.30")
        let two = FrameRecord(name: "Hallway", home: usual, away: away, frameID: "f1", lastAddress: away)
        let again = try state(app: #", "name": "Hallway", "id": "f1""#)
        let byNumber = FoundFrame(again, at: other, usual: usual, isByNumber: true).record([two])
        XCTAssertEqual(byNumber.addresses, [usual, other, away])
        XCTAssertEqual(byNumber.lastAddress, other)
        // Also when something else has answered to the name.
        let nameless = FoundFrame(again, at: other, isByNumber: true).record([two])
        XCTAssertEqual(nameless.addresses, [usual, other, away])
        // And a typed one takes the place of the way from elsewhere.
        let typed = FrameAddress(host: "10.0.0.40")
        let new = FoundFrame(try state(app: #", "name": "Hallway", "id": "f1""#), at: typed).record([byNumber])
        XCTAssertEqual(new.addresses, [usual, other, typed])

        XCTAssertNil(stranger.same([known]))
        let old = FrameRecord(name: "Hallway", home: usual)
        XCTAssertEqual(FoundFrame(try state(app: #", "name": "Hallway""#), at: usual).record([old]).id, old.id)
        XCTAssertNotEqual(FoundFrame(try state(app: #", "name": "Hallway""#), at: other).record([old]).id, old.id)
    }
}
