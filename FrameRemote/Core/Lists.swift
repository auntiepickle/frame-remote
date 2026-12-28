import Foundation

// The frame's lists, as it sends them and in its order. No group, gallery, filter or style is known to the app by name.
// The initializers from JSON stand in extensions, so that Swift still writes the ones from single values.

/// One entry of /library.json.
struct Piece: Codable, Identifiable, Equatable, Sendable {
    var key: PieceKey
    @Soft var name: String? = nil
    @Soft var title: String? = nil
    @Soft var type: String? = nil
    @Soft var mtime: Double? = nil
    @Soft var error: String? = nil
    /// Missing: "still".
    @Soft var medium: String? = nil
    @Soft var credit: Credit? = nil
    @Soft var favourite: Bool? = nil
    @Soft var less: Bool? = nil
    @Soft var hidden: Bool? = nil
    @Soft var hold: Hold? = nil
    @Soft var games: Bool? = nil
    @SoftList var caps: [String]? = nil
    @Soft var needsConfirm: Bool? = nil
    @Soft var when: JSONValue? = nil
    /// In bytes: is what arrived whole?
    @Soft var size: Int? = nil
    /// A piece with one of these two is another way of showing that one: left out of lists.
    @Soft var twinOf: PieceKey? = nil
    @Soft var layoutOf: PieceKey? = nil

    var id: PieceKey { key }
    var isGame: Bool { Piece.countsAsGame(games: games, caps: caps) }
    var holdsCartridges: Bool { caps?.contains("cartridges") ?? false }
    /// Only then is /file a picture, and not a program, a page's settings, a GIF or a video.
    var isPicture: Bool { type == "image" }
    /// One file holds more pieces than this, and deleting it would take them all.
    var isOneOfSeveral: Bool { key.contains("#") }
    var moves: Bool { medium == "moving" || medium == "live" }

    static func countsAsGame(games: Bool?, caps: [String]?) -> Bool {
        games == true || caps?.contains("games") == true || caps?.contains("cartridges") == true
    }
}

struct Gallery: Codable, Identifiable, Equatable, Sendable {
    struct Cover: Codable, Hashable, Sendable {
        var key: PieceKey
        /// For `t=` of its thumbnail. None: a web page.
        var t: Double? = nil
    }
    var name: String
    @Soft var count: Int? = nil
    @SoftList var covers: [Cover]? = nil
    @Soft var onWall: Bool? = nil
    @Soft var auto: Bool? = nil
    @Soft var folder: Bool? = nil
    @SoftList var keys: [PieceKey]? = nil
    @Soft var intervalMinutes: Double? = nil
    @Soft var look: String? = nil

    var id: String { name }
}

struct GalleryGroup: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var line: String? = nil
    var galleries: [Gallery]

    enum CodingKeys: String, CodingKey { case id, name, line, galleries }
}

extension GalleryGroup {
    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        id = try fields.decode(String.self, forKey: .id)
        name = (try? fields.decode(String.self, forKey: .name)) ?? id
        line = try? fields.decode(String.self, forKey: .line)
        galleries = (try? fields.decode(Lossy<Gallery>.self, forKey: .galleries))?.items ?? []
    }
}

/// GET /collection.json; the groups are its "wings".
struct CollectionList: Codable, Equatable, Sendable {
    var groups: [GalleryGroup]

    enum CodingKeys: String, CodingKey { case groups = "wings" }
}

extension CollectionList {
    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        groups = try fields.decode(Lossy<GalleryGroup>.self, forKey: .groups).items
    }
}

/// GET /library.json, the files of all albums in one row, and the albums' names.
struct Library: Equatable, Sendable {
    var pieces: [Piece]
    var albums: [String]
}

extension Library: Codable {
    private enum CodingKeys: String, CodingKey { case albums, pieces }

    /// An album as the frame sends it. The phone's own copy has the names alone, and the pieces beside them.
    private struct Album: Decodable, Sendable {
        var name: String
        @SoftList var files: [Piece]? = nil
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        if let kept = try? fields.decode(Lossy<Piece>.self, forKey: .pieces) {
            pieces = kept.items
            albums = try fields.decode([String].self, forKey: .albums)
        } else {
            let sent = try fields.decode(Lossy<Album>.self, forKey: .albums).items
            pieces = sent.flatMap { $0.files ?? [] }
            albums = sent.map { $0.name }
        }
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(albums, forKey: .albums)
        try fields.encode(pieces, forKey: .pieces)
    }
}

struct Filter: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    @Soft var family: String? = nil
    @Soft var desc: String? = nil
}

struct FilterFamily: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var name: String
}

/// What a filter would do to the piece on the wall.
struct FilterEffect: Codable, Equatable, Sendable {
    @Soft var applies: String? = nil
    @Soft var note: String? = nil
}

/// GET /filters.json
struct Filters: Codable, Equatable, Sendable {
    var families: [FilterFamily]
    var filters: [Filter]
    /// The wall's.
    var current: String? = nil
    /// By the filter's id.
    var effects: [String: FilterEffect]

