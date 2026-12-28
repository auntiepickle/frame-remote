import Foundation

/// What the frame says of one clip: a few moving seconds of a piece, without sound.
struct ClipEntry: Equatable, Sendable {
    /// Of its content: another clip has another version, and the same one is the same bytes for ever.
    var version: String
    /// 0: the frame did not say how many.
    var bytes = 0
    var milliseconds = 0
    /// One dot for each cell of a grid: to be enlarged with hard edges.
    var isCells = false
}

/// GET /clips.json: every piece that has a clip. The key of a cartridge's is the arcade's, "@", and the cartridge.
struct ClipList: Equatable, Sendable {
    var clips: [PieceKey: ClipEntry]

    static func key(_ arcade: PieceKey, cartridge: String) -> PieceKey { arcade + "@" + cartridge }
}

extension ClipList: Codable {
    private enum CodingKeys: String, CodingKey { case clips }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        clips = try fields.decode([String: JSONValue].self, forKey: .clips).compactMapValues { ClipEntry($0) }
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(clips.mapValues { $0.values }, forKey: .clips)
    }
}

extension ClipEntry {
    /// A row of values. More of them may come one day, and those that are missing cost only what they say; without a version there is no
    /// clip that could be asked for.
    fileprivate init?(_ value: JSONValue) {
        guard let values = value.asList, let version = values.first?.asText, !version.isEmpty else { return nil }
        func number(_ at: Int) -> Int {
            guard values.indices.contains(at), let number = values[at].asNumber else { return 0 }
            return max(0, Int(exactly: number.rounded()) ?? 0)
        }
        self.init(version: version, bytes: number(1), milliseconds: number(2),
                  isCells: number(3) == 1 || values.indices.contains(3) && values[3].asBool == true)
    }

    fileprivate var values: [JSONValue] {
        [.string(version), .number(Double(bytes)), .number(Double(milliseconds)), .number(isCells ? 1 : 0)]
    }
}

/// One clip as it is now.
struct ClipRef: Hashable, Sendable {
    var key: PieceKey
    var version: String

    /// Of its file on the phone.
    var name: String { ["clip", key, version].joined(separator: "\0") }
}
