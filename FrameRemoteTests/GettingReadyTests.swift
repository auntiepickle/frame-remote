import SwiftUI
import XCTest
@testable import FrameRemote

/// A frame and a phone of which a test says how each part goes. Time runs as fast as the test, in the steps of the page.
@MainActor
private final class Stage {
    var link = LinkState.fresh
    var can: Set<String> = ["pack"]
    var plan = ReadyPlan()
    var hasLists = false
    /// How many tries come to nothing before the lists are there.
    var listFailures = 0
    /// What each try for the pack does; when none is left it comes.
    var packTries: [any Error] = []
    /// Some bytes come all the time, and never all of them.
    var trickles = false
    /// Nothing comes from a try until the test lets it.
    var holdsPack = false, holdsTiles = false
    var tileBytes = 6500
    var tileError: FrameError?
    /// What hangs, and what the phone has of it.
    var hung: PictureRef?
    var here: [PictureRef: (image: CGImage, isSharp: Bool)] = [:]
    /// What a try for the pack shows, one after the other, before its last bytes.
    var news: [PackNews] = []

    private(set) var log: [String] = []
    private(set) var loaded: [PictureRef] = []
    var steps = 0
    /// Called with each step of the clock.
    var onStep: @MainActor (Int) -> Void = { _ in }

    static func image() -> CGImage {
        guard let image = PictureReader.picture(PicturesOnly.png(9, 16), longest: 96) else { fatalError("no picture") }
        return image
    }

    func pause() async throws {
        // The page's own clock and whoever waits by it sleep here. Each lets the others go first.
        for _ in 0..<10 { await Task.yield() }
        try Task.checkCancellation()
        steps += 1
        onStep(steps)
        if steps > 20_000 { throw CancellationError() }
    }

    private func hold(_ isHeld: @MainActor () -> Bool) async throws {
        while isHeld() { try await Task.sleep(for: .milliseconds(1)) }
    }

    func makeReady() -> GettingReady {
        let source = ReadySource(link: { self.link }, can: { self.can }, hasGalleries: { self.hasLists }, hasLists: { self.hasLists },
                                 readLists: {
                                     self.log.append("lists")
                                     if self.listFailures > 0 { self.listFailures -= 1 } else { self.hasLists = true }
                                 },
                                 readGames: { self.log.append("games") },
                                 plan: { self.plan },
                                 readPack: { tell, show in
                                     self.log.append("pack")
                                     if !self.packTries.isEmpty {
                                         let error = self.packTries.removeFirst()
                                         if !(error is PackInTheMaking) { tell(20_000, 50_000) }
                                         throw error
                                     }
                                     var have = 1000
                                     while self.trickles {
                                         have += 1
                                         tell(have, 50_000)
                                         await Task.yield()
                                         try Task.checkCancellation()
                                     }
                                     tell(30_000, 50_000)
                                     for (at, one) in self.news.enumerated() {
                                         tell(30_001 + at, 50_000)
                                         show(one)
                                         for _ in 0..<12 { await Task.yield() }
                                     }
                                     try await self.hold { self.holdsPack }
                                     tell(50_000, 50_000)
                                 },
                                 load: { ref in
                                     try await self.hold { self.holdsTiles }
                                     self.loaded.append(ref)
                                     if let error = self.tileError { throw error }
                                     if ref == self.hung { self.here[ref] = (image: Stage.image(), isSharp: true) }
                                     return self.tileBytes
                                 },
                                 tryAgain: { self.log.append("again") },
                                 hung: { self.hung }, here: { self.here[$0] })
        return GettingReady(source, pause: { _ in try await self.pause() })
    }
}

@MainActor
final class GettingReadyTests: XCTestCase {
    private let stage = Stage()

    private func piece(_ key: String, _ more: (inout Piece) -> Void = { _ in }) -> Piece {
        var piece = Piece(key: key, type: "image", mtime: 5)
        more(&piece)
        return piece
    }

    /// Two galleries with twelve pieces each; the second one hangs.
    private func makePlan() -> ReadyPlan {
        let one = (0..<12).map { "a\($0)" }, two = (0..<12).map { "b\($0)" }
        var plan = ReadyPlan()
        plan.pieces = Dictionary(uniqueKeysWithValues: (one + two + ["game"]).map { ($0, piece($0)) })
        plan.galleries = [Gallery(name: "One", covers: [Gallery.Cover(key: "a3", t: 5)], keys: one),
                          Gallery(name: "Two", covers: [Gallery.Cover(key: "b0", t: 5)], keys: two)]
        plan.hanging = ["Two"]
        plan.wall = ["b1", "b2"]
        plan.games = [piece("game")]
        return plan
    }

