import UIKit

enum PictureError: Error, Equatable {
    /// This piece has no picture beyond the 300 dots, or it is too large to be asked for unasked.
    case noLarger
    /// The wall went on while its picture was asked for: what came shows another piece.
    case anotherPiece
}

/// The pictures of one frame: from memory at once, from the phone's folder, or from the frame, through one queue. What it was given is
/// decoded off the main thread.
///
/// A picture of the wall is kept under a piece's key only when it is that piece: the frame said so before it was asked for
/// (`wallShows`), and the picture itself says so, or, from an older frame, the next /state does.
@MainActor
final class PictureStore {
    var api: (() async throws -> any FrameAPI)?
    /// What the frame can do, its `app.can`.
    var can: (() -> Set<String>)?
    /// The entry of the library with this key: `.page` depends on what the piece is.
    var piece: ((PieceKey) -> Piece?)?

    /// Called with each part of a pack: the frame is there, whatever else it does not answer.
    var onBytes: (@MainActor @Sendable () -> Void)?
    /// Called when the frame does not give its pack without the PIN, or not with this one.
    var onPINNeeded: (() -> Void)?

    /// Whether the clip of a tile in sight may be asked for now: not while something is on its way to the wall, nor before the pack is
    /// here.
    var mayGetClips: (() -> Bool)?

    let queue = PictureQueue()
    /// One of every piece, for the time until a sharper one is there.
    let soft = SoftPictures()
    /// Which pieces have a clip. What plays them is `ClipPlayer`.
    let moving = ClipShelf()
    /// How many bytes of pictures the frame has sent.
    private(set) var received = 0
    /// Somebody waits until the phone is up to date: nothing else is fetched for later.
    var isSyncing = false
    private var folder: PictureFolder
    private var packs: PackFile?
    private var reading: Task<Void, Never>?
    private var memory = PictureMemory(limit: 64_000_000)
    private var pending: [String: Pending] = [:]
    /// Those that `fetch` found still being drawn, and when.
    private var drawing: [PictureRef: Date] = [:]
    private var clips: [(name: String, frames: Frames)] = []
    private var walls: [PieceKey: (stamp: String, width: Int)] = [:]
    private var inSight: PieceKey?
    private var unsure: Unsure?
    /// Counted up with each other folder: what was asked for before belongs to another frame.
    private var turn = 0

    /// As many dots as the frame has on its longer side.
    private static let longest = 1920
    private static let largestFile = 1_000_000

    /// A picture that stands for one that is still being drawn.
    private struct Pending {
        let image: UIImage
        let askAt: Date
    }

    /// A picture of the wall, of which the frame did not say what it shows.
    private struct Unsure {
        let key: PieceKey
        let stamp: String
        let width: Int
        let data: Data
        let image: UIImage
        let at: Date
    }

