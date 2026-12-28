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

    private(set) var log: [String] = []
    private(set) var loaded: [PictureRef] = []
    var steps = 0
    /// Called with each step of the clock.
    var onStep: @MainActor (Int) -> Void = { _ in }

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
                                 readPack: { tell in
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
                                     try await self.hold { self.holdsPack }
                                     tell(50_000, 50_000)
                                 },
                                 load: { ref in
                                     try await self.hold { self.holdsTiles }
                                     self.loaded.append(ref)
                                     if let error = self.tileError { throw error }
                                     return self.tileBytes
                                 },
                                 tryAgain: { self.log.append("again") })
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

    /// Picture, words and buttons stand where the question before had them.
    func testItStandsWhereThePageBeforeStood() {
        let before = FindPage(title: "Is this your frame?", text: "It shows “Two moons”")
        let phone = WallSpace(size: CGSize(width: 393, height: 852), safe: .init(top: 59, leading: 0, bottom: 34, trailing: 0), column: nil,
                              isLargeText: false, letters: 1, folds: [])
        let side = WallSpace(size: CGSize(width: 852, height: 393), safe: .init(top: 0, leading: 59, bottom: 21, trailing: 59), column: nil,
                             isLargeText: false, letters: 1, folds: [])
        for space in [phone, side] {
            for isStuck in [false, true] {
                let now = ReadyWords.page(link: .fresh, isLost: isStuck, isStuck: isStuck, canOpen: false)
                XCTAssertEqual(FindPlaces.at(space, .frame(now), hasDone: false), FindPlaces.at(space, .frame(before), hasDone: false))
            }
        }
    }
}
