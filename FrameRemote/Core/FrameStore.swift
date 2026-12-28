import Foundation
import Observation

enum LinkState: Equatable {
    case asking, fresh, silent(since: Date), starting(phase: String?), pinNeeded, networkRefused, unknownName

    /// The frame does not answer here.
    var isLost: Bool {
        switch self {
        case .silent, .networkRefused, .unknownName: return true
        case .asking, .fresh, .starting, .pinNeeded: return false
        }
    }
}

/// What is on its way to the wall. Hanging a gallery makes no move, and an answer without `move` is done.
struct Going: Equatable {
    enum Step: Equatable {
        case asking, onItsWay, gettingReady(progress: Double?, remaining: Int?, soFar: Int), noAnswer, failed(String)
    }
    var key: PieceKey?
    var title: String?
    var step: Step
}

/// One line at the foot of the screen, with at most one button.
struct Notice: Identifiable {
    let id = UUID()
    var text: String
    var isError = false
    var button: String? = nil
    var seconds: Double = 6
    var act: (@MainActor () -> Void)? = nil
}

/// One frame, as the screens see it: the kept lists and the newest /state, and laid over both what was changed here and is not
/// confirmed yet. A function without "async" returns at once, shows its change at once, and reports a failure by `notice`; what a
/// success is worth saying, the screen says. While `link` is `.silent` it changes nothing and sends nothing, and `notice` says so.
@MainActor @Observable
final class FrameStore {
    typealias MakeAPI = (FrameAddress, String?) -> any FrameAPI

    enum Pace { case wall, screen, none }

    private(set) var record: FrameRecord
    private(set) var link = LinkState.asking
    /// The one that answers.
    private(set) var address: FrameAddress?
    private(set) var roundTrip: Duration?
    private(set) var state: FrameState?
    /// When it was asked for; long ago when it comes from memory.
    private(set) var stateAt: Date?
    private(set) var groups: [GalleryGroup] = []
    private(set) var pieces: [PieceKey: Piece] = [:]
    private(set) var albums: [String] = []
    private(set) var listsAt: Date?
    private(set) var going: Going?
    var notice: Notice?
    private var changes = Changes()

    // For the AppModel.
    /// Uploads have to go elsewhere.
    @ObservationIgnored var onAddress: (() -> Void)?
    @ObservationIgnored var onFresh: (() -> Void)?
    /// Each new /state as the frame sent it, and when it was asked for. Before any screen sees it.
    @ObservationIgnored var onState: ((FrameState, Date) -> Void)?
    /// Something is about to be sent: whoever uses the link quietly makes way.
    @ObservationIgnored var onSending: (() -> Void)?
    /// The same, for the clips of the tiles in sight.
    @ObservationIgnored var dropsClips: (() -> Void)?
    /// A tap needs the PIN. It is made up for after `unlock`.
    @ObservationIgnored var onPINNeeded: (() -> Void)?

    @ObservationIgnored private var pin: String?
    @ObservationIgnored private let kept: Kept
    @ObservationIgnored private let makeAPI: MakeAPI
    @ObservationIgnored private let book: FrameBook
    @ObservationIgnored private let keepPIN: (String?, UUID) -> Void
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private let pause: @MainActor (Duration) async throws -> Void

    /// What the frame said, without the changes.
    @ObservationIgnored private var said = Changes.Seen()
    @ObservationIgnored private var tags: [String: String] = [:]

    @ObservationIgnored private var paceNow = Pace.wall
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var leftAt: Date?
    @ObservationIgnored private var pulse: Task<Void, Never>?
    @ObservationIgnored private var asking: Task<FrameState, any Error>?
    @ObservationIgnored private var askedAt: Date?
    @ObservationIgnored private var seenAt: Date?
    @ObservationIgnored private var stateKeptAt: Date?
    /// When bytes of a long answer came the last time.
    @ObservationIgnored private var aliveAt: Date?
    /// Answers that failed to come, one after the other.
    @ObservationIgnored private var misses = 0
    /// Both addresses are asked again, and until one has answered the PIN goes nowhere.
    @ObservationIgnored private var mustChoose = true
    /// What answers at `address` is this frame, as far as its words go.
    @ObservationIgnored private var isProven = false
    /// Counted up with every other network: an answer from the one before says nothing of this one.
    @ObservationIgnored private var network = 0
    @ObservationIgnored private var isCheckingPIN = false
    @ObservationIgnored private var hasOfferedAway = false
    @ObservationIgnored private var afterUnlock: Act?

    @ObservationIgnored private var listing: Task<FrameError?, Never>?
    @ObservationIgnored private var listsLater: Task<Void, Never>?

    @ObservationIgnored private var waits: [Lane: [Job]] = [:]
    @ObservationIgnored private var busy: Set<Lane> = []
    @ObservationIgnored private var followed: Follow?
    @ObservationIgnored private var arcade: Task<Void, Never>?
    /// A frame without "screen" switches to and fro, and does it only after it has answered.
    @ObservationIgnored private var switched: (isOn: Bool, at: Date)?
    /// Counted up with everything that is asked for here and changes what hangs, but not with Put back for the galleries.
    @ObservationIgnored private var wishes = 0
    @ObservationIgnored private var hung: Hung?
    @ObservationIgnored private var hangAnsweredAt: Date?

    private typealias Act = @MainActor () -> Void

    /// The last four are there for the tests.
    init(record: FrameRecord, pin: String?, kept: Kept, makeAPI: @escaping MakeAPI, book: FrameBook = FrameBook(),
         keepPIN: @escaping (String?, UUID) -> Void = FrameStore.keepPIN, clock: @escaping () -> Date = { Date() },
         pause: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.record = record
        self.pin = pin
        self.kept = kept
        self.makeAPI = makeAPI
        self.book = book
        self.keepPIN = keepPIN
        self.clock = clock
        self.pause = pause
        if let old = kept.read(FrameState.self, Names.state) {
            said.state = old.value
            stateAt = old.at
            seenAt = old.at
        }
        if let old = kept.read(CollectionList.self, Names.collection) {
            said.groups = old.value.groups
            tags[Names.collection] = old.etag
        }
        if let old = kept.read(Library.self, Names.library) {
            take(old.value)
            tags[Names.library] = old.etag
            listsAt = old.at
        }
        state = said.state
        groups = said.groups
        pieces = said.pieces
    }

