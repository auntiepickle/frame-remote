import XCTest
@testable import FrameRemote

/// A frame of which only the state and the dark hours matter.
@MainActor
private final class Sleeper: FrameAPI {
    var now = FrameState()
    /// What the next saves say instead of yes.
    var errors: [FrameError] = []
    var isSilent = false
    private(set) var saved: [[String]] = []

    func state() async throws -> FrameState {
        if isSilent { throw FrameError.noAnswer }
        return now
    }

    func save(settings: [String: JSONValue]) async throws -> FrameSettings {
        if isSilent { throw FrameError.noAnswer }
        if !errors.isEmpty { throw errors.removeFirst() }
        let new = FrameSettings(settings)
        saved.append(new.quietHours)
        now.config?.quietHours = new.quietHours
        return new
    }

    func collection(etag: String?) async throws -> Wanted<CollectionList> { throw FrameError.noAnswer }
    func library(etag: String?) async throws -> Wanted<Library> { throw FrameError.noAnswer }
    func filters() async throws -> Filters { throw FrameError.noAnswer }
    func noteStyles() async throws -> NoteStyles { throw FrameError.noAnswer }
    func settings() async throws -> FrameSettings { FrameSettings([:]) }
    func schedule() async throws -> Schedule { throw FrameError.noAnswer }
    func arcade() async throws -> Arcade { throw FrameError.noAnswer }
    func arcadeNow() async throws -> ArcadeNow { throw FrameError.noAnswer }
    func clip(of key: PieceKey, onWall: Bool) async throws -> ClipAnswer { throw FrameError.noAnswer }
    func picture(_ path: String, _ query: [(String, String)]) async throws -> Picture { throw FrameError.noAnswer }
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
    func putUp(note: String, style: String, effect: String, seconds: Int) async throws -> Answer { throw FrameError.noAnswer }
    func takeNoteDown() async throws -> Answer { throw FrameError.noAnswer }
    func dismissMusic() async throws { throw FrameError.noAnswer }
}

@MainActor
final class NightWorkTests: XCTestCase {
    private let suite = "NightWorkTests"
    private let caches = URL.temporaryDirectory.appending(path: "NightWorkTests-" + UUID().uuidString, directoryHint: .isDirectory)
    private let usual = ["* 23 * * *", "* 0-6 * * *"], late = ["* 1-6 * * *"]
    private var frame = Sleeper()
    private var night = NightWork()

    override func setUp() async throws {
        frame = Sleeper()
        frame.now = FrameState(app: FrameState.App(name: "Hall"), media: FrameState.Media(screenOn: true),
                               config: FrameState.Config(quietHours: []))
        night = NightWork(UserDefaults(suiteName: suite) ?? .standard)
    }

