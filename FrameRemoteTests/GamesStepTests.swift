import XCTest
@testable import FrameRemote

final class GamesStepTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)
    private let moss = Cartridge(title: "Moss Runner", system: "pocket", systemName: "Pocket handheld", state: "plays", how: "bot",
                                 play: "bot", cartridgeID: "1a")
    private let kite = Cartridge(title: "Kite Season", system: "colour", systemName: "Colour handheld", state: "plays", how: "demo",
                                 play: "demo", cartridgeID: "2b")
    private let marbles = Piece(key: "local:Scenes/marbles.py", games: true)
    private let cabinet = FrameState.Current(key: "local:Scenes/cabinet.py", games: true, caps: ["console", "cartridges"])

    private func going(_ title: String, _ step: Going.Step = .onItsWay) -> Going { Going(key: nil, title: title, step: step) }

    private func arcade(_ playing: String?, _ asked: String? = nil, _ state: String? = nil, _ msg: String? = nil) -> ArcadeNow {
        ArcadeNow(playing: playing, asked: asked.map { ArcadeNow.Asked(id: $0, state: state, msg: msg) })
    }

    // MARK: A drawn game

    func testADrawnGame() {
        var now = GamesNow()
        XCTAssertEqual(now.step(of: marbles), .play("Play on frame"))
        now.going = Going(key: marbles.key, title: "Marbles", step: .asking)
        XCTAssertEqual(now.step(of: marbles), .asking)
        now.going?.step = .failed("No")
        XCTAssertEqual(now.step(of: marbles), .play("Play on frame"))
        now.going = Going(key: "another", title: "Another", step: .onItsWay)
        XCTAssertEqual(now.step(of: marbles), .play("Play on frame"))

        now = GamesNow(current: FrameState.Current(key: marbles.key))
        XCTAssertEqual(now.step(of: marbles), .hangs)
        now.isOff = true
        XCTAssertEqual(now.step(of: marbles), .play("Turn on and play"), "Nobody sees it, and nothing turns the screen on unsaid")
        now.isOff = false
        now.link = .silent(since: date)
        XCTAssertEqual(now.step(of: marbles), .play("Play on frame"), "What hangs is not known any more")
    }

    // MARK: A cartridge

    func testAPickFromTheTapToTheWall() {
        var now = GamesNow(arcade: arcade(nil), arcadeAt: date)
        XCTAssertEqual(now.step(of: moss), .play("Play on frame"))
        now.picked = moss
        now.going = going("Moss Runner", .asking)
        XCTAssertEqual(now.step(of: moss), .asking)
        XCTAssertEqual(now.step(of: kite), .play("Play on frame"))
        now.going?.step = .noAnswer
        XCTAssertEqual(now.step(of: moss), .asking)
        now.going?.step = .onItsWay
        now.arcade = arcade(nil, "1a", "starting")
        XCTAssertEqual(now.step(of: moss), .asking)
        now.arcade = arcade("1a", "1a", "playing")
        now.going = nil
        // The state is from before.
        now.stateAt = date.addingTimeInterval(-3)
        now.current = FrameState.Current(key: "a")
        XCTAssertEqual(now.step(of: moss), .hangs)
        now.stateAt = date.addingTimeInterval(1)
        now.current = cabinet
        XCTAssertEqual(now.step(of: moss), .hangs)
        XCTAssertEqual(now.step(of: kite), .play("Play on frame"))
        // The wall goes on, and the frame has not been asked for its cartridges since.
        now.stateAt = date.addingTimeInterval(9)
        now.current = FrameState.Current(key: marbles.key, games: true, caps: ["games"])
        XCTAssertEqual(now.step(of: moss), .play("Play on frame"))
    }

    func testThePickIsAnotherOneNow() {
        let now = GamesNow(going: going("Kite Season"), arcade: arcade(nil, "1a", "starting"), arcadeAt: date, picked: kite)
        XCTAssertEqual(now.step(of: kite), .asking)
        XCTAssertEqual(now.step(of: moss), .play("Play on frame"))
    }

    func testAnotherPhonesPick() {
        var now = GamesNow(arcade: arcade(nil, "2b", "asked"), arcadeAt: date)
        XCTAssertEqual(now.step(of: kite), .asking)
        XCTAssertTrue(now.isComing)
        now.arcade = arcade(nil, "2b", "failed", "It could not be set up.")
        XCTAssertEqual(now.step(of: kite), .play("Play on frame"))
        XCTAssertEqual(now.words(for: kite), "Plays its own demo", "Nobody here has asked for it")
        now.arcade = arcade(nil, "2b", "over")
        XCTAssertFalse(now.isComing)
    }

    func testAPickThatFails() {
        var now = GamesNow(arcade: arcade(nil, "1a", "failed", "It could not be set up."), arcadeAt: date, picked: moss)
        now.going = going("Moss Runner", .failed("It could not be set up."))
        XCTAssertEqual(now.step(of: moss), .play("Play on frame"))
        XCTAssertEqual(now.words(for: moss), "It could not be set up.")
        XCTAssertEqual(now.words(for: kite), "Plays its own demo")
        now.arcade = arcade(nil, "1a", "failed", "")
        XCTAssertEqual(now.words(for: moss), "It could not be shown.")
        now.going = going("Moss Runner", .asking)
        XCTAssertEqual(now.words(for: moss), "Plays itself", "It is being tried again")
    }

    func testWithoutAButton() {
        var fault = moss
        fault.state = "fault"
        fault.play = nil
        XCTAssertEqual(GamesNow().step(of: fault), .nothing)
        var nameless = moss
        nameless.cartridgeID = nil
        XCTAssertEqual(GamesNow().step(of: nameless), .nothing)
        XCTAssertEqual(GamesNow(arcade: arcade(nil, nil, nil), arcadeAt: date).step(of: nameless), .nothing)
        XCTAssertEqual(GamesNow(isOff: true).step(of: moss), .play("Turn on and play"))
    }

    func testWhatPlaysIsNotSaidOfASilentOrDarkFrame() {
        var now = GamesNow(current: cabinet, arcade: arcade("1a"), arcadeAt: date)
        XCTAssertEqual(now.step(of: moss), .hangs)
        now.isOff = true
        XCTAssertEqual(now.step(of: moss), .play("Turn on and play"))
        now.isOff = false
        now.link = .silent(since: date)
        XCTAssertEqual(now.step(of: moss), .play("Play on frame"))
    }

    // MARK: Words and places

    func testTheWords() {
        func words(_ state: String?, _ how: String? = nil) -> String? {
            GamesWords.about(Cartridge(title: "A", state: state, how: how))
        }
        XCTAssertEqual(words("plays", "bot"), "Plays itself")
        XCTAssertEqual(words("plays", "explorer"), "Plays itself")
        XCTAssertEqual(words("plays", "demo"), "Plays its own demo")
        XCTAssertEqual(words("rests", "demo"), "Resting")
        XCTAssertEqual(words("unprobed"), "Not tried yet")
        XCTAssertEqual(words("nodemo"), "Shows only its title screen")
        XCTAssertEqual(words("fault"), "Left out after a fault")
        XCTAssertEqual(words("nocore"), "This frame can't run it")
        XCTAssertEqual(words("off"), "Kept out")
        XCTAssertNil(words("something new"))
        XCTAssertNil(words(nil))
    }

    func testTheShelvesKeepTheFramesOrder() {
        var second = moss
        second.title = "Moss Runner Returns"
        let shelves = GamesShelf.shelves([moss, kite, second, Cartridge(title: "Loose")])
        XCTAssertEqual(shelves.map { $0.name }, ["Pocket handheld", "Colour handheld", ""])
        XCTAssertEqual(shelves.first?.cartridges.map { $0.title }, ["Moss Runner", "Moss Runner Returns"])
        XCTAssertEqual(GamesShelf.shelves([]), [])
    }

    func testNoTwoLinesAreCalledTheSame() {
        let shelves = GamesShelf.shelves([moss, moss, kite, Cartridge(title: "Loose")])
        let lines = shelves.enumerated().flatMap { GamesLine.lines($0.element.cartridges, on: $0.offset) }
        XCTAssertEqual(lines.map { $0.index }, [0, 1, 0, 0])
        XCTAssertEqual(Set(lines.map { $0.id }).count, 4)
    }

    func testTheColumns() {
        XCTAssertEqual(GamesGrid.columns(in: 393 - 40), 3)
        XCTAssertEqual(GamesGrid.columns(in: 320), 3)
        XCTAssertEqual(GamesGrid.columns(in: 319), 2)
        XCTAssertEqual(GamesGrid.columns(in: 709), 3)
        XCTAssertEqual(GamesGrid.columns(in: 1000), 4)
    }
}
