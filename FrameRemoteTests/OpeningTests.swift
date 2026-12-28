import XCTest
@testable import FrameRemote

/// A frame that says what it is and what it has, or is silent.
@MainActor
final class FrameAPIThatSays: FrameAPIOnlyPack {
    var said: FrameState?
    var list: Arcade?
    var pieces: [Piece]?
    /// Its answer is on its way.
    var isSlow = false
    /// The test is over, and so is every question.
    var isOver = false

    static func state(_ can: String) throws -> FrameState {
        let text = #"{"app": {"name": "Hall", "version": "1.4.0", "can": [\#(can)]}, "media": {}}"#
        return try JSONDecoder().decode(FrameState.self, from: Data(text.utf8))
    }

    override func collection(etag: String?) async throws -> Wanted<CollectionList> {
        guard pieces != nil else { throw FrameError.noAnswer }
        return .new(CollectionList(groups: []), etag: nil)
    }

    override func library(etag: String?) async throws -> Wanted<Library> {
        guard let pieces else { throw FrameError.noAnswer }
        return .new(Library(pieces: pieces, albums: []), etag: nil)
    }

    override func state() async throws -> FrameState {
        while !isOver, isSlow || said == nil { try await Task.sleep(for: .milliseconds(5)) }
        guard let said, !isOver else { throw FrameError.noAnswer }
        return said
    }

    override func arcade() async throws -> Arcade {
        guard let list else { throw FrameError.noAnswer }
        return list
    }
}

/// What the app shows first when it is opened again with a frame that it knows.
@MainActor
final class OpeningTests: XCTestCase {
    private let suite = "OpeningTests"
    private let frame = FrameAPIThatSays()
    private let record = FrameRecord(name: "Hall", home: FrameAddress(host: "192.0.2.1"))

    override func tearDown() async throws {
        frame.isOver = true
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        Kept(frame: record.id).removeAll()
        try? FileManager.default.removeItem(at: PackFile.place(of: record.id))
        try? FileManager.default.removeItem(at: AppModel.pictures(of: record.id))
    }

    private func state(_ can: String) throws -> FrameState { try FrameAPIThatSays.state(can) }

