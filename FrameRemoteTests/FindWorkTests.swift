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
    /// Something beside it needs a moment of real time.
    var waits = false

    func pause() async throws {
        steps += 1
        onStep(steps)
        if waits { try await Task.sleep(for: .milliseconds(20)) }
        // The question runs in a task of its own.
        for _ in 0..<10 { await Task.yield() }
        try Task.checkCancellation()
        if steps > 2000 { throw CancellationError() }
    }

    var seconds: Double { Double(steps) * FindWork.Seconds.step }
}

/// Who was knocked at, how often, and how many at once.
private actor Knocks {
    private(set) var count: [FrameAddress: Int] = [:]
    private(set) var most = 0
    private var now = 0
    /// Those that say nothing the first time.
    private let deaf: Set<FrameAddress>
    private let closed: Set<FrameAddress>
    /// Nobody answers before the test is over.
    private var holds: Bool

    init(deaf: Set<FrameAddress> = [], closed: Set<FrameAddress> = [], holds: Bool = false) {
        self.deaf = deaf
        self.closed = closed
        self.holds = holds
    }

    func knock(_ address: FrameAddress, _ open: Set<FrameAddress>) async -> HomeNetwork.Knock {
        count[address, default: 0] += 1
        now += 1
        most = max(most, now)
        defer { now -= 1 }
        if holds { try? await Task.sleep(for: .seconds(600)) } else { await Task.yield() }
        if closed.contains(address) { return .closed }
        if deaf.contains(address), count[address] == 1 { return .silent }
        return open.contains(address) ? .open : .silent
    }

    /// From now on they answer.
    func letGo() { holds = false }

    var isStill: Bool { now == 0 }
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
        return FindWork(first: FrameAddress(host: "192.0.2.1"), known: { [] }, network: HomeNetwork.none, makeAPI: { _, _ in other },
                        pause: { _ in try await clock.pause() })
    }

    // Numbers for documentation (RFC 5737): nobody has them.
    private let called = FrameAddress(host: "eo2.local")
    private func number(_ last: Int) -> FrameAddress { FrameAddress(host: "192.0.2.\(last)") }

    /// The name answers as `other` does. `there`: what answers at which number; at each of them something takes the connection.
    private func makeWork(_ there: [FrameAddress: Other], known: [FrameRecord] = [], looks: [FrameAddress]? = nil,
                          knocks: Knocks = Knocks(), isAnother: Bool = false) -> FindWork {
        let other = self.other, clock = self.clock, name = self.called, silent = Other(), open = Set(there.keys)
        let all = looks ?? (1...254).map { number($0) }
        // The knocking runs in real time, beside the clock of the test.
        clock.waits = true
        return FindWork(isAnother: isAnother, first: name, known: { known },
                        network: HomeNetwork(addresses: { all }, knock: { address, _ in await knocks.knock(address, open) }),
                        makeAPI: { address, pin in
                            XCTAssertNil(pin, "The PIN goes nowhere")
                            return address == name ? other : there[address] ?? silent
                        }, pause: { _ in try await clock.pause() })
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

    // MARK: The name says nothing

    /// The question for the name gets lost, and the frame is there all the same.
    func testFoundByItsNumber() async throws {
        let there = Other(), knocks = Knocks(deaf: [number(77)]), work = makeWork([number(77): there], knocks: knocks)
        there.mood = .answers(try state(#", "name": "Hallway", "id": "f1""#))
        work.flow.look()
        await work.run()
        guard case .found(let frame) = work.flow.step else { return XCTFail("It is found") }
        XCTAssertEqual(frame.address, number(77))
        XCTAssertGreaterThan(clock.seconds, FindWork.Seconds.alone - 0.1, "First only the name is asked")
        let count = await knocks.count, most = await knocks.most
        XCTAssertEqual(count[number(77)], 2, "In the first round it said nothing")
        XCTAssertLessThanOrEqual(most, NetworkScan.width)

        let record = frame.record([])
        XCTAssertEqual(record.home, called, "The name is not lost")
        XCTAssertEqual(record.number, number(77))
        XCTAssertEqual(record.lastAddress, number(77), "The next time it is asked first")
        XCTAssertNil(record.away)
        XCTAssertEqual(record.frameID, "f1")
    }

    func testTheNetworkIsLeftAloneWhenTheNameAnswers() async throws {
        let there = Other(), knocks = Knocks(), work = makeWork([number(7): there], knocks: knocks)
        other.mood = .answers(try state())
        work.flow.look()
        await work.run()
        guard case .found(let frame) = work.flow.step else { return XCTFail("It is found") }
        XCTAssertEqual(frame.address, called)
        XCTAssertNil(frame.usual)
        let count = await knocks.count
        XCTAssertEqual(count, [:])
    }

    func testAKnownFrameIsAskedWhereItWas() async throws {
        let there = Other(), knocks = Knocks(), here = FrameRecord(name: "Hall", home: called, number: number(9))
        let work = makeWork([number(9): there], known: [here], knocks: knocks)
        there.mood = .answers(try state())
        work.flow.look()
        await work.run()
        guard case .found(let frame) = work.flow.step else { return XCTFail("It is found") }
        XCTAssertEqual(frame.address, number(9))
        XCTAssertLessThan(clock.seconds, 1)
        XCTAssertEqual(other.questions, 1, "The name once, though it is known, too")
        let count = await knocks.count
        XCTAssertEqual(count, [:])
    }

    /// Whatever else is on this port is asked for the state, and left alone when it is no frame.
    func testSomethingElseInTheNetwork() async throws {
        let printer = Other(), there = Other(), work = makeWork([number(3): printer, number(200): there])
        printer.mood = .fails(.notAFrame)
        // The frame's own answer takes a while.
        let answer = try state()
        clock.onStep = { step in if step == 16 { there.mood = .answers(answer) } }
        work.flow.look()
        await work.run()
        guard case .found(let frame) = work.flow.step else { return XCTFail("It is found") }
        XCTAssertEqual(frame.address, number(200))
        XCTAssertLessThanOrEqual(printer.questions, 1)
    }

    func testOnlySomethingElseInTheNetwork() async {
        let printer = Other(), work = makeWork([number(3): printer])
        printer.mood = .fails(.notAFrame)
        work.flow.look()
        await work.run()
        XCTAssertEqual(work.flow.step, .nowhere(.noAnswer), "Of the printer nobody has asked")
        XCTAssertEqual(printer.questions, 1)
        XCTAssertLessThanOrEqual(clock.seconds, 20.5)
    }

    /// One of them is taken, and nothing goes on after it.
    func testTwoFrames() async throws {
        let one = Other(), two = Other(), knocks = Knocks(), work = makeWork([number(5): one, number(6): two], knocks: knocks)
        one.mood = .answers(try state(#", "id": "f1""#))
        two.mood = .answers(try state(#", "id": "f2""#))
        work.flow.look()
        await work.run()
        guard case .found(let frame) = work.flow.step else { return XCTFail("One is found") }
        XCTAssertTrue([number(5), number(6)].contains(frame.address))
        XCTAssertEqual(frame.id, frame.address == number(5) ? "f1" : "f2")
        XCTAssertNil(work.flow.search)
        try await Task.sleep(for: .milliseconds(100))
        let before = await knocks.count, isStill = await knocks.isStill
        try await Task.sleep(for: .milliseconds(100))
        let after = await knocks.count
        XCTAssertTrue(isStill)
        XCTAssertEqual(before, after)
    }

    /// Something that is no frame has its name, and the frame is somewhere else.
    func testTheNameBelongsToSomethingElse() async throws {
        let there = Other(), work = makeWork([number(8): there])
        other.mood = .fails(.notAFrame)
        there.mood = .answers(try state())
        work.flow.look()
        await work.run()
        guard case .found(let frame) = work.flow.step else { return XCTFail("It is found") }
        XCTAssertEqual(other.questions, 1)
        XCTAssertEqual(frame.record([]).addresses, [number(8)], "That name is not the frame's")
    }

    /// Two that nobody has given a name. The one that was taken is never mistaken for the other one, which has the usual name.
    func testTwoUnnamedFrames() async throws {
        let there = Other(), work = makeWork([number(8): there])
        let first = try state(#", "id": "f1""#), second = try state(#", "id": "f2""#)
        there.mood = .answers(second)
        work.flow.look()
        await work.run()
        guard case .found(let frame) = work.flow.step else { return XCTFail("It is found") }
        let record = frame.record([]), usual = called
        XCTAssertEqual(record.home, usual, "Nobody has answered to it")
        XCTAssertEqual(record.frameID, "f2")
        // Now it does, and it is the other one.
        let chosen = try await LinkChooser.choose(record, last: usual) { $0 == usual ? first : second }
        XCTAssertEqual(chosen.0, number(8))
        XCTAssertEqual(chosen.1.app?.id, "f2")
        do {
            _ = try await LinkChooser.choose(record, last: usual) { address in
                if address == usual { return first }
                throw FrameError.noAnswer
            }
            XCTFail("That is another frame")
        } catch {
            XCTAssertEqual(error as? FrameError, .notAFrame)
        }
    }

    /// Nobody says anything: it ends in time, whatever the network does.
    func testANetworkThatSaysNothing() async {
        let work = makeWork([:], knocks: Knocks(holds: true))
        work.flow.look()
        await work.run()
        XCTAssertEqual(work.flow.step, .nowhere(.noAnswer))
        XCTAssertEqual(clock.seconds, 20, accuracy: 0.6)
    }

    func testWithoutWiFi() async {
        let knocks = Knocks(), work = makeWork([:], looks: [], knocks: knocks)
        work.flow.look()
        await work.run()
        XCTAssertEqual(work.flow.step, .nowhere(.noAnswer))
        XCTAssertEqual(clock.seconds, FindWork.Seconds.limit, accuracy: 0.5)
        let count = await knocks.count
        XCTAssertEqual(count, [:])
    }

    /// What was typed is asked, and nothing else.
    func testATypedAddressAlone() async {
        let knocks = Knocks(), known = Other(), here = FrameRecord(name: "Hall", home: number(4))
        let work = makeWork([number(4): known], known: [here], knocks: knocks)
        work.flow.type()
        work.flow.typed = "10.0.0.20"
        work.flow.connect()
        await work.run()
        XCTAssertEqual(work.flow.trouble, .failed(.noAnswer))
        XCTAssertEqual(known.questions, 0)
        let count = await knocks.count
        XCTAssertEqual(count, [:])
    }

    /// Behind another app everything stops, and in front again it begins anew.
    func testNothingGoesOnBehindOtherApps() async throws {
        let there = Other(), knocks = Knocks(holds: true), here = FrameRecord(name: "Hall", home: number(4))
        let work = makeWork([:], known: [here], knocks: knocks)
        var questions = 0
        clock.onStep = { [other] step in
            if step == 20 { work.isInFront = false }
            if step == 40 { questions = other.questions }
            if step == 80 { XCTAssertEqual(other.questions, questions) }
            if step == 81 { work.isInFront = true }
        }
        let watch = Task { () -> Bool in
            while clock.steps < 60 { try await Task.sleep(for: .milliseconds(5)) }
            return await knocks.isStill
        }
        let search = Task {
            work.flow.look()
            await work.run()
        }
        let isStill = try await watch.value
        XCTAssertTrue(isStill)
        while clock.steps < 100 { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertGreaterThan(other.questions, questions)
        let again = await knocks.count.values.max()
        XCTAssertEqual(again, 2)

        // And the page is left.
        search.cancel()
        await search.value
        try await Task.sleep(for: .milliseconds(100))
        let isOver = await knocks.isStill
        XCTAssertTrue(isOver)
        XCTAssertEqual(work.flow.step, .looking)
        XCTAssertEqual(there.questions, 0)
    }

    /// The time counts from the return, whenever somebody has left: the network is looked through to its end.
    func testAReturnBeginsAnew() async throws {
        let answer = try state()
        for left in [4.0, 7.0, 12.0] {
            // The first time it takes long.
            let there = Other(), knocks = Knocks(holds: true), work = makeWork([number(200): there], knocks: knocks)
            let away = Int(left / FindWork.Seconds.step), back = away + 20
            clock.steps = 0
            clock.onStep = { step in
                if step == away {
                    XCTAssertEqual(work.flow.step, .looking, "\(left)")
                    work.isInFront = false
                    Task { await knocks.letGo() }
                }
                if step == back {
                    XCTAssertEqual(work.flow.step, .looking, "\(left)")
                    // It was plugged in meanwhile.
                    there.mood = .answers(answer)
                    work.isInFront = true
                }
            }
            work.flow.look()
            await work.run()
            XCTAssertTrue(isFound(work), "\(left)")
            XCTAssertGreaterThan(clock.steps, back + Int(FindWork.Seconds.alone / FindWork.Seconds.step) - 1, "First only the name again")
        }
    }

    func testAReturnToNothing() async {
        let work = makeWork([:], knocks: Knocks(holds: true)), back = 60
        clock.onStep = { step in
            if step == 35 { work.isInFront = false }
            if step == back { work.isInFront = true }
        }
        work.flow.look()
        await work.run()
        XCTAssertEqual(work.flow.step, .nowhere(.noAnswer))
        XCTAssertEqual(Double(clock.steps - back) * FindWork.Seconds.step, 20, accuracy: 0.8)
    }

    // MARK: One more frame

    private func hall(_ id: String? = "f1") -> FrameRecord {
        FrameRecord(name: "Hall", home: called, away: number(250), number: number(9), frameID: id, lastAddress: number(9))
    }

    /// The known one answers to the name and at its number, and is not what is looked for.
    func testAnotherFrameBesideTheKnownOne() async throws {
        let known = Other(), new = Other(), away = Other()
        let work = makeWork([number(9): known, number(200): new, number(250): away], known: [hall()], isAnother: true)
        let answerOfHall = try state(#", "name": "Hall", "id": "f1""#)
        other.mood = .answers(answerOfHall)
        known.mood = .answers(answerOfHall)
        away.mood = .answers(answerOfHall)
        let answer = try state(#", "name": "Hall", "id": "f2""#)
        // The known one is always the faster one.
        clock.onStep = { step in if step == 18 { new.mood = .answers(answer) } }
        work.flow.look()
        await work.run()
        guard case .found(let frame) = work.flow.step else { return XCTFail("It is found") }
        XCTAssertEqual(frame.id, "f2", "By its id: the name is the same")
        XCTAssertEqual(frame.address, number(200))
        XCTAssertEqual(other.questions, 1, "Once is enough to know it")
        let record = frame.record([hall()])
        XCTAssertEqual(record.addresses, [number(200)], "The name leads to the other one")
    }

    /// It has the number now that the known one had.
    func testAnotherFrameAtAnAddressThatIsKnown() async throws {
        let new = Other(), work = makeWork([number(9): new], known: [hall()], isAnother: true)
        new.mood = .answers(try state(#", "name": "Kitchen", "id": "f2""#))
        clock.onStep = { step in
            if step == 5 { XCTAssertEqual(new.questions, 0, "Known addresses are not asked beside the name") }
        }
        work.flow.look()
        await work.run()
        guard case .found(let frame) = work.flow.step else { return XCTFail("It is found") }
        XCTAssertEqual(frame.id, "f2")
    }

    /// Only the known one is there. The page does not say anything about that one.
    func testNoOtherFrame() async throws {
        let known = Other(), work = makeWork([number(9): known], known: [hall()], isAnother: true)
        let answerOfHall = try state(#", "name": "Hall", "id": "f1""#)
        other.mood = .answers(answerOfHall)
        known.mood = .answers(answerOfHall)
        work.flow.look()
        await work.run()
        XCTAssertEqual(work.flow.step, .nowhere(.noAnswer))
        XCTAssertLessThanOrEqual(clock.seconds, 20.5)
        let page = FindWords.page(work.flow, isFirst: false, device: "iPhone")
        XCTAssertEqual(page.title, "No other frame found")
        XCTAssertEqual(page.second?.act, .type)
        XCTAssertFalse(page.points.contains { $0.contains("Check that") }, "\(page.points)")
    }

    func testNoOtherFrameWithoutWiFi() async throws {
        let work = makeWork([:], known: [hall()], looks: [], isAnother: true)
        other.mood = .answers(try state(#", "name": "Hall", "id": "f1""#))
        work.flow.look()
        await work.run()
        XCTAssertEqual(work.flow.step, .nowhere(.noAnswer))
        XCTAssertEqual(other.questions, 1)
    }

    /// The phone has it from a time when frames had no ids. Its name stays silent, and it is found again by its number.
    func testAKnownFrameWithoutAnID() async throws {
        let known = Other(), record = FrameRecord(name: "Hall", home: called)
        // As it was then, and as it is now.
        for app in [#", "name": "Hall""#, #", "name": "Hall", "id": "f1""#] {
            let work = makeWork([number(9): known], known: [record], isAnother: true)
            clock.steps = 0
            known.mood = .answers(try state(app))
            work.flow.look()
            await work.run()
            XCTAssertEqual(work.flow.step, .nowhere(.noAnswer), app)
        }
        // Nor one that has an id on the phone and sends none.
        let work = makeWork([number(9): known], known: [hall()], isAnother: true)
        clock.steps = 0
        known.mood = .answers(try state(#", "name": "Hall""#))
        work.flow.look()
        await work.run()
        XCTAssertEqual(work.flow.step, .nowhere(.noAnswer))
    }

    /// The known one tells its id at its own address, also after the new one has answered.
    func testTheKnownFrameTellsItsID() async throws {
        let known = Other(), new = Other(), record = FrameRecord(name: "Hall", home: number(9))
        let work = makeWork([number(9): known, number(30): new], known: [record], isAnother: true)
        new.mood = .answers(try state(#", "name": "Hall", "id": "f2""#))
        let answer = try state(#", "name": "Hall", "id": "f1""#)
        clock.onStep = { step in
            if step == 20 {
                XCTAssertEqual(work.flow.step, .looking, "Nobody knows yet which one that is")
                known.mood = .answers(answer)
            }
        }
        work.flow.look()
        await work.run()
        guard case .found(let frame) = work.flow.step else { return XCTFail("It is found") }
        XCTAssertEqual(frame.id, "f2")
        XCTAssertEqual(new.questions, 1)
    }

    /// Whoever types an address means it.
    func testAKnownFrameThatIsTyped() async throws {
        let work = makeWork([:], known: [hall()], looks: [], isAnother: true)
        other.mood = .answers(try state(#", "name": "Hall", "id": "f1""#))
        work.flow.type()
        work.flow.typed = "eo2.local"
        work.flow.connect()
        await work.run()
        guard case .found(let frame) = work.flow.step else { return XCTFail("It is found") }
        XCTAssertEqual(frame.record([hall()]).frameID, "f1")
    }

    /// Without "another" the known one is what is looked for.
    func testTheKnownOneIsFoundOtherwise() async throws {
        let work = makeWork([:], known: [hall()])
        other.mood = .answers(try state(#", "name": "Hall", "id": "f1""#))
        work.flow.look()
        await work.run()
        XCTAssertTrue(isFound(work))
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
