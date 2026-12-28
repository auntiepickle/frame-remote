import Foundation

/// Where clips come from. This is the seam for a second place that has them larger: it is another ClipSource, which `ClipShelf` asks before
/// the frame. Its versions are its own, and if its files are no animated WebP, `ClipReel` is the one place that has to learn to read them.
@MainActor
protocol ClipSource: AnyObject {
    func list(etag: String?) async throws -> Wanted<ClipList>
    /// The bytes of the file.
    func film(_ ref: ClipRef) async throws -> Data
}

/// The frame itself.
final class FrameClips: ClipSource {
    private weak var pictures: PictureStore?

    init(_ pictures: PictureStore) { self.pictures = pictures }

    func list(etag: String?) async throws -> Wanted<ClipList> {
        guard let api = pictures?.api else { throw FrameError.noAnswer }
        return try await api().clips(etag: etag)
    }

    func film(_ ref: ClipRef) async throws -> Data {
        guard let pictures else { throw FrameError.noAnswer }
        let film = try await pictures.ask("/clip.webp", [("key", ref.key), ("v", ref.version)])
        // Its tag is its version. Where the frame has another one by now, it sends that.
        if let tag = film.etag, tag != "\"\(ref.version)\"" { throw ClipError.changed }
        return film.data
    }
}

enum ClipError: Error, Equatable {
    /// The list does not have it, or the frame said that there is none.
    case missing
    /// What came is not what the list says: it has another one by now.
    case changed
}

/// Which pieces of one frame have a clip, and their files. The list is kept on the phone, and so what moved the last time moves at once.
@MainActor @Observable
final class ClipShelf {
    private(set) var list: [PieceKey: ClipEntry] = [:]
    /// The list is from this start of the app, and not from the phone.
    @ObservationIgnored private(set) var isRenewed = false
    /// There is a list, be it an old one.
    @ObservationIgnored private(set) var isKnown = false
    @ObservationIgnored weak var pictures: PictureStore?
    @ObservationIgnored var source: (any ClipSource)?
    @ObservationIgnored private var kept: Kept?
    @ObservationIgnored private var etag: String?
    /// Those that are not to be had, or not to be read, as long as the list stays as it is.
    @ObservationIgnored private var without: Set<ClipRef> = []
    /// Those that failed again and again, and are passed over when clips come for later.
    @ObservationIgnored private var passed: Set<ClipRef> = []
    @ObservationIgnored private var strikes: [ClipRef: Int] = [:]
    @ObservationIgnored private var asking: Task<Bool, Never>?
    /// Counted up with every other frame.
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private let pause: @MainActor (Duration) async throws -> Void

    private nonisolated static let name = "clips"
    /// Nothing that belongs into a list is that large.
    private static let largest = 2_000_000
    /// So long a tile waits before it asks for its clip: a list that runs on leaves nothing under way, and the stills go first.
    static let calm = 1.0
    /// How often it looks then whether anything more important is on its way.
    private static let look = 0.25

    init(pause: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) { self.pause = pause }

    /// Another frame, or none.
    func use(_ kept: Kept?) {
        turn += 1
        self.kept = kept
        asking = nil
        forgetFailures()
        isRenewed = false
        let old = kept?.read(ClipList.self, ClipShelf.name)
        isKnown = old != nil
        etag = old?.etag
        list = old?.value.clips ?? [:]
    }

    func ref(of key: PieceKey) -> ClipRef? { list[key].map { ClipRef(key: key, version: $0.version) } }

    // MARK: The list

    /// Asks the frame, which mostly says that nothing has changed. False: it did not answer.
    @discardableResult
    func refresh() async -> Bool {
        if let asking { return await asking.value }
        let mine = turn, task = Task { await self.read(mine) }
        asking = task
        let isRead = await task.value
        if mine == turn { asking = nil }
        return isRead
    }

    private func read(_ mine: Int) async -> Bool {
        guard let pictures, let source, pictures.can?().contains("clips") == true else {
            // An older frame, or one that has got an older system again.
            if !list.isEmpty { list = [:] }
            isKnown = false
            etag = nil
            return true
        }
        do {
            let answer = try await source.list(etag: isKnown ? etag : nil)
            guard mine == turn else { return false }
            isRenewed = true
            guard case .new(let new, let etag) = answer else { return true }
            self.etag = etag
            isKnown = true
            forgetFailures()
            if list != new.clips { list = new.clips }
            if let kept { Task.detached { kept.write(new, etag: etag, ClipShelf.name) } }
            // None at all: somebody has turned them off on the frame, and may turn them on again.
            if !new.clips.isEmpty { await pictures.keepOnly(new.clips.map { ClipRef(key: $0.key, version: $0.value.version) }) }
            return true
        } catch {
            return false
        }
    }

