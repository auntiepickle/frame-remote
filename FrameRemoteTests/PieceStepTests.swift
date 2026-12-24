import XCTest
@testable import FrameRemote

final class PieceStepTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)
    private let picture = Piece(key: "a", type: "image")

    /// "a" hangs for ten more minutes.
    private var now: WallNow {
        var state = FrameState()
        state.media = FrameState.Media(screenOn: true, nextRotationInSeconds: 600, current: FrameState.Current(key: "a"))
        return WallNow(state: state, stateAt: date, date: date)
    }

    private func step(_ key: PieceKey, _ known: Piece?, _ now: WallNow, isOff: Bool = false) -> PieceStep {
        PieceStep.of(key, known, now, isOff: isOff)
    }

    func testOnItsWayThereIsNothingToBeDone() {
        var now = self.now
        now.going = Going(key: "b", title: "B", step: .asking)
        XCTAssertEqual(step("b", Piece(key: "b"), now), .nothing)
        XCTAssertEqual(step("c", Piece(key: "c"), now), .hang("Hang now"), "Another one is on its way")
        now.going = Going(key: "b", title: "B", step: .failed("No"))
        XCTAssertEqual(step("b", Piece(key: "b"), now), .hang("Hang now"))
        // The one that hangs is asked for once more.
        now.going = Going(key: "a", title: "A", step: .onItsWay)
        XCTAssertEqual(step("a", picture, now), .nothing)
    }

    func testItHangs() {
        let time = date.addingTimeInterval(600).formatted(date: .omitted, time: .shortened)
        XCTAssertEqual(step("a", picture, now), .hangs(until: "until \(time)"))
        XCTAssertEqual(step("a", nil, now), .hangs(until: "until \(time)"), "Newer than the lists")
        XCTAssertEqual(step("a", Piece(key: "a", hidden: true), now), .hangs(until: "until \(time)"), "Until the wall goes on")

        var game = now
        game.state?.media?.game = FrameState.Game(games: 3, done: 1, leftSeconds: 240)
        XCTAssertEqual(step("a", picture, game), .hangs(until: "game 2 of 3, about 4 min left"))
    }

    func testSomethingLiesOverIt() {
        var note = now
        note.state?.pixel = FrameState.Pixel(active: true)
        XCTAssertEqual(step("a", picture, note), .hangs(until: "behind a note"))
        var music = now
        music.state?.nowPlaying = FrameState.NowPlaying(takeover: FrameState.NowPlaying.Takeover(showing: true))
        XCTAssertEqual(step("a", picture, music), .hangs(until: "behind the music"))
        var off = now
        off.state?.media?.screenOn = false
        XCTAssertEqual(step("a", picture, off, isOff: true), .hangs(until: "the screen is off"))
    }

    /// Whether it still hangs, nobody knows then.
    func testASilentFrameHasNothingToSay() {
        for link in [LinkState.asking, .silent(since: date), .pinNeeded, .networkRefused, .unknownName] {
            var now = self.now
            now.link = link
            XCTAssertEqual(step("a", picture, now), .nothing)
            XCTAssertEqual(step("b", Piece(key: "b"), now), .hang("Hang now"), "It can be pressed, and then says what was not sent")
        }
    }

    func testStorage() {
        XCTAssertEqual(step("b", Piece(key: "b", hidden: true), now), .putBack)
    }

    func testTheKeySaysThatItTurnsTheScreenOn() {
        let game = Piece(key: "b", type: "scene", games: true)
        XCTAssertEqual(step("b", Piece(key: "b"), now, isOff: true), .hang("Turn on and hang"))
        XCTAssertEqual(step("b", game, now), .hang("Play on frame"))
        XCTAssertEqual(step("b", game, now, isOff: true), .hang("Turn on and play"))
        XCTAssertEqual(step("b", nil, WallNow()), .hang("Hang now"), "Not in the lists, and nothing is known of the wall")
    }
}
