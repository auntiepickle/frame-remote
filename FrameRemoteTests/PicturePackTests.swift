import XCTest
@testable import FrameRemote

/// A pack as the frame builds it, written down by hand.
enum MadePack {
    static func bytes(_ records: [(key: String, t: Int, data: Data)], count: Int? = nil) -> Data {
        var bytes = Data("EO2PACK1".utf8) + big(count ?? records.count, 4)
        for record in records {
            bytes += big(Int(truncatingIfNeeded: PicturePack.name(of: record.key)), 8) + big(record.t, 4) + big(record.data.count, 2)
            bytes += record.data
        }
        return bytes
    }

    /// On the phone, as after a fetch.
    static func lay(_ records: [(key: String, t: Int, data: Data)], for pieces: [Piece], at place: URL) async throws {
        let file = PackFile(place), library = await PackLibrary.of(pieces), bytes = MadePack.bytes(records)
        let turn = await file.open().turn
        _ = try await file.begin("one", from: 0, size: bytes.count, turn)
        _ = try await file.append(bytes, turn)
        _ = try await file.finish(library, turn, now: Date())
    }

    private static func big(_ number: Int, _ count: Int) -> Data {
        Data((0..<count).reversed().map { UInt8(truncatingIfNeeded: number >> (8 * $0)) })
    }
}

final class PicturePackTests: XCTestCase {
    private let a = Data([1, 2, 3]), b = Data([4, 5])

    private func t(_ pack: PicturePack?, _ key: String) -> Int? { pack?.records[PicturePack.name(of: key)]?.t }

    func testTheNameIsTheBeginningOfTheHash() {
        // printf abc | sha1sum
        XCTAssertEqual(PicturePack.name(of: "abc"), 0xA999_3E36_4706_816A)
    }

    func testAWholeOne() throws {
        let pack = try XCTUnwrap(PicturePack(MadePack.bytes([(key: "x/ä.jpg", t: 1_767_225_600, data: a), (key: "y", t: 7, data: b)])))
        XCTAssertTrue(pack.isWhole)
        XCTAssertEqual(pack.records.count, 2)
        XCTAssertEqual(t(pack, "x/ä.jpg"), 1_767_225_600)
        XCTAssertEqual(pack.records[PicturePack.name(of: "y")]?.data, b)
    }

    func testCutAnywhereItGivesWhatIsWhole() throws {
        let bytes = MadePack.bytes([(key: "x", t: 1, data: a), (key: "y", t: 2, data: b)])
        // 12 at the head, 17 for the first one, 16 for the second one.
        XCTAssertEqual(bytes.count, 45)
        for length in 0..<bytes.count {
            let pack = PicturePack(bytes.prefix(length))
            XCTAssertEqual(pack == nil, length < 12, "\(length)")
            XCTAssertEqual(pack?.records.count ?? 0, length < 29 ? 0 : 1, "\(length)")
            XCTAssertNotEqual(pack?.isWhole, true, "\(length)")
        }
        // Also one that does not begin at 0 in the memory that it was cut out of.
        let slice = (Data([9, 9, 9]) + bytes).dropFirst(3)
        XCTAssertEqual(PicturePack(slice)?.records.count, 2)
    }

    func testBrokenOnes() {
        XCTAssertNil(PicturePack(Data("<html>not a pack at all</html>".utf8)))
        XCTAssertNil(PicturePack(Data()))
        let many = PicturePack(MadePack.bytes([(key: "x", t: 1, data: a)], count: 0xFFFF_FFFF))
        XCTAssertEqual(many?.records.count, 1)
        XCTAssertEqual(many?.isWhole, false)
        let more = PicturePack(MadePack.bytes([(key: "x", t: 1, data: a)]) + Data([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]))
        XCTAssertEqual(more?.records.count, 1)
        XCTAssertEqual(more?.isWhole, true, "What follows is for apps to come")
        let empty = PicturePack(MadePack.bytes([]))
        XCTAssertEqual(empty?.isWhole, true)
    }

