import XCTest
@testable import FrameRemote

/// A place that has clips, as the script says.
@MainActor
final class ClipsOnly: ClipSource {
    var clips: [PieceKey: ClipEntry] = [:]
    var etag = "one"
    /// In place of each answer to the list, or to a clip.
    var listError: FrameError?, filmError: FrameError?
    /// By the key; else three bytes.
    var films: [PieceKey: Data] = [:]
    var onFilm: () -> Void = {}
    /// These alone fail.
    var bad: Set<PieceKey> = []
    /// How long a film takes.
    var slowness = Duration.milliseconds(5)
    /// Before it ends.
    var wait: () async -> Void = {}
    private(set) var lists = 0
    private(set) var tags: [String?] = []
    private(set) var asked: [String] = []
    private(set) var mostAtOnce = 0
    private var atOnce = 0

    func list(etag: String?) async throws -> Wanted<ClipList> {
        lists += 1
        tags.append(etag)
        if let listError { throw listError }
        return etag == self.etag ? .same : .new(ClipList(clips: clips), etag: self.etag)
    }

    func film(_ ref: ClipRef) async throws -> Data {
        asked.append("\(ref.key) \(ref.version)")
        onFilm()
        atOnce += 1
        mostAtOnce = max(mostAtOnce, atOnce)
        defer { atOnce -= 1 }
        await wait()
        try await Task.sleep(for: slowness)
        if bad.contains(ref.key) { throw FrameError.noAnswer }
        if let filmError { throw filmError }
        return films[ref.key] ?? Data([1, 2, 3])
    }
}

final class ClipListTests: XCTestCase {
    private func read(_ text: String) throws -> [PieceKey: ClipEntry] {
        try JSONDecoder().decode(ClipList.self, from: Data(text.utf8)).clips
    }

