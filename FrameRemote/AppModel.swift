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
    /// What is open over the wall, the last one in front.
    private(set) var way: [Place] = []
    var sheet: Sheet?
    /// A first frame has just been found: the wall then says once how to see all of the picture.
    var hasToLearn = false
    /// Set by the wall, which knows the window.
    @ObservationIgnored var pagesStandBeside = false
    let pictures: PictureStore
    let outbox: Outbox

    private let book: FrameBook
    private let defaults: UserDefaults
    private let makeAPI: FrameStore.MakeAPI
    /// The phone is in a mobile network, or somebody has asked iOS to use little data: nothing is asked for that is only nice to have.
    private(set) var sparesData = false
    @ObservationIgnored private var isInFront = false
    @ObservationIgnored private var monitor: NWPathMonitor?
    @ObservationIgnored private var gateways: Set<NWEndpoint>?
    @ObservationIgnored private var isOffline = false

    private enum Keys {
        static let hasStarted = "hasStarted"
        /// The frame whose pictures were still on their way.
        static let unready = "gettingReady"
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
        pictures = PictureStore(folder: AppModel.pictures(of: nil))
        outbox = Outbox(book: book, makeAPI: makeAPI)
        #if DEBUG
        apply(arguments)
        #endif
        if store == nil, let record = book.current {
            open(record, pin: Keychain.pin(for: record.id))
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
            let isDear = path.isExpensive || path.isConstrained
            Task { @MainActor [weak self] in
                self?.networkIs(isThere, gateways)
                if self?.sparesData != isDear { self?.sparesData = isDear }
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

    /// Also for a frame that is known already, with a new address for example.
    func use(_ record: FrameRecord, pin: String?) {
        var frames = book.frames
        if let index = frames.firstIndex(where: { $0.id == record.id }) { frames[index] = record } else { frames.append(record) }
        book.frames = frames
        if let pin { Keychain.save(pin, for: record.id) }
        open(record, pin: pin ?? Keychain.pin(for: record.id))
    }

    /// After a first connection, right after `use`. Not for a frame of which everything is on the phone. `picture`: what hangs on it.
    func getReady(_ picture: CGImage?) {
        guard let store, store.listsAt == nil || !PackFile.isThere(for: store.record.id) else { return }
        defaults.set(store.record.id.uuidString, forKey: Keys.unready)
        // The page asks for the state now and then, and leaves the link to the pictures.
        store.pace = .screen
        ready = GettingReady(ReadySource(store, pictures), picture: picture)
    }

    /// To the wall, whether all has come or somebody does not want to wait.
    func goOn(after ready: GettingReady) {
        guard self.ready === ready else { return }
        self.ready = nil
        defaults.removeObject(forKey: Keys.unready)
    }

    func forget(_ id: UUID) {
        for item in outbox.items where item.frame == id { outbox.stop(item.id) }
        let isInUse = store?.record.id == id
        if isInUse { leave() }
        book.frames.removeAll { $0.id == id }
        Keychain.remove(for: id)
        Kept(frame: id).removeAll()
        if isInUse, let next = book.current { open(next, pin: Keychain.pin(for: next.id)) }
        try? FileManager.default.removeItem(at: AppModel.pictures(of: id))
        try? FileManager.default.removeItem(at: PackFile.place(of: id))
    }

    private func leave() {
        store?.stop()
        store = nil
        ready = nil
        pictures.use(folder: AppModel.pictures(of: nil))
        pictures.api = nil
        pictures.can = nil
        pictures.piece = nil
        way = []
        sheet = nil
    }

    private func open(_ record: FrameRecord, pin: String?) {
        leave()
        book.currentID = record.id
        let new = FrameStore(record: record, pin: pin, kept: Kept(frame: record.id), makeAPI: makeAPI, book: book)
        new.onAddress = { [weak self] in self?.outbox.addressChanged(of: record.id) }
        new.onFresh = { [weak self] in
            guard let self else { return }
            Task { await self.outbox.refresh() }
        }
        new.onPINNeeded = { [weak self] in self?.sheet = .pin }
        new.onState = { [weak self] state, askedAt in self?.pictures.wallShows(state.pieceInSight, askedAt: askedAt) }
        store = new
        lendPictures(to: new)
        if isInFront { new.start() }
    }

    private func lendPictures(to store: FrameStore) {
        pictures.use(folder: AppModel.pictures(of: store.record.id), pack: PackFile.place(of: store.record.id))
        pictures.api = { [weak store] in
            guard let store else { throw FrameError.noAnswer }
            return try await store.api()
        }
        pictures.can = { [weak store] in store?.can ?? [] }
        pictures.piece = { [weak store] key in store?.pieces[key] }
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
