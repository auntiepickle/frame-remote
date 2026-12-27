import XCTest
@testable import FrameRemote

final class WallWordsTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    private func state(_ json: String) throws -> FrameState {
        try JSONDecoder().decode(FrameState.self, from: Data(json.utf8))
    }

    private func recorded(_ name: String) throws -> FrameState {
        let folder = try XCTUnwrap(Bundle(for: WallWordsTests.self).url(forResource: "fixtures", withExtension: nil))
        return try JSONDecoder().decode(FrameState.self, from: Data(contentsOf: folder.appendingPathComponent(name + ".json")))
    }

    private func moment(_ state: FrameState?) -> WallNow {
        WallNow(state: state, stateAt: date, date: date)
    }

    private func clock(_ seconds: Double) -> String {
        date.addingTimeInterval(seconds).formatted(date: .omitted, time: .shortened)
    }

    // MARK: The piece

    func testTheTitleAndTheSecondLine() throws {
        let current = try XCTUnwrap(recorded("state-building").media?.current)
        XCTAssertEqual(WallWords.piece(current, nil),
                       WallPiece(key: "local:Quiet shores/harbour.jpg", title: "The harbour before rain",
                                 second: "J. M. W. Turner, about 1840"))
        let game = try XCTUnwrap(recorded("state-game").media?.current)
        XCTAssertEqual(WallWords.piece(game, nil).second, "Games after dinner")

        let bare = FrameState.Current(key: "a", originalFileName: "IMG_1.jpg", album: "Summer")
        XCTAssertEqual(WallWords.piece(bare, nil), WallPiece(key: "a", title: "IMG_1", second: "Summer"))
        let known = Piece(key: "a", title: "The lake", credit: Credit(artist: "Gustaf Fjæstad", date: "1897"))
        XCTAssertEqual(WallWords.piece(bare, known), WallPiece(key: "a", title: "The lake", second: "Gustaf Fjæstad, 1897"))
        XCTAssertEqual(WallWords.piece("a", title: nil, known), WallPiece(key: "a", title: "The lake", second: "Gustaf Fjæstad, 1897"))
        XCTAssertEqual(WallWords.piece("a", title: "Lake", nil), WallPiece(key: "a", title: "Lake", second: ""))
        XCTAssertEqual(WallWords.piece("a", title: "", nil).title, "Untitled")
    }

    func testWhatIsWholeAtRest() {
        func whole(_ current: FrameState.Current?, _ piece: Piece?, note: Bool = false, music: Bool = false) -> Bool {
            var state = FrameState()
            state.media = FrameState.Media(current: current)
            state.pixel = FrameState.Pixel(active: note)
            state.nowPlaying = FrameState.NowPlaying(takeover: FrameState.NowPlaying.Takeover(showing: music))
            return WallWords.isWhole(state, piece)
        }
        let one = FrameState.Current(key: "a"), credit = Credit(artist: "Utagawa Hiroshige")
        let painting = Piece(key: "a", type: "image", credit: credit), photo = Piece(key: "a", type: "image")
        XCTAssertFalse(whole(one, painting))
        XCTAssertFalse(whole(one, Piece(key: "a", type: "video", credit: credit)))
        XCTAssertFalse(whole(one, Piece(key: "a", type: "scene")), "A scene needs no credit")
        XCTAssertTrue(whole(one, photo))
        XCTAssertTrue(whole(one, Piece(key: "a", type: "video")))
        XCTAssertTrue(whole(one, Piece(key: "a", type: "image", credit: Credit())), "An empty credit is none")
        XCTAssertFalse(whole(FrameState.Current(key: "a", credit: credit), photo), "The list may be older than the state")
        XCTAssertTrue(whole(FrameState.Current(key: "a", games: true), painting))
        XCTAssertTrue(whole(one, painting, note: true))
        XCTAssertTrue(whole(one, painting, music: true))
        XCTAssertTrue(whole(one, nil), "Not known yet")
        XCTAssertTrue(whole(nil, painting))
        XCTAssertTrue(WallWords.isWhole(nil, nil))
    }

    // MARK: The line of time

    func testUntilWhen() throws {
        var state = FrameState()
        state.media = FrameState.Media(rotationAssets: 4, nextRotationInSeconds: 900, current: FrameState.Current(key: "a"),
                                       upNext: FrameState.Brief(key: "b", title: "Moonlight"))
        XCTAssertEqual(WallWords.line(moment(state)), WallLine(text: "Until \(clock(900)) · Next: Moonlight"))
        XCTAssertEqual(WallWords.small(moment(state)), "Until \(clock(900))")

        state.media?.nextRotationInSeconds = -1
        XCTAssertEqual(WallWords.line(moment(state))?.text, "Next: Moonlight")
        XCTAssertEqual(WallWords.small(moment(state)), "")
        state.media?.upNext = nil
        XCTAssertNil(WallWords.line(moment(state)))

        state.media?.nextRotationInSeconds = 10
        var later = moment(state)
        later.date = date.addingTimeInterval(11)
        XCTAssertNil(WallWords.line(later), "That moment has passed")
    }

    func testByHand() throws {
        var state = try recorded("state-by-hand")
        XCTAssertEqual(WallWords.line(moment(state))?.text, "Until \(clock(900)), then back to the galleries.")
        state.media?.playlist?.selected = ["Paintings"]
        XCTAssertEqual(WallWords.line(moment(state))?.text, "Until \(clock(900)), then back to Paintings.")
    }

    func testAGame() throws {
        var state = try recorded("state-game")
        XCTAssertEqual(WallWords.line(moment(state)), WallLine(text: "Game 2 of 3, about 4 min left"))
        XCTAssertEqual(WallWords.small(moment(state)), "Game 2 of 3, about 4 min left")
        state.media?.game = FrameState.Game(games: 3, done: 3)
        XCTAssertEqual(WallWords.line(moment(state))?.text, "Game 3 of 3")
        state.media?.game = FrameState.Game(games: 1, done: 0, leftSeconds: 20)
        XCTAssertEqual(WallWords.line(moment(state))?.text, "About 1 min left")
    }

    func testANoteAndMusic() throws {
        XCTAssertEqual(WallWords.line(moment(try recorded("state-note"))),
                       WallLine(text: "A note hangs: “Back at six”", short: "A note hangs", button: "Take down",
                                spoken: "Take down the note", act: .takeNoteDown))
        let music = try XCTUnwrap(WallWords.line(moment(try recorded("state-music"))))
        XCTAssertEqual(music.button, "Back to the art")
        XCTAssertEqual(music.act, .dismissMusic)
    }

    func testTheScreenIsOff() throws {
        var dark = moment(try state(#"{"media":{"screenOn":false,"rotationAssets":4},"pixel":{"active":true}}"#))
        XCTAssertEqual(WallWords.line(dark), WallLine(text: "The frame’s screen is off."), "The note is not to be seen")
        dark.darkUntil = date.addingTimeInterval(3600)
        XCTAssertEqual(WallWords.line(dark)?.text, "Off until \(clock(3600)).")
        dark.date = date.addingTimeInterval(3601)
        XCTAssertEqual(WallWords.line(dark)?.text, "The frame’s screen is off.", "It is still off, for another reason")
    }

    func testNothingHangs() throws {
        let line = try XCTUnwrap(WallWords.line(moment(try recorded("state-empty"))))
        XCTAssertEqual(line.text, "Nothing is on the wall.")
        XCTAssertEqual(line.act, .collection)
    }

    func testAChangeOnItsWay() throws {
        var now = moment(try recorded("state-building"))
        func text(_ step: Going.Step, _ title: String? = "Paper waves") -> String? {
            now.going = Going(key: "a", title: title, step: step)
            return WallWords.line(now)?.text
        }
        XCTAssertEqual(text(.asking), "Asking the frame…")
        XCTAssertEqual(text(.onItsWay), "On the wall in a moment")
        XCTAssertEqual(text(.gettingReady(progress: 0.4, remaining: 20, soFar: 9)), "On the wall in about 20 sec")
        XCTAssertEqual(text(.gettingReady(progress: 0.4, remaining: 119, soFar: 9)), "On the wall in about 2 min")
        XCTAssertEqual(text(.gettingReady(progress: 0.4, remaining: nil, soFar: 9)), "Getting it ready, 40%")
        XCTAssertEqual(text(.gettingReady(progress: nil, remaining: nil, soFar: 12)), "Getting it ready, 12 sec so far")
        XCTAssertEqual(text(.gettingReady(progress: nil, remaining: nil, soFar: 2)), "Getting it ready")
        XCTAssertEqual(text(.failed("The file is damaged")), "Can’t show Paper waves. The file is damaged.")
        XCTAssertEqual(text(.failed("")), "Can’t show Paper waves.")
        XCTAssertEqual(text(.failed(""), nil), "Can’t show it.")
        XCTAssertEqual(WallWords.line(now)?.short, "Can’t show it", "The capsule needs no period")
        XCTAssertEqual(WallWords.line(now)?.mark, WallLine.Mark.none, "Nothing is on its way any more")
        now.hasArrived = true
        now.going = nil
        XCTAssertEqual(WallWords.line(now), WallLine(text: "On the wall", short: "On the wall", mark: .arrived))
    }

    func testTheAnswerToATap() throws {
        var now = moment(try recorded("state-by-hand"))
        now.answer = WallAnswer(kind: .less)
        XCTAssertEqual(WallWords.line(now)?.text, "You’ll see this half as often.")
        now.answer = WallAnswer(kind: .more)
        XCTAssertEqual(WallWords.line(now)?.text, "You’ll see this more often.")
        now.state?.media?.playlist?.shuffleMode = "off"
        XCTAssertEqual(WallWords.line(now)?.text, "The wall plays in order; this changes nothing now.")

        now.answer = WallAnswer(kind: .takenDown(WallPiece(key: "a", title: "Pool")))
        now.going = Going(key: nil, title: nil, step: .onItsWay)
        XCTAssertEqual(WallWords.line(now), WallLine(text: "Taken down. It’s in Storage.", short: "Taken down", mark: .wait,
                                                     button: "Put back", spoken: "Put back Pool", act: .putBack("a")))
        now.going = nil
        now.answer?.isNew = false
        XCTAssertEqual(WallWords.line(now)?.text, "“Pool” is in Storage.", "Under the name of the next one")
        XCTAssertNil(WallWords.line(now)?.short)
    }

    /// Next behind a dark screen changes nothing, and nothing turns the screen on by itself.
    func testNextWhileTheScreenIsOff() throws {
        var now = moment(try recorded("state-by-hand"))
        now.state?.media?.screenOn = false
        now.answer = WallAnswer(kind: .screenOff)
        XCTAssertEqual(WallWords.line(now), WallLine(text: "The frame’s screen is off.", short: "The screen is off", button: "Turn on",
                                                     act: .turnOn))
        now.darkUntil = date.addingTimeInterval(3600)
        XCTAssertEqual(WallWords.line(now)?.text, "Off until \(clock(3600)).")
        now.state?.media?.screenOn = true
        XCTAssertNotEqual(WallWords.line(now)?.act, .turnOn, "Somebody has turned it on meanwhile")
    }

    func testHowToSeeAllOfThePicture() throws {
        var now = moment(try recorded("state-by-hand"))
        now.answer = WallAnswer(kind: .tip)
        XCTAssertEqual(WallWords.line(now)?.short, "Tap the picture to see all of it")
        now.state?.media?.playlist?.shuffleMode = "off"
        XCTAssertEqual(WallWords.line(now)?.short, "Tap the picture to see all of it")
    }

    /// On the page of the games nothing is said twice.
    func testWhatAGameSaysByItself() throws {
        var now = moment(try recorded("state-building"))
        func isSaid(_ key: PieceKey?, _ title: String?, _ step: Going.Step) -> Bool {
            let going = Going(key: key, title: title, step: step)
            now.going = going
            return WallWords.isSaidByGames(now, going) { $0 == "marbles" }
        }
        XCTAssertTrue(isSaid(nil, "Moss Runner", .asking))
        XCTAssertTrue(isSaid(nil, "Moss Runner", .failed("No fuse")), "Its row says why")
        XCTAssertTrue(isSaid("marbles", "Marbles", .onItsWay))
        XCTAssertFalse(isSaid("marbles", "Marbles", .failed("No")), "Beside it stands only the button again")
        XCTAssertFalse(isSaid("a", "Pool", .onItsWay), "Not a game")
        XCTAssertFalse(isSaid(nil, nil, .asking), "Previous")

        now.failure = "“Play on frame” wasn't sent."
        XCTAssertFalse(isSaid(nil, "Moss Runner", .asking))
        now.failure = nil
        now.link = .silent(since: date)
        XCTAssertFalse(isSaid(nil, "Moss Runner", .noAnswer))

        // It hangs since a moment ago.
        now = moment(try recorded("state-game"))
        now.hasArrived = true
        XCTAssertTrue(WallWords.isSaidByGames(now, nil) { _ in false })
        now.state?.media?.current = FrameState.Current(key: "a")
        XCTAssertFalse(WallWords.isSaidByGames(now, nil) { _ in false })
        now.hasArrived = false
        XCTAssertFalse(WallWords.isSaidByGames(now, nil) { _ in false })
    }

    // MARK: The link

    func testTheFrameIsSilent() throws {
        var now = moment(try recorded("state-game"))
        now.link = .silent(since: date.addingTimeInterval(-60))
        now.going = Going(key: "a", title: "Pool", step: .noAnswer)
        XCTAssertEqual(WallWords.line(now), WallLine(text: "Can’t reach the frame. Last seen \(clock(-60)).",
                                                     short: "Can’t reach the frame", mark: .lost, button: "Try again", act: .tryAgain))
        now.failure = "“Next” wasn’t sent. Can’t reach the frame. Last seen 9:20 PM."
        now.failureButton = "Try again"
        XCTAssertEqual(WallWords.line(now), WallLine(text: "“Next” wasn’t sent. Can’t reach the frame.", short: "“Next” wasn’t sent",
                                                     mark: .lost, button: "Try again", act: .failure))
        now.isTrying = true
        XCTAssertEqual(WallWords.line(now), WallLine(text: "Looking for the frame…", short: "Looking for the frame…", mark: .wait))
        XCTAssertEqual(WallWords.small(now), "", "No time that may be wrong")
    }

    func testOtherTroubleWithTheLink() {
        func act(_ link: LinkState) -> WallLine.Act? { WallWords.line(WallNow(link: link))?.act }
        XCTAssertEqual(act(.pinNeeded), .unlock)
        XCTAssertEqual(act(.networkRefused), .settings)
        XCTAssertEqual(act(.unknownName), .find)
        XCTAssertEqual(WallWords.line(WallNow(link: .starting(phase: "reading the library")))?.text,
                       "The frame is starting: reading the library")
        XCTAssertEqual(WallWords.line(WallNow(link: .starting(phase: nil)))?.text, "The frame is starting")
    }

    func testTheFirstAnswerIsAwaited() throws {
        var now = WallNow(link: .asking)
        XCTAssertEqual(WallWords.line(now), WallLine(text: "Looking for the frame…", mark: .wait))
        now.isSlow = true
        XCTAssertEqual(WallWords.line(now)?.short, "Looking for the frame…")
    }

    func testAFailure() throws {
        var now = moment(try recorded("state-game"))
        now.failure = "The frame did not do it."
        XCTAssertEqual(WallWords.line(now), WallLine(text: "The frame did not do it.", short: "The frame did not do it"))
        now.failure = "“More often” wasn’t sent. The frame is busy."
        now.failureButton = "Try again"
        XCTAssertEqual(WallWords.line(now)?.act, .failure)
        XCTAssertEqual(WallWords.line(now)?.short, now.failure, "Two sentences keep their periods")
    }

    // MARK: The dark hours

    func testDarkHours() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        func day(_ day: Int, _ hour: Int, _ minute: Int = 0, _ second: Int = 0) throws -> Date {
            // The 15th is a Sunday.
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute, second: second)))
        }
        let night = DarkHours(["* 23 * * *", "* 0-6 * * *"])
        XCTAssertEqual(night.end(from: try day(13, 23, 30, 12), calendar), try day(14, 7))
        XCTAssertEqual(night.end(from: try day(14, 6, 59), calendar), try day(14, 7))
        XCTAssertNil(night.end(from: try day(14, 7), calendar))
        XCTAssertNil(night.end(from: try day(14, 22, 59), calendar))

        XCTAssertEqual(DarkHours(["0-29 12 * * *"]).end(from: try day(14, 12, 5), calendar), try day(14, 12, 30))
        XCTAssertEqual(DarkHours(["* 22,23 * * 0"]).end(from: try day(15, 22), calendar), try day(16, 0), "On a Sunday")
        XCTAssertNil(DarkHours(["* 22,23 * * 0"]).end(from: try day(14, 22), calendar), "On a Saturday")
        XCTAssertEqual(DarkHours(["*/2 * * * *"]).end(from: try day(14, 12, 4), calendar), try day(14, 12, 5))
        XCTAssertNil(DarkHours(["* * * * *"]).end(from: try day(14, 12), calendar), "It never ends")

        // The frame's own zone counts: 23:30 in Tokyo is 14:30 in Greenwich, and the night ends there at seven.
        let state = try self.state(#"{"config":{"quietHours":["* 23 * * *","* 0-6 * * *"],"timezone":"Asia/Tokyo"}}"#)
        XCTAssertEqual(DarkHours.end(state.config, from: try day(14, 14, 30)), try day(14, 22))
        XCTAssertNil(DarkHours.end(state.config, from: try day(14, 22)))
        XCTAssertNil(DarkHours.end(try self.state(#"{"config":{"quietHours":[]}}"#).config, from: date))
        XCTAssertNil(DarkHours.end(nil, from: date))

        for line in ["", "bad", "* * * *", "* x * * *", "23:00-07:00", "* 5- * * *", "* 1/x * * *"] {
            XCTAssertNil(DarkHours([line]).end(from: try day(14, 5), calendar), line)
        }
    }
}