    /// More values may come one day, and what cannot be read costs only itself.
    func testItIsReadSoftly() throws {
        let clips = try read(#"""
            {"clips": {"a#1": ["7e4a01c3", 21034, 3000, 0], "b": ["19b2c7f0", 9000, 2400, 1, 270, {"x": []}],
                       "c": ["00000001"], "d": [], "e": [5, 1, 1, 0], "f": null, "g": ["2", "many", -4, 0]}, "more": 1}
            """#)
        XCTAssertEqual(clips["a#1"], ClipEntry(version: "7e4a01c3", bytes: 21034, milliseconds: 3000))
        XCTAssertEqual(clips["b"], ClipEntry(version: "19b2c7f0", bytes: 9000, milliseconds: 2400, isCells: true))
        XCTAssertEqual(clips["c"], ClipEntry(version: "00000001"))
        XCTAssertEqual(clips["g"], ClipEntry(version: "2"))
        XCTAssertEqual(clips.count, 4)
        XCTAssertThrowsError(try read(#"{"ok": true}"#), "That is no list")
    }

    func testThePhoneKeepsIt() throws {
        let list = ClipList(clips: ["a": ClipEntry(version: "1", bytes: 2, milliseconds: 3, isCells: true), "b": ClipEntry(version: "2")])
        XCTAssertEqual(try JSONDecoder().decode(ClipList.self, from: JSONEncoder().encode(list)), list)
    }

    /// As the stills come, then the cartridges, and each once.
    func testTheOrder() {
        let list = ["a": "1", "b": "2", "z@9": "3", "c@8": "4"].mapValues { ClipEntry(version: $0) }
        let stills: [PictureRef] = [.tile("x", t: 1), .tile("b", t: 1), .page("b", t: 1), .tile("a", t: 1)]
        XCTAssertEqual(ClipPlan.order(list, stills).map { $0.key }, ["b", "a", "c@8", "z@9"])
    }
}

@MainActor
final class ClipShelfTests: XCTestCase {
    private let source = ClipsOnly()
    private let place = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    private let frame = UUID()
    /// The pictures are held here: a shelf knows them only weakly.
    private var pictures: PictureStore?
    private var can: Set<String> = ["clips"]
    /// How often a shelf has waited.
    private let pauses = Box(0)

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: place)
    }

    /// As after a new start of the app.
    private func makeShelf() -> ClipShelf {
        let store = PictureStore(folder: place), pauses = self.pauses
        let shelf = ClipShelf(pause: { _ in
            pauses.value += 1
            try await Task.sleep(for: .milliseconds(1))
        })
        store.can = { [weak self] in self?.can ?? [] }
        shelf.pictures = store
        shelf.source = source
        shelf.use(Kept(frame: frame, in: place))
        pictures = store
        return shelf
    }

    /// The shelf has looked a few times more whether it may ask.
    private func afterSomeLooks() async {
        let before = pauses.value
        await until { self.pauses.value >= before + 5 }
    }

    private func ref(_ key: PieceKey, _ version: String) -> ClipRef { ClipRef(key: key, version: version) }

    func testTheListIsKeptAndAskedForWithItsTag() async {
        source.clips = ["a": ClipEntry(version: "1")]
        let shelf = makeShelf()
        XCTAssertFalse(shelf.isKnown)
        await shelf.refresh()
        XCTAssertEqual(shelf.ref(of: "a"), ref("a", "1"))
        await until { Kept(frame: self.frame, in: self.place).read(ClipList.self, "clips") != nil }

        let later = makeShelf()
        XCTAssertEqual(later.ref(of: "a"), ref("a", "1"), "Before the frame has answered")
        XCTAssertFalse(later.isRenewed)
        source.listError = .busy
        var isRead = await later.refresh()
        XCTAssertFalse(isRead)
        XCTAssertNotNil(later.ref(of: "a"), "An old one is better than none")
        source.listError = nil
        isRead = await later.refresh()
        XCTAssertTrue(isRead)
        XCTAssertTrue(later.isRenewed)
        XCTAssertNotNil(later.ref(of: "a"))
        XCTAssertEqual(source.tags, [nil, "one", "one"])
    }

    func testAnOlderFrameIsNotAsked() async {
        can = ["pack"]
        let shelf = makeShelf()
        let isRead = await shelf.refresh()
        XCTAssertTrue(isRead)
        XCTAssertEqual(source.lists, 0)
        XCTAssertTrue(shelf.list.isEmpty)
    }

    func testAnotherVersionTakesThePlaceOfTheOldOne() async throws {
        source.clips = ["a": ClipEntry(version: "1", bytes: 3), "b": ClipEntry(version: "1", bytes: 3)]
        let shelf = makeShelf(), old = ref("a", "1"), new = ref("a", "2"), same = ref("b", "1")
        await shelf.refresh()
        _ = try await shelf.fetch(all: [old, same])
        var kept = await pictures?.areKept([old, same])
        XCTAssertEqual(kept, [true, true])

        source.clips["a"] = ClipEntry(version: "2", bytes: 3)
        source.etag = "two"
        await shelf.refresh()
        kept = await pictures?.areKept([old, same])
        XCTAssertEqual(kept, [false, true])
        let missing = await shelf.missing([new, same])
        XCTAssertEqual(missing, [new])
        let film = await shelf.film(new, mayFetch: true)
        XCTAssertEqual(film, Data([1, 2, 3]))
        XCTAssertEqual(source.asked.filter { $0.hasPrefix("b") }.count, 1, "What is here is not asked for again")
    }

    func testNoMoreThanTwoAtOnce() async throws {
        let keys = (1...7).map { "p\($0)" }
        source.clips = Dictionary(uniqueKeysWithValues: keys.map { ($0, ClipEntry(version: "1")) })
        let shelf = makeShelf()
        await shelf.refresh()
        // The first one goes on when it has company, however long that takes.
        source.wait = { await self.until { self.source.mostAtOnce >= 2 } }
        let failed = try await shelf.fetch(all: keys.map { ref($0, "1") })
        XCTAssertEqual(failed, [])
        XCTAssertEqual(source.asked.count, 7)
        XCTAssertEqual(source.mostAtOnce, 2)
    }

    /// What the frame does not have is asked for once, as long as the list stays.
    func testNotFound() async throws {
        source.clips = ["a": ClipEntry(version: "1")]
        source.filmError = .refused(status: 404, message: "no clip")
        let shelf = makeShelf()
        await shelf.refresh()
        _ = try await shelf.fetch(all: [ref("a", "1")])
        let film = await shelf.film(ref("a", "1"), mayFetch: true)
        XCTAssertNil(film)
        XCTAssertEqual(source.asked.count, 1)
        let missing = await shelf.missing([ref("a", "1")])
        XCTAssertEqual(missing, [])
    }

    func testABusyFrameIsAskedAgain() async throws {
        source.clips = ["a": ClipEntry(version: "1")]
        source.filmError = .busy
        let shelf = makeShelf()
        await shelf.refresh()
        let failed = try await shelf.fetch(all: [ref("a", "1")])
        XCTAssertEqual(failed, [ref("a", "1")])
        source.filmError = nil
        let film = await shelf.film(ref("a", "1"), mayFetch: true)
        XCTAssertNotNil(film)
    }

    /// The frame sends the clip that there is now, which may be a newer one than the list says.
    func testWhatIsNotAsTheListSaysIsNotKept() async {
        source.clips = ["a": ClipEntry(version: "1", bytes: 4)]
        let shelf = makeShelf()
        await shelf.refresh()
        let film = await shelf.film(ref("a", "1"), mayFetch: true)
        XCTAssertNil(film)
        let kept = await pictures?.areKept([ref("a", "1")])
        XCTAssertEqual(kept, [false])
        XCTAssertFalse(shelf.isRenewed, "The list is to be asked for again")
    }

    /// A clip of the same length may be another one all the same.
    func testItsTagIsItsVersion() async throws {
        let shelf = makeShelf(), store = try XCTUnwrap(pictures), frame = FrameAPIOnlyPack()
        source.clips = ["a": ClipEntry(version: "1", bytes: 3)]
        await shelf.refresh()
        store.api = { frame }
        let own = FrameClips(store)
        shelf.source = own
        frame.answer = Picture(data: Data([1, 2, 3]), etag: "\"1\"")
        let right = try await own.film(ref("a", "1"))
        XCTAssertEqual(right.count, 3)
        frame.answer = Picture(data: Data([4, 5, 6]), etag: "\"2\"")
        let film = await shelf.film(ref("a", "1"), mayFetch: true)
        XCTAssertNil(film)
        XCTAssertFalse(shelf.isRenewed)
    }

    func testOnlyWhatThePhoneHas() async throws {
        source.clips = ["a": ClipEntry(version: "1"), "b": ClipEntry(version: "1")]
        let shelf = makeShelf()
        await shelf.refresh()
        _ = try await shelf.fetch(all: [ref("a", "1")])
        let here = await shelf.film(ref("a", "1"), mayFetch: false), other = await shelf.film(ref("b", "1"), mayFetch: false)
        XCTAssertNotNil(here)
        XCTAssertNil(other)
        XCTAssertEqual(source.asked, ["a 1"])
    }

    // MARK: In sight

    func testOneAtATimeAndAPictureDropsIt() async throws {
        source.clips = ["a": ClipEntry(version: "1"), "b": ClipEntry(version: "1")]
        source.slowness = .seconds(60)
        let shelf = makeShelf()
        await shelf.refresh()
        let queue = try XCTUnwrap(pictures).queue
        let one = Task { await shelf.film(self.ref("a", "1"), mayFetch: true) }
        await until { self.source.asked.count == 1 }
        let two = Task { await shelf.film(self.ref("b", "1"), mayFetch: true) }
        await until { queue.waitingCount == 1 }
        XCTAssertTrue(queue.isCalm, "What comes for later need not make way")

        // It is dropped, and none begins while somebody waits for a picture.
        source.slowness = .milliseconds(5)
        let isDone = Box(false)
        try await queue.run("still", isUrgent: true, order: 1) {
            await self.until { queue.runningCount == 1 }
            await self.afterSomeLooks()
            XCTAssertEqual(self.source.asked.count, 1)
            isDone.value = true
        }
        XCTAssertTrue(isDone.value)
        let films = [await one.value, await two.value]
        XCTAssertFalse(films.contains(nil))
        XCTAssertEqual(source.asked.filter { $0 == "a 1" }.count, 2, "It began again")
        XCTAssertEqual(source.mostAtOnce, 1)
    }

    func testNoneWhileSomethingElseIsMoreImportant() async throws {
        source.clips = ["a": ClipEntry(version: "1")]
        let shelf = makeShelf(), mayGet = Box(false)
        await shelf.refresh()
        let store = try XCTUnwrap(pictures)
        store.mayGetClips = { mayGet.value }
        store.isSyncing = true
        let film = Task { await shelf.film(self.ref("a", "1"), mayFetch: true) }
        await afterSomeLooks()
        store.isSyncing = false
        await afterSomeLooks()
        XCTAssertEqual(source.asked, [])
        mayGet.value = true
        let data = await film.value
        XCTAssertNotNil(data)
    }

    // MARK: Quietly, after the stills

    private func makeFill(_ frame: FrameAPIOnlyPack, _ pictures: PictureStore, getsTiles: Bool = true,
                          getsClips: Bool = true) throws -> QuietFill {
        let record = FrameRecord(name: "Hall", home: FrameAddress(host: "192.0.2.1")), kept = Kept(frame: record.id, in: place)
        var piece = Piece(key: "a", type: "scene", mtime: 1)
        piece.hidden = true
        kept.write(Library(pieces: [piece], albums: []), etag: nil, "library")
        kept.write(try FrameAPIThatSays.state(#""clips""#), etag: nil, "state")
        let store = FrameStore(record: record, pin: nil, kept: kept, makeAPI: { _, _ in frame })
        return QuietFill(store, pictures, getsTiles: getsTiles, getsClips: getsClips, pause: { _ in await Task.yield() })
    }

    private func makePictures(_ frame: FrameAPIOnlyPack) -> PictureStore {
        let pictures = PictureStore(folder: place.appending(path: "pictures"))
        pictures.api = { frame }
        pictures.can = { ["clips"] }
        pictures.moving.source = source
        frame.answer = Picture(data: PicturesOnly.png(9, 16))
        source.clips = ["z@1": ClipEntry(version: "1"), "a": ClipEntry(version: "1")]
        return pictures
    }

    func testTheClipsComeAfterTheStills() async throws {
        let frame = FrameAPIOnlyPack(), pictures = makePictures(frame), fill = try makeFill(frame, pictures)
        let stills = Box<[Int]>([])
        source.onFilm = { stills.value.append(frame.pictures) }
        let isAll = await fill.round()
        XCTAssertTrue(isAll)
        XCTAssertEqual(source.asked, ["a 1", "z@1 1"])
        XCTAssertEqual(stills.value, [1, 1])
        _ = await fill.round()
        XCTAssertEqual(source.asked.count, 2)
    }

    /// The others come all the same, and in the end it is left alone until there is another list.
    func testABadOneStopsNobody() async throws {
        let frame = FrameAPIOnlyPack(), pictures = makePictures(frame), fill = try makeFill(frame, pictures)
        source.bad = ["a"]
        for at in 1...12 { source.clips["p\(at)"] = ClipEntry(version: "1") }
        func tries() -> Int { source.asked.filter { $0 == "a 1" }.count }
        var isAll = await fill.round()
        XCTAssertFalse(isAll)
        XCTAssertEqual(Set(source.asked).count, 14)
        XCTAssertEqual(tries(), 2)
        _ = await fill.round()
        isAll = await fill.round()
        XCTAssertTrue(isAll)
        XCTAssertEqual(tries(), 4)
        source.etag = "two"
        await pictures.moving.refresh()
        let missing = await pictures.moving.missing([ref("a", "1")])
        XCTAssertEqual(missing.count, 1)
    }

    func testNoneOnMobileDataOrWhereNothingMayMove() async throws {
        let frame = FrameAPIOnlyPack(), pictures = makePictures(frame)
        let sparing = try makeFill(frame, pictures, getsTiles: false), still = try makeFill(frame, pictures, getsClips: false)
        _ = await sparing.round()
        _ = await still.round()
        XCTAssertEqual(source.asked, [])
    }
}