    init(folder: URL) {
        self.folder = PictureFolder(folder)
        moving.pictures = self
        moving.source = FrameClips(self)
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.forgetMemory()
            }
        }
    }

    /// Another frame, whose pieces may have the same keys.
    /// `pack`: where the soft pictures of this one lie. They are read at once.
    func use(folder: URL, pack: URL? = nil) {
        self.folder = PictureFolder(folder)
        turn += 1
        inSight = nil
        forgetAll()
        reading?.cancel()
        reading = nil
        soft.forget()
        packs = pack.map { PackFile($0) }
        if packs != nil { reading = Task { [weak self] in await self?.readPack() } }
    }

    // MARK: Pictures

    /// From memory, at once; also one that is out of date, or stands for another that is being drawn; and of a piece at least its soft
    /// one, if there is nothing better. That one also when the piece has changed since.
    func held(_ ref: PictureRef) -> UIImage? {
        memory.image(ref.name) ?? softened(ref) ?? pending[ref.name]?.image
    }

    /// The same without the soft one: this very picture, or what the frame has sent in its place.
    func exact(_ ref: PictureRef) -> UIImage? {
        memory.image(ref.name) ?? pending[ref.name]?.image
    }

    /// The soft one of the piece that `ref` shows, if it shows one piece as it is.
    func softened(_ ref: PictureRef) -> UIImage? {
        ref.piece.flatMap { soft.image(of: $0) }
    }

    /// From memory or from the phone's folder, without asking the frame. For the wall: as it looked when this piece hung last.
    func kept(_ ref: PictureRef) async -> UIImage? {
        if let image = exact(ref) { return image }
        let part: PictureFolder.Part
        if case .wall = ref { part = .walls } else if ref.isForGood { part = .pictures } else { return nil }
        let started = turn
        guard let data = await folder.read(ref.name, part),
              let image = await PictureReader.still(data, longest: PictureStore.longest), started == turn else { return nil }
        // A newer one may have come meanwhile.
        if let newer = exact(ref) { return newer }
        let made = UIImage(cgImage: image)
        memory.put(made, ref.name)
        return made
    }

    /// Cancel it to give up. `isUrgent`: it is in sight. The wall is always asked for anew, everything else only when it is not here.
    /// `.page` throws at once for a piece without a larger picture. After it, `pendingFor` says whether this was the last word.
    func load(_ ref: PictureRef, isUrgent: Bool) async throws -> UIImage {
        if let image = fresh(ref) { return image }
        let started = turn
        if ref.isForGood, pending[ref.name] == nil, let image = await kept(ref) { return image }
        guard started == turn else { throw CancellationError() }
        let (path, query) = try request(for: ref)
        return try await queue.run(ref.name, isUrgent: isUrgent, order: ref.order) {
            guard started == turn else { throw CancellationError() }
            // Somebody else may have asked for the same one while this waited.
            if let image = fresh(ref) { return image }
            let shown = inSight
            let picture = try await ask(path, query)
            guard let read = await PictureReader.still(picture.data, longest: PictureStore.longest) else { throw FrameError.unreadable }
            guard started == turn else { throw CancellationError() }
            let image = UIImage(cgImage: read)
            if case .wall(let key, let stamp, let width) = ref {
                try await take(picture, image, wallWith: key, stamp, width ?? 270, wasInSight: shown == key)
            } else {
                await take(picture, image, ref)
            }
            return image
        }
    }

    /// In how many seconds to `load` it again, because what there is stands for a picture that is still being drawn. nil: no need to.
    func pendingFor(_ ref: PictureRef) -> Double? {
        pending[ref.name].map { max(0, $0.askAt.timeIntervalSinceNow) }
    }

    /// With each new /state: the `pieceInSight` it tells, and when it was asked for.
    func wallShows(_ key: PieceKey?, askedAt: Date) {
        inSight = key
        guard let picture = unsure, askedAt >= picture.at else { return }
        unsure = nil
        guard picture.key == key else { return }
        guard keepInMemory(picture.image, wallWith: picture.key, picture.stamp, picture.width) else { return }
        let folder = self.folder, name = PictureRef.wall(picture.key, stamp: picture.stamp, width: nil).name
        Task { await folder.write(picture.data, name, .walls) }
    }

    // MARK: For later

    /// It lies in the phone's folder.
    func isKept(_ ref: PictureRef) async -> Bool {
        await folder.has(ref.name, .pictures)
    }

    /// Those of them that lie there.
    func areKept(_ refs: [PictureRef]) async -> Set<PictureRef> {
        let isThere = await folder.has(all: refs.map { $0.name }, .pictures)
        return Set(zip(refs, isThere).filter { $0.1 }.map { $0.0 })
    }

    /// Into the phone's folder, and not into memory: for when somebody will want to see it. After everything that somebody waits for.
    /// False: the frame is still drawing it.
    func fetch(_ ref: PictureRef) async throws -> Bool {
        let started = turn, folder = self.folder
        let (path, query) = try request(for: ref)
        return try await queue.run(ref.name, isUrgent: false, order: 9) {
            guard started == turn else { throw CancellationError() }
            if await folder.has(ref.name, .pictures) { return true }
            let picture = try await ask(path, query)
            guard started == turn else { throw CancellationError() }
            guard picture.pendingFor == nil else {
                drawing[ref] = Date()
                return false
            }
            drawing[ref] = nil
            await folder.write(picture.data, ref.name, .pictures)
            return true
        }
    }

    /// The frame was asked for it a short time ago and is drawing it. Each time that it is asked it may begin anew.
    func isBeingDrawn(_ ref: PictureRef, now: Date) -> Bool {
        drawing[ref].map { abs(now.timeIntervalSince($0)) < 600 } ?? false
    }

    /// What was not there the last time may be there now.
    func forgetMisses() { drawing = [:] }

    /// Takes the files away that nobody will ask for any more: of a piece that is gone, or as it was before it changed.
    func keepOnly(_ galleries: [Gallery], _ pieces: [PieceKey: Piece], can: Set<String>) async {
        // An empty library is more likely a mistake than a frame without anything.
        guard !pieces.isEmpty else { return }
        let started = turn, folder = self.folder
        var refs = pieces.values.flatMap { [$0.small, $0.tile, $0.page] }
        for gallery in galleries {
            for cover in gallery.covers ?? [] {
                let t = PictureRef.stamp(cover.t)
                refs += [.small(cover.key, t: t), .tile(cover.key, t: t), .page(cover.key, t: t)]
            }
            if let ref = PictureRef(cover: gallery, can: can) { refs.append(ref) }
        }
        let names = refs.map { $0.name }, walls = pieces.keys.map { PictureRef.wall($0, stamp: "", width: nil).name }
        guard started == turn else { return }
        await folder.keepOnly(names, .pictures)
        await folder.keepOnly(walls, .walls)
    }

    // MARK: The pack

    /// What the phone has of it is in memory now.
    func packIsRead() async {
        await reading?.value
    }

    /// In how many seconds the frame has to be asked for the soft pictures of this library. 0: now. nil: there is no need to.
    func packWait(for library: PackLibrary, now: Date = Date()) async -> Double? {
        await packIsRead()
        guard let packs else { return nil }
        return await packs.wait(for: library, soft.pack, now: now)
    }

    func needsPack(for library: PackLibrary, now: Date = Date()) async -> Bool {
        await packWait(for: library, now: now) == 0
    }

    /// One try, which goes on where the last one broke off; so does the next one when this throws. `tell`: how many bytes are there, and
    /// how many it will be. `show`: the pictures themselves, each as soon as it is whole; after a break also those from before it.
    func loadPack(for library: PackLibrary, now: Date = Date(), _ tell: @escaping @MainActor @Sendable (Int, Int) -> Void,
                  show: (@MainActor @Sendable (PackNews) -> Void)? = nil) async throws {
        await packIsRead()
        guard let packs, let api else { throw FrameError.noAnswer }
        let started = turn
        let frame = try await api()
        let begun = await packs.open(isWatched: show != nil), mine = begun.turn
        do {
            let isNew = Mark(), onBytes = self.onBytes
            try await frame.pack(id: begun.id, from: begun.from, have: begun.have) { part in
                await onBytes?()
                switch part {
                case .head(let id, let from, let size):
                    guard try await packs.begin(id, from: from, size: size, mine) else { return false }
                    await isNew.set()
                    await tell(from, size)
                case .bytes(let data):
                    let (have, size) = try await packs.append(data, mine)
                    await tell(have, size)
                }
                if let show, let news = try await packs.news(mine) { await show(news) }
                return true
            }
            guard started == turn else { throw CancellationError() }
            guard await isNew.isSet else { return await packs.same(library, now: now) }
            let pack = try await packs.finish(library, mine, now: now)
            guard started == turn else { throw CancellationError() }
            soft.use(pack)
        } catch {
            // What has come is good for something already.
            if started == turn, !soft.pack.isWhole { await readPack() }
            if started == turn, (error as? FrameError) == .pinNeeded { onPINNeeded?() }
            throw error
        }
    }

    private func readPack() async {
        guard let packs else { return }
        let started = turn, pack = await packs.read()
        guard started == turn, !pack.records.isEmpty else { return }
        soft.use(pack)
    }

    /// Whether something has happened, told from somewhere else.
    private actor Mark {
        private(set) var isSet = false
        func set() { isSet = true }
    }

    // MARK: Clips

    /// With the mask of the clip, if it has one, already in the pictures.
    func frames(of clip: Clip) async throws -> Frames {
        let name = clip.url + "\0" + (clip.mask ?? "")
        if let known = clips.first(where: { $0.name == name }) { return known.frames }
        let mask = clip.mask.flatMap { PictureReader.bytes(ofDataURL: $0) }
        guard clip.mask == nil || mask != nil else { throw FrameError.unreadable }
        // Only then has another film another address.
        let isForGood = clip.url.contains("&v=") || clip.url.contains("?v=")
        let started = turn, folder = self.folder

        if isForGood, let data = await folder.read(clip.url, .clips), let frames = await PictureReader.frames(data, mask: mask),
           started == turn {
            return remember(frames, name)
        }
        guard started == turn else { throw CancellationError() }
        return try await queue.run(name, isUrgent: true, order: 4) {
            guard started == turn else { throw CancellationError() }
            if let known = clips.first(where: { $0.name == name }) { return known.frames }
            let data = try await ask(clip.url, []).data
            let read = await PictureReader.frames(data, mask: mask)
            try Task.checkCancellation()
            guard let frames = read else { throw FrameError.unreadable }
            guard started == turn else { throw CancellationError() }
            if isForGood { await folder.write(data, clip.url, .clips) }
            return remember(frames, name)
        }
    }

    // The clips of `moving`, each by its key and version, folded up as they came.

    func kept(_ clip: ClipRef) async -> Data? {
        let started = turn, data = await folder.read(clip.name, .clips)
        return started == turn ? data : nil
    }

    func areKept(_ clips: [ClipRef]) async -> [Bool] {
        await folder.has(all: clips.map { $0.name }, .clips)
    }

    /// Nobody waits for anything else.
    var hasRoomForClips: Bool { queue.isCalm && !isSyncing && mayGetClips?() ?? true }

    /// From the phone, or by `film` when its turn has come. For a tile in sight it throws a CancellationError also when something more
    /// important has come between.
    func fetch(_ clip: ClipRef, _ rank: PictureQueue.Rank, order: Int,
               _ film: @escaping @MainActor () async throws -> Data) async throws -> Data {
        let started = turn, folder = self.folder
        return try await queue.run(clip.name, rank, order: order) {
            guard started == turn else { throw CancellationError() }
            if let data = await folder.read(clip.name, .clips) { return data }
            guard rank == .later || hasRoomForClips else { throw CancellationError() }
            let data = rank == .later ? try await film() : try await queue.droppable(film)
            guard started == turn else { throw CancellationError() }
            await folder.write(data, clip.name, .clips)
            return data
        }
    }

    func remove(_ clip: ClipRef) async {
        await folder.remove(clip.name, .clips)
    }

    /// Those of another version go, and those of pieces that have none any more.
    func keepOnly(_ clips: [ClipRef]) async {
        await folder.keepOnly(clips.map { $0.name }, .clips)
    }

    // MARK: What is kept

    func bytesKept() async -> Int {
        await folder.bytes()
    }

    func clear() async {
        forgetAll()
        await folder.removeAll()
    }

    /// One picture from the frame. Not for the views: they `load`, and wait their turn.
    func ask(_ path: String, _ query: [(String, String)]) async throws -> Picture {
        guard let api else { throw FrameError.noAnswer }
        let picture = try await api().picture(path, query)
        received += picture.data.count
        return picture
    }

    // MARK: Inside

    /// What can be shown without asking the frame.
    private func fresh(_ ref: PictureRef) -> UIImage? {
        if let age = memory.age(ref.name), age < ref.lifetime { return memory.image(ref.name) }
        if let picture = pending[ref.name], picture.askAt > Date() { return picture.image }
        return nil
    }

    private func request(for ref: PictureRef) throws -> (path: String, query: [(String, String)]) {
        guard case .page(let key, _) = ref else { return ref.request }
        // /file gives a scene's program and a page's settings as readily as a picture.
        guard let entry = self.piece?(key), entry.isPicture else { throw PictureError.noLarger }
        if can?().contains("large") == true { return ref.request }
        guard let bytes = entry.size, bytes <= PictureStore.largestFile else { throw PictureError.noLarger }
        return (path: "/file", query: [("key", key)])
    }

    private func take(_ picture: Picture, _ image: UIImage, _ ref: PictureRef) async {
        if let wait = picture.pendingFor {
            let now = Date()
            // Of those that nobody asked for again in ten minutes nothing is left.
            pending = pending.filter { $0.value.askAt > now.addingTimeInterval(-600) }
            pending[ref.name] = Pending(image: image, askAt: now.addingTimeInterval(wait))
            return
        }
        pending[ref.name] = nil
        memory.put(image, ref.name)
        if ref.isForGood { await folder.write(picture.data, ref.name, .pictures) }
    }

    private func take(_ picture: Picture, _ image: UIImage, wallWith key: PieceKey, _ stamp: String, _ width: Int,
                      wasInSight: Bool) async throws {
        unsure = nil
        if let shown = picture.key {
            guard shown == key else { throw PictureError.anotherPiece }
            guard wasInSight, keepInMemory(image, wallWith: key, stamp, width) else { return }
            await folder.write(picture.data, PictureRef.wall(key, stamp: stamp, width: nil).name, .walls)
        } else if wasInSight, can?().contains("sharp") != true {
            // A frame with "sharp" would have named the piece, if the picture showed one.
            unsure = Unsure(key: key, stamp: stamp, width: width, data: picture.data, image: image, at: Date())
        }
    }

    /// False: there is a sharper one of the same state, which stays.
    private func keepInMemory(_ image: UIImage, wallWith key: PieceKey, _ stamp: String, _ width: Int) -> Bool {
        if let last = walls[key], last.stamp == stamp, last.width > width { return false }
        walls[key] = (stamp: stamp, width: width)
        memory.put(image, PictureRef.wall(key, stamp: stamp, width: width).name)
        return true
    }

    /// The last two: the one that plays, and the one before it.
    private func remember(_ frames: Frames, _ name: String) -> Frames {
        clips.removeAll { $0.name == name }
        clips = Array(clips.suffix(1)) + [(name: name, frames: frames)]
        return frames
    }

    private func forgetMemory() {
        memory.removeAll()
        clips = []
    }

    private func forgetAll() {
        forgetMemory()
        pending = [:]
        drawing = [:]
        walls = [:]
        unsure = nil
    }
}

