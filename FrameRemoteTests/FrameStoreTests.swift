import XCTest
@testable import FrameRemote

/// Time that goes on only when a test says so.
@MainActor
private final class HandClock {
    private(set) var now = Date(timeIntervalSince1970: 1_000_000)
    private var sleepers: [UUID: (until: Date, wake: CheckedContinuation<Void, any Error>)] = [:]
    var isSomebodyAsleep: Bool { !sleepers.isEmpty }

    func pause(_ duration: Duration) async throws {
        let id = UUID(), seconds = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (wake: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled { return wake.resume(throwing: CancellationError()) }
                sleepers[id] = (until: now.addingTimeInterval(seconds), wake: wake)
            }
        } onCancel: {
            Task { @MainActor in self.sleepers.removeValue(forKey: id)?.wake.resume(throwing: CancellationError()) }
        }
    }

    func advance(_ seconds: Double) {
        now += seconds
        for (id, sleeper) in sleepers where sleeper.until <= now {
            sleepers[id] = nil
            sleeper.wake.resume()
        }
    }
}

/// A frame that does as the test says, at any number of addresses.
@MainActor
private final class Script {
    var state = FrameState()
    var groups: [GalleryGroup] = []
    var library = Library(pieces: [], albums: [])
    var dead: Set<String> = []
    var pin: String?
    var arcade: [ArcadeNow] = []
    /// What a call says instead of its answer, once for each entry.
    var errors: [String: [FrameError]] = [:]
    /// The answers to these are kept back until `release`.
    var held: Set<String> = []
    var move: FrameState.Move?
    private(set) var log: [String] = []
    private(set) var pinsAt: [String: Set<String>] = [:]
    private(set) var mostStatesAtOnce = 0
    private var statesAtOnce = 0
    private var waiting: [String: [CheckedContinuation<Void, Never>]] = [:]

    func calls(_ start: String) -> [String] { log.filter { $0.hasPrefix(start) } }

    func release(_ call: String) {
        held.remove(call)
        for one in waiting.removeValue(forKey: call) ?? [] { one.resume() }
    }

    /// `needsPIN` is for everything but the state and the galleries.
    func call(_ name: String, _ detail: String = "", _ api: ScriptedAPI, needsPIN: Bool = true) async throws {
        log.append(detail.isEmpty ? name : name + " " + detail)
        if let pin = api.pin { pinsAt[api.address.host, default: []].insert(pin) }
        if name == "state" {
            statesAtOnce += 1
            mostStatesAtOnce = max(mostStatesAtOnce, statesAtOnce)
        }
        defer { if name == "state" { statesAtOnce -= 1 } }
        if held.contains(name) { await withCheckedContinuation { waiting[name, default: []].append($0) } }
        if dead.contains(api.address.host) { throw FrameError.noAnswer }
        if var row = errors[name], !row.isEmpty {
            let error = row.removeFirst()
            errors[name] = row
            throw error
        }
        if needsPIN, let pin, api.pin != pin { throw FrameError.pinNeeded }
    }
}

@MainActor
private final class ScriptedAPI: FrameAPI {
    let script: Script
    let address: FrameAddress
    let pin: String?

    init(_ script: Script, _ address: FrameAddress, _ pin: String?) {
        self.script = script
        self.address = address
        self.pin = pin
    }

    private var yes: Answer { Answer(ok: true, move: script.move) }

    func state() async throws -> FrameState {
        try await script.call("state", self.address.host, self, needsPIN: false)
        return script.state
    }
    func collection(etag: String?) async throws -> Wanted<CollectionList> {
        try await script.call("collection", self, needsPIN: false)
        return .new(CollectionList(groups: script.groups), etag: nil)
    }
    func library(etag: String?) async throws -> Wanted<Library> {
        try await script.call("library", self)
        return .new(script.library, etag: nil)
    }
    func filters() async throws -> Filters { throw FrameError.notAFrame }
    func noteStyles() async throws -> NoteStyles { throw FrameError.notAFrame }
    func settings() async throws -> FrameSettings {
        try await script.call("settings", self)
        return FrameSettings([:])
    }
    func schedule() async throws -> Schedule { throw FrameError.notAFrame }
    func arcade() async throws -> Arcade { throw FrameError.notAFrame }
    func arcadeNow() async throws -> ArcadeNow {
        try await script.call("arcadeNow", self)
        return script.arcade.count > 1 ? script.arcade.removeFirst() : script.arcade.first ?? ArcadeNow()
    }
    func clip(of key: PieceKey, onWall: Bool) async throws -> ClipAnswer { throw FrameError.notAFrame }
    func picture(_ path: String, _ query: [(String, String)]) async throws -> Picture { throw FrameError.notAFrame }

