import XCTest
@testable import FrameRemote

/// A value that a closure changes and a test reads.
@MainActor
final class Box<Value> {
    var value: Value
    init(_ value: Value) { self.value = value }
}

@MainActor
final class QuietFillTests: XCTestCase {
    private let frame = FrameAPIOnlyPack()
    private let place = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: place)
    }

    private func makeFill(_ pictures: PictureStore) -> QuietFill {
        let record = FrameRecord(name: "Hall", home: FrameAddress(host: "192.0.2.1")), frame = self.frame
        let store = FrameStore(record: record, pin: nil, kept: Kept(frame: record.id, in: place), makeAPI: { _, _ in frame })
        return QuietFill(store, pictures, pause: { _ in
            await Task.yield()
            try Task.checkCancellation()
        })
    }

    /// What the screen wants goes first: what is under way for later is dropped, and begins again afterwards.
    func testItMakesWay() async throws {
        let pictures = PictureStore(folder: place), fill = makeFill(pictures), frame = self.frame
        frame.answer = Picture(data: PicturesOnly.png(9, 16))
        pictures.api = { frame }
        let tries = Box(0), dropped = Box(0)
        let quiet = Task {
            try await fill.quietly { () -> Int in
                tries.value += 1
                guard tries.value == 1 else { return tries.value }
                do {
                    try await Task.sleep(for: .seconds(60))
                } catch {
                    dropped.value += 1
                    throw error
                }
                return 0
            }
        }
        await until { tries.value == 1 }
        _ = try await pictures.load(.tile("a", t: 1), isUrgent: true)
        let last = try await quiet.value
        XCTAssertEqual(last, 2)
        XCTAssertEqual(dropped.value, 1)
        XCTAssertNil(pictures.queue.onUrgent)
    }

    func testItEndsWithItsTask() async {
        let pictures = PictureStore(folder: place), fill = makeFill(pictures)
        let isRunning = Box(false)
        let quiet = Task {
            try await fill.quietly {
                isRunning.value = true
                try await Task.sleep(for: .seconds(60))
            }
        }
        await until { isRunning.value }
        quiet.cancel()
        do {
            try await quiet.value
            XCTFail("It was cancelled")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
    }

    /// The pack comes some minutes after a change was seen, and not only with the next long round.
    func testAChangedLibraryEndsTheRest() async throws {
        let frame = FrameAPIThatSays(), pictures = PictureStore(folder: place), pack = place.appending(path: "pack")
        let old = Piece(key: "a", mtime: 1)
        try await MadePack.lay([(key: "a", t: 1, data: PicturesOnly.png(9, 16))], for: [old], at: pack)
        pictures.use(folder: place.appending(path: "pictures"), pack: pack)
        let record = FrameRecord(name: "Hall", home: FrameAddress(host: "192.0.2.1")), kept = Kept(frame: record.id, in: place)
        let state = try FrameAPIThatSays.state(#""pack""#)
        frame.said = state
        kept.write(state, etag: nil, "state")
        kept.write(Library(pieces: [old], albums: []), etag: nil, "library")
        let suite = "QuietFillTests", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = FrameStore(record: record, pin: nil, kept: kept, makeAPI: { _, _ in frame }, book: FrameBook(defaults))

        let pauses = Box(0)
        let fill = QuietFill(store, pictures, pause: { _ in
            pauses.value += 1
            guard pauses.value == 10, frame.pieces != nil else { return }
            await store.refreshLists(now: true)
        })
        try await fill.rest(600)
        XCTAssertEqual(pauses.value, 120, "Nothing has changed")

        pauses.value = 0
        frame.pieces = [Piece(key: "a", mtime: 2)]
        try await fill.rest(600)
        XCTAssertEqual(pauses.value, 46, "50 seconds until it was seen, and three minutes more")
    }

    func testAFailureIsTold() async {
        let fill = makeFill(PictureStore(folder: place))
        do {
            try await fill.quietly { throw FrameError.noAnswer }
            XCTFail("It failed")
        } catch {
            XCTAssertEqual(error as? FrameError, .noAnswer)
        }
    }
}