    nonisolated static func keepPIN(_ pin: String?, _ frame: UUID) {
        if let pin { Keychain.save(pin, for: frame) } else { Keychain.remove(for: frame) }
    }

    /// Of the kept files.
    private enum Names {
        static let state = "state", collection = "collection", library = "library"
    }

    // MARK: What the screens read

    var can: Set<String> { Set(state?.app?.can ?? []) }
    /// Gallery names; [] = everything; nil: not known, as from a frame that is starting.
    var hanging: [String]? { state?.media?.playlist?.selected }
    var formerWall: [String]? { record.formerWall }
    var games: [Piece] { sorted { $0.isGame && FrameStore.isListed($0) } }
    var storage: [Piece] { sorted { $0.hidden == true && $0.twinOf == nil && $0.layoutOf == nil } }

    /// Only as long as the frame says so: what the screen was like the last time says nothing.
    var isScreenOff: Bool { link != .asking && !link.isLost && state?.media?.screenOn == false }

    func gallery(_ name: String) -> Gallery? {
        for group in groups {
            if let gallery = group.galleries.first(where: { $0.name == name }) { return gallery }
        }
        return nil
    }

    func pieces(of gallery: Gallery) -> [Piece] {
        (gallery.keys ?? []).compactMap { pieces[$0] }.filter { FrameStore.isListed($0) }
    }

    func isWaiting(_ mark: Mark) -> Bool { changes.isWaiting(mark) }

    /// Something that was tapped is on its way.
    var isSending: Bool { !busy.isEmpty }

    private static func isListed(_ piece: Piece) -> Bool {
        piece.hidden != true && piece.twinOf == nil && piece.layoutOf == nil && piece.needsConfirm != true
    }

    private func sorted(_ isWanted: (Piece) -> Bool) -> [Piece] {
        pieces.values.filter(isWanted).sorted { one, other in
            let order = (one.title ?? one.name ?? "").localizedStandardCompare(other.title ?? other.name ?? "")
            return order == .orderedSame ? one.key < other.key : order == .orderedAscending
        }
    }

    // MARK: Asking for the state

    /// Set by the screen in front.
    var pace: Pace {
        get { paceNow }
        set {
            guard newValue != paceNow else { return }
            paceNow = newValue
            guard let wait = nextPause else {
                pulse?.cancel()
                return
            }
            let since = askedAt.map { clock().timeIntervalSince($0) } ?? .infinity
            hurry(after: since < wait ? wait - since : 0)
        }
    }

    /// The app comes to the front.
    func start() {
        isRunning = true
        if let leftAt, clock().timeIntervalSince(leftAt) > 60 { doubtAddress() }
        leftAt = nil
        if nextPause != nil { hurry() }
    }

    /// And leaves it.
    func stop() {
        guard isRunning else { return }
        isRunning = false
        leftAt = clock()
        pulse?.cancel()
        listsLater?.cancel()
        if let state = said.state { kept.write(state.forKeeping, etag: nil, Names.state) }
    }

    /// The phone is in another network, or in one again.
    func networkChanged() {
        network += 1
        doubtAddress()
        if nextPause != nil { hurry() }
    }

    func tryAgain() {
        mustChoose = true
        hurry()
    }

    private func doubtAddress() {
        mustChoose = true
        isProven = false
    }

    /// In seconds, from an answer to the next question. nil: none.
    private var nextPause: Double? {
        if paceNow == .none, followed == nil { return nil }
        if misses > 0 { return misses <= 3 ? [5, 10, 20][misses - 1] : 30 }
        switch link {
        case .starting: return 3
        case .networkRefused, .unknownName: return 10
        default: break
        }
        if followed != nil { return 1.5 }
        return paceNow == .wall ? 5 : 15
    }

    /// Begins the row of questions anew. One that is under way goes on and counts as the first.
    private func hurry(after seconds: Double = 0) {
        pulse?.cancel()
        guard isRunning else { return }
        pulse = Task { [weak self] in
            var wait: Double? = seconds
            while let seconds = wait {
                guard let self else { return }
                if seconds > 0 {
                    do { try await self.pause(.seconds(seconds)) } catch { return }
                }
                if Task.isCancelled { return }
                _ = try? await self.ask()
                if Task.isCancelled { return }
                wait = self.nextPause
            }
        }
    }

    /// Only one /state is ever under way: whoever comes meanwhile gets its answer.
    private func ask() async throws -> FrameState {
        if let asking { return try await asking.value }
        let task: Task<FrameState, any Error> = Task {
            defer { self.asking = nil }
            return try await self.askOnce()
        }
        asking = task
        return try await task.value
    }

    /// Asked for from now on, not before.
    private func stateNow() async throws -> FrameState {
        if let asking { _ = try? await asking.value }
        return try await ask()
    }

    private func askOnce() async throws -> FrameState {
        while true {
            let network = self.network
            let began = clock()
            askedAt = began
            let result: Result<(FrameAddress, FrameState), any Error>
            do { result = .success(try await find()) } catch { result = .failure(error) }
            guard network == self.network else { continue }
            switch result {
            case .success(let (address, state)):
                took(state, at: address, askedAt: began)
                return state
            case .failure(let error):
                missed(error)
                throw error
            }
        }
    }

    private func find() async throws -> (FrameAddress, FrameState) {
        if let address, !mustChoose {
            let state = try await makeAPI(address, nil).state()
            // One that has been a stranger before is no surprise.
            if !isProven || LinkChooser.isSame(state, as: record) { return (address, state) }
        }
        var apis = [record.home: makeAPI(record.home, nil)]
        if let away = record.away { apis[away] = makeAPI(away, nil) }
        let all = apis
        return try await LinkChooser.choose(record, last: record.lastAddress) { address in
            guard let api = all[address] else { throw FrameError.noAnswer }
            return try await api.state()
        }
    }