    private func keys(_ refs: [PictureRef]) -> [String] { refs.compactMap { $0.piece } }

    // MARK: The order

    func testWhatIsSeenFirstComesFirst() {
        var plan = makePlan()
        XCTAssertEqual(plan.first, ["a3", "b0", "b1", "b2", "game"].map { PictureRef.tile($0, t: 5) })

        let small = keys(plan.small)
        XCTAssertEqual(Array(small.prefix(4)), ["a3", "b0", "b1", "b2"])
        XCTAssertEqual(small.count, Set(small).count, "Each one once")
        XCTAssertEqual(Set(small), Set((0..<9).flatMap { ["a\($0)", "b\($0)"] } + ["game"]))
        XCTAssertTrue(plan.small.allSatisfy { if case .small = $0 { return true } else { return false } })

        let all = plan.all(can: []), order = keys(all)
        XCTAssertEqual(Set(order), Set(plan.pieces.keys))
        XCTAssertEqual(order.count, Set(order).count)
        let hung = (0..<12).compactMap { order.firstIndex(of: "b\($0)") }, seen = (0..<9).compactMap { order.firstIndex(of: "a\($0)") }
        let rest = (9..<12).compactMap { order.firstIndex(of: "a\($0)") }
        XCTAssertLessThan(hung.max() ?? 99, order.firstIndex(of: "a0") ?? 0)
        XCTAssertLessThan(seen.max() ?? 99, rest.min() ?? 0)
        XCTAssertEqual(plan.all(can: ["large"]).filter { if case .page = $0 { return true } else { return false } },
                       [PictureRef.page("a3", t: 5), PictureRef.page("b0", t: 5)])

        plan.pieces["a0"]?.hidden = true
        plan.pieces["a1"]?.error = "torn"
        plan.pieces["a2"]?.mtime = nil
        let less = keys(plan.all(can: []))
        for key in ["a0", "a1", "a2"] { XCTAssertFalse(less.contains(key), key) }
    }

    func testAnEmptyFrame() async {
        stage.plan = ReadyPlan()
        let ready = stage.makeReady()
        await ready.run()
        XCTAssertTrue(ready.isDone)
        XCTAssertEqual(ready.progress.shown, 1)
    }

    // MARK: The progress

    func testTheProgressNeverRunsBackwards() {
        var progress = ReadyProgress()
        var last = 0.0
        func look(_ line: UInt = #line) {
            progress.show()
            XCTAssertGreaterThanOrEqual(progress.shown, last, line: line)
            XCTAssertLessThan(progress.shown, 1, line: line)
            last = progress.shown
        }
        look()
        progress.lists.done = progress.lists.expected
        look()
        // More than was guessed.
        progress.soft.done = 400_000
        look()
        progress.soft.expected = 2_000_000
        look()
        XCTAssertLessThan(progress.share, progress.shown)
        // From the beginning.
        progress.soft.done = 0
        look()
        progress.soft.done = 2_000_000
        look()
        progress.sharp.done = progress.sharp.expected
        look()
        XCTAssertEqual(progress.share, 1)
        progress.end()
        XCTAssertEqual(progress.shown, 1)
    }

    // MARK: The end

    func testItEndsByItself() async {
        stage.plan = makePlan()
        let ready = stage.makeReady()
        await ready.run()
        XCTAssertTrue(ready.isDone)
        XCTAssertFalse(ready.canOpen)
        XCTAssertEqual(stage.log, ["lists", "pack", "games"])
        XCTAssertEqual(stage.loaded, stage.plan.first)
        XCTAssertGreaterThanOrEqual(ready.seconds, GettingReady.Seconds.least - 0.01)
        XCTAssertLessThan(ready.seconds, 5)
    }

    func testOnlySoManySharpOnes() async {
        stage.plan = makePlan()
        stage.tileBytes = ReadyProgress.sharpBytes / 2
        let ready = stage.makeReady()
        await ready.run()
        XCTAssertTrue(ready.isDone)
        XCTAssertEqual(stage.loaded.count, 2)
    }

