import UIKit
import XCTest
@testable import FrameRemote

/// A frame that has nothing but pictures. While `isHolding`, whoever asks waits until `release`.
@MainActor
final class PicturesOnly: FrameAPI {
    private(set) var asked: [String] = []
    private(set) var mostAtOnce = 0
    var isHolding = false
    var answer: (_ path: String, _ query: [String: String]) throws -> Picture = { _, _ in throw FrameError.noAnswer }
    private var atOnce = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func release() {
        isHolding = false
        let all = waiting
        waiting = []
        for one in all { one.resume() }
    }

    func picture(_ path: String, _ query: [(String, String)]) async throws -> Picture {
        asked.append(([path] + query.map { $0.0 + "=" + $0.1 }).joined(separator: " "))
        atOnce += 1
        mostAtOnce = max(mostAtOnce, atOnce)
        defer { atOnce -= 1 }
        if isHolding { await withCheckedContinuation { waiting.append($0) } }
        try Task.checkCancellation()
        return try answer(path, Dictionary(query, uniquingKeysWith: { first, _ in first }))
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

    /// A PNG of so many dots, red on its left half and blue on its right one.
    static func png(_ width: Int, _ height: Int, left: UIColor = .red, right: UIColor = .blue) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).pngData { context in
            left.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
            right.setFill()
            context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        }
    }
}