    private func took(_ state: FrameState, at address: FrameAddress, askedAt: Date) {
        misses = 0
        mustChoose = false
        seenAt = clock()
        roundTrip = .seconds(clock().timeIntervalSince(askedAt))
        self.address = address
        said.state = state
        onState?(state, askedAt)
        stateAt = askedAt
        changes.settle(.state, askedAt: askedAt, seen: said)
        lay()
        if stateKeptAt.map({ clock().timeIntervalSince($0) >= 30 }) ?? true {
            stateKeptAt = clock()
            kept.write(state.forKeeping, etag: nil, Names.state)
        }

        renewRecord(state)
        isProven = LinkChooser.isSame(state, as: record)
        if isProven, record.lastAddress != address {
            var new = record
            new.lastAddress = address
            keep(new)
            onAddress?()
        }
        followMove(state, askedAt: askedAt)
        updateLink(state)
    }

    private func updateLink(_ state: FrameState) {
        let wasFresh = link == .fresh
        if state.app?.starting == true {
            link = .starting(phase: state.app?.phase)
        } else if state.app?.pinSet == true, pin == nil || !isProven {
            link = .pinNeeded
        } else {
            link = .fresh
        }
        guard link == .fresh, !wasFresh else { return }
        onFresh?()
        if listsAt == nil { Task { await refreshLists() } }
        if !hasOfferedAway, let away = record.away, address == record.home {
            hasOfferedAway = true
            Task { try? await accept(away) }
        }
    }

    private func missed(_ error: any Error) {
        switch error as? FrameError {
        case .starting(let phase)?:
            misses = 0
            link = .starting(phase: phase)
        case .busy?:
            break
        case .networkRefused?:
            doubtAddress()
            link = .networkRefused
        case .unknownName?:
            doubtAddress()
            link = .unknownName
        default:
            misses += 1
            if misses >= 2 { fallSilent() }
        }
    }

    /// Part of a long answer has come. On a slow link it takes all the room, and a short answer may be too late beside it: that is no
    /// silence.
    func heardBytes() { aliveAt = clock() }

    private var isAlive: Bool {
        guard let aliveAt else { return false }
        return (0..<10).contains(clock().timeIntervalSince(aliveAt))
    }

    private func fallSilent() {
        if isAlive {
            misses = 1
            return
        }
        misses = max(misses, 2)
        doubtAddress()
        if case .silent = link { return }
        link = .silent(since: seenAt ?? clock())
        if followed != nil { going?.step = .noAnswer }
    }

    // MARK: Which frame it is

    /// The outbox knows the frame by this record, so a new name must not make it a stranger.
    private func renewRecord(_ state: FrameState) {
        guard let app = state.app, app.starting != true else { return }
        var new = record
        let name = FrameStore.name(app)
        if let known = record.frameID {
            if app.id == known { new.name = name }
        } else if app.pinSet != true {
            // Nothing can be asked that only this frame would answer. One that had a PIN has to keep its name at least.
            if pin == nil || name == record.name {
                new.name = name
                new.frameID = app.id
            }
        } else if app.id != nil, pin != nil, name == record.name, !isCheckingPIN {
            isCheckingPIN = true
            Task {
                // Only a frame that takes the PIN is believed its id.
                if (try? await withAPI({ try await $0.settings() })) != nil { believe(app) }
                isCheckingPIN = false
            }
        }
        if new != record { keep(new) }
    }

    private func believe(_ app: FrameState.App) {
        var new = record
        new.name = FrameStore.name(app)
        if let id = app.id { new.frameID = id }
        if new != record { keep(new) }
    }

    private static func name(_ app: FrameState.App) -> String {
        guard let name = app.name, !name.isEmpty else { return FrameRecord.unnamed }
        return name
    }

    private func keep(_ new: FrameRecord) {
        record = new
        var frames = book.frames
        guard let index = frames.firstIndex(where: { $0.id == new.id }) else { return }
        frames[index] = new
        book.frames = frames
    }

    /// Throws `.pinNeeded` when it is wrong.
    func unlock(_ typed: String) async throws {
        if address == nil || mustChoose { _ = try await ask() }
        guard let address else { throw FrameError.noAnswer }
        _ = try await makeAPI(address, typed).settings()
        pin = typed
        keepPIN(typed, record.id)
        guard let state = said.state, let app = state.app else { return }
        believe(app)
        // The one who typed it has said that this is the frame.
        isProven = LinkChooser.isSame(state, as: record)
        if isProven, record.lastAddress != address {
            var new = record
            new.lastAddress = address
            keep(new)
            onAddress?()
        }
        updateLink(state)
        let act = afterUnlock
        afterUnlock = nil
        act?()
    }

    /// It was changed on the frame. A stranger has not seen it, and so has not refused it.
    private func losePIN() {
        if pin != nil, isProven {
            pin = nil
            keepPIN(nil, record.id)
        }
        link = .pinNeeded
    }

    /// The pictures are asked for without the store, and the frame wants the PIN for them.
    func picturesNeedPIN() { losePIN() }

    /// For the reads of one screen.
    func api() async throws -> any FrameAPI {
        if address == nil || mustChoose { _ = try await ask() }
        guard let address else { throw FrameError.noAnswer }
        return makeAPI(address, isProven ? pin : nil)
    }

    private func withAPI<T>(_ work: (any FrameAPI) async throws -> T) async throws -> T {
        let api = try await self.api()
        do {
            return try await work(api)
        } catch FrameError.pinNeeded {
            losePIN()
            throw FrameError.pinNeeded
        }
    }

    func save(settings: [String: JSONValue]) async throws -> FrameSettings {
        onSending?()
        dropsClips?()
        let new = try await withAPI { try await $0.save(settings: settings) }
        hurry(after: 0.5)
        return new
    }

    /// The address is kept also when this throws; the frame is then told of it the next time that it answers at home.
    func setAway(_ address: FrameAddress?) async throws {
        var new = record
        new.away = address
        keep(new)
        hasOfferedAway = false
        guard let address else { return }
        try await accept(address)
        hasOfferedAway = true
    }