    enum CodingKeys: String, CodingKey { case families, filters, current, effects }
}

extension Filters {
    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        families = (try? fields.decode(Lossy<FilterFamily>.self, forKey: .families))?.items ?? []
        filters = try fields.decode(Lossy<Filter>.self, forKey: .filters).items
        current = try? fields.decode(String.self, forKey: .current)
        let all = (try? fields.decode([String: Soft<FilterEffect>].self, forKey: .effects)) ?? [:]
        effects = all.compactMapValues { $0.wrappedValue }
    }
}

struct NoteChoice: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    @Soft var desc: String? = nil
}

/// GET /notes: how a note can look, and what the frame takes when nothing is said.
struct NoteStyles: Codable, Equatable, Sendable {
    var styles: [NoteChoice]
    var effects: [NoteChoice]
    var style: String? = nil
    var effect: String? = nil

    enum CodingKeys: String, CodingKey { case styles, effects, style, effect }
}

extension NoteStyles {
    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        styles = try fields.decode(Lossy<NoteChoice>.self, forKey: .styles).items
        effects = (try? fields.decode(Lossy<NoteChoice>.self, forKey: .effects))?.items ?? []
        style = try? fields.decode(String.self, forKey: .style)
        effect = try? fields.decode(String.self, forKey: .effect)
    }
}

struct Cartridge: Codable, Identifiable, Equatable, Sendable {
    var title: String
    @Soft var system: String? = nil
    @Soft var systemName: String? = nil
    @Soft var state: String? = nil
    @Soft var how: String? = nil
    @Soft var play: String? = nil
    /// Another one after each start of the frame. Missing: this one cannot be picked.
    @Soft var cartridgeID: String? = nil
    /// The same after every start: by it the list of clips names the cartridge. Missing: an older frame.
    @Soft var cartridge: String? = nil

    var id: String { cartridgeID ?? "\(system ?? "")/\(title)" }

    enum CodingKeys: String, CodingKey {
        case title, system, systemName, state, how, play, cartridge
        case cartridgeID = "id"
    }
}

/// GET /arcade/play
struct ArcadeNow: Decodable, Equatable, Sendable {
    struct Asked: Decodable, Equatable, Sendable {
        @Soft var id: String? = nil
        @Soft var state: String? = nil
        @Soft var msg: String? = nil
    }
    /// The id of the cartridge on the wall.
    @Soft var playing: String? = nil
    @Soft var asked: Asked? = nil
}

struct Arcade: Sendable {
    var cartridges: [Cartridge]
    var now: ArcadeNow
}

/// The part of /settings.json that the app knows; extraHosts is its web.extraHosts.
struct FrameSettings: Equatable, Sendable {
    var name: String? = nil
    var intervalMinutes: Double? = nil
    var quietHours: [String]
    var extraHosts: [String]
    /// display.photoFit: how a photo that is not 9:16 will hang.
    var photoFit: String? = nil
}

extension FrameSettings {
    init(_ fields: [String: JSONValue]) {
        name = fields["name"]?.asText
        intervalMinutes = fields["intervalMinutes"]?.asNumber
        quietHours = (fields["quietHours"]?.asList ?? []).compactMap { $0.asText }
        extraHosts = (fields["web"]?.asFields?["extraHosts"]?.asList ?? []).compactMap { $0.asText }
        photoFit = fields["display"]?.asFields?["photoFit"]?.asText
    }
}

/// GET /schedule, only to be read: which galleries hang at which time of the day.
struct Schedule: Decodable, Equatable, Sendable {
    struct Part: Decodable, Identifiable, Equatable, Sendable {
        var id: String
        @Soft var name: String? = nil
        /// "HH:mm"
        @Soft var from: String? = nil
        @Soft var to: String? = nil
        @Soft var enabled: Bool? = nil
        /// A gallery's name; "" changes nothing, "*" is everything.
        @Soft var playlist: String? = nil
    }
    var parts: [Part]

    enum CodingKeys: String, CodingKey { case parts }
}

extension Schedule {
    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        parts = try fields.decode(Lossy<Part>.self, forKey: .parts).items
    }
}

/// The few moving seconds of a piece.
struct Clip: Decodable, Equatable, Sendable {
    /// A path on the frame, with its query.
    var url: String
    @Soft var ms: Int? = nil
    @Soft var loops: Int? = nil
    @Soft var bytes: Int? = nil
    /// To be enlarged with hard edges.
    @Soft var pixel: Bool? = nil
    /// Where it lies on the picture of the wall: x, y, width, height, as fractions.
    @Soft var box: [Double]? = nil
    /// A PNG as a data URL, multiplied into the box: without it a picture made of dots changes its look when it starts.
    @Soft var mask: String? = nil
}

/// Without a clip but with `again`, the question itself made the frame film. Ask again then, six times at most.
struct ClipAnswer: Decodable, Sendable {
    @Soft var moves: Bool? = nil
    @Soft var clip: Clip? = nil
    /// Worth asking for once more after so many seconds.
    @Soft var again: Double? = nil
}