    /// Lists and soft ones are there, and the sharp ones hang in the link.
    func testOpenNowAndTheLimit() async {
        stage.plan = makePlan()
        stage.holdsTiles = true
        let ready = stage.makeReady()
        let opened = Box<Double?>(nil), shown = Box(0.0)
        stage.onStep = { _ in
            if ready.canOpen, opened.value == nil { opened.value = ready.seconds }
            XCTAssertGreaterThanOrEqual(ready.progress.shown, shown.value)
            shown.value = ready.progress.shown
        }
        await ready.run()
        XCTAssertEqual(opened.value ?? 0, GettingReady.Seconds.long, accuracy: 0.5)
        XCTAssertTrue(ready.isDone, "Nobody waits for them for ever")
        XCTAssertLessThan(ready.seconds, GettingReady.Seconds.old + 5)
        stage.holdsTiles = false
    }

    func testNoOpenNowWithoutThePack() async {
        stage.plan = makePlan()
        stage.holdsPack = true
        let ready = stage.makeReady()
        stage.onStep = { [stage] _ in
            if ready.seconds > 14 { stage.holdsPack = false } else { XCTAssertFalse(ready.canOpen) }
        }
        await ready.run()
        XCTAssertTrue(ready.isDone)
        XCTAssertFalse(ready.isLost)
    }

    /// Nothing is wrong, and it would take minutes.
    func testATrickleHoldsNobody() async {
        stage.plan = makePlan()
        stage.trickles = true
        let ready = stage.makeReady()
        let button = Box<Double?>(nil)
        stage.onStep = { [stage] _ in
            XCTAssertFalse(ready.isStuck)
            guard button.value == nil, let key = ready.page.second else { return }
            button.value = ready.seconds
            XCTAssertEqual(key, FindPage.Key(title: ReadyWords.openAnyway, act: .open))
            stage.trickles = false
        }
        await ready.run()
        XCTAssertTrue(ready.isDone)
        XCTAssertEqual(button.value ?? 0, GettingReady.Seconds.held, accuracy: 0.5)
    }

    func testStuckAndTriedAgain() async {
        stage.plan = makePlan()
        stage.holdsPack = true
        let ready = stage.makeReady()
        let stuck = Box<Double?>(nil)
        stage.onStep = { [stage] _ in
            guard ready.isStuck, stuck.value == nil else { return }
            stuck.value = ready.seconds
            XCTAssertEqual(ready.page.main?.act, .again)
            XCTAssertEqual(ready.page.second?.title, ReadyWords.openAnyway)
            stage.holdsPack = false
            ready.tryAgain()
            XCTAssertFalse(ready.isStuck)
        }
        await ready.run()
        XCTAssertTrue(ready.isDone)
        XCTAssertEqual(stuck.value ?? 0, GettingReady.Seconds.stuck, accuracy: 2)
        XCTAssertEqual(stage.log.filter { $0 == "lists" }.count, 1, "What is there is not asked for again")
        XCTAssertTrue(stage.log.contains("again"))
    }

    func testALostLinkGoesOn() async {
        stage.plan = makePlan()
        stage.listFailures = 2
        stage.packTries = [FrameError.noAnswer, FrameError.noAnswer, FrameError.noAnswer]
        let ready = stage.makeReady()
        let wasLost = Box(false)
        stage.onStep = { _ in if ready.isLost { wasLost.value = true } }
        await ready.run()
        XCTAssertTrue(ready.isDone)
        XCTAssertTrue(wasLost.value)
        XCTAssertFalse(ready.isLost)
        XCTAssertEqual(stage.log, ["lists", "lists", "lists", "pack", "pack", "pack", "pack", "games"])
        XCTAssertFalse(stage.loaded.contains { if case .small = $0 { return true } else { return false } })
    }

    func testTimeStandsStillWhileTheAppIsAway() async {
        stage.plan = makePlan()
        stage.holdsPack = true
        let ready = stage.makeReady()
        ready.isInFront = false
        let isBack = Box(false)
        stage.onStep = { [stage] step in
            guard step > 500, !isBack.value else { return }
            isBack.value = true
            XCTAssertEqual(ready.seconds, 0)
            XCTAssertFalse(ready.isStuck)
            ready.isInFront = true
            stage.holdsPack = false
        }
        await ready.run()
        XCTAssertTrue(ready.isDone)
    }

