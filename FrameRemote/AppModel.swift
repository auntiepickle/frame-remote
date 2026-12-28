import CoreGraphics
import Foundation
import Network
import Observation

/// The frame in use, and where in the app one is.
@MainActor @Observable
final class AppModel {
    /// What covers everything.
    enum Sheet: Hashable, Identifiable {
        case pin, find, sending([URL]), note
        var id: Self { self }
    }

    /// nil: the first start.
    private(set) var store: FrameStore?
    /// The frame is new to this phone, and its pictures are on their way: they come before the wall.
    private(set) var ready: GettingReady?
    /// Brings the phone up to date with this frame when somebody asks for it.
    private(set) var sync: FrameSync?
    /// The frame has just been opened, and nothing of it is shown yet: what the phone has is still being read, and a frame without its
    /// pack on the phone may be one that has it since its update. When its answer takes a while, `ready` is there already, and shows the
    /// page of the wait. Ends with `finishOpening` or `askOn`.
    private(set) var isOpening = false
    /// How long it has been waited for the answer.
    @ObservationIgnored private var openingSeconds = 0.0
    @ObservationIgnored private var looksForPack = false
    /// The frame has answered once and could have sent its pack: what was to be decided then has been decided.
    @ObservationIgnored private var hasLooked = false
    /// What is open over the wall, the last one in front.
    private(set) var way: [Place] = []
    var sheet: Sheet?
    /// A first frame has just been found: the wall then says once how to see all of the picture.
    var hasToLearn = false
    /// Set by the wall, which knows the window.
    @ObservationIgnored var pagesStandBeside = false
    let pictures: PictureStore
    /// Of all clips that are in sight.
    let player: ClipPlayer
    let outbox: Outbox

    private let book: FrameBook
    private let defaults: UserDefaults
    private let makeAPI: FrameStore.MakeAPI
    /// The phone is in a mobile network, or somebody has asked iOS to use little data: nothing is asked for that is only nice to have.
    var sparesData: Bool { isExpensive || isConstrained }
    /// Mobile data or a hotspot. The soft pictures come all the same, for all of them together are no larger than one photo.
    private(set) var isExpensive = false
    /// Low Data Mode: nothing comes that nobody has asked for.
    private(set) var isConstrained = false
    /// Whether iOS has said what these two tell.
    @ObservationIgnored private var knowsNetwork = false
    @ObservationIgnored private var isInFront = false
    @ObservationIgnored private var monitor: NWPathMonitor?
    @ObservationIgnored private var gateways: Set<NWEndpoint>?
    @ObservationIgnored private var isOffline = false

    private enum Keys {
        static let hasStarted = "hasStarted"
        /// The frame whose pictures were still on their way.
        static let unready = "gettingReady"
        /// The frames after which somebody has waited already, or did not want to: once is enough.
        static let waited = "hasWaited"
        /// The frames that have said that they have no pack: their owner need not see the page of the wait at every start.
        static let withoutPack = "hasNoPack"
        /// When the page of the wait was there last and no answer came, by the frame.
        static let inVain = "waitedInVain"
    }

    init(defaults: UserDefaults = Places.defaults, makeAPI: @escaping FrameStore.MakeAPI = { FrameClient(address: $0, pin: $1) }) {
        let book = FrameBook(defaults)
        self.defaults = defaults
        self.book = book
        self.makeAPI = makeAPI
        #if DEBUG
        let arguments = TestArguments()
        if arguments.isReset { AppModel.reset(book, defaults) }
        #endif
        if !defaults.bool(forKey: Keys.hasStarted) {
            // The Keychain outlives the app.
            Keychain.removeAll()
            defaults.set(true, forKey: Keys.hasStarted)
        }
        let pictures = PictureStore(folder: AppModel.pictures(of: nil))
        self.pictures = pictures
        player = ClipPlayer(pictures.moving)
        outbox = Outbox(book: book, makeAPI: makeAPI)
        #if DEBUG
        apply(arguments)
        #endif
        if store == nil, let record = book.current {
            open(record, pin: Keychain.pin(for: record.id), looksForPack: true)
            // The app was closed while it waited, or iOS has cleared all that it knew: there would be only empty fields. Not when somebody
            // did not want to wait.
            let isCleared = store?.listsAt == nil && store?.state == nil
            if defaults.string(forKey: Keys.unready) == record.id.uuidString || isCleared { getReady(nil) }
        }
    }

    // MARK: Coming and going

    /// The app comes to the front.
    func start() {
        isInFront = true
        store?.start()
        watchNetwork()
        Task { await outbox.refresh() }
    }

    /// And leaves it.
    func stop() {
        isInFront = false
        store?.stop()
        monitor?.cancel()
        monitor = nil
    }

