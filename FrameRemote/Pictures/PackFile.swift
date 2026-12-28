import Foundation

/// The pack of one frame on the phone: the whole one, and beside it the one that is on its way, which goes on where the link broke. It
/// lies where iOS does not clear it, because without it every start would begin with empty fields; and it is left out of the backup.
actor PackFile {
    /// What stands beside the bytes. Written before a new part begins and after a whole one lies in its place, so that a name never
    /// stands beside the bytes of another pack.
    private struct About: Codable {
        var whole: String? = nil
        /// `PackLibrary.tag` of the library that it was asked for with.
        var library: String? = nil
        var askedAt: Date? = nil
        var part: String? = nil
        var size = 0
    }

    private let folder: URL
    private var about: About
    /// Counted up with everyone who fetches: whoever was there before writes no more.
    private var turn = 0
    private var bytes = 0
    private var handle: FileHandle?

    init(_ folder: URL) {
        self.folder = folder
        let file = folder.appending(path: "about", directoryHint: .notDirectory)
        let kept = (try? Data(contentsOf: file)).flatMap { try? PropertyListDecoder().decode(About.self, from: $0) }
        about = kept ?? About()
    }

    /// Each frame has its own.
    static func place(of frame: UUID) -> URL {
        Places.folder.appending(path: "packs/" + frame.uuidString, directoryHint: .isDirectory)
    }

    static func isThere(for frame: UUID) -> Bool {
        let file = place(of: frame).appending(path: "whole", directoryHint: .notDirectory)
        return FileManager.default.fileExists(atPath: file.path(percentEncoded: false))
    }

    private var whole: URL { folder.appending(path: "whole", directoryHint: .notDirectory) }
    private var part: URL { folder.appending(path: "part", directoryHint: .notDirectory) }

    // MARK: Reading

    /// The whole one, and laid over it what has come of the next.
    func read() -> PicturePack {
        var pack = (try? Data(contentsOf: whole)).flatMap { PicturePack($0) } ?? PicturePack()
        if about.part != nil, let new = (try? Data(contentsOf: part)).flatMap({ PicturePack($0) }) { pack.take(new) }
        return pack
    }

    /// Whether the frame has to be asked again. One in which a picture is missing is asked for once an hour: by then it may be drawn.
    func isOld(for library: PackLibrary, _ pack: PicturePack, now: Date = Date()) -> Bool {
        guard about.whole != nil, about.library == library.tag, FileManager.default.fileExists(atPath: path(whole)) else { return true }
        let isLacking = library.times.contains { pack.records[$0.key]?.t != $0.value }
        return isLacking && (about.askedAt.map { now.timeIntervalSince($0) > 3600 || $0 > now } ?? true)
    }

    // MARK: Writing

    /// Whoever fetches, first of all: his number for everything that follows, and where the frame shall begin.
    func open() -> (turn: Int, id: String?, from: Int) {
        turn += 1
        close()
        guard let id = about.part, let here = self.size(of: part), here > 0, here < about.size else { return (turn, nil, 0) }
        return (turn, id, here)
    }

    /// The frame has said what comes. False: it is the one that is here already.
    func begin(_ id: String, from: Int, size: Int, _ turn: Int) throws -> Bool {
        try check(turn)
        if from == 0, id == about.whole, self.size(of: whole) != nil {
            forgetPart()
            save()
            return false
        }
        guard makeFolder() else { throw FrameError.unreadable }
        if from > 0 {
            guard id == about.part, let here = self.size(of: part), here >= from else {
                forgetPart()
                save()
                throw FrameError.unreadable
            }
        } else {
            forgetPart()
            about.part = id
            about.size = size
            save()
            guard FileManager.default.createFile(atPath: path(part), contents: nil) else { throw FrameError.unreadable }
        }
        let handle = try FileHandle(forWritingTo: part)
        try handle.truncate(atOffset: UInt64(from))
        try handle.seek(toOffset: UInt64(from))
        self.handle = handle
        bytes = from
        return true
    }

    /// How many are there now, of how many.
    func append(_ data: Data, _ turn: Int) throws -> (have: Int, size: Int) {
        try check(turn)
        guard let handle else { throw FrameError.unreadable }
        try handle.write(contentsOf: data)
        bytes += data.count
        return (min(bytes, about.size), about.size)
    }

    /// The answer has ended. If all has come it takes the place of the last one, and from that keeps the pieces of the library that the
    /// new one does not have. Throws `.noAnswer` when something is missing: then it goes on the next time.
    func finish(_ library: PackLibrary, _ turn: Int) throws -> PicturePack {
        try check(turn)
        close()
        guard let id = about.part, let data = try? Data(contentsOf: part), data.count >= about.size else { throw FrameError.noAnswer }
        guard var pack = PicturePack(data), pack.isWhole else {
            // Going on with it would never mend it.
            forgetPart()
            save()
            throw FrameError.unreadable
        }
        if let old = (try? Data(contentsOf: whole)).flatMap({ PicturePack($0) }) { pack.fill(from: old, Set(library.times.keys)) }
        // Until the new one has its name again, it has none.
        about.whole = nil
        save()
        try pack.bytes.write(to: whole, options: .atomic)
        forgetPart()
        about.whole = id
        same(library)
        return pack
    }

    /// The frame has no other one for this library.
    func same(_ library: PackLibrary, now: Date = Date()) {
        about.library = library.tag
        about.askedAt = now
        save()
    }

    /// Nobody writes any more.
    func close() {
        try? handle?.close()
        handle = nil
    }

    func removeAll() {
        turn += 1
        close()
        about = About()
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: Inside

    private func check(_ turn: Int) throws {
        guard turn == self.turn else { throw CancellationError() }
    }

    private func forgetPart() {
        close()
        try? FileManager.default.removeItem(at: part)
        about.part = nil
        about.size = 0
        bytes = 0
    }

    private func save() {
        guard makeFolder(), let data = try? PropertyListEncoder().encode(about) else { return }
        try? data.write(to: folder.appending(path: "about", directoryHint: .notDirectory), options: .atomic)
    }

    private func path(_ url: URL) -> String { url.path(percentEncoded: false) }

    private func size(of url: URL) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: path(url)))?[.size] as? Int
    }

    private func makeFolder() -> Bool {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var marked = folder
            try marked.setResourceValues(values)
            return true
        } catch {
            return false
        }
    }
}