    func testAPieceThatIsMissingKeepsItsOldPicture() throws {
        let old = try XCTUnwrap(PicturePack(MadePack.bytes(["x", "y", "gone"].map { (key: $0, t: 1, data: a) })))
        var new = try XCTUnwrap(PicturePack(MadePack.bytes([(key: "x", t: 2, data: b)])))
        new.fill(from: old, Set(["x", "y"].map { PicturePack.name(of: $0) }))
        XCTAssertEqual(t(new, "x"), 2)
        XCTAssertEqual(t(new, "y"), 1)
        XCTAssertNil(t(new, "gone"))
        let again = try XCTUnwrap(PicturePack(new.bytes))
        XCTAssertTrue(again.isWhole)
        XCTAssertEqual(again.records.count, 2)
        XCTAssertEqual(t(again, "x"), 2)
        XCTAssertEqual(again.records[PicturePack.name(of: "y")]?.data, a)
    }

    func testTheLibrarysTag() async {
        let x = Piece(key: "x", mtime: 5.9), y = Piece(key: "y", mtime: 6)
        let one = await PackLibrary.of([x, y]), other = await PackLibrary.of([y, x])
        XCTAssertEqual(one.tag, other.tag)
        XCTAssertEqual(one.times[PicturePack.name(of: "x")], 5)
        var loved = x
        loved.favourite = true
        let hearts = await PackLibrary.of([loved, y]), changed = await PackLibrary.of([x, Piece(key: "y", mtime: 7)])
        XCTAssertEqual(one.tag, hearts.tag, "A heart changes no picture")
        XCTAssertNotEqual(one.tag, changed.tag)
    }
}

/// The pack on the phone, and the pictures that come out of it.
@MainActor
final class PackFileTests: XCTestCase {
    /// Sends a pack as the script says, and can break off.
    @MainActor
    private final class Sender: FrameAPIOnlyPack {
        var id = "one"
        var body = Data()
        /// After so many bytes of each answer.
        var cutAfter: Int?
        var error: FrameError?
        /// It answers "nothing new", as frames do that send a tag.
        var knowsTags = false
        private(set) var asked: [String] = []
        private(set) var haves: [String?] = []
        private(set) var sent = 0

        override func pack(id: String?, from: Int, have: String?, _ take: @Sendable (PackPart) async throws -> Bool) async throws {
            asked.append("\(id ?? "-") \(from)")
            haves.append(have)
            if let error { throw error }
            if knowsTags, have == self.id { return }
            let start = id == self.id && from < body.count ? from : 0
            guard try await take(.head(id: self.id, from: start, size: body.count)) else { return }
            let rest = body.subdata(in: start..<body.count), part = cutAfter.map { rest.prefix($0) } ?? rest
            for at in stride(from: 0, to: part.count, by: 10) {
                let some = part.subdata(in: at..<min(at + 10, part.count))
                sent += some.count
                guard try await take(.bytes(some)) else { return }
            }
            if cutAfter != nil { throw FrameError.noAnswer }
        }
    }

