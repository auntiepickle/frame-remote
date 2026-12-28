import CryptoKit
import Foundation

/// The files of the pictures of one frame, inside the folder that iOS may clear. What was not looked at for longest goes first.
actor PictureFolder {
    enum Part: String, CaseIterable, Sendable {
        /// Thumbnails and covers.
        case pictures
        case clips
        /// The wall as it looked with a piece on it, one for each.
        case walls
    }

    struct Limits: Sendable {
        var pictures = 150_000_000
        var clips = 40_000_000
        /// Not bytes but pieces.
        var walls = 30
    }

    private struct File {
        var bytes: Int
        var usedAt: Date
    }

    private let folder: URL
    private let limits: Limits
    /// What is there, by the names of the files; read from the disk once.
    private var known: [Part: [String: File]] = [:]

    init(_ folder: URL, limits: Limits = Limits()) {
        self.folder = folder
        self.limits = limits
    }

    func read(_ name: String, _ part: Part) -> Data? {
        let file = PictureFolder.file(name)
        guard files(part)[file] != nil else { return nil }
        let url = place(part).appending(path: file, directoryHint: .notDirectory)
        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            // iOS has cleared it.
            known[part]?[file] = nil
            return nil
        }
        let now = Date()
        known[part]?[file]?.usedAt = now
        try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: url.path(percentEncoded: false))
        return data
    }

    /// Without looking at it: it does not count as used.
    func has(_ name: String, _ part: Part) -> Bool {
        files(part)[PictureFolder.file(name)] != nil
    }

    func has(all names: [String], _ part: Part) -> [Bool] {
        let known = files(part)
        return names.map { known[PictureFolder.file($0)] != nil }
    }

    /// One that fails costs only another request later.
    func write(_ data: Data, _ name: String, _ part: Part) {
        let file = PictureFolder.file(name)
        let folder = place(part)
        _ = files(part)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: folder.appending(path: file, directoryHint: .notDirectory), options: .atomic)
        } catch {
            return
        }
        known[part]?[file] = File(bytes: data.count, usedAt: Date())
        makeRoom(part)
    }

    func remove(_ name: String, _ part: Part) {
        let file = PictureFolder.file(name)
        try? FileManager.default.removeItem(at: place(part).appending(path: file, directoryHint: .notDirectory))
        if known[part] != nil { known[part]?[file] = nil }
    }

    func bytes() -> Int {
        Part.allCases.reduce(0) { $0 + PictureFolder.sum(files($1)) }
    }

    func keepOnly(_ names: [String], _ part: Part) {
        let wanted = Set(names.map { PictureFolder.file($0) })
        for file in files(part).keys where !wanted.contains(file) {
            try? FileManager.default.removeItem(at: place(part).appending(path: file, directoryHint: .notDirectory))
            known[part]?[file] = nil
        }
    }

    func removeAll() {
        for part in Part.allCases {
            try? FileManager.default.removeItem(at: place(part))
            known[part] = [:]
        }
    }

    private func makeRoom(_ part: Part) {
        let all = files(part)
        var over: Int
        switch part {
        case .pictures: over = PictureFolder.sum(all) - limits.pictures
        case .clips: over = PictureFolder.sum(all) - limits.clips
        case .walls: over = all.count - limits.walls
        }
        guard over > 0 else { return }
        // A little more than needed, so that not every new picture has to look for the oldest one.
        if part == .pictures { over += limits.pictures / 20 }
        for (file, about) in all.sorted(by: { $0.value.usedAt < $1.value.usedAt }) {
            guard over > 0 else { return }
            try? FileManager.default.removeItem(at: place(part).appending(path: file, directoryHint: .notDirectory))
            known[part]?[file] = nil
            over -= part == .walls ? 1 : about.bytes
        }
    }

    private func files(_ part: Part) -> [String: File] {
        if let files = known[part] { return files }
        var files: [String: File] = [:]
        let wanted: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: place(part), includingPropertiesForKeys: Array(wanted))) ?? []
        for url in urls {
            let values = try? url.resourceValues(forKeys: wanted)
            files[url.lastPathComponent] = File(bytes: values?.fileSize ?? 0, usedAt: values?.contentModificationDate ?? .distantPast)
        }
        known[part] = files
        return files
    }

    private func place(_ part: Part) -> URL {
        folder.appending(path: part.rawValue, directoryHint: .isDirectory)
    }

    private static func sum(_ files: [String: File]) -> Int {
        files.values.reduce(0) { $0 + $1.bytes }
    }

    /// Hashed, because a name holds a piece's key, with slashes and of any length.
    private static func file(_ name: String) -> String {
        SHA256.hash(data: Data(name.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
