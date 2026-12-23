import Foundation

/// The photos on their way, on disk: a folder for each, with the file and `item.json`.
///
/// The app and its share sheet both write here. There is no list that both would change. A folder is filled under another name
/// and then renamed, so that nobody meets half of one.
struct OutboxFiles: Sendable {
    private let folder: URL
    private static let itemName = "item.json"
    private static let unfinished = "new-"

    init(folder: URL = Places.folder.appending(path: "outbox", directoryHint: .isDirectory)) {
        self.folder = folder
    }

    /// The oldest first.
    func items() -> [Outgoing] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        let items = names.compactMap { name -> Outgoing? in
            guard let id = UUID(uuidString: name), let data = try? Data(contentsOf: itemFile(id)),
                  let item = try? JSONDecoder().decode(Outgoing.self, from: data), item.id == id else { return nil }
            return item
        }
        return items.sorted { ($0.addedAt, $0.id.uuidString) < ($1.addedAt, $1.id.uuidString) }
    }

    /// Takes a copy of the file; what becomes of the original is for the caller to say.
    func add(_ item: Outgoing, file: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var marked = folder
        try? marked.setResourceValues(values)

        let new = folder.appending(path: OutboxFiles.unfinished + item.id.uuidString, directoryHint: .isDirectory)
        do {
            try manager.createDirectory(at: new, withIntermediateDirectories: false)
            // The ending stays, because a player goes by it.
            let ending = file.pathExtension.isEmpty ? "" : "." + file.pathExtension.lowercased()
            try manager.copyItem(at: file, to: new.appending(path: "file" + ending, directoryHint: .notDirectory))
            try JSONEncoder().encode(item).write(to: new.appending(path: OutboxFiles.itemName, directoryHint: .notDirectory))
            try manager.moveItem(at: new, to: itemFolder(item.id))
        } catch {
            try? manager.removeItem(at: new)
            throw error
        }
    }

    /// Throws for one that was removed meanwhile, and does not bring it back.
    func update(_ item: Outgoing) throws {
        try JSONEncoder().encode(item).write(to: itemFile(item.id), options: .atomic)
    }

    func remove(_ id: UUID) {
        try? FileManager.default.removeItem(at: itemFolder(id))
    }

    /// The photo alone: once it has arrived, only what became of it is still wanted.
    func removeFile(of id: UUID) {
        guard let file = self.file(of: id) else { return }
        try? FileManager.default.removeItem(at: file)
    }

    func file(of id: UUID) -> URL? {
        let inside = try? FileManager.default.contentsOfDirectory(at: itemFolder(id), includingPropertiesForKeys: nil)
        return inside?.first { $0.deletingPathExtension().lastPathComponent == "file" }
    }

    /// What a program left that was stopped in the middle of `add`. A day is long enough for any that is still at it.
    func removeUnfinished(olderThan age: TimeInterval = 86400) {
        let inside = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])
        for left in inside ?? [] where left.lastPathComponent.hasPrefix(OutboxFiles.unfinished) {
            let made = (try? left.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
            if made.timeIntervalSinceNow < -age { try? FileManager.default.removeItem(at: left) }
        }
    }

    private func itemFolder(_ id: UUID) -> URL {
        folder.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    private func itemFile(_ id: UUID) -> URL {
        itemFolder(id).appending(path: OutboxFiles.itemName, directoryHint: .notDirectory)
    }
}