    /// An older frame refuses a number that it does not know as its own. The list goes back whole.
    private func accept(_ address: FrameAddress) async throws {
        try await withAPI { api in
            if can.contains("anyhost") { return }
            let hosts = try await api.settings().extraHosts
            if hosts.contains(address.host) { return }
            let list = (hosts + [address.host]).map { JSONValue.string($0) }
            _ = try await api.save(settings: ["web": .object(["extraHosts": .array(list)])])
        }
    }

    // MARK: The lists

    /// Asks only if they are older than 60 s; `now`: always, and returns when it is done. What then fails, `notice` says.
    func refreshLists(now isWanted: Bool = false) async {
        if !isWanted {
            if let listsAt, clock().timeIntervalSince(listsAt) < 60 { return }
            if case .silent = link { return }
            if let listing {
                _ = await listing.value
                return
            }
        }
        let error = await readLists()
        if isWanted, let error { tell(error) }
    }

    /// For `FrameSync`: from now on, not before; and what fails is thrown, and not said.
    func readState() async throws { _ = try await stateNow() }

    func readListsNow() async throws {
        if let error = await readLists() { throw error }
        // Without the PIN only half of them comes, and that is no failure of the link.
        if link == .pinNeeded { throw FrameError.pinNeeded }
    }

    /// Why something could not be read that somebody has asked for.
    func tell(_ error: FrameError) {
        switch error {
        case .pinNeeded: onPINNeeded?()
        case .refused(_, let message) where !message.isEmpty: say(message)
        default: say(Words.noAnswer)
        }
    }

    /// Begins after this call, also when others are being read.
    private func readLists() async -> FrameError? {
        while let listing { _ = await listing.value }
        let task = Task { () async -> FrameError? in
            defer { self.listing = nil }
            do {
                try await self.readBoth()
                return nil
            } catch {
                return error as? FrameError ?? .noAnswer
            }
        }
        listing = task
        return await task.value
    }

    private func readBoth() async throws {
        try await withAPI { api in
            var began = clock()
            if case .new(let list, let etag) = try await api.collection(etag: tags[Names.collection]) {
                said.groups = list.groups
                await write(list, etag, Names.collection)
            }
            changes.settle(.collection, askedAt: began, seen: said)
            lay()
            // Without the PIN there is no more to be had.
            if link == .pinNeeded { return }
            began = clock()
            if case .new(let list, let etag) = try await api.library(etag: tags[Names.library]) {
                take(list)
                await write(list, etag, Names.library)
            }
            changes.settle(.library, askedAt: began, seen: said)
            lay()
            listsAt = began
        }
    }

