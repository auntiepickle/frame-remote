import XCTest
@testable import FrameRemote

@MainActor
private final class Stage: ClipStage {
    var place: (rect: CGRect, window: CGRect)?
    private(set) var shown = 0
    private(set) var isClear = true

    static let window = CGRect(x: 0, y: 0, width: 400, height: 800)

    init(_ y: CGFloat) { move(to: y) }

    /// As wide as the window, and a hundred points high.
    func move(to y: CGFloat) { place = (rect: CGRect(x: 0, y: y, width: 400, height: 100), window: Stage.window) }

    func show(_ picture: CGImage) {
        shown += 1
        isClear = false
    }

    func clear() { isClear = true }
}

@MainActor
final class ClipPlayerTests: XCTestCase {
    private var now = 100.0
    private var asked: [(key: PieceKey, mayFetch: Bool)] = []
    private var film: Data? = FramesTests.film
    /// The player holds them only weakly.
    private var stages: [Stage] = []

    private func makePlayer(processors: Int = 2) -> ClipPlayer {
        let player = ClipPlayer(processors: processors, hasClock: false, film: { [weak self] ref, mayFetch in
            self?.asked.append((key: ref.key, mayFetch: mayFetch))
            return self?.film
        })
        player.follow {
            $0.isInFront = true
            $0.canAsk = true
        }
        return player
    }

    private func put(_ player: ClipPlayer, _ stage: Stage, _ key: PieceKey = "a", isOpened: Bool = false,
                     isAlone: Bool = false) -> ClipSeat {
        stages.append(stage)
        let seat = player.seat(stage)
        player.set(seat, ClipRef(key: key, version: "1"), isInFront: true, isOpened: isOpened, isAlone: isAlone)
        return seat
    }

    /// Thirty looks a second. Between them the drawing gets its turn.
    private func pass(_ player: ClipPlayer, _ seconds: Double, _ each: (Double) -> Void = { _ in }) async {
        let end = now + seconds
        while now < end {
            each(1 / 30)
            player.tick(now)
            now += 1 / 30
            try? await Task.sleep(for: .milliseconds(3))
        }
    }

    func testItPlaysWhenTheListHasComeToRest() async {
        let player = makePlayer(), stage = Stage(300), seat = put(player, stage)
        var y: CGFloat = 300
        await pass(player, 1) { seconds in
            // To and fro, two thousand points a second.
            y = y > 500 ? 100 : y + 2000 * seconds
            stage.move(to: y)
        }
        XCTAssertEqual(stage.shown, 0)
        XCTAssertTrue(asked.isEmpty, "Nothing is asked for on the way")
        await pass(player, 4)
        XCTAssertTrue(seat.isPlaying)
        XCTAssertGreaterThan(stage.shown, 4, "It begins again at its end")
        XCTAssertLessThan(stage.shown, 28, "Each picture stays as long as it says: two in 0.35 s")
        XCTAssertLessThanOrEqual(player.aheadCount, 4)

        let before = stage.shown
        await pass(player, 0.5) { seconds in
            y = y > 500 ? 100 : y + 2000 * seconds
            stage.move(to: y)
        }
        XCTAssertLessThanOrEqual(stage.shown, before + 1, "It stands still while the list runs")
        XCTAssertFalse(stage.isClear)
    }

    func testThoseNearestTheMiddleAndNoMore() async {
        let player = makePlayer()
        let seats = (0..<12).map { put(player, Stage(CGFloat($0) * 66), "p\($0)") }
        await pass(player, 4)
        XCTAssertLessThanOrEqual(player.playingCount, 8, "The most for so few processors")
        XCTAssertGreaterThanOrEqual(player.playingCount, 2)
        XCTAssertTrue(seats[5].isPlaying)
        XCTAssertFalse(seats[0].isPlaying)
        XCTAssertFalse(seats[11].isPlaying)
        XCTAssertLessThanOrEqual(player.aheadCount, 4 * player.playingCount)
    }

    func testOutOfSight() async {
        let player = makePlayer(), stage = Stage(300), seat = put(player, stage)
        await pass(player, 2)
        XCTAssertTrue(seat.isPlaying)
        // Its page is covered, and comes back.
        player.set(seat, seat.ref, isInFront: false)
        XCTAssertFalse(seat.isPlaying)
        XCTAssertEqual(player.aheadCount, 0)
        XCTAssertFalse(stage.isClear, "Its last picture stays")
        player.set(seat, seat.ref, isInFront: true)
        await pass(player, 2)
        XCTAssertTrue(seat.isPlaying)

        stage.move(to: 3000)
        await pass(player, 0.1)
        XCTAssertFalse(seat.isPlaying)
        XCTAssertTrue(stage.isClear, "Far away it holds no picture")
        player.leave(seat)
        XCTAssertEqual(player.playingCount, 0)
    }

    func testWhereNothingMayMove() async {
        let player = makePlayer(), stage = Stage(300), seat = put(player, stage)
        await pass(player, 2)
        player.follow { $0.isReduced = true }
        XCTAssertFalse(seat.isPlaying)
        XCTAssertEqual(player.aheadCount, 0)
        let before = stage.shown, alone = Stage(500)
        _ = put(player, alone, "arcade@1", isAlone: true)
        await pass(player, 2)
        XCTAssertEqual(stage.shown, before)
        XCTAssertEqual(alone.shown, 1, "Its first picture is its still")
        player.follow { $0.isReduced = false }
        await pass(player, 2)
        XCTAssertGreaterThan(stage.shown, before)
        XCTAssertGreaterThan(alone.shown, 1)
    }

