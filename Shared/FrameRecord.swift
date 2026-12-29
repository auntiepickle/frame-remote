import Foundation

/// A frame this phone knows. The PIN is not in it: that is in the Keychain.
struct FrameRecord: Codable, Identifiable, Equatable, Sendable {
    /// What a frame is called to which nobody has given a name.
    static let unnamed = "My frame"

    /// The phone's own; the Keychain and the kept files go by it.
    var id = UUID()
    /// `app.name`, or `unnamed`.
    var name: String
    var home: FrameAddress
    var away: FrameAddress?
    /// Its number in the network at home, when it was found by that: the name in `home` stays, for a router may give out another number.
    var number: FrameAddress?
    /// `app.id`, once the frame tells it.
    var frameID: String?
    /// The one that answered last: uploads go there.
    var lastAddress: FrameAddress?
    /// What hung before the last Hang, until "Put back"; [] = everything. Here, not in the kept files: iOS may clear those.
    var formerWall: [String]?

    /// Every way to it, each once.
    var addresses: [FrameAddress] {
        var all = [home]
        for address in [number, away].compactMap({ $0 }) where !all.contains(address) { all.append(address) }
        return all
    }
}

/// The frames this phone knows. The share sheet and Siri's actions read it, too.
struct FrameBook {
    private let defaults: UserDefaults
    private static let framesKey = "frames"
    private static let currentKey = "currentFrame"

    /// A record that cannot be read costs only itself.
    private struct Entry: Decodable {
        let record: FrameRecord?
        init(from decoder: Decoder) throws { record = try? FrameRecord(from: decoder) }
    }

    init(_ defaults: UserDefaults = Places.defaults) {
        self.defaults = defaults
    }

    var frames: [FrameRecord] {
        get {
            guard let data = defaults.data(forKey: FrameBook.framesKey),
                  let kept = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
            return kept.compactMap { $0.record }
        }
        nonmutating set {
            // Everything kept for a frame goes by its id, so no two records may have the same.
            var seen: Set<UUID> = []
            let records = newValue.filter { seen.insert($0.id).inserted }
            guard let data = try? JSONEncoder().encode(records) else { return }
            defaults.set(data, forKey: FrameBook.framesKey)
            if let id = currentID, !seen.contains(id) { currentID = nil }
        }
    }

    var currentID: UUID? {
        get { defaults.string(forKey: FrameBook.currentKey).flatMap { UUID(uuidString: $0) } }
        nonmutating set {
            if let newValue {
                defaults.set(newValue.uuidString, forKey: FrameBook.currentKey)
            } else {
                defaults.removeObject(forKey: FrameBook.currentKey)
            }
        }
    }

    /// The chosen frame, else the first one there is.
    var current: FrameRecord? {
        let all = frames
        let id = currentID
        return all.first { $0.id == id } ?? all.first
    }
}