    private func watchNetwork() {
        guard monitor == nil else { return }
        let monitor = NWPathMonitor()
        self.monitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            let isThere = path.status == .satisfied, gateways = Set(path.gateways)
            let isExpensive = path.isExpensive, isConstrained = path.isConstrained
            Task { @MainActor [weak self] in
                self?.networkIs(isThere, gateways)
                if self?.isExpensive != isExpensive { self?.isExpensive = isExpensive }
                if self?.isConstrained != isConstrained { self?.isConstrained = isConstrained }
                self?.knowsNetwork = true
            }
        }
        monitor.start(queue: DispatchQueue(label: "Network"))
    }

    /// Another gateway is another network, where something else may have the frame's address.
    func networkIs(_ isThere: Bool, _ new: Set<NWEndpoint>) {
        guard isThere else {
            isOffline = true
            return
        }
        let old = gateways, wasOffline = isOffline
        gateways = new
        isOffline = false
        // One more or one less is still the same network: iOS finds them one by one.
        if let old, old != new, old.isDisjoint(with: new) {
            outbox.networkChanged()
            store?.networkChanged()
        } else if wasOffline {
            store?.networkChanged()
        }
    }

    // MARK: Going somewhere

    /// A button of the row. From deeper in the same place it leads to its beginning, and there a second tap closes it.
    func go(to place: Place) { way = way == [place] ? [] : [place] }

    /// Over what is open.
    func open(_ place: Place) {
        if way.last != place { way.append(place) }
    }

    func back() { _ = way.popLast() }

    func goToWall() {
        sheet = nil
        way = []
    }

    /// Something was sent to the wall: what covers the picture goes, and what stands beside it stays. Only a panel closes there, for the
    /// words of the wall stand in its place.
    func lookAtWall() {
        guard pagesStandBeside else { return goToWall() }
        while way.last?.panel != nil { back() }
    }

    // MARK: Frames

    /// Those that this phone knows besides the one in use.
    var others: [FrameRecord] { book.frames.filter { $0.id != store?.record.id } }

    /// Also for a frame that is known already, with a new address for example. `looksForPack`: nobody has said "Yes" to it just now, and
    /// its pictures may be missing all the same.
    func use(_ record: FrameRecord, pin: String?, looksForPack: Bool = false) {
        var frames = book.frames
        if let index = frames.firstIndex(where: { $0.id == record.id }) { frames[index] = record } else { frames.append(record) }
        book.frames = frames
        if let pin { Keychain.save(pin, for: record.id) }
        open(record, pin: pin ?? Keychain.pin(for: record.id), looksForPack: looksForPack)
    }

    /// After a first connection, right after `use`. Not for a frame of which everything is on the phone. `picture`: what hangs on it.
    func getReady(_ picture: CGImage?) {
        guard let store, store.listsAt == nil || !PackFile.isThere(for: store.record.id) else { return }
        defaults.set(store.record.id.uuidString, forKey: Keys.unready)
        // The page asks for the state now and then, and leaves the link to the pictures.
        store.pace = .screen
        // The page may be there already, and goes on.
        if ready == nil || !isOpening { ready = GettingReady(ReadySource(store, pictures), picture: picture) }
        isOpening = false
        hasLooked = true
    }

    /// The frame answers. If that was too late for `finishOpening`, or the frame has got its update since, the wait comes now, as long as
    /// nobody is busy with something else.
    private func lookAgain(_ store: FrameStore) {
        guard self.store === store, looksForPack, !hasLooked, !isOpening, store.link == .fresh, store.can.contains("pack") else { return }
        hasLooked = true
        let id = store.record.id
        guard ready == nil, way.isEmpty, sheet == nil, store.going == nil, store.notice == nil, knowsNetwork, !isConstrained,
              !PackFile.isThere(for: id), !waited.contains(id.uuidString) else { return }
        getReady(nil)
    }

    enum Opening: Equatable { case wait, wall, pictures }

    /// What comes after the start, for a frame that is known and has no pack on the phone. Only a frame that answers can say that it has
    /// one. `isConstrained` nil: iOS has not said it yet.
    nonisolated static func opening(_ link: LinkState, can: Set<String>, isConstrained: Bool?) -> Opening {
        if isConstrained == true { return .wall }
        switch link {
        case .asking: return .wait
        case .fresh:
            guard can.contains("pack") else { return .wall }
            return isConstrained == nil ? .wait : .pictures
        case .silent, .starting, .pinNeeded, .networkRefused, .unknownName: return .wall
        }
    }

    /// In seconds, from the start.
    enum OpeningTime {
        static let step = 0.05
        /// So long there is only the ground. After it comes the page of the wait.
        static let ground = 0.8
        /// Then the page has a button to go on without the pictures.
        static let leave = 3.0
        /// The frame's first answer takes some seconds on a slow link, and when it is lost the next one is asked for after eleven. Without
        /// one by then the app opens as it always did.
        static let longest = 16.0
        /// So long the page does not come before the answer again, when there was none the last time.
        static let vain = 86_400.0
    }

    /// Before the first page: the soft pictures of the phone are in memory, and it is known whether they have to be fetched. If that takes
    /// longer the page of the wait comes, and goes on with `askOn`.
    func finishOpening(pause: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) async {
        guard isOpening, ready == nil, let store else { return }
        await pictures.packIsRead()
        guard isOpening, ready == nil, self.store === store else { return }
        let id = store.record.id
        guard looksForPack, !PackFile.isThere(for: id), !waited.contains(id.uuidString) else {
            isOpening = false
            return
        }
        let next = await firstAnswer(until: OpeningTime.ground, pause)
        guard !Task.isCancelled, isOpening, ready == nil, self.store === store else { return }
        let wasInVain = inVain[id.uuidString].map { abs($0.timeIntervalSinceNow) < OpeningTime.vain } ?? false
        if next == .wait, !wasInVain, store.can.contains("pack") || !withoutPack.contains(id.uuidString) {
            ready = GettingReady(ReadySource(store, pictures))
        } else {
            open(with: next)
        }
    }

    /// The page of the wait is there. True: the pictures are to be fetched now. False: the page is over.
    func askOn(_ ready: GettingReady, pause: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) async -> Bool {
        guard isOpening else { return self.ready === ready }
        let next = await firstAnswer(until: OpeningTime.longest, pause)
        guard !Task.isCancelled, isOpening, self.ready === ready else { return false }
        if let store {
            let isInVain = next == .wait || store.link.isLost
            inVain[store.record.id.uuidString] = isInVain ? Date() : nil
        }
        open(with: next)
        return self.ready === ready
    }

    /// `.wait`: there was none in this time.
    private func firstAnswer(until end: Double, _ pause: @MainActor (Duration) async throws -> Void) async -> Opening {
        while isOpening, let store, openingSeconds < end - 0.001 {
            if isInFront {
                let next = AppModel.opening(store.link, can: store.can, isConstrained: knowsNetwork ? isConstrained : nil)
                if next != .wait { return next }
                openingSeconds += OpeningTime.step
                if openingSeconds > OpeningTime.leave - 0.001, let ready, !ready.isHeldUp { ready.isHeldUp = true }
            }
            do { try await pause(.seconds(OpeningTime.step)) } catch { return .wait }
        }
        return .wait
    }

    private func open(with next: Opening) {
        if let store, store.link == .fresh {
            let id = store.record.id.uuidString
            withoutPack.removeAll { $0 == id }
            if !store.can.contains("pack") { withoutPack.append(id) }
        }
        if next == .pictures { getReady(nil) } else { ready = nil }
        isOpening = false
    }

    private var waited: [String] {
        get { defaults.stringArray(forKey: Keys.waited) ?? [] }
        set { defaults.set(newValue, forKey: Keys.waited) }
    }

    private var withoutPack: [String] {
        get { defaults.stringArray(forKey: Keys.withoutPack) ?? [] }
        set { defaults.set(newValue, forKey: Keys.withoutPack) }
    }

    private var inVain: [String: Date] {
        get { defaults.dictionary(forKey: Keys.inVain) as? [String: Date] ?? [:] }
        set { defaults.set(newValue, forKey: Keys.inVain) }
    }

    /// To the wall. `byHand`: somebody does not want to wait. Then the wait does not come again; and neither when the pack has come. But a
    /// frame that was still making it gets another chance at the next start.
    func goOn(after ready: GettingReady, byHand: Bool = false) {
        guard self.ready === ready else { return }
        self.ready = nil
        isOpening = false
        hasLooked = true
        if ready.hasPack { sync?.isUpToDate() }
        if let id = store?.record.id, byHand || PackFile.isThere(for: id), !waited.contains(id.uuidString) { waited.append(id.uuidString) }
        defaults.removeObject(forKey: Keys.unready)
    }

    func forget(_ id: UUID) {
        for item in outbox.items where item.frame == id { outbox.stop(item.id) }
        let isInUse = store?.record.id == id
        if isInUse { leave() }
        book.frames.removeAll { $0.id == id }
        Keychain.remove(for: id)
        Kept(frame: id).removeAll()
        GamesArcade.forget(id)
        waited.removeAll { $0 == id.uuidString }
        withoutPack.removeAll { $0 == id.uuidString }
        inVain[id.uuidString] = nil
        if isInUse, let next = book.current { open(next, pin: Keychain.pin(for: next.id), looksForPack: true) }
        try? FileManager.default.removeItem(at: AppModel.pictures(of: id))
        try? FileManager.default.removeItem(at: PackFile.place(of: id))
    }

    private func leave() {
        store?.stop()
        store = nil
        sync?.stop()
        sync = nil
        ready = nil
        isOpening = false
        pictures.use(folder: AppModel.pictures(of: nil))
        pictures.moving.use(nil)
        pictures.api = nil
        pictures.can = nil
        pictures.piece = nil
        pictures.onBytes = nil
        pictures.mayGetClips = nil
        pictures.onPINNeeded = nil
        way = []
        sheet = nil
    }

    private func open(_ record: FrameRecord, pin: String?, looksForPack: Bool) {
        leave()
        self.looksForPack = looksForPack
        isOpening = true
        openingSeconds = 0
        hasLooked = false
        book.currentID = record.id
        let new = FrameStore(record: record, pin: pin, kept: Kept(frame: record.id), makeAPI: makeAPI, book: book)
        new.onAddress = { [weak self] in self?.outbox.addressChanged(of: record.id) }
        new.onFresh = { [weak self, weak new] in
            guard let self else { return }
            Task { await self.outbox.refresh() }
            // When the store is through with this answer.
            Task { if let new { self.lookAgain(new) } }
        }
        new.onPINNeeded = { [weak self] in self?.sheet = .pin }
        new.onState = { [weak self] state, askedAt in self?.pictures.wallShows(state.pieceInSight, askedAt: askedAt) }
        store = new
        lendPictures(to: new)
        sync = FrameSync(SyncSource(new, pictures), kept: Kept(frame: record.id))
        if isInFront { new.start() }
    }

    private func lendPictures(to store: FrameStore) {
        pictures.use(folder: AppModel.pictures(of: store.record.id), pack: PackFile.place(of: store.record.id))
        pictures.moving.use(Kept(frame: store.record.id))
        pictures.api = { [weak store] in
            guard let store else { throw FrameError.noAnswer }
            return try await store.api()
        }
        pictures.can = { [weak store] in store?.can ?? [] }
        pictures.piece = { [weak store] key in store?.pieces[key] }
        pictures.mayGetClips = { [weak self, weak store] in
            guard let self, let store, !store.isSending, store.going == nil else { return false }
            // In Low Data Mode the pack does not come by itself, and a clip only for a piece that somebody has opened.
            return self.isConstrained || !store.can.contains("pack") || self.pictures.soft.pack.isWhole
        }
        store.dropsClips = { [weak self] in self?.pictures.queue.dropClips() }
        pictures.onBytes = { [weak store] in store?.heardBytes() }
        pictures.onPINNeeded = { [weak store] in store?.picturesNeedPIN() }
    }

    /// Two frames can have pieces of the same name, so each has a folder of its own.
    static func pictures(of frame: UUID?) -> URL {
        URL.cachesDirectory.appending(path: "pictures/" + (frame?.uuidString ?? "none"), directoryHint: .isDirectory)
    }

    // MARK: Test runs

    #if DEBUG
    private static func reset(_ book: FrameBook, _ defaults: UserDefaults) {
        let files = OutboxFiles()
        for item in files.items() { files.remove(item.id) }
        for frame in book.frames {
            Keychain.remove(for: frame.id)
            Kept(frame: frame.id).removeAll()
            try? FileManager.default.removeItem(at: pictures(of: frame.id))
            try? FileManager.default.removeItem(at: PackFile.place(of: frame.id))
        }
        book.frames = []
        defaults.removeObject(forKey: Keys.hasStarted)
        defaults.removeObject(forKey: Keys.unready)
        defaults.removeObject(forKey: Keys.waited)
        defaults.removeObject(forKey: Keys.withoutPack)
        defaults.removeObject(forKey: Keys.inVain)
    }

    private func apply(_ arguments: TestArguments) {
        if let host = arguments.host {
            use(FrameRecord(name: FrameRecord.unnamed, home: host, away: arguments.away), pin: nil)
            if arguments.getsReady { getReady(nil) }
            if let pin = arguments.pin, let store { Task { try? await store.unlock(pin) } }
        }
        switch arguments.open {
        case .collection?: go(to: .collection)
        case .storage?, .hanging?:
            go(to: .collection)
            open(arguments.open == .storage ? .storage : .hanging)
        case .games?: go(to: .games)
        case .frame?: go(to: .frame)
        case .sending?: sheet = .sending([])
        case .note?: sheet = .note
        case .wall?, nil: break
        }
    }
    #endif
}