@MainActor
final class PictureStoreTests: XCTestCase {
    private let frame = PicturesOnly()
    private let place = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)

    /// With the same folder as every other of this test, as after a new start of the app.
    private func makeStore(can: Set<String> = [], _ pieces: Piece...) -> PictureStore {
        let store = PictureStore(folder: place), frame = self.frame
        store.api = { frame }
        store.can = { can }
        store.piece = { key in pieces.first { $0.key == key } }
        addTeardownBlock { [place] in try? FileManager.default.removeItem(at: place) }
        return store
    }

    private func error(_ work: () async throws -> UIImage) async -> (any Error)? {
        do {
            _ = try await work()
            return nil
        } catch {
            return error
        }
    }

    // MARK: Order

    func testAllInSightGetTheirSoftPictureBeforeAnySharpOne() async throws {
        let store = makeStore(), pieces = (1...6).map { Piece(key: "p\($0)", mtime: 5) }
        let bytes = PicturesOnly.png(9, 16)
        frame.answer = { _, _ in Picture(data: bytes) }
        frame.isHolding = true
        let tiles = pieces.map { piece in
            Task {
                _ = try await store.load(piece.small, isUrgent: true)
                _ = try await store.load(piece.tile, isUrgent: true)
            }
        }
        await until { store.queue.waitingCount == 4 && self.frame.asked.count == 2 }
        frame.release()
        for tile in tiles { try await tile.value }

        XCTAssertEqual(frame.asked.count, 12)
        XCTAssertTrue(frame.asked.prefix(6).allSatisfy { $0.hasSuffix("s=160") }, "\(frame.asked)")
        XCTAssertFalse(frame.asked.suffix(6).contains { $0.hasSuffix("s=160") }, "\(frame.asked)")
        XCTAssertEqual(frame.mostAtOnce, 2)
        for piece in pieces { XCTAssertNotNil(store.held(piece.tile)) }
    }

    func testATileThatScrolledAwayAsksNoMore() async throws {
        let store = makeStore(), bytes = PicturesOnly.png(9, 16)
        frame.answer = { _, _ in Picture(data: bytes) }
        frame.isHolding = true
        let tasks = ["a", "b", "gone"].map { key in Task { try await store.load(.tile(key, t: 5), isUrgent: true) } }
        await until { store.queue.waitingCount == 1 && self.frame.asked.count == 2 }
        // Which of the three waits is not for the test to say.
        let waits = try XCTUnwrap(["a", "b", "gone"].firstIndex { key in !frame.asked.contains { $0.contains("key=\(key) ") } })
        tasks[waits].cancel()
        await until { store.queue.waitingCount == 0 }
        frame.release()
        for (at, task) in tasks.enumerated() {
            let failure = await error { try await task.value }
            XCTAssertEqual(failure is CancellationError, at == waits)
        }
        XCTAssertEqual(frame.asked.count, 2)
    }

    func testTwoWhoWantTheSameAskOnce() async throws {
        let store = makeStore(), bytes = PicturesOnly.png(9, 16)
        frame.answer = { _, _ in Picture(data: bytes) }
        frame.isHolding = true
        let tasks = (0..<2).map { _ in Task { try await store.load(.tile("a", t: 5), isUrgent: true) } }
        await until { store.queue.waitingCount == 1 && self.frame.asked.count == 1 }
        frame.release()
        for task in tasks { _ = try await task.value }
        XCTAssertEqual(frame.asked.count, 1)
    }

    // MARK: Keeping

    func testAKeptPictureIsNeverAskedForAgain() async throws {
        let bytes = PicturesOnly.png(9, 16)
        frame.answer = { _, _ in Picture(data: bytes) }
        let first = makeStore()
        _ = try await first.load(.tile("a", t: 5), isUrgent: true)
        let size = await first.bytesKept()
        XCTAssertEqual(size, bytes.count)

        let later = makeStore()
        XCTAssertNil(later.held(.tile("a", t: 5)))
        let image = try await later.load(.tile("a", t: 5), isUrgent: true)
        XCTAssertEqual(image.size, CGSize(width: 9, height: 16))
        XCTAssertNotNil(later.held(.tile("a", t: 5)))
        XCTAssertEqual(frame.asked.count, 1)

        // Changed on the frame.
        _ = try await later.load(.tile("a", t: 6), isUrgent: true)
        XCTAssertEqual(frame.asked.count, 2)

        await later.clear()
        XCTAssertNil(later.held(.tile("a", t: 5)))
        let left = await later.bytesKept()
        XCTAssertEqual(left, 0)
    }

    func testAPictureStillBeingDrawnIsShownAndNotKept() async throws {
        let bytes = PicturesOnly.png(9, 16), ref = PictureRef.tile("a", t: 5)
        frame.answer = { _, _ in Picture(data: bytes, pendingFor: 60) }
        let store = makeStore()
        _ = try await store.load(ref, isUrgent: true)
        XCTAssertNotNil(store.held(ref))
        XCTAssertEqual(try XCTUnwrap(store.pendingFor(ref)), 60, accuracy: 5)
        _ = try await store.load(ref, isUrgent: true)
        XCTAssertEqual(frame.asked.count, 1, "It is not time yet")
        let size = await store.bytesKept(), kept = await makeStore().kept(ref)
        XCTAssertEqual(size, 0)
        XCTAssertNil(kept)

        // Its time has come at once here, and then the picture is there.
        let other = PictureRef.tile("b", t: 5)
        frame.answer = { _, _ in Picture(data: bytes, pendingFor: 0) }
        _ = try await store.load(other, isUrgent: true)
        XCTAssertEqual(store.pendingFor(other), 0)
        frame.answer = { _, _ in Picture(data: bytes) }
        _ = try await store.load(other, isUrgent: true)
        XCTAssertNil(store.pendingFor(other))
        XCTAssertEqual(frame.asked.count, 3)
    }

    func testAnotherFrameHasOtherPicturesUnderTheSameKeys() async throws {
        let bytes = PicturesOnly.png(9, 16), ref = PictureRef.tile("a", t: 5)
        frame.answer = { _, _ in Picture(data: bytes) }
        let store = makeStore()
        _ = try await store.load(ref, isUrgent: true)
        frame.isHolding = true
        let late = Task { try await store.load(.tile("b", t: 5), isUrgent: true) }
        await until { self.frame.asked.count == 2 }
        store.use(folder: place.appending(path: "other", directoryHint: .isDirectory))
        frame.release()
        let failure = await error { try await late.value }
        XCTAssertTrue(failure is CancellationError)
        XCTAssertNil(store.held(ref))
        XCTAssertNil(store.held(.tile("b", t: 5)))
        let kept = await store.kept(ref)
        XCTAssertNil(kept)
    }

    func testWhatIsNoPicture() async {
        frame.answer = { _, _ in Picture(data: Data("<html>".utf8)) }
        let store = makeStore()
        let failure = await error { try await store.load(.tile("a", t: 5), isUrgent: true) }
        XCTAssertEqual(failure as? FrameError, .unreadable)
        store.api = nil
        let silence = await error { try await store.load(.tile("a", t: 5), isUrgent: true) }
        XCTAssertEqual(silence as? FrameError, .noAnswer)
    }

    // MARK: The wall

    private let wall = PictureRef.wall("a", stamp: "1", width: nil)

    /// After a new start of the app.
    private func isWallKept() async -> Bool {
        await makeStore().kept(wall) != nil
    }

    func testTheWallIsKeptWhenThePictureNamesThePiece() async throws {
        let bytes = PicturesOnly.png(9, 16)
        frame.answer = { _, _ in Picture(data: bytes, key: "a") }
        let store = makeStore(can: ["sharp"])
        store.wallShows("a", askedAt: Date())
        _ = try await store.load(wall, isUrgent: true)
        XCTAssertNotNil(store.held(.wall("a", stamp: "2", width: 1080)), "The look before, until the new one is there")
        let isKept = await isWallKept()
        XCTAssertTrue(isKept)
        _ = try await store.load(wall, isUrgent: true)
        XCTAssertEqual(frame.asked.count, 2, "The wall is always asked for")
    }

    func testABlackScreenOrANoteIsNotKept() async throws {
        let bytes = PicturesOnly.png(9, 16)
        frame.answer = { _, _ in Picture(data: bytes) }
        for can: Set<String> in [["sharp"], []] {
            let store = makeStore(can: can)
            store.wallShows(nil, askedAt: Date())
            _ = try await store.load(wall, isUrgent: true)
            store.wallShows("a", askedAt: Date())
            XCTAssertNil(store.held(wall))
        }
        // The frame names no piece, though it could.
        let store = makeStore(can: ["sharp"])
        store.wallShows("a", askedAt: Date())
        _ = try await store.load(wall, isUrgent: true)
        store.wallShows("a", askedAt: Date())
        XCTAssertNil(store.held(wall))
        let isKept = await isWallKept()
        XCTAssertFalse(isKept)
    }

    func testAnotherPieceOnTheWallIsNotTakenForThisOne() async {
        let bytes = PicturesOnly.png(9, 16)
        frame.answer = { _, _ in Picture(data: bytes, key: "b") }
        let store = makeStore(can: ["sharp"])
        store.wallShows("a", askedAt: Date())
        let failure = await error { try await store.load(wall, isUrgent: true) }
        XCTAssertEqual(failure as? PictureError, .anotherPiece)
        XCTAssertNil(store.held(wall))
    }

    func testAnOlderFrameSaysItInTheNextState() async throws {
        let bytes = PicturesOnly.png(9, 16)
        frame.answer = { _, _ in Picture(data: bytes) }
        let store = makeStore(), before = Date()
        store.wallShows("a", askedAt: before)
        _ = try await store.load(wall, isUrgent: true)
        XCTAssertNil(store.held(wall))
        store.wallShows("a", askedAt: before)
        XCTAssertNil(store.held(wall), "Asked for before the picture came: says nothing about it")
        store.wallShows("a", askedAt: Date())
        XCTAssertNotNil(store.held(wall))

        let other = makeStore()
        other.wallShows("a", askedAt: before)
        _ = try await other.load(wall, isUrgent: true)
        other.wallShows("b", askedAt: Date())
        other.wallShows("a", askedAt: Date())
        XCTAssertNil(other.held(wall))
    }

    func testANoteThatWasThereWhenItWasAskedForIsNotKept() async throws {
        let bytes = PicturesOnly.png(9, 16)
        frame.answer = { _, _ in Picture(data: bytes) }
        frame.isHolding = true
        let store = makeStore(), wall = self.wall
        store.wallShows(nil, askedAt: Date())
        let task = Task { try await store.load(wall, isUrgent: true) }
        await until { self.frame.asked.count == 1 }
        store.wallShows("a", askedAt: Date())
        frame.release()
        _ = try await task.value
        store.wallShows("a", askedAt: Date())
        XCTAssertNil(store.held(wall))
    }

    func testASoftPictureDoesNotReplaceTheSharpOne() async throws {
        let soft = PicturesOnly.png(27, 48), sharp = PicturesOnly.png(108, 192)
        frame.answer = { _, query in Picture(data: query["w"] == "1080" ? sharp : soft, key: "a") }
        let store = makeStore(can: ["sharp"])
        store.wallShows("a", askedAt: Date())
        _ = try await store.load(.wall("a", stamp: "1", width: 1080), isUrgent: true)
        _ = try await store.load(wall, isUrgent: true)
        XCTAssertEqual(store.held(wall)?.size.width, 108)
        // It looks different now: rather soft than old.
        _ = try await store.load(.wall("a", stamp: "2", width: nil), isUrgent: true)
        XCTAssertEqual(store.held(wall)?.size.width, 27)
    }

    // MARK: Larger ones

    func testAPageIsALargeThumbnailOrASmallFile() async throws {
        let bytes = PicturesOnly.png(9, 16)
        frame.answer = { _, _ in Picture(data: bytes) }
        let small = Piece(key: "small", type: "image", mtime: 5, size: 900_000)
        let big = Piece(key: "big", type: "image", mtime: 5, size: 1_100_000)
        let scene = Piece(key: "scene", type: "scene", mtime: 5, size: 900)

        let old = makeStore(small, big, scene)
        for piece in [big, scene] {
            let failure = await error { try await old.load(piece.page, isUrgent: true) }
            XCTAssertEqual(failure as? PictureError, .noLarger)
        }
        XCTAssertEqual(frame.asked, [])
        _ = try await old.load(small.page, isUrgent: true)
        XCTAssertEqual(frame.asked, ["/file key=small"])

        let new = makeStore(can: ["large"], small, big, scene)
        _ = try await new.load(big.page, isUrgent: true)
        XCTAssertEqual(frame.asked.last, "/thumb key=big t=5 f=webp s=960")
        let failure = await error { try await new.load(scene.page, isUrgent: true) }
        XCTAssertEqual(failure as? PictureError, .noLarger)
        XCTAssertEqual(frame.asked.count, 2)
    }

    func testAHugePictureIsMadeSmaller() async throws {
        let bytes = PicturesOnly.png(3000, 2400)
        frame.answer = { _, _ in Picture(data: bytes) }
        let image = try await makeStore().load(.tile("a", t: 5), isUrgent: true)
        XCTAssertEqual(image.size, CGSize(width: 1920, height: 1536))
    }

    // MARK: Clips

    func testAClipIsKeptByItsName() async throws {
        let bytes = try XCTUnwrap(FramesTests.film)
        frame.answer = { _, _ in Picture(data: bytes) }
        let clip = Clip(url: "/clip.webp?key=a&v=1")
        let first = makeStore()
        let frames = try await first.frames(of: clip)
        XCTAssertEqual(frames.images.count, 2)
        _ = try await first.frames(of: clip)
        _ = try await makeStore().frames(of: clip)
        XCTAssertEqual(frame.asked, ["/clip.webp?key=a&v=1"])
        _ = try await first.frames(of: Clip(url: "/clip.webp?key=a&v=2"))
        XCTAssertEqual(frame.asked.count, 2)
    }
}