    private func take(_ library: Library) {
        said.pieces = Dictionary(library.pieces.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        albums = library.albums
    }

    /// Not here: a library of some thousand pieces takes its time.
    private func write<T: Encodable & Sendable>(_ list: T, _ etag: String?, _ name: String) async {
        tags[name] = etag
        let kept = self.kept
        await Task.detached { kept.write(list, etag: etag, name) }.value
    }

    private func readListsSoon() {
        listsLater?.cancel()
        listsLater = Task { [weak self] in
            guard let self, (try? await self.pause(.seconds(3))) != nil, !Task.isCancelled else { return }
            _ = await self.readLists()
        }
    }

    private func lay() {
        let seen = changes.over(said)
        state = seen.state
        if pieces != seen.pieces { pieces = seen.pieces }
        if groups != seen.groups { groups = seen.groups }
    }

    // MARK: What a change is

    private enum Words {
        static let noAnswer = "Can’t reach the frame."
        static let refused = "The frame did not do it."
        static let tryAgain = "Try again"
    }

    /// What goes one after the other. To the wall everything goes that was tapped; else only the last one of those that wait.
    private enum Lane: Hashable {
        case wall, of(Mark)

        init(_ mark: Mark?) {
            switch mark {
            case nil: self = .wall
            case .less(let key)?: self = .of(.heart(key))       // one choice with two buttons
            case .automatic?: self = .of(.brightness)           // and here as well
            case let mark?: self = .of(mark)
            }
        }
    }

    private struct Job {
        /// The word on its button.
        let name: String
        let mark: Mark?
        let change: UUID?
        /// nil: there was nothing to be sent.
        let send: @MainActor (any FrameAPI) async throws -> Answer?
        let done: @MainActor (Answer?) -> Void
        let undone: Act
        let refusal: String
        /// Something that nobody has tapped for. If it fails, nothing is said.
        let isQuiet: Bool
        /// The same tap once more, with the same `once`.
        let again: Act
    }

    /// `show` lays the change over what is seen, `undone` takes back what lies beside `changes`.
    private func change(_ name: String, _ mark: Mark?, refusal: String = Words.refused, isQuiet: Bool = false,
                        show: @escaping @MainActor () -> UUID?,
                        send: @escaping @MainActor (any FrameAPI) async throws -> Answer?,
                        done: @escaping @MainActor (Answer?) -> Void = { _ in }, undone: @escaping Act = {}) {
        let again: Act = { [weak self] in
            self?.change(name, mark, refusal: refusal, isQuiet: isQuiet, show: show, send: send, done: done, undone: undone)
        }
        guard isReachable(for: name, again) else { return }
        onSending?()
        dropsClips?()
        let lane = Lane(mark)
        if lane != .wall { drop(lane) }
        notice = nil
        let job = Job(name: name, mark: mark, change: show(), send: send, done: done, undone: undone, refusal: refusal,
                      isQuiet: isQuiet, again: again)
        lay()
        waits[lane, default: []].append(job)
        guard busy.insert(lane).inserted else { return }
        Task {
            while let next = waits[lane]?.first {
                waits[lane]?.removeFirst()
                if await !run(next) { drop(lane) }
            }
            waits[lane] = nil
            busy.remove(lane)
        }
    }

    private func isReachable(for name: String, _ again: @escaping Act) -> Bool {
        switch link {
        case .asking, .fresh, .starting:
            return true
        case .silent(let since):
            let time = since.formatted(date: .omitted, time: .shortened)
            say("“\(name)” wasn’t sent. \(Words.noAnswer) Last seen \(time).", Words.tryAgain, retry(again))
        case .pinNeeded:
            afterUnlock = again
            onPINNeeded?()
        case .networkRefused:
            say("“\(name)” wasn’t sent. Allow Local Network in Settings, so the app can find your frame.")
        case .unknownName:
            say("“\(name)” wasn’t sent. Your frame does not accept this address yet. Open the app once at home, then it works.")
        }
        return false
    }

    /// First it has to answer again, or `again` says that it does not.
    private func retry(_ again: @escaping Act) -> Act {
        { [weak self] in
            guard let self else { return }
            self.notice = nil
            self.mustChoose = true
            Task {
                _ = try? await self.stateNow()
                again()
            }
        }
    }

    /// Those that have not set out.
    private func drop(_ lane: Lane) {
        guard let jobs = waits[lane], !jobs.isEmpty else { return }
        waits[lane] = []
        for job in jobs.reversed() { takeBack(job) }
        lay()
    }

    private func takeBack(_ job: Job) {
        if let id = job.change { changes.takenBack(id) }
        job.undone()
    }

    /// Whether those behind it may set out.
    private func run(_ job: Job) async -> Bool {
        do {
            let answer = try await withAPI(job.send)
            if let id = job.change { changes.confirmed(id, at: clock()) }
            lay()
            job.done(answer)
            hurry(after: 0.5)
            if let mark = job.mark, mark.documents != [.state] { readListsSoon() }
            return true
        } catch {
            takeBack(job)
            lay()
            if job.isQuiet { return true }
            guard let error = error as? FrameError else { return false }
            return failed(job, error)
        }
    }

    private func failed(_ job: Job, _ error: FrameError) -> Bool {
        let lost = "“\(job.name)” wasn’t sent. "
        switch error {
        case .refused(_, let message):
            say(message.isEmpty ? job.refusal : message)
            return true
        case .pinNeeded:
            afterUnlock = job.again
            onPINNeeded?()
        case .busy:
            say(lost + "The frame is busy.", Words.tryAgain, job.again)
        case .starting(let phase):
            link = .starting(phase: phase)
            hurry(after: 3)
            say(lost + "The frame is starting.", Words.tryAgain, job.again)
        case .networkRefused, .unknownName:
            missed(error)
            _ = isReachable(for: job.name, job.again)
        case .noAnswer, .notAFrame, .unreadable:
            fallSilent()
            hurry(after: 5)
            say(lost + Words.noAnswer, Words.tryAgain, retry(job.again))
        }
        return false
    }

    private func say(_ text: String, _ button: String? = nil, _ act: Act? = nil) {
        notice = Notice(text: text, isError: true, button: button, act: act)
    }

    // MARK: To the wall

    func next() {
        let coming = knowsNext ? state?.media?.upNext : nil
        control(.next, "Next", key: coming?.key, title: coming?.title)
    }

    /// A second Next goes on from the piece that is coming. The frame counts from that one as soon as it gets it ready; until it has said
    /// so, nobody knows here what the second one brings.
    private var knowsNext: Bool {
        switch going?.step {
        case nil, .failed?: return true
        default: break
        }
        guard waits[.wall]?.isEmpty != false, let id = followed?.id, let move = said.state?.media?.move else { return false }
        return move.id == id && move.state == .building
    }

    func previous() {
        control(.previous, "Previous", key: nil, title: nil, refusal: "There is nothing before this one.")
    }

    private func control(_ action: ControlAction, _ name: String, key: PieceKey?, title: String?,
                         refusal: String = Words.refused) {
        let once = UUID().uuidString
        toWall(name, key: key, title: title, refusal: refusal, send: { try await $0.control(action, once: once) })
    }

    /// Turns the screen on first. nil: for as long as the piece has.
    func show(_ key: PieceKey, seconds: Int? = nil) {
        let once = UUID().uuidString
        toWall("Hang now", key: key, title: title(of: key), send: { [self] api in
            try await turnOn(api, once)
            return try await api.show(key, seconds: can.contains("showfor") ? seconds : nil)
        })
    }

    func putUpNote(_ text: String, style: String, effect: String, seconds: Int) {
        toWall("Hang now", .note, key: nil, title: nil, show: { [self] in
            add(.note, isIn: { $0.state?.pixel?.active == true }, apply: { seen in
                seen.state?.pixel = FrameState.Pixel(active: true, text: text, style: style, effect: effect,
                                                     remainingSeconds: seconds == 0 ? -1 : seconds)
            })
        }, send: { try await $0.putUp(note: text, style: style, effect: effect, seconds: seconds) })
    }

    func takeNoteDown() {
        toWall("Take down", .note, key: nil, title: nil, show: { [self] in
            add(.note, isIn: { $0.state?.pixel?.active != true }, apply: { $0.state?.pixel?.active = false })
        }, send: { try await $0.takeNoteDown() })
    }

    private func toWall(_ name: String, _ mark: Mark? = nil, key: PieceKey?, title: String?, refusal: String = Words.refused,
                        show: @escaping @MainActor () -> UUID? = { nil },
                        send: @escaping @MainActor (any FrameAPI) async throws -> Answer?) {
        change(name, mark, refusal: refusal, show: { [self] in
            begin(key, title)
            return show()
        }, send: send, done: { [self] in follow($0) }, undone: { [self] in endMove() })
    }

    /// Turns the screen on first, as `show` does.
    func play(_ cartridge: Cartridge, _ follow: @escaping @MainActor (ArcadeNow) -> Void) {
        guard let id = cartridge.cartridgeID else { return }
        let once = UUID().uuidString
        change("Play on frame", nil, show: { [self] in
            begin(nil, cartridge.title)
            return nil
        }, send: { [self] api in
            try await turnOn(api, once)
            do {
                watch(id, try await api.play(cartridge: id), follow)
            } catch let error as FrameError {
                // The ids are new after each start of the frame.
                guard case .refused(404, _) = error,
                      let new = try await api.arcade().cartridges.first(where: { other in
                          other.title == cartridge.title && other.system == cartridge.system
                      })?.cartridgeID, new != id else { throw error }
                watch(new, try await api.play(cartridge: new), follow)
            }
            return nil
        }, undone: { [self] in endMove() })
    }

    /// Asks every 2 s, for 10 minutes at most, until it plays or will not.
    private func watch(_ id: String, _ first: ArcadeNow, _ tell: @escaping @MainActor (ArcadeNow) -> Void) {
        followed = Follow(since: clock())
        going?.step = .onItsWay
        arcade?.cancel()
        arcade = Task { [weak self] in
            var now = first
            var failure: String?
            for _ in 0..<300 {
                tell(now)
                if now.playing == id { break }
                if let asked = now.asked {
                    if let other = asked.id, other != id { break }          // somebody has picked another one
                    if asked.state == "failed" { failure = asked.msg ?? "" }
                    if asked.state == "failed" || asked.state == "over" { break }
                }
                guard let self, (try? await self.pause(.seconds(2))) != nil, !Task.isCancelled else { return }
                if let next = try? await self.withAPI({ try await $0.arcadeNow() }) { now = next }
                if Task.isCancelled { return }
            }
            if let failure { self?.failMove(failure) } else { self?.endMove() }
            self?.hurry()
        }
    }

    // MARK: Following a move

    private struct Follow {
        /// nil: one that `watch` looks after, or `gone` is set.
        var id: Int? = nil
        /// Until this piece no longer hangs.
        var gone: PieceKey? = nil
        let since: Date
    }

    private func begin(_ key: PieceKey?, _ title: String?) {
        wishes += 1
        arcade?.cancel()
        followed = nil
        going = Going(key: key, title: title, step: .asking)
    }

    private func follow(_ answer: Answer?) {
        // The next one is under way already, and that is the one to wait for.
        if let waiting = waits[.wall], !waiting.isEmpty { return }
        guard let move = answer?.move else { return endMove() }
        follow(move)
    }

    private func follow(_ move: FrameState.Move) {
        followed = Follow(id: move.id, since: clock())
        going = Going(key: move.key ?? going?.key, title: move.title ?? going?.title, step: .onItsWay)
    }

    /// Taking a piece down makes no move: the frame goes on by itself.
    private func awaitEnd(of key: PieceKey) {
        guard said.state?.media?.current?.key == key else { return }
        begin(nil, nil)
        followed = Follow(gone: key, since: clock())
        going?.step = .onItsWay
    }

    private func endMove() {
        followed = nil
        going = nil
    }

    private func failMove(_ message: String) {
        followed = nil
        going?.step = .failed(message)
        let failed = going
        Task {
            try? await pause(.seconds(6))
            if going == failed { going = nil }
        }
    }

    private func followMove(_ state: FrameState, askedAt: Date) {
        let latest = state.media?.move
        if followed == nil, going == nil, let latest, let step = latest.state, [.asked, .waiting, .building].contains(step) {
            follow(latest)          // somebody else's, or one from before the app was opened
        }
        guard let awaited = followed, askedAt >= awaited.since || awaited.id == latest?.id else { return }
        let age = clock().timeIntervalSince(awaited.since)
        if let key = awaited.gone {
            if state.media?.current?.key != key || state.media?.rotationAssets == 0 || age > 120 { endMove() }
            return
        }
        guard let id = awaited.id else { return }
        // The ids only grow: a higher one is somebody else's, and has taken the place of ours.
        guard let move = latest, move.id >= id, age <= (move.state == .building ? 600 : 120) else { return endMove() }
        if move.id > id {
            followed?.id = move.id
            going = Going(key: move.key, title: move.title, step: .onItsWay)
        } else {
            if let key = move.key { going?.key = key }
            if let title = move.title { going?.title = title }
        }
        switch move.state {
        case .up?, .over?:
            endMove()
        case .failed?:
            failMove(move.error ?? "")
        case .building?:
            let build = state.progress?.items?.items.first { $0.id == "build" }
            going?.step = .gettingReady(progress: build?.progress, remaining: build?.remainingSeconds, soFar: Int(age))
        case .asked?, .waiting?, nil:
            going?.step = .onItsWay
        }
    }

    // MARK: A piece

    func setHeart(_ on: Bool, _ key: PieceKey) {
        change("More often", .heart(key), show: { [self] in
            add(.heart(key), key, on, \.favourite, \.favourite, over: (\.less, \.less))
        }, send: { try await $0.setHeart(on, key) })
    }

    func setLess(_ on: Bool, _ key: PieceKey) {
        change("Less often", .less(key), show: { [self] in
            add(.less(key), key, on, \.less, \.less, over: (\.favourite, \.favourite))
        }, send: { try await $0.setLess(on, key) })
    }

    func takeDown(_ key: PieceKey) {
        change("Take down", .takenDown(key), show: { [self] in addTakenDown(true, key) },
               send: { try await $0.setTakenDown(true, key) }, done: { [self] _ in awaitEnd(of: key) })
    }

    func putBack(_ key: PieceKey, onTheWall: Bool) {
        change("Put back", .takenDown(key), show: { [self] in
            if onTheWall { begin(key, title(of: key)) }
            return addTakenDown(false, key)
        }, send: { api in
            let answer = try await api.setTakenDown(false, key)
            return onTheWall ? try await api.show(key, seconds: nil) : answer
        }, done: { [self] in
            if onTheWall { follow($0) }
        }, undone: { [self] in
            if onTheWall { endMove() }
        })
    }

    func setHold(_ hold: Hold, _ key: PieceKey) {
        let new = hold == Hold() ? nil : hold
        change("Time on the wall", .hold(key), show: { [self] in
            add(.hold(key), isIn: { seen in
                if let current = seen.state?.media?.current, current.key == key, current.hold != new { return false }
                if let piece = seen.pieces[key], piece.hold != new { return false }
                return true
            }, apply: { seen in
                if seen.state?.media?.current?.key == key {
                    seen.state?.media?.current?.hold = new
                    seen.state?.media?.current?.holdText = nil
                }
                seen.pieces[key]?.hold = new
            })
        }, send: { try await $0.setHold(hold, key) })
    }

    /// Not offered for `isOneOfSeveral`.
    func delete(_ key: PieceKey) {
        change("Delete", .deleted(key), show: { [self] in
            add(.deleted(key), isIn: { seen in
                seen.pieces[key] == nil && !seen.groups.contains { $0.galleries.contains { $0.keys?.contains(key) == true } }
            }, apply: { seen in
                seen.pieces[key] = nil
                seen.changeGalleries { gallery in
                    gallery.keys?.removeAll { $0 == key }
                    gallery.covers?.removeAll { $0.key == key }
                }
            })
        }, send: { api in
            try await api.delete(key)
            return nil
        }, done: { [self] _ in awaitEnd(of: key) })
    }

    /// "" for a piece: the wall's again.
    func setFilter(_ id: String, for target: FilterTarget) {
        change("Filter", .filter(target), show: { [self] in
            add(.filter(target), isIn: { seen in
                guard let current = seen.state?.media?.current else { return true }
                let isOwn = current.filter?.scope == "piece"
                switch target {
                case .wall: return isOwn || current.filter?.id == id
                case .piece(let key):
                    if current.key != key { return true }
                    return id.isEmpty ? !isOwn : isOwn && current.filter?.id == id
                }
            }, apply: { seen in
                guard let current = seen.state?.media?.current else { return }
                switch target {
                case .wall where current.filter?.scope != "piece":
                    seen.state?.media?.current?.filter = FrameState.FilterNow(id: id, scope: "wall")
                case .piece(let key) where current.key == key:
                    seen.state?.media?.current?.filter = id.isEmpty ? nil : FrameState.FilterNow(id: id, scope: "piece")
                default: break
                }
            })
        }, send: { api in
            try await api.setFilter(id, for: target)
            return nil
        })
    }

    private func title(of key: PieceKey) -> String? {
        if let piece = pieces[key] { return piece.title ?? piece.name }
        return state?.media?.current?.key == key ? state?.media?.current?.title : nil
    }

    // MARK: The galleries

    func hang(only gallery: String) { hang("Hang", [gallery]) }

    func hangEverything() { hang("Hang everything", []) }

    func hang(asWell gallery: String) {
        hang("Hang as well", (hanging ?? []) + [gallery]) { now in
            // Everything hangs by now, this one too. Its name alone would take all the rest down.
            if now.isEmpty { throw FrameError.refused(status: 200, message: "Everything on the frame is on the wall.") }
            return now.contains(gallery) ? now : now + [gallery]
        }
    }

    func takeOff(_ gallery: String) {
        hang("Take off the wall", (hanging ?? []).filter { $0 != gallery }) { now in
            if now.isEmpty { throw FrameError.refused(status: 200, message: "Everything on the frame is on the wall.") }
            return now.filter { $0 != gallery }
        }
    }

    /// The piece that hung comes back as well, as long as nothing else has been asked for since.
    func putFormerWallBack() {
        guard let wall = record.formerWall else { return }
        hang("Put back", wall, isForgetting: true, piece: hung)
    }

    /// What hung when Hang was tapped. The frame goes on to another piece then.
    private struct Hung {
        let key: PieceKey
        let wishes: Int
        /// The newest that the frame had been asked for, from wherever. The ids only grow.
        let move: Int
    }

    /// nil: that is not known. After another Hang the state says it only from the next answer on.
    private var hangingNow: Hung? {
        guard link == .fresh, let stateAt, stateAt > hangAnsweredAt ?? .distantPast, let media = said.state?.media,
              let key = media.current?.key else { return nil }
        return Hung(key: key, wishes: wishes, move: max(followed?.id ?? 0, media.move?.id ?? 0))
    }

    /// The galleries are back in any case, so nothing is said if this fails.
    private func bringBack(_ piece: Hung) {
        guard link == .fresh, wishes == piece.wishes else { return }
        change("Put back", nil, isQuiet: true, show: { nil }, send: { [self] api in
            guard let media = try await stateNow().media, media.screenOn == true, media.current?.key != piece.key,
                  media.move?.id ?? 0 <= piece.move, wishes == piece.wishes, pieces[piece.key]?.hidden != true else { return nil }
            begin(piece.key, title(of: piece.key))
            return try await api.show(piece.key, seconds: nil)
        }, done: { [self] answer in
            if let answer { follow(answer) }
        }, undone: { [self] in
            if going?.key == piece.key { endMove() }
        })
    }

    /// `change` gets what hangs now: another phone may have changed it, so the list that is shown at once is only a guess.
    private func hang(_ name: String, _ wall: [String], isForgetting: Bool = false, piece: Hung? = nil,
                      change list: (@MainActor ([String]) throws -> [String])? = nil) {
        drop(Lane(.hang))
        let former = record.formerWall, formerPiece = hung, before = hanging
        change(name, .hang, show: { [self] in
            if isForgetting {
                setFormerWall(nil)
            } else {
                wishes += 1
                if let before, before != wall {
                    setFormerWall(before)
                    hung = hangingNow
                }
            }
            return add(.hang, isIn: { seen in
                if let media = seen.state?.media, Set(media.playlist?.selected ?? []) != Set(wall) { return false }
                return seen.groups.allSatisfy { $0.galleries.allSatisfy { ($0.onWall ?? false) == wall.contains($0.name) } }
            }, apply: { seen in
                if seen.state?.media != nil {
                    var playlist = seen.state?.media?.playlist ?? FrameState.Hanging()
                    playlist.selected = wall
                    seen.state?.media?.playlist = playlist
                }
                seen.changeGalleries { $0.onWall = wall.contains($0.name) }
            })
        }, send: { [self] api in
            guard let list else {
                try await api.hang(wall)
                return nil
            }
            guard let now = try await stateNow().media?.playlist?.selected else { throw FrameError.starting(phase: nil) }
            try await api.hang(try list(now))
            return nil
        }, done: { [self] _ in
            hangAnsweredAt = clock()
            if let piece { bringBack(piece) }
        }, undone: { [self] in
            setFormerWall(former)
            hung = formerPiece
        })
    }

    private func setFormerWall(_ wall: [String]?) {
        var new = record
        new.formerWall = wall
        if new != record { keep(new) }
    }

    // MARK: The frame

    func setInterval(minutes: Int) {
        change("Time for each piece", .interval, show: { [self] in
            add(.interval, isIn: { $0.state?.media?.playlist?.intervalMinutes == Double(minutes) },
                apply: { $0.state?.media?.playlist?.intervalMinutes = Double(minutes) })
        }, send: { api in
            _ = try await api.save(settings: ["intervalMinutes": .number(Double(minutes))])
            return nil
        })
    }

    func setScreen(_ on: Bool) {
        let once = UUID().uuidString
        change("Screen", .screen, show: { [self] in
            add(.screen, isIn: { $0.state?.media?.screenOn == on }, apply: { $0.state?.media?.screenOn = on })
        }, send: { [self] in try await switchScreen(on, $0, once) })
    }

    /// Without "screen" in `can` it can only be turned over, so what it is has to be known first.
    private func switchScreen(_ on: Bool, _ api: any FrameAPI, _ once: String) async throws -> Answer? {
        if can.contains("screen") { return try await api.control(.screen(on: on), once: once) }
        let isOn: Bool?
        if let switched, clock().timeIntervalSince(switched.at) < 5 {
            isOn = switched.isOn
        } else if link == .fresh, let stateAt, clock().timeIntervalSince(stateAt) < 5 {
            isOn = said.state?.media?.screenOn
        } else {
            isOn = try await stateNow().media?.screenOn
        }
        if isOn == on { return nil }
        let answer = try await api.control(.toggleScreen, once: once)
        switched = (isOn: on, at: clock())
        return answer
    }

    /// Nothing can be hung on a dark screen.
    private func turnOn(_ api: any FrameAPI, _ once: String) async throws {
        guard said.state?.media?.screenOn == false else { return }
        _ = try await switchScreen(true, api, once + "-screen")
        for _ in 0..<10 {
            if try await stateNow().media?.screenOn == true { return }
            try await pause(.seconds(1))
        }
        throw FrameError.refused(status: 200, message: "The frame’s screen didn’t turn on.")
    }

    func setBrightness(_ level: Int) {
        let once = UUID().uuidString
        change("Brightness", .brightness, refusal: "This frame’s screen has no brightness to set.", show: { [self] in
            add(.brightness, isIn: { $0.state?.ambient?.panelBrightness == level }, apply: { seen in
                seen.state?.ambient?.panelBrightness = level
                seen.state?.ambient?.settings?.autoBrightness = false
            })
        }, send: { try await $0.control(.brightness(level), once: once) })
    }

    func setAutomatic(_ on: Bool) {
        change("Automatic", .automatic, show: { [self] in
            add(.automatic, isIn: { $0.state?.ambient?.settings?.autoBrightness == on },
                apply: { $0.state?.ambient?.settings?.autoBrightness = on })
        }, send: { api in
            try await api.setAutomaticBrightness(on)
            return nil
        })
    }

    func dismissMusic() {
        change("Back to the art", .music, show: { [self] in
            add(.music, isIn: { $0.state?.nowPlaying?.takeover?.showing != true },
                apply: { $0.state?.nowPlaying?.takeover?.showing = false })
        }, send: { api in
            try await api.dismissMusic()
            return nil
        })
    }

    // MARK: Changes that several have

    private func add(_ mark: Mark, isIn: @escaping (Changes.Seen) -> Bool, apply: @escaping (inout Changes.Seen) -> Void) -> UUID {
        changes.add(mark, in: mark.documents, isIn: isIn, apply: apply)
    }

    /// A yes or no that stands in /state for the piece on the wall, and in the library; `over`: what a yes ends.
    private func add(_ mark: Mark, _ key: PieceKey, _ on: Bool, _ onWall: WritableKeyPath<FrameState.Current, Bool?>,
                     _ inLibrary: WritableKeyPath<Piece, Bool?>,
                     over: (WritableKeyPath<FrameState.Current, Bool?>, WritableKeyPath<Piece, Bool?>)) -> UUID {
        add(mark, isIn: { seen in
            if let current = seen.state?.media?.current, current.key == key,
               (current[keyPath: onWall] ?? false) != on { return false }
            if let piece = seen.pieces[key], (piece[keyPath: inLibrary] ?? false) != on { return false }
            return true
        }, apply: { seen in
            if var current = seen.state?.media?.current, current.key == key {
                current[keyPath: onWall] = on
                if on { current[keyPath: over.0] = false }
                seen.state?.media?.current = current
            }
            if var piece = seen.pieces[key] {
                piece[keyPath: inLibrary] = on
                if on { piece[keyPath: over.1] = false }
                seen.pieces[key] = piece
            }
        })
    }

    private func addTakenDown(_ isDown: Bool, _ key: PieceKey) -> UUID {
        add(.takenDown(key), isIn: { seen in
            if let current = seen.state?.media?.current, current.key == key, (current.hidden ?? false) != isDown { return false }
            if let piece = seen.pieces[key], (piece.hidden ?? false) != isDown { return false }
            return !isDown || !seen.groups.contains { $0.galleries.contains { $0.covers?.contains { $0.key == key } == true } }
        }, apply: { seen in
            if seen.state?.media?.current?.key == key { seen.state?.media?.current?.hidden = isDown }
            seen.pieces[key]?.hidden = isDown
            if isDown { seen.changeGalleries { gallery in gallery.covers?.removeAll { $0.key == key } } }
        })
    }
}

private extension Changes.Seen {
    mutating func changeGalleries(_ change: (inout Gallery) -> Void) {
        for group in groups.indices {
            for gallery in groups[group].galleries.indices { change(&groups[group].galleries[gallery]) }
        }
    }
}