    private let sender = Sender()
    private let place = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    private let red = PicturesOnly.png(9, 16), blue = PicturesOnly.png(18, 32)
    private var told: [Int] = []

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: place)
    }

    /// As after a new start of the app.
    private func makeStore() -> PictureStore {
        let store = PictureStore(folder: place), sender = self.sender
        store.use(folder: place.appending(path: "pictures"), pack: place.appending(path: "pack"))
        store.api = { sender }
        return store
    }

    private func load(_ store: PictureStore, _ library: PackLibrary, now: Date = Date()) async -> (any Error)? {
        do {
            try await store.loadPack(for: library, now: now) { [weak self] have, _ in self?.told.append(have) }
            return nil
        } catch {
            return error
        }
    }

    func testItGoesOnWhereItBrokeOff() async {
        let library = await PackLibrary.of([Piece(key: "a", mtime: 1), Piece(key: "b", mtime: 1)])
        sender.body = MadePack.bytes([(key: "a", t: 1, data: red), (key: "b", t: 1, data: blue)])
        let first = 12 + 14 + red.count + 5
        sender.cutAfter = first
        let store = makeStore()
        let failure = await load(store, library)
        XCTAssertEqual(failure as? FrameError, .noAnswer)
        XCTAssertNotNil(store.held(.tile("a", t: 1)), "What has come is of use already")
        XCTAssertNil(store.held(.tile("b", t: 1)))

        // The app was closed meanwhile.
        let later = makeStore()
        var needs = await later.needsPack(for: library)
        XCTAssertTrue(needs)
        XCTAssertNotNil(later.held(.tile("a", t: 1)))
        sender.cutAfter = nil
        let none = await load(later, library)
        XCTAssertNil(none)
        XCTAssertEqual(sender.asked, ["- 0", "one \(first)"])
        XCTAssertEqual(sender.sent, sender.body.count, "No byte came twice")
        XCTAssertEqual(told, told.sorted())
        XCTAssertEqual(told.last, sender.body.count)
        XCTAssertNotNil(later.held(.tile("b", t: 1)))

        needs = await later.needsPack(for: library)
        XCTAssertFalse(needs)
        let last = makeStore()
        needs = await last.needsPack(for: library)
        XCTAssertFalse(needs)
        XCTAssertEqual(last.held(.small("b", t: 1))?.size.width, 18, "There after the next start, without the frame")
    }

    func testAnotherPackMeanwhileBeginsAnew() async {
        let library = await PackLibrary.of([Piece(key: "a", mtime: 1)])
        sender.body = MadePack.bytes([(key: "a", t: 1, data: red)])
        sender.cutAfter = 30
        let store = makeStore()
        _ = await load(store, library)
        sender.id = "two"
        sender.cutAfter = nil
        let failure = await load(store, library)
        XCTAssertNil(failure)
        XCTAssertEqual(sender.asked, ["- 0", "one 30"])
        XCTAssertNotNil(store.held(.page("a", t: 1)))
    }

    func testAChangedPieceKeepsItsPictureUntilTheNewOneIsHere() async {
        let before = await PackLibrary.of([Piece(key: "a", mtime: 1), Piece(key: "b", mtime: 1)])
        sender.body = MadePack.bytes([(key: "a", t: 1, data: red), (key: "b", t: 1, data: red)])
        let store = makeStore()
        _ = await load(store, before)
        XCTAssertEqual(store.held(.tile("a", t: 2))?.size.width, 9)

        let after = await PackLibrary.of([Piece(key: "a", mtime: 2), Piece(key: "b", mtime: 2)])
        // The other one is still being drawn.
        sender.id = "two"
        sender.body = MadePack.bytes([(key: "a", t: 2, data: blue)])
        _ = await load(store, after)
        XCTAssertEqual(store.held(.tile("a", t: 2))?.size.width, 18)
        XCTAssertEqual(store.held(.tile("b", t: 2))?.size.width, 9)
        let again = await store.needsPack(for: after)
        XCTAssertFalse(again, "Not at once: it may take a while")
    }

    /// The frame builds its pack anew some minutes after a change.
    func testWhenTheFrameIsAskedAgain() async throws {
        let start = Date()
        func after(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }
        let before = await PackLibrary.of([Piece(key: "a", mtime: 1), Piece(key: "b", mtime: 1)])
        sender.body = MadePack.bytes([(key: "a", t: 1, data: red), (key: "b", t: 1, data: red)])
        let store = makeStore()
        var wait = await store.packWait(for: before, now: start)
        XCTAssertEqual(wait, 0, "There is none at all")
        _ = await load(store, before, now: start)
        wait = await store.packWait(for: before, now: after(500))
        XCTAssertNil(wait)

        let changed = await PackLibrary.of([Piece(key: "a", mtime: 2), Piece(key: "b", mtime: 1)])
        wait = await store.packWait(for: changed, now: after(500))
        XCTAssertEqual(try XCTUnwrap(wait), 180, accuracy: 0.1)
        wait = await store.packWait(for: changed, now: after(501))
        XCTAssertEqual(try XCTUnwrap(wait), 120, accuracy: 0.1, "It counts from when the change was seen")
        var needs = await store.needsPack(for: changed, now: after(503.01))
        XCTAssertTrue(needs)

        // It has not got to it yet, and is asked less and less often.
        _ = await load(store, changed, now: after(503))
        wait = await store.packWait(for: changed, now: after(503))
        XCTAssertEqual(try XCTUnwrap(wait), 180, accuracy: 0.1)
        _ = await load(store, changed, now: after(510))
        wait = await store.packWait(for: changed, now: after(510))
        XCTAssertEqual(try XCTUnwrap(wait), 600, accuracy: 0.1)

        sender.id = "two"
        sender.body = MadePack.bytes([(key: "a", t: 2, data: blue), (key: "b", t: 1, data: red)])
        _ = await load(store, changed, now: after(520))
        wait = await store.packWait(for: changed, now: after(520))
        XCTAssertNil(wait)

        // One that is gone needs no other pack.
        let fewer = await PackLibrary.of([Piece(key: "b", mtime: 1)])
        needs = await store.needsPack(for: fewer, now: after(900))
        XCTAssertFalse(needs)
    }

    /// The file stays, and the next question waits longer.
    func testNothingNew() async throws {
        let start = Date(), library = await PackLibrary.of([Piece(key: "a", mtime: 1), Piece(key: "b", mtime: 1)])
        sender.knowsTags = true
        sender.body = MadePack.bytes([(key: "a", t: 1, data: red)])
        let store = makeStore()
        _ = await load(store, library, now: start)
        let sent = sender.sent
        let failure = await load(store, library, now: start.addingTimeInterval(400))
        XCTAssertNil(failure)
        XCTAssertEqual(sender.haves, [nil, "one"])
        XCTAssertEqual(sender.sent, sent)
        let wait = await store.packWait(for: library, now: start.addingTimeInterval(400))
        XCTAssertEqual(try XCTUnwrap(wait), 400, accuracy: 0.1)
        let later = makeStore()
        await later.packIsRead()
        XCTAssertNotNil(later.held(.tile("a", t: 1)))

        // Another one breaks off: what is gone on with is no question for something new.
        sender.id = "two"
        sender.cutAfter = 20
        _ = await load(store, library)
        sender.cutAfter = nil
        _ = await load(store, library)
        XCTAssertEqual(sender.haves, [nil, "one", "one", nil])
        XCTAssertEqual(sender.asked.last, "two 20")
    }

    func testThePINIsAskedFor() async {
        let library = await PackLibrary.of([Piece(key: "a", mtime: 1)]), store = makeStore(), calls = Box(0)
        store.onPINNeeded = { calls.value += 1 }
        sender.error = .noAnswer
        _ = await load(store, library)
        XCTAssertEqual(calls.value, 0)
        sender.error = .pinNeeded
        let failure = await load(store, library)
        XCTAssertEqual(failure as? FrameError, .pinNeeded)
        XCTAssertEqual(calls.value, 1)
    }

    /// Right after the first connection the frame is still drawing some.
    func testWhatWasNotDrawnYetComesSoon() async throws {
        let start = Date(), library = await PackLibrary.of([Piece(key: "a", mtime: 1), Piece(key: "b", mtime: 1)])
        sender.body = MadePack.bytes([(key: "a", t: 1, data: red)])
        let store = makeStore()
        _ = await load(store, library, now: start)
        var wait = await store.packWait(for: library, now: start)
        XCTAssertEqual(try XCTUnwrap(wait), 180, accuracy: 0.1)
        _ = await load(store, library, now: start.addingTimeInterval(400))
        wait = await store.packWait(for: library, now: start.addingTimeInterval(400))
        XCTAssertEqual(try XCTUnwrap(wait), 400, accuracy: 0.1, "Less and less often")
    }

    /// The frame still has the same one, and it comes all the same.
    func testADamagedOneIsFetchedAgain() async throws {
        let library = await PackLibrary.of([Piece(key: "a", mtime: 1), Piece(key: "b", mtime: 1)])
        sender.body = MadePack.bytes([(key: "a", t: 1, data: red), (key: "b", t: 1, data: blue)])
        _ = await load(makeStore(), library)
        let whole = place.appending(path: "pack/whole")
        try Data(contentsOf: whole).dropLast(4).write(to: whole)

        let store = makeStore()
        let needs = await store.needsPack(for: library)
        XCTAssertTrue(needs)
        XCTAssertNotNil(store.held(.tile("a", t: 1)), "What can be read of it is shown")
        XCTAssertNil(store.held(.tile("b", t: 1)))
        let failure = await load(store, library)
        XCTAssertNil(failure)
        XCTAssertNotNil(store.held(.tile("b", t: 1)))
        let later = await makeStore().needsPack(for: library)
        XCTAssertFalse(later)
    }

    func testTheSamePackIsNotFetchedAgain() async {
        let library = await PackLibrary.of([Piece(key: "a", mtime: 1)])
        sender.body = MadePack.bytes([(key: "a", t: 1, data: red)])
        let store = makeStore()
        _ = await load(store, library)
        let sent = sender.sent, more = await PackLibrary.of([Piece(key: "a", mtime: 1), Piece(key: "web")])
        _ = await load(store, more)
        XCTAssertEqual(sender.sent, sent)
        XCTAssertNotNil(store.held(.tile("a", t: 1)))
    }

    func testTheBytesAreASignOfLife() async {
        let library = await PackLibrary.of([Piece(key: "a", mtime: 1)]), store = makeStore(), signs = Box(0)
        sender.body = MadePack.bytes([(key: "a", t: 1, data: red)])
        store.onBytes = { signs.value += 1 }
        _ = await load(store, library)
        XCTAssertGreaterThan(signs.value, 1)
    }

    func testABrokenOneIsThrownAway() async {
        let library = await PackLibrary.of([Piece(key: "a", mtime: 1)])
        sender.body = Data(repeating: 7, count: 100)
        let store = makeStore()
        var failure = await load(store, library)
        XCTAssertEqual(failure as? FrameError, .unreadable)
        sender.body = MadePack.bytes([(key: "a", t: 1, data: red)])
        failure = await load(store, library)
        XCTAssertNil(failure)
        XCTAssertEqual(sender.asked, ["- 0", "- 0"])
    }

    /// The soft one is there for those who look, and never taken for the sharp one.
    func testWhatIsHeld() async throws {
        let library = await PackLibrary.of([Piece(key: "a", mtime: 1)])
        sender.body = MadePack.bytes([(key: "a", t: 1, data: red)])
        sender.answer = Picture(data: blue)
        let store = makeStore(), tile = PictureRef.tile("a", t: 1)
        _ = await load(store, library)
        XCTAssertNotNil(store.held(tile))
        XCTAssertNil(store.exact(tile))
        XCTAssertNil(store.held(.wall("a", stamp: "", width: nil)))
        XCTAssertNil(store.held(.filter("sepia", "a")))
        let kept = await store.kept(tile)
        XCTAssertNil(kept)
        let sharp = try await store.load(tile, isUrgent: true)
        XCTAssertEqual(sharp.size.width, 18, "It was asked for all the same")
        XCTAssertEqual(store.held(tile)?.size.width, 18)

        store.use(folder: place.appending(path: "other"), pack: place.appending(path: "other pack"))
        XCTAssertNil(store.held(tile), "Another frame's piece")
    }

    /// Into the folder only, and not what stands for another picture.
    func testForLater() async throws {
        let store = makeStore(), tile = PictureRef.tile("a", t: 1)
        sender.answer = Picture(data: blue, pendingFor: 5)
        var isThere = try await store.fetch(tile), isKept = await store.isKept(tile)
        XCTAssertFalse(isThere)
        XCTAssertFalse(isKept)
        sender.answer = Picture(data: blue)
        isThere = try await store.fetch(tile)
        isKept = await store.isKept(tile)
        XCTAssertTrue(isThere)
        XCTAssertTrue(isKept)
        XCTAssertNil(store.held(tile))
        _ = try await store.fetch(tile)
        XCTAssertEqual(sender.pictures, 2, "Not a third time")
    }

    func testWhoeverIsWaitedForIsToldOf() async throws {
        let store = makeStore()
        sender.answer = Picture(data: blue)
        var calls = 0
        store.queue.onUrgent = { calls += 1 }
        XCTAssertTrue(store.queue.isCalm)
        _ = try await store.fetch(.tile("a", t: 1))
        XCTAssertEqual(calls, 0)
        _ = try await store.load(.tile("b", t: 1), isUrgent: true)
        XCTAssertEqual(calls, 1)
        XCTAssertTrue(store.queue.isCalm)
    }
}