    /// As after the update of an app that has its lists.
    private func makeModel() throws -> AppModel {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite)), kept = Kept(frame: record.id), frame = self.frame
        defaults.set(true, forKey: "hasStarted")
        FrameBook(defaults).frames = [record]
        kept.write(try state(""), etag: nil, "state")
        kept.write(Library(pieces: [Piece(key: "a", mtime: 1)], albums: []), etag: nil, "library")
        return AppModel(defaults: defaults, makeAPI: { _, _ in frame })
    }

    func testWhatComesFirst() {
        typealias Opening = AppModel.Opening
        func opening(_ link: LinkState, _ can: Set<String> = ["pack"], _ isConstrained: Bool? = false) -> Opening {
            AppModel.opening(link, can: can, isConstrained: isConstrained)
        }
        XCTAssertEqual(opening(.fresh), .pictures)
        XCTAssertEqual(opening(.fresh, ["large"]), .wall)
        XCTAssertEqual(opening(.fresh, ["pack"], true), .wall)
        XCTAssertEqual(opening(.fresh, ["pack"], nil), .wait)
        XCTAssertEqual(opening(.asking, ["pack"], true), .wall, "It opens at once")
        XCTAssertEqual(opening(.asking), .wait, "What it could the last time says nothing")
        for link in [LinkState.silent(since: Date()), .pinNeeded, .networkRefused, .unknownName, .starting(phase: nil)] {
            XCTAssertEqual(opening(link), .wall)
        }
    }

    func testAKnownFrameThatHasThePackNow() async throws {
        frame.said = try state(#""pack""#)
        let model = try makeModel()
        XCTAssertNotNil(model.store?.listsAt)
        XCTAssertTrue(model.isOpening, "The wall does not flash up before it")
        XCTAssertNil(model.ready)
        model.start()
        await model.finishOpening()
        model.stop()
        try XCTSkipIf(model.isConstrained, "This machine spares data")
        let ready = try XCTUnwrap(model.ready)
        XCTAssertFalse(model.isOpening)

        // Once: whoever did not want to wait is not asked again.
        model.goOn(after: ready, byHand: true)
        let later = try makeModel()
        later.start()
        await later.finishOpening()
        later.stop()
        XCTAssertNil(later.ready)
        XCTAssertFalse(later.isOpening)
    }

    /// The page is there before the answer, and goes on when it comes.
    func testASlowAnswer() async throws {
        frame.said = try state(#""pack""#)
        frame.isSlow = true
        let model = try makeModel()
        model.start()
        let steps = Box(0)
        await model.finishOpening { _ in steps.value += 1 }
        XCTAssertEqual(steps.value, 16, "0.8 s")
        try XCTSkipIf(model.isConstrained, "This machine spares data")
        let ready = try XCTUnwrap(model.ready)
        XCTAssertTrue(model.isOpening)
        XCTAssertEqual(ready.page.title, ReadyWords.title)
        XCTAssertEqual(ready.progress.shown, 0)
        let more = Box(0), open = FindPage.Key(title: ReadyWords.openAnyway, act: .open)
        let goesOn = await model.askOn(ready) { [frame] _ in
            more.value += 1
            if more.value == 40 { XCTAssertNil(ready.page.second) }
            if more.value == 46 {
                XCTAssertEqual(ready.page.second, open, "After three seconds one can go")
                frame.isSlow = false
            }
            if more.value > 46 { try await Task.sleep(for: .milliseconds(50)) }
        }
        model.stop()
        XCTAssertTrue(goesOn)
        XCTAssertTrue(model.ready === ready, "The same page")
        XCTAssertFalse(model.isOpening)
        XCTAssertNotNil(try makeModel().ready, "Closed during it, it comes again")
    }

    func testAnOlderFrameOpensAsBefore() async throws {
        frame.said = try state(#""large""#)
        frame.isSlow = true
        let model = try makeModel()
        model.start()
        await model.finishOpening { _ in }
        try XCTSkipIf(model.isConstrained, "This machine spares data")
        let ready = try XCTUnwrap(model.ready)
        frame.isSlow = false
        let goesOn = await model.askOn(ready)
        model.stop()
        XCTAssertFalse(goesOn)
        XCTAssertNil(model.ready)
        XCTAssertFalse(model.isOpening)

        // It has said so, and the page does not come at every start.
        frame.isSlow = true
        let later = try makeModel()
        later.start()
        await later.finishOpening { _ in }
        later.stop()
        XCTAssertNil(later.ready)
        XCTAssertFalse(later.isOpening)
    }

    func testWithoutAnAnswerTheWaitIsLeftForTheNextStart() async throws {
        let model = try makeModel()
        model.start()
        let steps = Box(0)
        await model.finishOpening { _ in steps.value += 1 }
        try XCTSkipIf(model.isConstrained, "This machine spares data")
        let ready = try XCTUnwrap(model.ready)
        let goesOn = await model.askOn(ready) { _ in steps.value += 1 }
        model.stop()
        XCTAssertFalse(goesOn)
        XCTAssertNil(model.ready)
        XCTAssertFalse(model.isOpening)
        XCTAssertEqual(steps.value, 320, "16 s in all")

        // Not at every start: only the ground is there. The step itself is not used up.
        frame.isSlow = true
        frame.said = try state(#""pack""#)
        let later = try makeModel()
        later.start()
        await later.finishOpening { _ in }
        XCTAssertNil(later.ready)
        XCTAssertFalse(later.isOpening)
        try await Task.sleep(for: .milliseconds(300))
        frame.isSlow = false
        await until { later.ready != nil }
        later.stop()

        // A day later.
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removeObject(forKey: "gettingReady")
        defaults.set([record.id.uuidString: Date().addingTimeInterval(-90_000)], forKey: "waitedInVain")
        frame.isSlow = true
        let tomorrow = try makeModel()
        tomorrow.start()
        await tomorrow.finishOpening { _ in }
        tomorrow.stop()
        XCTAssertNotNil(tomorrow.ready)
    }

    /// The app was updated before the frame, and the frame's first answer after its own update takes a while.
    func testTheFrameIsUpdatedAfterTheApp() async throws {
        frame.said = try state(#""large""#)
        let model = try makeModel()
        model.start()
        await model.finishOpening()
        model.stop()
        XCTAssertNil(model.ready)

        frame.said = try state(#""pack""#)
        for isBusy in [true, false] {
            frame.isSlow = true
            let later = try makeModel()
            later.start()
            await later.finishOpening { _ in }
            XCTAssertNil(later.ready)
            XCTAssertFalse(later.isOpening, "The wall is there")
            try await Task.sleep(for: .milliseconds(300))
            try XCTSkipIf(later.isConstrained, "This machine spares data")
            if isBusy { later.open(.collection) }
            frame.isSlow = false
            await until { later.store?.link == .fresh }
            try await Task.sleep(for: .milliseconds(100))
            later.stop()
            XCTAssertEqual(later.ready == nil, isBusy, "Nobody is torn away from a page")
        }
    }

    /// The step came to its end, and the frame was still making its pack.
    func testWithoutThePackTheStepIsNotUsedUp() async throws {
        frame.said = try state(#""pack""#)
        let model = try makeModel()
        model.start()
        await model.finishOpening()
        model.stop()
        try XCTSkipIf(model.isConstrained, "This machine spares data")
        model.goOn(after: try XCTUnwrap(model.ready))
        XCTAssertNil(model.ready)

        let next = try makeModel()
        XCTAssertNil(next.ready)
        next.start()
        await next.finishOpening()
        next.stop()
        XCTAssertNotNil(next.ready)
    }

    /// No page can be opened before the pictures of the phone are in memory.
    func testThePackIsReadBeforeTheWall() async throws {
        try await MadePack.lay([(key: "a", t: 1, data: PicturesOnly.png(9, 16))], for: [Piece(key: "a", mtime: 1)],
                               at: PackFile.place(of: record.id))
        let later = try makeModel()
        XCTAssertTrue(later.isOpening)
        // Without the frame, and without waiting for it.
        let steps = Box(0)
        await later.finishOpening { _ in steps.value += 1 }
        XCTAssertEqual(steps.value, 0)
        XCTAssertFalse(later.isOpening)
        XCTAssertNotNil(later.pictures.held(.tile("a", t: 1)))
    }

    // MARK: The cartridges

    func testTheCartridgesAreThereAfterTheNextStart() async throws {
        let kept = Kept(frame: record.id), moss = Cartridge(title: "Moss Runner", system: "pocket", cartridgeID: "c1"), frame = self.frame
        frame.said = try state("")
        let store = FrameStore(record: record, pin: nil, kept: kept, makeAPI: { _, _ in frame })
        let first = GamesArcade(kept: kept)
        XCTAssertNil(first.cartridges)
        frame.list = Arcade(cartridges: [moss], now: ArcadeNow())
        await first.read(store)
        XCTAssertEqual(first.cartridges, [moss])
        await until { kept.read([Cartridge].self, "cartridges") != nil }

        let later = GamesArcade(kept: kept)
        XCTAssertEqual(later.cartridges, [moss])
        XCTAssertFalse(later.isRenewed)
        frame.list = nil
        await later.read(store)
        XCTAssertTrue(later.hasFailed)
        XCTAssertEqual(later.cartridges, [moss], "Better than none")
        frame.list = Arcade(cartridges: [], now: ArcadeNow())
        await later.read(store)
        XCTAssertEqual(later.cartridges, [])
        XCTAssertTrue(later.isRenewed)
    }
}