    func control(_ action: ControlAction, once: String) async throws -> Answer {
        try await script.call("control", "\(action) \(once)", self)
        return yes
    }
    func show(_ key: PieceKey, seconds: Int?) async throws -> Answer {
        try await script.call("show", key, self)
        return yes
    }
    func play(cartridge id: String) async throws -> ArcadeNow {
        try await script.call("play", id, self)
        return ArcadeNow(asked: ArcadeNow.Asked(id: id, state: "asked"))
    }
    func setHeart(_ on: Bool, _ key: PieceKey) async throws -> Answer {
        try await script.call("heart", "\(on)", self)
        return Answer(ok: true)
    }
    func setLess(_ on: Bool, _ key: PieceKey) async throws -> Answer {
        try await script.call("less", "\(on)", self)
        return Answer(ok: true)
    }
    func setTakenDown(_ on: Bool, _ key: PieceKey) async throws -> Answer {
        try await script.call("hide", "\(on)", self)
        return Answer(ok: true)
    }
    func setHold(_ hold: Hold, _ key: PieceKey) async throws -> Answer { yes }
    func delete(_ key: PieceKey) async throws { try await script.call("delete", key, self) }
    func hang(_ galleries: [String]) async throws { try await script.call("hang", galleries.joined(separator: "|"), self) }
    func setFilter(_ id: String, for target: FilterTarget) async throws { try await script.call("filter", id, self) }
    func setAutomaticBrightness(_ on: Bool) async throws { try await script.call("automatic", self) }
    func save(settings: [String: JSONValue]) async throws -> FrameSettings {
        try await script.call("save", self)
        return FrameSettings(settings)
    }
    func putUp(note: String, style: String, effect: String, seconds: Int) async throws -> Answer { yes }
    func takeNoteDown() async throws -> Answer { yes }
    func dismissMusic() async throws {}
}

private extension Script {
    func call(_ name: String, _ api: ScriptedAPI, needsPIN: Bool = true) async throws {
        try await call(name, "", api, needsPIN: needsPIN)
    }
}

@MainActor
final class FrameStoreTests: XCTestCase {
    private let suite = "FrameStoreTests"
    private let caches = URL.temporaryDirectory.appending(path: "FrameStoreTests-" + UUID().uuidString,
                                                          directoryHint: .isDirectory)
    private let key = "local:A/a.png"
    private var script = Script()
    private var clock = HandClock()
    private var keptPINs: [String?] = []

    override func setUp() async throws {
        script = Script()
        clock = HandClock()
        keptPINs = []
        script.state = makeState()
        script.library = Library(pieces: [Piece(key: key, title: "A"), Piece(key: "local:A/b.png", title: "B")], albums: ["A"])
    }