    override func tearDown() async throws {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: caches)
    }

    /// Its waits are so short that nobody has to wait for them.
    private func makeStore() async throws -> FrameStore {
        let record = FrameRecord(name: "Hall", home: FrameAddress(host: "eo2.local")), frame = self.frame
        let store = FrameStore(record: record, pin: nil, kept: Kept(frame: record.id, in: caches), makeAPI: { _, _ in frame },
                               book: FrameBook(UserDefaults(suiteName: suite) ?? .standard), keepPIN: { _, _ in },
                               pause: { _ in try await Task.sleep(for: .milliseconds(10)) })
        store.start()
        try await until("fresh") { store.link == .fresh }
        return store
    }

    private func until(_ what: String, _ isSo: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(5)
        while !isSo() {
            if ContinuousClock.now > end { return XCTFail("Never: " + what) }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    // MARK: On and off

    func testOnOffAndOnAgainKeepsTheHours() async throws {
        let store = try await makeStore()
        XCTAssertEqual(night.reading(store), .off)
        XCTAssertEqual(night.hours(store), .usual)
        XCTAssertTrue(night.turn(true, store))
        XCTAssertEqual(night.reading(store), .on(.usual), "At once")
        try await until("saved") { frame.saved == [usual] }

        let mine = NightHours(from: 60, to: 420, nights: .all)
        night.set(mine, store)
        try await until("the new hours") { frame.saved == [usual, late] }
        XCTAssertTrue(night.turn(false, store))
        XCTAssertEqual(night.reading(store), .off)
        XCTAssertEqual(night.hours(store), mine)
        try await until("off") { frame.saved.last == [] }

        // Also after another start of the app.
        XCTAssertEqual(NightWork(UserDefaults(suiteName: suite) ?? .standard).hours(store), mine)
        XCTAssertTrue(night.turn(true, store))
        try await until("on") { frame.saved.last == late }
    }

    func testOfManyTapsTheLastOneCounts() async throws {
        let store = try await makeStore()
        for hour in 1...5 { night.set(NightHours(from: hour * 60, to: 420), store) }
        XCTAssertEqual(night.hours(store).from, 300)
        try await until("the last") { frame.saved.last == ["* 5-6 * * *"] }
        XCTAssertLessThanOrEqual(frame.saved.count, 2)
    }

    /// Nothing is sent while a wheel is open, and a tap on the other time or on the same one closes it.
    func testAWheelIsSentWhenItIsClosed() async throws {
        let store = try await makeStore()
        XCTAssertTrue(night.turn(true, store))
        try await until("saved") { frame.saved == [usual] }
        night.choose(.from, store)
        XCTAssertEqual(night.choice, NightChoice(end: .from, minute: 23 * 60))
        night.turnWheel(.from, to: 60)
        XCTAssertEqual(night.hours(store), .usual)
        night.choose(.to, store)
        // The first wheel still turns while it goes.
        night.turnWheel(.from, to: 120)
        XCTAssertEqual(night.choice, NightChoice(end: .to, minute: 7 * 60))
        XCTAssertEqual(night.hours(store).from, 60)
        night.choose(.to, store)
        XCTAssertNil(night.choice)
        try await until("the new hours") { frame.saved.last == late }
    }

    func testOffWhileAWheelIsOpenKeepsWhatItSays() async throws {
        let store = try await makeStore()
        XCTAssertTrue(night.turn(true, store))
        try await until("saved") { frame.saved == [usual] }
        night.choose(.from, store)
        night.turnWheel(.from, to: 60)
        XCTAssertTrue(night.turn(false, store))
        XCTAssertNil(night.choice)
        XCTAssertEqual(night.hours(store), NightHours(from: 60, to: 420))
        try await until("off") { frame.saved.last == [] }
    }

    func testAnotherPhonesHoursComeThrough() async throws {
        let store = try await makeStore()
        XCTAssertTrue(night.turn(true, store))
        try await until("saved") { frame.saved.count == 1 }
        frame.now.config?.quietHours = late
        try await until("theirs") { night.rules(store) == late }
    }

    func testTheSameTimesAreNoNight() async throws {
        let store = try await makeStore()
        night.set(NightHours(from: 60, to: 60), store)
        XCTAssertNotNil(store.notice)
        XCTAssertEqual(night.reading(store), .off)
    }

    // MARK: What fails

    func testWhatFailsIsTakenBackAndSaid() async throws {
        let store = try await makeStore()
        frame.errors = [.busy]
        XCTAssertTrue(night.turn(true, store))
        try await until("said") { store.notice != nil }
        XCTAssertEqual(night.reading(store), .off)
        XCTAssertEqual(store.notice?.text, "“Off at night” wasn’t sent. The frame is busy.")
        XCTAssertEqual(store.notice?.button, "Try again")
        store.notice?.act?()
        try await until("saved") { frame.saved == [usual] }
        XCTAssertNil(store.notice)
        XCTAssertEqual(night.reading(store), .on(.usual))
    }

    func testASilentFrameGetsNothing() async throws {
        let store = try await makeStore()
        frame.isSilent = true
        try await until("silent") { store.link.isLost }
        XCTAssertFalse(night.turn(true, store), "The switch goes back")
        XCTAssertEqual(night.reading(store), .off)
        XCTAssertEqual(store.notice?.text, "“Off at night” wasn’t sent. Can’t reach the frame.")
        frame.isSilent = false
        store.notice?.act?()
        try await until("saved") { frame.saved == [usual] }
    }

    func testAfterThePIN() async throws {
        let store = try await makeStore()
        var asked = 0
        store.onPINNeeded = { asked += 1 }
        frame.errors = [.pinNeeded]
        XCTAssertTrue(night.turn(true, store))
        try await until("asked for") { asked == 1 }
        XCTAssertEqual(night.reading(store), .off)
        XCTAssertNil(store.notice)
        try await until("fresh") { store.link == .fresh }
        night.goOn(store)
        try await until("saved") { frame.saved == [usual] }
        night.goOn(store)
        XCTAssertEqual(night.reading(store), .on(.usual), "Only once")
    }

    // MARK: The screen

    /// One hour that is over, and one that is now.
    private func hours(around date: Date, isNow: Bool) -> [String] {
        let hour = Calendar.current.component(.hour, from: date)
        return ["* \(isNow ? "\(hour),\((hour + 1) % 24)" : "\((hour + 12) % 24)") * * *"]
    }

    func testWhatWouldTurnTheScreenOnIsAskedFirst() async throws {
        frame.now.media?.screenOn = false
        let store = try await makeStore()
        let light = hours(around: Date(), isNow: false)
        guard case .on(let wanted) = NightHours.read(light) else { return XCTFail("Not a night") }
        night.set(wanted, store)
        XCTAssertEqual(night.question, light)
        XCTAssertEqual(night.reading(store), .off)
        XCTAssertEqual(frame.saved, [])
        night.question = nil
        night.agree(light, store)
        try await until("saved") { frame.saved == [light] }
    }

    func testOffWhileItIsDark() async throws {
        frame.now.media?.screenOn = false
        frame.now.config?.quietHours = hours(around: Date(), isNow: true)
        let store = try await makeStore()
        XCTAssertTrue(night.turn(false, store))
        try await until("said") { store.notice?.button == "Turn on" }
        XCTAssertEqual(frame.saved, [[]])
    }

    func testWhatTheFrameDoesWithItsScreen() {
        let date = Date(), dark = hours(around: date, isNow: true), light = hours(around: date, isNow: false)
        func wakes(_ old: [String], _ new: [String]) -> Bool { NightWork.wakes(old, new, FrameState.Config(timezone: ""), at: date) }
        XCTAssertTrue(wakes([], light), "The first rules of all")
        XCTAssertTrue(wakes(dark, light), "The dark time is over")
        XCTAssertFalse(wakes(light, light), "Somebody has turned it off, and it stays so")
        XCTAssertFalse(wakes(light, dark))
        XCTAssertFalse(wakes([], dark))
        XCTAssertFalse(wakes(dark, []), "Without rules it does nothing at all")
    }
}