    // MARK: The files

    /// For a tile in sight: from the phone, or after a moment from the frame. nil: there is none now.
    func film(_ ref: ClipRef, mayFetch: Bool) async -> Data? {
        guard !without.contains(ref) else { return nil }
        if let data = await pictures?.kept(ref) { return data }
        guard mayFetch, has(ref), (try? await pause(.seconds(ClipShelf.calm))) != nil else { return nil }
        return try? await fetchInSight(ref)
    }

    /// Whatever is more important goes first, and drops this one, which then begins again before the others that wait.
    private func fetchInSight(_ ref: ClipRef) async throws -> Data {
        let mine = turn
        var order = 1
        while mine == turn, has(ref), let pictures {
            while !pictures.hasRoomForClips {
                try await pause(.seconds(ClipShelf.look))
                // The quiet filling may have brought it meanwhile, also from a frame that can make no pack.
                if await pictures.areKept([ref]) == [true], let data = await pictures.kept(ref) { return data }
            }
            do {
                return try await fetch(ref, .clip, order: order)
            } catch is CancellationError {
                try Task.checkCancellation()
                order = 0
                try await pause(.seconds(ClipShelf.look))
            }
        }
        throw ClipError.missing
    }

    /// Those of them that are still to be fetched, in this order.
    func missing(_ refs: [ClipRef]) async -> [ClipRef] {
        let wanted = refs.filter { has($0) && !passed.contains($0) }
        guard let pictures, !wanted.isEmpty else { return [] }
        let isThere = await pictures.areKept(wanted)
        return zip(wanted, isThere).filter { !$0.1 }.map { $0.0 }
    }

    /// For later. The queue lets no more than two of them set out at once. Gives those that failed; what the frame does not have is no
    /// failure. Throws only when it was cancelled.
    func fetch(all refs: [ClipRef]) async throws -> [ClipRef] {
        let failed = await withTaskGroup(of: ClipRef?.self) { group in
            for ref in refs {
                group.addTask { @MainActor in
                    do {
                        _ = try await self.fetch(ref, .later, order: 10)
                        return nil
                    } catch {
                        return error is ClipError ? nil : ref
                    }
                }
            }
            var failed: [ClipRef] = []
            for await ref in group { if let ref { failed.append(ref) } }
            return failed
        }
        try Task.checkCancellation()
        return failed
    }

    /// It failed also by itself, while others came. After the second time it is passed over until the next list.
    func strike(_ ref: ClipRef) {
        strikes[ref, default: 0] += 1
        if strikes[ref, default: 0] > 1 { passed.insert(ref) }
    }

    private func forgetFailures() {
        without = []
        passed = []
        strikes = [:]
    }

    /// Its file cannot be read.
    func drop(_ ref: ClipRef) {
        without.insert(ref)
        guard let pictures else { return }
        Task { await pictures.remove(ref) }
    }

    private func has(_ ref: ClipRef) -> Bool { list[ref.key]?.version == ref.version && !without.contains(ref) }

    private func fetch(_ ref: ClipRef, _ rank: PictureQueue.Rank, order: Int) async throws -> Data {
        guard has(ref), let entry = list[ref.key], entry.bytes <= ClipShelf.largest, let pictures, let source else {
            throw ClipError.missing
        }
        let mine = turn
        do {
            return try await pictures.fetch(ref, rank, order: order) {
                let data = try await source.film(ref)
                guard entry.bytes == 0 || data.count == entry.bytes else { throw ClipError.changed }
                return data
            }
        } catch {
            guard mine == turn else { throw error }
            if (error as? ClipError) == .changed {
                without.insert(ref)
                isRenewed = false
            } else if case .refused? = error as? FrameError {
                without.insert(ref)
                throw ClipError.missing
            }
            throw error
        }
    }
}

/// In which order the clips come that nobody waits for: as the stills do, and then those of which no list of pieces knows.
enum ClipPlan {
    static func order(_ list: [PieceKey: ClipEntry], _ stills: [PictureRef]) -> [ClipRef] {
        var seen: Set<PieceKey> = []
        let first = stills.compactMap { $0.piece }.filter { list[$0] != nil && seen.insert($0).inserted }
        let rest = list.keys.filter { !seen.contains($0) }.sorted()
        return (first + rest).compactMap { key in list[key].map { ClipRef(key: key, version: $0.version) } }
    }
}