    func testItWaitsForThePIN() async {
        stage.plan = makePlan()
        stage.link = .pinNeeded
        let ready = stage.makeReady()
        stage.onStep = { [stage] step in
            guard step == 20 else { return }
            XCTAssertEqual(stage.log, [])
            XCTAssertEqual(ready.page.main?.act, .pin)
            XCTAssertEqual(ready.page.second?.act, .open)
            stage.link = .fresh
        }
        await ready.run()
        XCTAssertTrue(ready.isDone)
    }

    /// The PIN was set or changed meanwhile. That is no broken link.
    func testThePackNeedsThePIN() async {
        stage.plan = makePlan()
        stage.packTries = [FrameError.pinNeeded]
        let ready = stage.makeReady(), since = Box<Int?>(nil), hasAsked = Box(false)
        stage.onStep = { [stage] step in
            XCTAssertFalse(ready.isLost)
            guard stage.log.contains("pack") else { return }
            // As the store says it.
            if since.value == nil {
                since.value = step
                stage.link = .pinNeeded
            }
            if ready.page.main?.act == .pin { hasAsked.value = true }
            if step == (since.value ?? 0) + 20 { stage.link = .fresh }
        }
        await ready.run()
        XCTAssertTrue(ready.isDone)
        XCTAssertTrue(hasAsked.value)
        XCTAssertEqual(stage.log, ["lists", "pack", "pack", "games"])
    }

    // MARK: Older frames

    func testAFrameWithoutThePack() async {
        stage.plan = makePlan()
        stage.can = []
        let ready = stage.makeReady()
        await ready.run()
        XCTAssertTrue(ready.isDone)
        XCTAssertFalse(stage.log.contains("pack"))
        XCTAssertEqual(stage.loaded, stage.plan.small + stage.plan.first)
    }

    func testAnOlderFrameHasALimit() async {
        stage.plan = makePlan()
        stage.can = []
        stage.holdsTiles = true
        let ready = stage.makeReady()
        await ready.run()
        XCTAssertTrue(ready.isDone)
        XCTAssertEqual(ready.seconds, GettingReady.Seconds.old, accuracy: 2)
        stage.holdsTiles = false
    }

    /// It takes too long until the pack is made. The page says why it waits, and one can go.
    func testAPackThatIsNotMadeYet() async {
        stage.plan = makePlan()
        stage.packTries = Array(repeating: PackInTheMaking(after: 8), count: 50)
        let ready = stage.makeReady()
        let button = Box<Double?>(nil), text = Box("")
        stage.onStep = { _ in
            guard ready.isBuilding else { return }
            text.value = ready.page.text
            XCTAssertFalse(ready.isStuck)
            if button.value == nil, ready.page.second?.act == .open { button.value = ready.seconds }
        }
        await ready.run()
        XCTAssertTrue(ready.isDone)
        XCTAssertFalse(ready.isBuilding)
        XCTAssertEqual(text.value, "Your frame is getting them ready.")
        XCTAssertEqual(button.value ?? 0, GettingReady.Seconds.long, accuracy: 0.5)
        XCTAssertEqual(ready.seconds, GettingReady.Seconds.building, accuracy: 3)
        XCTAssertEqual(stage.log.filter { $0 == "pack" }.count, 6, "At 0, 8, 16, 24, 32 and 40 seconds")
        XCTAssertEqual(stage.loaded, stage.plan.small + stage.plan.first)
    }

    func testOnePictureThatIsNotThere() async {
        stage.plan = makePlan()
        stage.tileError = .refused(status: 404, message: "no thumbnail")
        let ready = stage.makeReady()
        await ready.run()
        XCTAssertTrue(ready.isDone)
        XCTAssertEqual(stage.loaded, stage.plan.first, "Each is asked for once")
    }

    // MARK: Words and places

