import Foundation
import Network
import Observation

enum AppTab: Hashable, CaseIterable { case wall, collection, games, frame }

/// What is pushed inside a tab.
enum Place: Hashable {
    case gallery(String), storage, piece(PieceKey), hanging
    case filter(FilterTarget), night, connection, appSettings
}

/// The frame in use, and where in the app one is.
@MainActor @Observable
final class AppModel {
    /// What covers the tabs.
    enum Sheet: Hashable, Identifiable {
        case pin, find, sending([URL]), note
        var id: Self { self }
    }

    /// nil: the first start.
    private(set) var store: FrameStore?
    var tab = AppTab.wall
    /// Each tab keeps where it was.
    private(set) var trails: [AppTab: Trail] = [:]
    var sheet: Sheet?
    /// The picture alone, over everything.
    var alone: PieceKey?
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
        if store == nil, let record = book.current { open(record, pin: Keychain.pin(for: record.id)) }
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

    func trail(_ tab: AppTab) -> Trail { trails[tab] ?? Trail(beginsWithList: tab != .wall) }

    /// In the tab in front, over everything that is open there.
    func open(_ place: Place) { change { $0.open(place) } }

    /// In the tab in front, from a list: takes the place of what was chosen in it before. nil: the tab's first page.
    func choose(_ place: Place, in list: Place?) { change { $0.choose(place, in: list) } }

    /// The tab's stack was changed by iOS: Back, or the swipe.
    func stack(_ tab: AppTab, is shown: [Place], _ pages: Pages) {
        var trail = self.trail(tab)
        trail.stackIs(shown, areTwo: pages.areTwo)
        trails[tab] = trail
    }

    private func change(_ step: (inout Trail) -> Void) {
        var trail = self.trail(tab)
        step(&trail)
        trails[tab] = trail
    }

    func goToWall() {
        alone = nil
        sheet = nil
        trails[.wall] = nil
        tab = .wall
    }

    // MARK: Frames

    /// Also for a frame that is known already, with a new address for example.
    func use(_ record: FrameRecord, pin: String?) {
        var frames = book.frames
        if let index = frames.firstIndex(where: { $0.id == record.id }) { frames[index] = record } else { frames.append(record) }
        book.frames = frames
        if let pin { Keychain.save(pin, for: record.id) }
        open(record, pin: pin ?? Keychain.pin(for: record.id))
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
    }

    private func leave() {
        store?.stop()
        store = nil
        pictures.use(folder: AppModel.pictures(of: nil))
        pictures.api = nil
        pictures.can = nil
        pictures.piece = nil
        trails = [:]
        tab = .wall
        sheet = nil
        alone = nil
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
        pictures.use(folder: AppModel.pictures(of: store.record.id))
        pictures.api = { [weak store] in
            guard let store else { throw FrameError.noAnswer }
            return try await store.api()
        }
        pictures.can = { [weak store] in store?.can ?? [] }
        pictures.piece = { [weak store] key in store?.pieces[key] }
    }

    /// Two frames can have pieces of the same name, so each has a folder of its own.
    private static func pictures(of frame: UUID?) -> URL {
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
        }
        book.frames = []
        defaults.removeObject(forKey: Keys.hasStarted)
    }

    private func apply(_ arguments: TestArguments) {
        if let host = arguments.host {
            use(FrameRecord(name: FrameRecord.unnamed, home: host, away: arguments.away), pin: nil)
            if let pin = arguments.pin, let store { Task { try? await store.unlock(pin) } }
        }
        switch arguments.open {
        case .collection?: tab = .collection
        case .games?: tab = .games
        case .frame?: tab = .frame
        case .sending?: sheet = .sending([])
        case .note?: sheet = .note
        case .wall?, nil: break
        }
    }
    #endif
}
