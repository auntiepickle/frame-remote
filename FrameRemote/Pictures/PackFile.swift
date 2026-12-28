import Foundation

/// The pack of one frame on the phone: the whole one, and beside it the one that is on its way, which goes on where the link broke. It
/// lies where iOS does not clear it, because without it every start would begin with empty fields; and it is left out of the backup.
actor PackFile {
    /// What stands beside the bytes. Written before a new part begins and after a whole one lies in its place, so that a name never
    /// stands beside the bytes of another pack.
    private struct About: Codable {
        var whole: String? = nil
        /// `PackLibrary.tag` of the library that was seen last, and when it was first seen like this.
        var library: String? = nil
        var changedAt: Date? = nil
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
    /// Somebody looks at the pictures while they come.
    private var reader: PackReader?
    private var fresh: [PackNews.Record] = []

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

    /// The whole one, and laid over it what has come of the next. A damaged one is good for what can be read of it, and is taken away, so
    /// that the frame is asked for it as if there were none.
    func read() -> PicturePack {
        let data = try? Data(contentsOf: whole)
        var pack = data.flatMap { PicturePack($0) } ?? PicturePack()
        if data != nil, !pack.isWhole {
            try? FileManager.default.removeItem(at: whole)
            about.whole = nil
            save()
        }
        if about.part != nil, let new = (try? Data(contentsOf: part)).flatMap({ PicturePack($0) }) { pack.take(new) }
        return pack
    }

    /// In how many seconds the frame has to be asked. 0: now. nil: no picture is missing or out of date. A few minutes after a change the
    /// frame has built its pack anew, and if it has not, each wait is twice as long as the one before, up to an hour.
    func wait(for library: PackLibrary, _ pack: PicturePack, now: Date) -> Double? {
        note(library, now)
        guard about.whole != nil, FileManager.default.fileExists(atPath: path(whole)) else { return 0 }
        let isLacking = library.times.contains { name, t in
            guard let record = pack.records[name] else { return true }
            // One without a time: a web page.
            return t != 0 && record.t != t
        }
        guard isLacking else { return nil }
        let changedAt = about.changedAt ?? about.askedAt ?? .distantPast
        guard let askedAt = about.askedAt, askedAt >= changedAt else {
            return left(PackFile.soon, since: changedAt, now)
        }
        return left(min(3600, max(PackFile.soon, askedAt.timeIntervalSince(changedAt))), since: askedAt, now)
    }

    private static let soon = 180.0

    private func left(_ wait: Double, since: Date, _ now: Date) -> Double {
        let past = now.timeIntervalSince(since)
        // The clock was set back.
        return past < 0 ? 0 : max(0, wait - past)
    }

    private func note(_ library: PackLibrary, _ now: Date) {
        guard about.library != library.tag else { return }
        // The first one has not changed: its time runs from when the frame was asked.
        if about.library != nil { about.changedAt = now }
        about.library = library.tag
        save()
    }

    // MARK: Writing

    /// Whoever fetches, first of all: his number for everything that follows, and where the frame shall begin. `have`: the name of the
    /// whole one, if nothing has to be gone on with. `isWatched`: `news` will be asked for.
    func open(isWatched: Bool = false) -> (turn: Int, id: String?, from: Int, have: String?) {
        turn += 1
        reader = isWatched ? PackReader() : nil
        fresh = []
        close()
        guard let id = about.part, let here = self.size(of: part), here > 0, here < about.size else {
            return (turn, nil, 0, self.size(of: whole) == nil ? nil : about.whole)
        }
        return (turn, id, here, nil)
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
        if reader != nil {
            // What came before the link broke counts, too.
            reader = PackReader()
            fresh = []
            if from > 0, let here = try? Data(contentsOf: part) { look(at: here) }
        }
        return true
    }

    /// How many are there now, of how many.
    func append(_ data: Data, _ turn: Int) throws -> (have: Int, size: Int) {
        try check(turn)
        guard let handle else { throw FrameError.unreadable }
        try handle.write(contentsOf: data)
        bytes += data.count
        look(at: data)
        return (min(bytes, about.size), about.size)
    }

    /// The records that have become whole since the last call. nil: nobody watches, or not even the head is here.
    func news(_ turn: Int) throws -> PackNews? {
        try check(turn)
        guard let reader, let total = reader.total else { return nil }
        defer { fresh = [] }
        return PackNews(total: total, have: reader.have, records: fresh)
    }

    private func look(at data: Data) {
        guard let new = reader?.take(data) else { return }
        fresh += new
    }

    /// The answer has ended. If all has come it takes the place of the last one, and from that keeps the pieces of the library that the
    /// new one does not have. Throws `.noAnswer` when something is missing: then it goes on the next time.
    func finish(_ library: PackLibrary, _ turn: Int, now: Date) throws -> PicturePack {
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
        same(library, now: now)
        return pack
    }

    /// The frame has no other one for this library.
    func same(_ library: PackLibrary, now: Date) {
        note(library, now)
        if about.changedAt == nil { about.changedAt = now }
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