    func testTheWords() {
        func page(_ link: LinkState = .fresh, lost: Bool = false, stuck: Bool = false, open: Bool = false) -> FindPage {
            ReadyWords.page(link: link, isLost: lost, isStuck: stuck, canOpen: open)
        }
        XCTAssertNil(page().main)
        XCTAssertNil(page().second)
        XCTAssertEqual(page(open: true).second, FindPage.Key(title: "Open now", act: .open))
        XCTAssertNil(page(open: true).main, "A quiet one")
        XCTAssertNotEqual(page(lost: true).text, page().text)
        XCTAssertEqual(page(stuck: true).main?.act, .again)
        XCTAssertEqual(page(.silent(since: Date())).text, page(lost: true).text)
        XCTAssertEqual([0, 0.1, 0.3, 0.6, 0.8, 1].map { ReadyWords.quarter($0) },
                       [nil, nil, "25 percent", "50 percent", "75 percent", nil])
    }

    func testTheLineGetsMoreExact() {
        func line(_ stage: GettingReady.Stage) -> String {
            ReadyWords.page(link: .fresh, isLost: false, isStuck: false, canOpen: false, stage: stage).text
        }
        XCTAssertEqual(line(.finding), "Finding your library")
        XCTAssertEqual(line(.library(1)), "1 piece is on your frame")
        XCTAssertEqual(line(.library(1306)), "\(1306.formatted()) pieces are on your frame")
        XCTAssertEqual(line(.coming(412, of: 1306)), "412 of \(1306.formatted())")
        XCTAssertEqual(line(.sharp(1306, of: 1306)), "All \(1306.formatted()) are here. Now the first sharp ones.")
        XCTAssertEqual(line(.sharp(80, of: 90)), "80 are here. Now the first sharp ones.")
        let lost = ReadyWords.page(link: .fresh, isLost: true, isStuck: false, canOpen: false, stage: .coming(1, of: 2))
        XCTAssertFalse(lost.text.contains("of"), "What went wrong is said instead")
    }

    /// Two hundred pieces of news: what is shown changes three times a second at most, never goes back, and VoiceOver hears one sentence.
    func testTheNumbersDoNotRace() async {
        stage.plan = makePlan()
        stage.hung = .tile("b1", t: 5)
        stage.news = (1...200).map { PackNews(total: 200, have: $0, records: []) }
        let ready = stage.makeReady()
        let last = Box(0), changes = Box<[Double]>([]), spoken = Box<Set<String>>([])
        stage.onStep = { _ in
            guard case .coming(let have, let total) = ready.stage else { return }
            XCTAssertEqual(total, 200)
            XCTAssertGreaterThanOrEqual(have, last.value)
            spoken.value.insert(ready.spoken)
            if have != last.value { changes.value.append(ready.seconds) }
            last.value = have
        }
        await ready.run()
        XCTAssertGreaterThan(changes.value.count, 2)
        for (one, next) in zip(changes.value, changes.value.dropFirst()) {
            XCTAssertGreaterThanOrEqual(next - one, GettingReady.Seconds.words - 0.001)
        }
        XCTAssertEqual(spoken.value, ["200 pictures are on their way"])
    }

    // MARK: The large picture

    func testWhatHangsComesFirstAndOnce() async {
        stage.plan = makePlan()
        stage.hung = .tile("b1", t: 5)
        let ready = stage.makeReady()
        XCTAssertFalse(ready.followsQuestion)
        await ready.run()
        XCTAssertNotNil(ready.picture)
        XCTAssertEqual(stage.loaded.first, .tile("b1", t: 5))
        XCTAssertEqual(Array(stage.loaded.dropFirst()), stage.plan.first, "The other time it comes from the phone")
    }

    func testThePictureHoldsNothingUp() async {
        stage.plan = makePlan()
        stage.hung = .tile("b1", t: 5)
        stage.holdsTiles = true
        let ready = stage.makeReady(), begun = Box<Double?>(nil)
        stage.onStep = { [stage] _ in
            guard begun.value == nil, stage.log.contains("pack") else { return }
            begun.value = ready.seconds
            stage.holdsTiles = false
        }
        await ready.run()
        XCTAssertTrue(ready.isDone)
        XCTAssertEqual(begun.value ?? 0, GettingReady.Seconds.picture, accuracy: 0.5)
    }

    func testThePictureOfWhatHangsIsNotAskedForTwice() async {
        stage.plan = makePlan()
        stage.hung = .tile("b1", t: 5)
        stage.here = [.tile("b1", t: 5): (image: Stage.image(), isSharp: true)]
        let ready = stage.makeReady()
        await ready.run()
        XCTAssertEqual(stage.loaded, stage.plan.first)
        XCTAssertNotNil(ready.picture)
    }