/// A frame with a pack and one picture.
@MainActor
class FrameAPIOnlyPack: FrameAPI {
    var answer: Picture?
    private(set) var pictures = 0

    func pack(id: String?, from: Int, have: String?, _ take: @Sendable (PackPart) async throws -> Bool) async throws {
        throw FrameError.noAnswer
    }
    func picture(_ path: String, _ query: [(String, String)]) async throws -> Picture {
        pictures += 1
        guard let answer else { throw FrameError.noAnswer }
        return answer
    }
    func state() async throws -> FrameState { throw FrameError.noAnswer }
    func collection(etag: String?) async throws -> Wanted<CollectionList> { throw FrameError.noAnswer }
    func library(etag: String?) async throws -> Wanted<Library> { throw FrameError.noAnswer }
    func filters() async throws -> Filters { throw FrameError.noAnswer }
    func noteStyles() async throws -> NoteStyles { throw FrameError.noAnswer }
    func settings() async throws -> FrameSettings { throw FrameError.noAnswer }
    func schedule() async throws -> Schedule { throw FrameError.noAnswer }
    func arcade() async throws -> Arcade { throw FrameError.noAnswer }
    func arcadeNow() async throws -> ArcadeNow { throw FrameError.noAnswer }
    func clip(of key: PieceKey, onWall: Bool) async throws -> ClipAnswer { throw FrameError.noAnswer }
    func control(_ action: ControlAction, once: String) async throws -> Answer { throw FrameError.noAnswer }
    func show(_ key: PieceKey, seconds: Int?) async throws -> Answer { throw FrameError.noAnswer }
    func play(cartridge id: String) async throws -> ArcadeNow { throw FrameError.noAnswer }
    func setHeart(_ on: Bool, _ key: PieceKey) async throws -> Answer { throw FrameError.noAnswer }
    func setLess(_ on: Bool, _ key: PieceKey) async throws -> Answer { throw FrameError.noAnswer }
    func setTakenDown(_ on: Bool, _ key: PieceKey) async throws -> Answer { throw FrameError.noAnswer }
    func setHold(_ hold: Hold, _ key: PieceKey) async throws -> Answer { throw FrameError.noAnswer }
    func delete(_ key: PieceKey) async throws { throw FrameError.noAnswer }
    func hang(_ galleries: [String]) async throws { throw FrameError.noAnswer }
    func setFilter(_ id: String, for target: FilterTarget) async throws { throw FrameError.noAnswer }
    func setAutomaticBrightness(_ on: Bool) async throws { throw FrameError.noAnswer }
    func save(settings: [String: JSONValue]) async throws -> FrameSettings { throw FrameError.noAnswer }
    func putUp(note: String, style: String, effect: String, seconds: Int) async throws -> Answer { throw FrameError.noAnswer }
    func takeNoteDown() async throws -> Answer { throw FrameError.noAnswer }
    func dismissMusic() async throws { throw FrameError.noAnswer }
}
