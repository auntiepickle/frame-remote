import CryptoKit
import Foundation

/// The soft pictures of all pieces, as `GET /pictures.pack` sends them in one answer. The numbers in it begin with their largest byte:
///
///     8 bytes   "EO2PACK1"
///     4 bytes   how many records follow
///     each: 8 bytes of the hash of the piece's key, 4 bytes its time, 2 bytes the length of its picture, and the picture, a WebP
///
/// What was cut off gives the records that are whole. What comes after the last record is not looked at.
struct PicturePack: Sendable {
    /// Which piece: the first 8 bytes of the SHA-1 of its key.
    typealias Name = UInt64

    struct Record: Sendable {
        /// The piece's time in whole seconds, as in the `t=` of its other pictures.
        var t: Int
        var data: Data
    }

    private(set) var records: [Name: Record] = [:]
    /// All that were announced are there.
    private(set) var isWhole = false

    static let magic = Data("EO2PACK1".utf8)
    fileprivate static let head = 12, recordHead = 14

    init() {}

    /// nil: this is no pack.
    init?(_ data: Data) {
        // Counted from 0, whatever the bytes were cut out of.
        let bytes = data.startIndex == 0 ? data : Data(data)
        guard bytes.count >= PicturePack.head, bytes.prefix(8) == PicturePack.magic else { return nil }
        let count = Int(PicturePack.number(bytes, 8, 4))
        var at = PicturePack.head, seen = 0
        while seen < count, at + PicturePack.recordHead <= bytes.count {
            let start = at + PicturePack.recordHead, length = Int(PicturePack.number(bytes, at + 12, 2))
            guard start + length <= bytes.count else { break }
            if length > 0 {
                let t = Int(PicturePack.number(bytes, at + 8, 4))
                records[PicturePack.number(bytes, at, 8)] = Record(t: t, data: bytes.subdata(in: start..<(start + length)))
            }
            at = start + length
            seen += 1
        }
        isWhole = seen == count
    }

    fileprivate static func number(_ bytes: Data, _ at: Int, _ count: Int) -> UInt64 {
        bytes[at..<(at + count)].reduce(0) { $0 << 8 | UInt64($1) }
    }

    static func name(of key: PieceKey) -> Name {
        Insecure.SHA1.hash(data: Data(key.utf8)).prefix(8).reduce(0) { $0 << 8 | UInt64($1) }
    }

    /// Takes over what the other one has and this one has not: a piece that is just being drawn anew is in no pack, and its picture
    /// from before is better than none. `names`: only these.
    mutating func fill(from old: PicturePack, _ names: Set<Name>) {
        for (name, record) in old.records where records[name] == nil && names.contains(name) { records[name] = record }
    }

    /// The other one's records take the place of those that are here.
    mutating func take(_ new: PicturePack) {
        records.merge(new.records) { _, new in new }
    }

    /// As the frame would send it, in the order of the names: the same records are always the same bytes.
    var bytes: Data {
        var bytes = PicturePack.magic
        func add(_ number: UInt64, _ count: Int) {
            for at in (0..<count).reversed() { bytes.append(UInt8(truncatingIfNeeded: number >> UInt64(8 * at))) }
        }
        add(UInt64(records.count), 4)
        for (name, record) in records.sorted(by: { $0.key < $1.key }) {
            add(name, 8)
            add(UInt64(max(0, record.t)), 4)
            add(UInt64(record.data.count), 2)
            bytes.append(record.data)
        }
        return bytes
    }
}

/// What has come of a pack since the last time somebody looked.
struct PackNews: Sendable {
    struct Record: Sendable {
        var name: PicturePack.Name
        var data: Data
    }

    /// How many records the pack has in all, and how many of them are here.
    var total = 0
    var have = 0
    /// The new ones, in the order in which they came.
    var records: [Record] = []
}

/// Reads a pack while it comes: gives each record as soon as its last byte is there, and keeps what is cut off for the next time.
struct PackReader: Sendable {
    /// nil: its head is not here yet, or this is no pack.
    private(set) var total: Int?
    private(set) var have = 0
    private var rest = Data()
    private var isBroken = false

    init() {}

    mutating func take(_ new: Data) -> [PackNews.Record] {
        guard !isBroken else { return [] }
        rest.append(new)
        if total == nil {
            guard rest.count >= PicturePack.head else { return [] }
            guard rest.prefix(8) == PicturePack.magic else {
                isBroken = true
                rest = Data()
                return []
            }
            total = Int(PicturePack.number(rest, 8, 4))
            rest = Data(rest.dropFirst(PicturePack.head))
        }
        var records: [PackNews.Record] = [], at = 0
        while have < total ?? 0, at + PicturePack.recordHead <= rest.count {
            let start = at + PicturePack.recordHead, end = start + Int(PicturePack.number(rest, at + 12, 2))
            guard end <= rest.count else { break }
            if end > start { records.append(PackNews.Record(name: PicturePack.number(rest, at, 8), data: rest.subdata(in: start..<end))) }
            at = end
            have += 1
        }
        // Counted from 0 again.
        if at > 0 { rest = Data(rest.dropFirst(at)) }
        return records
    }
}

/// What the frame's library says of a pack: which pieces it could hold.
struct PackLibrary: Sendable, Equatable {
    /// The names of all pieces, and their times.
    private(set) var times: [PicturePack.Name: Int] = [:]
    /// The same for the same pieces with the same times, in whatever order they come.
    private(set) var tag = ""

    /// Those of which the pack has no picture, or one from before their last change.
    func lacking(in pack: PicturePack) -> Set<PicturePack.Name> {
        Set(times.filter { name, t in
            guard let record = pack.records[name] else { return true }
            // One without a time: a web page.
            return t != 0 && record.t != t
        }.keys)
    }

    /// The pieces with these names, the newest first. Not on the main thread either.
    static func pieces(_ names: Set<PicturePack.Name>, of pieces: [Piece]) async -> [(name: PicturePack.Name, piece: Piece)] {
        pieces.map { (name: PicturePack.name(of: $0.key), piece: $0) }
            .filter { names.contains($0.name) }
            .sorted { ($0.piece.mtime ?? 0, $0.piece.key) > ($1.piece.mtime ?? 0, $1.piece.key) }
    }

    /// Not on the main thread: these are some thousand hashes.
    static func of(_ pieces: [Piece]) async -> PackLibrary {
        var library = PackLibrary(), sum: UInt64 = 0
        for piece in pieces {
            let name = PicturePack.name(of: piece.key), t = PictureRef.stamp(piece.mtime) ?? 0
            library.times[name] = t
            sum = sum &+ (name ^ UInt64(truncatingIfNeeded: t) &* 0x9E37_79B9_7F4A_7C15)
        }
        library.tag = "\(pieces.count)-" + String(sum, radix: 16)
        return library
    }
}