    override func tearDown() async throws {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: caches)
    }

    private func makeState(_ can: [String] = [], id: String? = nil, pinSet: Bool = false) -> FrameState {
        FrameState(app: FrameState.App(version: "9.9", name: "Hall", pinSet: pinSet, id: id, can: can),
                   media: FrameState.Media(screenOn: true, rotationAssets: 5, current: FrameState.Current(key: key, title: "A"),
                                           upNext: FrameState.Brief(key: "local:A/b.png", title: "B"),
                                           playlist: FrameState.Hanging(selected: ["One"], intervalMinutes: 10)))
    }

    private var book: FrameBook { FrameBook(UserDefaults(suiteName: suite) ?? .standard) }

    private func makeStore(pin: String? = nil, away: FrameAddress? = nil, id: String? = nil) -> FrameStore {
        let record = FrameRecord(name: "Hall", home: FrameAddress(host: "eo2.local"), away: away, frameID: id)
        book.frames = [record]
        let script = self.script, clock = self.clock
        return FrameStore(record: record, pin: pin, kept: Kept(frame: record.id, in: caches),
                          makeAPI: { ScriptedAPI(script, $0, $1) }, book: book,
                          keepPIN: { [weak self] pin, _ in self?.keptPINs.append(pin) }, clock: { clock.now },
                          pause: { try await clock.pause($0) })
    }

    /// Started, answered, and with its lists.
    private func makeFreshStore(pin: String? = nil, id: String? = nil) async throws -> FrameStore {
        let store = makeStore(pin: pin, id: id)
        store.start()
        try await until("fresh") { store.link == .fresh && store.listsAt != nil && clock.isSomebodyAsleep }
        clock.advance(1)
        return store
    }

    /// Lets the others work until it is so. Nobody waits for a time here but the five seconds after which it has failed.
    private func until(_ what: String, _ isSo: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(5)
        while !isSo() {
            if ContinuousClock.now > end { return XCTFail("Never: " + what) }
            await Task.yield()
        }
    }

    /// Whoever has something to do does it, and lies down.
    private func calm() async {
        for _ in 0..<100 { await Task.yield() }
    }

    /// The next question for the state, and its answer.
    private func nextState(_ store: FrameStore, after seconds: Double) async throws {
        let before = store.stateAt
        await calm()
        clock.advance(seconds)
        try await until("a new state") { store.stateAt != before }
    }

    // MARK: Changes

    func testThePicturesHearOfAStateBeforeTheScreensDo() async throws {
        let store = makeStore()
        var pieces: [PieceKey?] = [], asked: [Date] = [], shown: [Date?] = []
        store.onState = { [weak store] state, askedAt in
            pieces.append(state.pieceInSight)
            asked.append(askedAt)
            shown.append(store?.stateAt)
        }
        let start = clock.now
        store.start()
        try await until("a state") { store.state != nil }
        XCTAssertEqual(pieces, [key])
        XCTAssertEqual(asked, [start])
        XCTAssertEqual(shown, [nil])
    }

    func testAHeartStaysOnTheTileAfterTheNextState() async throws {
        let store = try await makeFreshStore()
        store.setHeart(true, key)
        XCTAssertEqual(store.pieces[key]?.favourite, true)
        XCTAssertTrue(store.isWaiting(.heart(key)))
        try await until("confirmed") { !store.isWaiting(.heart(key)) }
        script.state.media?.current?.favourite = true
        try await nextState(store, after: 0.5)
        XCTAssertEqual(store.pieces[key]?.favourite, true, "The library is still the old one")
        XCTAssertEqual(store.state?.media?.current?.favourite, true)
    }

    func testAStateFromBeforeTheAnswerDoesNotTakeTheHeartBack() async throws {
        let store = try await makeFreshStore()
        script.held = ["state"]
        clock.advance(5)
        try await until("asked") { script.calls("state").count == 2 }
        store.setHeart(true, key)
        try await until("confirmed") { !store.isWaiting(.heart(key)) }
        let before = store.stateAt
        script.release("state")
        try await until("the old answer") { store.stateAt != before }
        XCTAssertEqual(store.state?.media?.current?.favourite, true)
    }

    func testARefusedHeartGoesBackWithTheFramesWords() async throws {
        let store = try await makeFreshStore()
        script.errors["heart"] = [.refused(status: 200, message: "Not this one")]
        store.setHeart(true, key)
        try await until("refused") { store.notice != nil }
        XCTAssertEqual(store.notice?.text, "Not this one")
        XCTAssertNotEqual(store.pieces[key]?.favourite, true)
        XCTAssertEqual(store.link, .fresh)
    }

    func testTheLastOfSeveralTapsWins() async throws {
        let store = try await makeFreshStore()
        script.held = ["heart"]
        store.setHeart(true, key)
        try await until("the first is under way") { script.calls("heart").count == 1 }
        store.setHeart(false, key)
        store.setHeart(true, key)
        store.setLess(true, key)
        XCTAssertEqual(store.pieces[key]?.less, true)
        XCTAssertEqual(store.pieces[key]?.favourite, false)
        script.release("heart")
        try await until("the last is through") { script.calls("less").count == 1 && !store.isWaiting(.less(key)) }
        XCTAssertEqual(script.calls("heart").count, 1)
        XCTAssertEqual(store.pieces[key]?.favourite, false)
    }

    func testWhileTheFrameIsSilentNothingIsSent() async throws {
        let store = try await makeFreshStore()
        script.dead = ["eo2.local"]
        script.errors["heart"] = [.noAnswer]
        store.setHeart(true, key)
        try await until("lost") { store.notice != nil }
        XCTAssertNotEqual(store.pieces[key]?.favourite, true)
        guard case .silent = store.link else { return XCTFail("\(store.link)") }
        XCTAssertEqual(store.notice?.button, "Try again")

        store.next()
        XCTAssertNil(store.going)
        XCTAssertEqual(store.notice?.text.hasPrefix("“Next” wasn’t sent. Can’t reach the frame."), true)
        XCTAssertEqual(script.calls("control"), [])
    }

    /// A long answer takes all of the link, and the short ones are too late beside it.
    func testWhileBytesComeTheFrameIsNotSilent() async throws {
        let store = try await makeFreshStore()
        script.dead = ["eo2.local"]
        for _ in 0..<4 {
            store.heardBytes()
            await calm()
            clock.advance(5)
            await calm()
        }
        XCTAssertGreaterThan(script.calls("state").count, 3)
        XCTAssertEqual(store.link, .fresh)
        store.heardBytes()
        store.setHeart(true, key)
        try await until("not sent") { store.notice != nil }
        XCTAssertEqual(store.link, .fresh, "The next tap is not refused")

        for _ in 0..<4 {
            await calm()
            clock.advance(20)
        }
        try await until("silent now") { store.link.isLost }
    }

    func testThePicturesNeedThePIN() async throws {
        let store = try await makeFreshStore(pin: "1234")
        store.picturesNeedPIN()
        XCTAssertEqual(store.link, .pinNeeded)
        XCTAssertEqual(keptPINs, [nil], "As when the lists need another one")
    }

    // MARK: To the wall

    func testNextThreeTimesIsThreeRequests() async throws {
        let store = try await makeFreshStore()
        store.next()
        XCTAssertEqual(store.going, Going(key: "local:A/b.png", title: "B", step: .asking))
        store.next()
        store.next()
        try await until("all three") { script.calls("control").count == 3 }
        XCTAssertEqual(Set(script.calls("control")).count, 3, "Each has its own once")
    }

    /// The frame counts from the piece that is coming, and says so as soon as it gets that one ready.
    func testASecondNextGoesOnFromThePieceThatIsComing() async throws {
        let store = try await makeFreshStore()
        store.pace = .none
        script.move = FrameState.Move(id: 7, key: "local:A/b.png", title: "B")
        store.next()
        try await until("answered") { store.going?.step == .onItsWay }
        script.state.media?.move = FrameState.Move(id: 7, key: "local:A/b.png", title: "B", state: .building)
        script.state.media?.upNext = FrameState.Brief(key: "local:A/c.png", title: "C")
        try await nextState(store, after: 0.5)
        store.next()
        XCTAssertEqual(store.going, Going(key: "local:A/c.png", title: "C", step: .asking))
        store.next()
        XCTAssertEqual(store.going, Going(key: nil, title: nil, step: .asking), "What the third one brings, nobody has said")
    }

    func testALostNextGoesAgainWithTheSameOnce() async throws {
        let store = try await makeFreshStore()
        script.errors["control"] = [.noAnswer]
        store.next()
        try await until("lost") { store.notice?.act != nil }
        XCTAssertNil(store.going)
        store.notice?.act?()
        try await until("sent again") { script.calls("control").count == 2 }
        XCTAssertEqual(Set(script.calls("control")).count, 1)
    }

    func testPreviousHasItsOwnWords() async throws {
        let store = try await makeFreshStore()
        script.errors["control"] = [.refused(status: 200, message: "")]
        store.previous()
        try await until("refused") { store.notice != nil }
        XCTAssertEqual(store.notice?.text, "There is nothing before this one.")
    }

    /// The piece of a Next is still being made ready: Previous keeps the one that hangs, and brings that one next.
    func testPreviousWhileTheNextOneIsMadeReady() async throws {
        let store = try await makeFreshStore()
        store.pace = .none
        script.state.media?.history = FrameState.History(back: 0, forward: 0)
        script.move = FrameState.Move(id: 7, key: "local:A/b.png", title: "B")
        store.next()
        try await until("answered") { store.going?.step == .onItsWay }
        script.state.media?.move = FrameState.Move(id: 7, action: "next", key: "local:A/b.png", title: "B", state: .building)
        script.state.media?.upNext = FrameState.Brief(key: "local:A/c.png", title: "C")
        script.state.media?.history = FrameState.History(back: 1, forward: 0)
        try await nextState(store, after: 0.5)
        XCTAssertEqual(store.state?.media?.history?.back, 1, "So Previous is offered, with nothing before the one that hangs")

        script.move = FrameState.Move(id: 8, key: key, title: "A")
        store.previous()
        try await until("answered again") { store.going?.key == key }
        script.state.media?.move = FrameState.Move(id: 8, action: "previous", key: key, title: "A", state: .up)
        script.state.media?.upNext = FrameState.Brief(key: "local:A/b.png", title: "B")
        try await nextState(store, after: 0.5)
        XCTAssertNil(store.going)
        XCTAssertNil(store.notice)
        XCTAssertEqual(store.state?.media?.current?.key, key)

        store.next()
        XCTAssertEqual(store.going, Going(key: "local:A/b.png", title: "B", step: .asking))
    }

    /// A game was told to leave, and starts a new run: it is made ready while it hangs.
    func testAGameThatStaysIsMadeReadyAnew() async throws {
        let store = try await makeFreshStore()
        store.pace = .none
        script.move = FrameState.Move(id: 8, key: key, title: "A")
        store.previous()
        try await until("answered") { store.going?.key == key }
        script.state.media?.move = FrameState.Move(id: 8, action: "previous", key: key, title: "A", state: .building)
        try await nextState(store, after: 0.5)
        XCTAssertEqual(store.going?.step, .gettingReady(progress: nil, remaining: nil, soFar: 0))
        script.state.media?.move = FrameState.Move(id: 8, action: "previous", key: key, title: "A", state: .up)
        try await nextState(store, after: 1.5)
        XCTAssertNil(store.going)
    }

    func testAMoveIsFollowedToItsEnd() async throws {
        let store = try await makeFreshStore()
        store.pace = .none
        script.move = FrameState.Move(id: 7, key: key, title: "A")
        store.show(key)
        try await until("answered") { store.going?.step == .onItsWay }

        script.state.media?.move = FrameState.Move(id: 7, key: key, title: "A", state: .building)
        script.state.progress = FrameState.Waits(items: Lossy([FrameState.Wait(id: "build", progress: 0.4, remainingSeconds: 20)]))
        try await nextState(store, after: 0.5)
        XCTAssertEqual(store.going?.step, .gettingReady(progress: 0.4, remaining: 20, soFar: 0))

        script.state.media?.move = FrameState.Move(id: 7, key: key, state: .up)
        try await nextState(store, after: 1.5)
        XCTAssertNil(store.going)
    }

    func testAMoveThatFailedSaysWhy() async throws {
        let store = try await makeFreshStore()
        script.move = FrameState.Move(id: 7, key: key, title: "A")
        store.show(key)
        try await until("answered") { store.going?.step == .onItsWay }
        script.state.media?.move = FrameState.Move(id: 7, key: key, title: "A", state: .failed, error: "No room")
        try await nextState(store, after: 0.5)
        XCTAssertEqual(store.going, Going(key: key, title: "A", step: .failed("No room")))
        await calm()
        clock.advance(6)
        await calm()
        XCTAssertNil(store.going)
    }

    func testAfterTakeDownItWaitsForAnotherPiece() async throws {
        let store = try await makeFreshStore()
        store.takeDown(key)
        XCTAssertEqual(store.storage.map { $0.key }, [key])
        try await until("on its way") { store.going?.step == .onItsWay }
        try await nextState(store, after: 0.5)
        XCTAssertNotNil(store.going, "It still hangs")
        script.state.media?.current = FrameState.Current(key: "local:A/b.png")
        try await nextState(store, after: 1.5)
        XCTAssertNil(store.going)
    }

    func testACartridgeIsAskedForUntilItPlays() async throws {
        let store = try await makeFreshStore()
        script.arcade = [ArcadeNow(playing: "c1")]
        var heard: [String?] = []
        store.play(Cartridge(title: "Example", cartridgeID: "c1")) { heard.append($0.playing) }
        try await until("asked for") { !heard.isEmpty }
        await calm()
        clock.advance(2)
        try await until("it plays") { store.going == nil }
        XCTAssertEqual(heard, [nil, "c1"])
    }

    // MARK: Galleries

    func testAsWellGoesByWhatHangsNow() async throws {
        let store = try await makeFreshStore()
        script.state.media?.playlist?.selected = ["One", "Three, or four"]
        store.hang(asWell: "Two")
        XCTAssertEqual(store.hanging, ["One", "Two"])
        try await until("sent") { !script.calls("hang").isEmpty }
        XCTAssertEqual(script.calls("hang"), ["hang One|Three, or four|Two"])
    }

    func testTheFormerWallIsKeptAndForgotten() async throws {
        let store = try await makeFreshStore()
        store.hang(only: "Two")
        XCTAssertEqual(store.formerWall, ["One"])
        XCTAssertEqual(book.frames.first?.formerWall, ["One"])
        try await until("sent") { !store.isWaiting(.hang) }
        store.putFormerWallBack()
        XCTAssertEqual(store.hanging, ["One"])
        XCTAssertNil(store.formerWall)
        try await until("sent") { script.calls("hang").count == 2 }
    }

    // MARK: Put back brings the piece back as well

    /// "Two" hangs instead of "One", and the frame has gone on from `key` to another piece.
    private func makeStoreAfterHang() async throws -> FrameStore {
        let store = try await makeFreshStore()
        store.pace = .none
        store.hang(only: "Two")
        try await until("hung") { !store.isWaiting(.hang) }
        script.state.media?.playlist?.selected = ["Two"]
        script.state.media?.current = FrameState.Current(key: "local:B/x.png", title: "X")
        try await nextState(store, after: 1)
        return store
    }

    private var hangsAndShows: [String] { script.log.filter { $0.hasPrefix("hang") || $0.hasPrefix("show") } }

    /// Put back, and then nothing but the galleries, without a word. `isAsked`: only the frame knows that the piece must not come.
    private func putsBackOnlyTheGalleries(_ store: FrameStore, _ hangs: [String], isAsked: Bool = true, line: UInt = #line) async throws {
        let shows = script.calls("show").count, states = script.calls("state").count
        store.putFormerWallBack()
        try await until("the galleries are back") { !store.isWaiting(.hang) }
        if isAsked { try await until("asked what hangs") { script.calls("state").count > states } }
        for _ in 0..<5 { await calm() }
        XCTAssertEqual(script.calls("hang"), hangs, line: line)
        XCTAssertEqual(script.calls("show").count, shows, line: line)
        XCTAssertNil(store.notice, line: line)
    }

    func testPutBackHangsTheGalleriesFirstAndThenThePiece() async throws {
        let store = try await makeStoreAfterHang()
        script.move = FrameState.Move(id: 7, key: key, title: "A")
        store.putFormerWallBack()
        XCTAssertNil(store.going, "Nothing is promised before the frame has been asked")
        try await until("the piece is on its way") { store.going?.step == .onItsWay }
        XCTAssertEqual(hangsAndShows, ["hang Two", "hang One", "show " + key])
        XCTAssertEqual(store.going?.key, key)
    }

    func testBehindADarkScreenOnlyTheGalleriesComeBack() async throws {
        let store = try await makeStoreAfterHang()
        script.state.media?.screenOn = false
        try await putsBackOnlyTheGalleries(store, ["hang Two", "hang One"])
    }

    func testThePieceThatStillHangsIsNotHungAgain() async throws {
        let store = try await makeStoreAfterHang()
        script.state.media?.current = FrameState.Current(key: key, title: "A")
        try await putsBackOnlyTheGalleries(store, ["hang Two", "hang One"])
    }

    func testAfterNextThePieceStaysAway() async throws {
        let store = try await makeStoreAfterHang()
        store.next()
        try await until("sent") { store.going == nil }
        try await putsBackOnlyTheGalleries(store, ["hang Two", "hang One"], isAsked: false)
    }

    func testAfterPreviousThePieceStaysAway() async throws {
        let store = try await makeStoreAfterHang()
        store.previous()
        try await until("sent") { store.going == nil }
        try await putsBackOnlyTheGalleries(store, ["hang Two", "hang One"], isAsked: false)
    }

    func testAfterAnotherHangThePieceStaysAway() async throws {
        let store = try await makeStoreAfterHang()
        script.errors["hang"] = [.refused(status: 200, message: "No")]
        store.hang(only: "Three")
        try await until("refused") { store.notice != nil }
        store.notice = nil
        try await putsBackOnlyTheGalleries(store, ["hang Two", "hang Three", "hang One"], isAsked: false)
    }

    /// Somebody has tapped Next on another phone, or on the frame itself.
    func testAfterAWishFromElsewhereThePieceStaysAway() async throws {
        let store = try await makeStoreAfterHang()
        script.state.media?.move = FrameState.Move(id: 9, key: "local:B/y.png", state: .up)
        try await putsBackOnlyTheGalleries(store, ["hang Two", "hang One"])
    }

    func testAPieceThatDoesNotComeBackIsNotWorthAWord() async throws {
        let store = try await makeStoreAfterHang()
        script.errors["show"] = [.refused(status: 200, message: "No")]
        store.putFormerWallBack()
        try await until("asked for") { !script.calls("show").isEmpty }
        try await until("given up") { store.going == nil }
        XCTAssertNil(store.notice)
        XCTAssertNil(store.formerWall)
        XCTAssertEqual(store.hanging, ["One"], "The galleries are back all the same")
    }

    func testARefusedHangKeepsTheFormerWall() async throws {
        let store = try await makeFreshStore()
        script.errors["hang"] = [.refused(status: 200, message: "No")]
        store.hang(only: "Two")
        try await until("refused") { store.notice != nil }
        XCTAssertNil(store.formerWall)
        XCTAssertEqual(store.hanging, ["One"])
    }

    // MARK: The screen's switch

    /// It can only be turned over. The answer got lost, the frame did it: a second one would undo it.
    func testTheSwitchIsNotTurnedTwice() async throws {
        let store = try await makeFreshStore()
        script.errors["control"] = [.noAnswer]
        store.setScreen(false)
        try await until("lost") { store.notice?.act != nil }
        script.state.media?.screenOn = false
        store.notice?.act?()
        try await until("asked again") {
            store.link == .fresh && !store.isWaiting(.screen) && store.state?.media?.screenOn == false
        }
        XCTAssertEqual(script.calls("control").count, 1)
    }

    func testOffAndOnAgainIsTurnedTwice() async throws {
        let store = try await makeFreshStore()
        store.setScreen(false)
        try await until("off") { script.calls("control").count == 1 && !store.isWaiting(.screen) }
        store.setScreen(true)
        try await until("on") { script.calls("control").count == 2 }
    }

    func testANewerFrameIsToldWhatToBe() async throws {
        script.state = makeState(["screen"])
        let store = try await makeFreshStore()
        store.setScreen(false)
        try await until("sent") { script.calls("control").count == 1 }
        XCTAssertTrue(script.calls("control")[0].contains("screen(on: false)"))
    }

    // MARK: Asking

    func testThePaceNoneAsksNothing() async throws {
        let store = makeStore()
        store.pace = .none
        store.start()
        for _ in 0..<5 {
            clock.advance(60)
            await calm()
        }
        XCTAssertEqual(script.log, [])
    }

    func testOnlyOneStateAtATime() async throws {
        let store = makeStore()
        script.held = ["state"]
        store.start()
        try await until("asked") { script.calls("state").count == 1 }
        store.tryAgain()
        store.pace = .screen
        let reading = Task { try await store.api() }
        await calm()
        script.release("state")
        _ = try await reading.value
        XCTAssertEqual(script.mostStatesAtOnce, 1)
    }

    func testAPullEndsAlsoWhenTheFrameIsSilent() async throws {
        let store = try await makeFreshStore()
        script.dead = ["eo2.local"]
        script.errors["collection"] = [.noAnswer]
        await store.refreshLists(now: true)
        XCTAssertEqual(store.notice?.text, "Can’t reach the frame.")
        XCTAssertEqual(store.pieces.count, 2)
    }

    func testYoungListsAreNotAskedForAgain() async throws {
        let store = try await makeFreshStore()
        await store.refreshLists()
        XCTAssertEqual(script.calls("library").count, 1)
        clock.advance(61)
        await store.refreshLists()
        XCTAssertEqual(script.calls("library").count, 2)
    }

    func testAStartingFrame() async throws {
        script.state = FrameState(app: FrameState.App(version: "9.9", name: "Hall", starting: true, phase: "scenes"),
                                  media: FrameState.Media(screenOn: true))
        let store = makeStore()
        store.start()
        try await until("starting") { store.link == .starting(phase: "scenes") }
        XCTAssertNil(store.hanging)
        script.state = makeState()
        try await nextState(store, after: 3)
        XCTAssertEqual(store.link, .fresh)
    }

    func testWhatIsKeptIsThereAtOnce() async throws {
        let store = try await makeFreshStore()
        store.stop()
        let second = FrameStore(record: store.record, pin: nil, kept: Kept(frame: store.record.id, in: caches),
                                makeAPI: { [script] in ScriptedAPI(script, $0, $1) }, book: book, keepPIN: { _, _ in })
        XCTAssertEqual(second.pieces.count, 2)
        XCTAssertEqual(second.albums, ["A"])
        XCTAssertEqual(second.state?.media?.current?.key, key)
        XCTAssertEqual(second.link, .asking)
    }

    // MARK: Two addresses, and which frame it is

    func testEitherAddressWillDo() async throws {
        let home = "eo2.local", away = "10.0.0.9"
        for (dead, alive) in [(home, away), (away, home)] {
            script.dead = [dead]
            let store = makeStore(away: FrameAddress(host: away))
            var isTold = false
            store.onAddress = { isTold = true }
            store.start()
            try await until("fresh") { store.link == .fresh }
            XCTAssertEqual(store.address?.host, alive)
            XCTAssertEqual(book.frames.first?.lastAddress?.host, alive)
            XCTAssertTrue(isTold)
            store.stop()
        }
    }

    func testAStrangerGetsNoPINUntilSomebodyTypesIt() async throws {
        script.pin = "1234"
        script.state = makeState(pinSet: true)
        script.state.app?.name = "Kitchen"
        let store = makeStore(pin: "1234")
        store.start()
        try await until("the PIN is asked for") { store.link == .pinNeeded }
        XCTAssertEqual(script.pinsAt, [:])
        XCTAssertEqual(book.frames.first?.name, "Hall")

        var isAsked = false
        store.onPINNeeded = { isAsked = true }
        store.setHeart(true, key)
        XCTAssertTrue(isAsked)
        do {
            try await store.unlock("9999")
            XCTFail("That was the wrong one")
        } catch {
            XCTAssertEqual(error as? FrameError, .pinNeeded)
        }
        try await store.unlock("1234")
        XCTAssertEqual(store.link, .fresh)
        XCTAssertEqual(book.frames.first?.name, "Kitchen")
        XCTAssertEqual(keptPINs, ["1234"])
        try await until("the tap is made up for") { script.calls("heart") == ["heart true"] }
    }

    func testAPINThatWasChangedIsForgottenAndAskedFor() async throws {
        script.pin = "1234"
        script.state = makeState(pinSet: true)
        let store = try await makeFreshStore(pin: "1234")
        script.pin = "5678"
        var isAsked = false
        store.onPINNeeded = { isAsked = true }
        store.setHeart(true, key)
        try await until("asked for") { isAsked }
        XCTAssertEqual(store.link, .pinNeeded)
        XCTAssertEqual(keptPINs, [nil])
        XCTAssertNotEqual(store.pieces[key]?.favourite, true)
    }

    func testANewNameReachesTheBook() async throws {
        script.state = makeState(id: "eo2-1a2b")
        let store = try await makeFreshStore()
        XCTAssertEqual(book.frames.first?.frameID, "eo2-1a2b")
        script.state.app?.name = "Kitchen"
        try await nextState(store, after: 5)
        XCTAssertEqual(store.record.name, "Kitchen")
        XCTAssertEqual(book.frames.first?.name, "Kitchen")
    }

    /// An id is only a word. It is believed when the frame has taken the PIN.
    func testAnIdIsKeptAfterThePIN() async throws {
        script.pin = "1234"
        script.state = makeState(id: "eo2-1a2b", pinSet: true)
        _ = try await makeFreshStore(pin: "1234")
        try await until("kept") { book.frames.first?.frameID == "eo2-1a2b" }
        XCTAssertFalse(script.calls("settings").isEmpty)
    }
}
