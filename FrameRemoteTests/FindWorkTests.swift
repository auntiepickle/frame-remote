import XCTest
@testable import FrameRemote

/// Something at the other end: it answers, says no, or is silent.
@MainActor
private final class Other: FrameAPI {
    enum Mood { case answers(FrameState), fails(FrameError), silent }
    var mood = Mood.silent
    var pictures: [String: Picture] = [:]
    private(set) var questions = 0
    private(set) var paths: [String] = []

    func state() async throws -> FrameState {
        questions += 1
        switch mood {
        case .answers(let state): return state
        case .fails(let error): throw error
        case .silent:
            try await Task.sleep(for: .seconds(600))
            throw FrameError.noAnswer
        }
    }

    func picture(_ path: String, _ query: [(String, String)]) async throws -> Picture {
        paths.append(path)
        guard let picture = pictures[path] else { throw FrameError.noAnswer }
        return picture
    }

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

/// Time that runs as fast as the test, in steps of the search.
@MainActor
private final class Clock {
    var steps = 0
    var onStep: @MainActor (Int) -> Void = { _ in }

    func pause() async throws {
        steps += 1
        onStep(steps)
        // The question runs in a task of its own.
        for _ in 0..<10 { await Task.yield() }
        try Task.checkCancellation()
        if steps > 2000 { throw CancellationError() }
    }

    var seconds: Double { Double(steps) * FindWork.Seconds.step }
}

@MainActor
final class FindWorkTests: XCTestCase {
    private let other = Other()
    private let clock = Clock()
    private let suite = "FindWorkTests"

    override func tearDown() async throws {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    }

    private func makeWork() -> FindWork {
        let other = self.other, clock = self.clock
        return FindWork(first: FrameAddress(host: "192.0.2.1"), makeAPI: { _, _ in other }, pause: { _ in try await clock.pause() })
    }

    private func state(_ app: String = "") throws -> FrameState {
        let media = #"{"screenOn": true, "current": {"key": "a", "title": "The lake", "mtime": 7}}"#
        let json = #"{"app": {"version": "1.4.0"\#(app)}, "media": \#(media)}"#
        return try JSONDecoder().decode(FrameState.self, from: Data(json.utf8))
    }

    private func isFound(_ work: FindWork) -> Bool {
        if case .found = work.flow.step { return true }
        return false
    }

    // MARK: The search

