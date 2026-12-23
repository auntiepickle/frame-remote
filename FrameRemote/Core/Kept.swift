import CryptoKit
import Foundation

/// The files kept for one frame, so that the app opens on what it last knew. iOS may clear them, and nothing here is needed.
///
/// `/wall.json` and `/settings.json` are never written here: the first can name people. The state is written as
/// `FrameState.forKeeping`.
struct Kept: Sendable {
    /// Counted up when a type that is kept here changes. An older copy is then not read, and neither is its tag: with it the frame
    /// would answer "not changed", and the new fields would stay empty for ever.
    static let format = 1

    let folder: URL
    private let frame: UUID

    init(frame: UUID, in caches: URL = .cachesDirectory) {
        self.frame = frame
        folder = caches.appending(path: frame.uuidString, directoryHint: .isDirectory)
    }

    /// nil: there is none, it cannot be read, or it is another frame's.
    func read<T: Decodable>(_ type: T.Type, _ name: String) -> (value: T, etag: String?, at: Date)? {
        guard let bytes = try? Data(contentsOf: file(name)),
              let entry = try? PropertyListDecoder().decode(Entry.self, from: bytes),
              entry.format == Kept.format, entry.frame == frame, entry.name == name,
              let value = try? JSONDecoder().decode(type, from: entry.data) else { return nil }
        return (value: value, etag: entry.etag, at: entry.at)
    }

    /// A write that fails costs only the next quick start.
    func write<T: Encodable>(_ value: T, etag: String?, _ name: String) {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? JSONEncoder().encode(value) else { return }
        let entry = Entry(format: Kept.format, frame: frame, name: name, at: Date(), etag: etag, data: data)
        guard makeFolder(), let bytes = try? encoder.encode(entry) else { return }
        try? bytes.write(to: file(name), options: .atomic)
    }

    func removeAll() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// All in one file, so that a tag never stands beside the document of another moment.
    private struct Entry: Codable {
        let format: Int
        let frame: UUID
        let name: String
        let at: Date
        let etag: String?
        let data: Data
    }

    /// Hashed, because a name may hold a piece's key, with slashes and of any length.
    private func file(_ name: String) -> URL {
        let hash = SHA256.hash(data: Data(name.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appending(path: hash, directoryHint: .notDirectory)
    }

    private func makeFolder() -> Bool {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // iOS leaves out the caches' folder by itself, but the folder comes from outside.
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