    // MARK: Where it stands

    private let phone = WallSpace(size: CGSize(width: 393, height: 852), safe: .init(top: 59, leading: 0, bottom: 34, trailing: 0))
    private let small = WallSpace(size: CGSize(width: 375, height: 667), safe: .init(top: 20, leading: 0, bottom: 0, trailing: 0))
    private let side = WallSpace(size: CGSize(width: 852, height: 393), safe: .init(top: 0, leading: 59, bottom: 21, trailing: 59))
    private let open = WallSpace(size: CGSize(width: 604, height: 859), safe: .init(top: 52, leading: 0, bottom: 21, trailing: 0))
    private let pad = WallSpace(size: CGSize(width: 1024, height: 1366), safe: .init(top: 24, leading: 0, bottom: 20, trailing: 0))

    /// Wall and picture stay where they are when the buttons come, and nothing lies over anything that is read.
    func testTheBlockAtTheFoot() throws {
        let plain = ReadyWords.page(link: .fresh, isLost: false, isStuck: false, canOpen: false, stage: .coming(1, of: 2))
        let quiet = ReadyWords.page(link: .fresh, isLost: false, isStuck: false, canOpen: true, stage: .coming(1, of: 2))
        let stuck = ReadyWords.page(link: .fresh, isLost: false, isStuck: true, canOpen: false, stage: .coming(1, of: 2))
        for space in [phone, small, open, pad] {
            let all = [plain, quiet, stuck].map { ReadyPlaces.at(space, $0, scale: 3) }
            for (places, page) in zip(all, [plain, quiet, stuck]) {
                XCTAssertNil(places.list)
                XCTAssertEqual(places.wall, all[0].wall)
                XCTAssertEqual(places.picture, all[0].picture)
                XCTAssertEqual(places.buttons, all[0].buttons)
                let picture = try XCTUnwrap(places.picture), ground = try XCTUnwrap(places.ground)
                XCTAssertGreaterThanOrEqual(picture.minY, space.safe.top)
                XCTAssertLessThanOrEqual(picture.maxY, ground)
                XCTAssertLessThan(ground, places.words.minY)
                let keys: CGFloat = page.main != nil ? 104 : page.second != nil ? 44 : 0
                XCTAssertLessThanOrEqual(places.words.maxY, places.buttons.maxY - keys)
                XCTAssertLessThanOrEqual(places.buttons.maxY, space.size.height - 16)
                XCTAssertEqual(places.wall.minY, 0)
                XCTAssertEqual(places.wall.width, space.size.width)
            }
        }
    }

    func testWallAndWordsHaveASideEach() throws {
        var bent = open
        bent.folds = [Fold(frame: CGRect(x: 0, y: 410, width: 604, height: 40), isActive: true)]
        var book = WallSpace(size: CGSize(width: 859, height: 604), safe: .init(top: 24, leading: 0, bottom: 21, trailing: 0))
        book.folds = [Fold(frame: CGRect(x: 410, y: 0, width: 40, height: 604), isActive: true)]
        let page = ReadyWords.page(link: .fresh, isLost: false, isStuck: true, canOpen: false)
        for space in [side, bent, book] {
            let places = ReadyPlaces.at(space, page, scale: 3)
            XCTAssertNil(places.list)
            XCTAssertNil(places.ground)
            let picture = try XCTUnwrap(places.picture)
            XCTAssertTrue(places.wall.contains(picture))
            for text in [places.words, places.buttons] {
                XCTAssertFalse(places.wall.intersects(text))
                XCTAssertTrue(CGRect(origin: .zero, size: space.size).contains(text))
            }
            for fold in space.folds { XCTAssertFalse(fold.frame.intersects(places.wall)) }
        }
    }

    func testTheLargestLettersWin() throws {
        var space = phone
        space.isLargeText = true
        space.letters = 3
        let page = ReadyWords.page(link: .fresh, isLost: false, isStuck: true, canOpen: false)
        let places = ReadyPlaces.at(space, page, scale: 3, listHeight: 700)
        let list = try XCTUnwrap(places.list)
        XCTAssertNil(places.picture)
        XCTAssertEqual(list.height, 700)
        XCTAssertEqual(places.ground, list.minY)
    }
}