/// The decoded pictures, up to so many bytes; what was not looked at for longest goes first. Not an NSCache, which iOS empties when the app
/// is left: the tiles would be gone on the way back.
private struct PictureMemory {
    private struct Entry {
        let image: UIImage
        let bytes: Int
        let at: Date
        var use: Int
    }

    private var entries: [String: Entry] = [:]
    private var bytes = 0
    private var uses = 0
    private let limit: Int

    init(limit: Int) { self.limit = limit }

    mutating func image(_ name: String) -> UIImage? {
        uses += 1
        entries[name]?.use = uses
        return entries[name]?.image
    }

    /// In seconds.
    func age(_ name: String) -> Double? {
        entries[name].map { -$0.at.timeIntervalSinceNow }
    }

    mutating func put(_ image: UIImage, _ name: String) {
        remove(name)
        let size = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
        uses += 1
        entries[name] = Entry(image: image, bytes: size, at: Date(), use: uses)
        bytes += size
        // The newest stays, however large it is.
        while bytes > limit, entries.count > 1, let oldest = entries.min(by: { $0.value.use < $1.value.use }) {
            remove(oldest.key)
        }
    }

    mutating func removeAll() {
        entries = [:]
        bytes = 0
    }

    private mutating func remove(_ name: String) {
        if let gone = entries.removeValue(forKey: name) { bytes -= gone.bytes }
    }
}