    func testFoundAtOnceWithItsPicture() async throws {
        let work = makeWork()
        other.mood = .answers(try state(#", "can": ["sharp"]"#))
        other.pictures["/thumb"] = Picture(data: PicturesOnly.png(9, 16))
        other.pictures["/preview.png"] = Picture(data: PicturesOnly.png(18, 32), key: "a")
        await work.run()
        XCTAssertEqual(other.questions, 0, "Nothing is asked before somebody taps")

        work.flow.look()
        await work.run()
        XCTAssertTrue(isFound(work))
        XCTAssertEqual(other.questions, 1)
        XCTAssertLessThan(clock.seconds, 1)
        await work.run()
        XCTAssertEqual(work.picture?.width, 18)
        XCTAssertEqual(other.paths, ["/thumb", "/preview.png"])
    }

    func testAPictureOfAnotherPieceIsNotShown() async throws {
        let work = makeWork()
        other.mood = .answers(try state(#", "can": ["sharp"]"#))
        other.pictures["/thumb"] = Picture(data: PicturesOnly.png(9, 16))
        other.pictures["/preview.png"] = Picture(data: PicturesOnly.png(18, 32), key: "b")
        work.flow.look()
        await work.run()
        await work.run()
        XCTAssertEqual(work.picture?.width, 9)
    }

    func testNothingThere() async {
        for mood in [Other.Mood.silent, .fails(.noAnswer)] {
            let work = makeWork()
            other.mood = mood
            clock.steps = 0
            var wasSlow = false
            clock.onStep = { _ in if work.flow.isSlow { wasSlow = true } }
            work.flow.look()
            await work.run()
            XCTAssertEqual(work.flow.step, .nowhere(.noAnswer))
            XCTAssertEqual(clock.seconds, FindWork.Seconds.limit, accuracy: 0.5)
            XCTAssertTrue(wasSlow, "It says that it takes longer")
        }
    }

    /// On a weak link the first question may be lost.
    func testASilentQuestionIsNotWaitedFor() async throws {
        let work = makeWork(), answer = try state()
        clock.onStep = { [other] step in
            if step == 2 { other.mood = .answers(answer) }
        }
        work.flow.look()
        await work.run()
        XCTAssertTrue(isFound(work))
        XCTAssertEqual(other.questions, 2, "The first one is still silent")
        XCTAssertLessThan(clock.seconds, 3)
    }

    func testAnotherThingAnswers() async {
        let work = makeWork()
        other.mood = .fails(.notAFrame)
        work.flow.look()
        await work.run()
        XCTAssertEqual(work.flow.step, .nowhere(.notAFrame))
        XCTAssertLessThan(clock.seconds, 1, "Nobody has to wait for that")
    }

    func testAStartingFrameIsWaitedFor() async {
        let work = makeWork()
        other.mood = .fails(.starting(phase: nil))
        work.flow.look()
        await work.run()
        XCTAssertEqual(work.flow.step, .nowhere(.starting(phase: nil)))
        XCTAssertGreaterThan(other.questions, 3)
    }

    // MARK: iOS's question

    func testTimeStandsStillBelowTheQuestion() async throws {
        let work = makeWork(), answer = try state()
        other.mood = .fails(.networkRefused)
        clock.onStep = { [other] step in
            if step == 2 { work.isInFront = false }
            // Somebody reads it for a minute.
            if step == 300 {
                work.isInFront = true
                other.mood = .answers(answer)
            }
        }
        work.flow.look()
        await work.run()
        XCTAssertTrue(isFound(work))
        XCTAssertEqual(other.questions, 2, "One before, one after")
    }

    func testRefusedAndThenAllowed() async throws {
        let work = makeWork(), answer = try state()
        other.mood = .fails(.networkRefused)
        work.flow.look()
        await work.run()
        XCTAssertEqual(work.flow.step, .refused)
        XCTAssertGreaterThanOrEqual(clock.seconds, FindWork.Seconds.doubt, "Not believed at once")

        // To iOS's settings and back.
        clock.steps = 0
        clock.onStep = { [other] step in
            if step == 60 { work.isInFront = false }
            if step == 200 {
                work.isInFront = true
                other.mood = .answers(answer)
            }
        }
        await work.run()
        XCTAssertTrue(isFound(work))
        XCTAssertLessThan(clock.steps, 205, "At once")
    }

    func testAllowedButNoFrameThere() async {
        let work = makeWork()
        other.mood = .fails(.networkRefused)
        work.flow.look()
        await work.run()
        other.mood = .fails(.noAnswer)
        await work.run()
        XCTAssertEqual(work.flow.step, .looking, "It looks again as from the start")
        await work.run()
        XCTAssertEqual(work.flow.step, .nowhere(.noAnswer))
    }

    // MARK: Yes

    func testYesLeadsToTheWall() async throws {
        let model = AppModel(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        let work = makeWork()
        other.mood = .answers(try state(#", "pinSet": true, "name": "Hallway""#))
        other.pictures["/thumb"] = Picture(data: PicturesOnly.png(9, 16))
        work.flow.look()
        await work.run()
        await work.run()
        await work.take(model)
        let record = try XCTUnwrap(model.store?.record)
        XCTAssertEqual(record.name, "Hallway")
        XCTAssertEqual(record.home, FrameAddress(host: "192.0.2.1"))
        XCTAssertEqual(model.sheet, .pin, "It is asked for at once")
        XCTAssertEqual(model.store?.state?.media?.current?.title, "The lake", "The wall begins with what is known")
        let kept = await model.pictures.kept(.tile("a", t: 7))
        XCTAssertNotNil(kept, "And with the picture that was seen here")
        XCTAssertNotNil(model.ready?.picture, "First the other pictures come")
        model.forget(record.id)
    }
}