    /// On mobile data only what somebody has opened.
    func testWhatMayBeFetched() async {
        let player = makePlayer()
        player.follow { $0.sparesData = true }
        film = nil
        _ = put(player, Stage(200))
        _ = put(player, Stage(400), "b", isOpened: true)
        await pass(player, 3)
        XCTAssertEqual(asked.first { $0.key == "a" }?.mayFetch, false)
        XCTAssertEqual(asked.first { $0.key == "b" }?.mayFetch, true)
        XCTAssertEqual(asked.count, 2, "Not again and again")
        XCTAssertEqual(player.playingCount, 0)
    }

    func testItGivesMemoryBack() async {
        let player = makePlayer(), stage = Stage(300)
        _ = put(player, stage)
        await pass(player, 2)
        XCTAssertEqual(player.playingCount, 1)
        player.freeMemory()
        XCTAssertEqual(player.aheadCount, 0)
        await pass(player, 5)
        XCTAssertEqual(player.playingCount, 0)
        await pass(player, 7)
        XCTAssertEqual(player.playingCount, 1)
    }

    func testWhatIsNoFilm() async {
        film = Data("no film".utf8)
        let player = makePlayer(), stage = Stage(300)
        _ = put(player, stage)
        await pass(player, 2)
        XCTAssertEqual(stage.shown, 0)
        XCTAssertEqual(asked.count, 1)
    }
}

final class ClipRulesTests: XCTestCase {
    func testWhenAnythingMoves() {
        let all = ClipRules(isInFront: true)
        XCTAssertTrue(all.mayPlay)
        let changes: [(inout ClipRules) -> Void] = [
            { $0.isInFront = false }, { $0.isReduced = true }, { $0.playsImages = false }, { $0.isLowPower = true }, { $0.isHot = true }
        ]
        for change in changes {
            var rules = all
            change(&rules)
            XCTAssertFalse(rules.mayPlay)
        }
        XCTAssertFalse(all.mayFetch(isOpened: true), "The frame does not answer")
    }

    func testHowMany() {
        XCTAssertEqual(ClipLimits.ceiling(processors: 6), 20)
        XCTAssertEqual(ClipLimits.most(cost: nil, rate: 12, ceiling: 20), 6)
        XCTAssertEqual(ClipLimits.most(cost: 0.0006, rate: 12, ceiling: 20), 20)
        XCTAssertEqual(ClipLimits.most(cost: 0.005, rate: 12, ceiling: 20), 4)
        XCTAssertEqual(ClipLimits.most(cost: 1, rate: 12, ceiling: 20), 2)
        XCTAssertEqual(ClipLimits.ahead(bytes: 135 * 240 * 4, playing: 20), 4)
        XCTAssertEqual(ClipLimits.ahead(bytes: 270 * 480 * 4, playing: 20), 1)
        XCTAssertEqual(ClipLimits.ahead(bytes: 270 * 480 * 4, playing: 6), 4)
    }

    func testHowAListRuns() {
        var motion = ClipMotion()
        motion.saw(40, in: 1 / 30)
        XCTAssertTrue(motion.isFast)
        motion.saw(10, in: 1 / 30)
        XCTAssertFalse(motion.isFast)
        XCTAssertFalse(motion.isAtRest)
        for _ in 0..<9 { motion.saw(0, in: 1 / 30) }
        XCTAssertTrue(motion.isAtRest)
        motion.saw(10, in: 1 / 30)
        XCTAssertFalse(motion.isAtRest)
    }

    func testWhoIsFirst() {
        let window = CGRect(x: 0, y: 0, width: 400, height: 800)
        func place(_ id: Int, _ y: CGFloat, isOpened: Bool = false) -> ClipChoice.Place {
            ClipChoice.Place(id: id, rect: CGRect(x: 0, y: y, width: 400, height: 100), isOpened: isOpened)
        }
        let places = [place(1, 0), place(2, 340), place(3, 600), place(4, -80), place(5, 900), place(6, 700, isOpened: true)]
        XCTAssertEqual(ClipChoice.order(places, in: window), [6, 2, 3, 1])
        XCTAssertTrue(ClipChoice.isInSight(CGRect(x: 0, y: -2000, width: 400, height: 2700), window), "It fills the window")
    }

    /// As the still below is cut: the same part of its height lies on the same part of the place's.
    @MainActor
    func testHowItIsCut() {
        let same = ClipView.part(of: CGSize(width: 135, height: 240), in: CGSize(width: 90, height: 160), crop: 0.37)
        XCTAssertEqual(same.width, 1, accuracy: 0.001)
        XCTAssertEqual(same.height, 1, accuracy: 0.001)
        let band = ClipView.part(of: CGSize(width: 100, height: 200), in: CGSize(width: 400, height: 200), crop: 0.37)
        XCTAssertEqual(band.width, 1, accuracy: 0.001)
        XCTAssertEqual(band.height, 0.25, accuracy: 0.001)
        XCTAssertEqual(band.minY, 0.75 * 0.37, accuracy: 0.001)
    }
}
