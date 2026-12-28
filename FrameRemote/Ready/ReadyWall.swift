import CoreGraphics
import Foundation
import Observation

/// The pictures that hang on the page of the wait, in the order in which they came there. Where each hangs `ReadyGrid` says. One that hangs
/// stays, and only as many are decoded as there is room for.
@MainActor @Observable
final class ReadyWall {
    private(set) var tiles: [CGImage] = []
    /// How many of them have a place on the page, as the page itself says. Only for the tests.
    var hanging = 0
    /// How many the page has room for.
    @ObservationIgnored var room = 0 {
        didSet { if room > oldValue { goOn() } }
    }
    /// It hangs there in large already.
    @ObservationIgnored var hung: PieceKey? {
        didSet { if hung != oldValue { hungName = hung.map { PicturePack.name(of: $0) } } }
    }
    @ObservationIgnored private(set) var hungName: PicturePack.Name?

    @ObservationIgnored private var share = 0.0
    @ObservationIgnored private var pool = ReadyPool()
    @ObservationIgnored private var seen: Set<PicturePack.Name> = []
    /// Those that lie across. An upright tile would show little of them, and that enlarged: they come when there are no others.
    @ObservationIgnored private var wide: [CGImage] = []
    @ObservationIgnored private var drawing: Task<Void, Never>?

    /// Decoded off the main thread.
    private struct Ready: @unchecked Sendable {
        var images: [CGImage] = []
    }

    /// Many at the beginning, so that it looks like a wall soon, and the last ones when all have come. So it grows all the time.
    nonisolated static func count(_ share: Double, room: Int) -> Int {
        guard share > 0, room > 0 else { return 0 }
        return min(room, Int((Double(room) * pow(min(1, share), 0.4)).rounded(.up)))
    }

    func take(_ news: PackNews) {
        guard news.total > 0 else { return }
        share = max(share, Double(news.have) / Double(news.total))
        pool.take(news.records.filter { $0.name != hungName && seen.insert($0.name).inserted })
        goOn()
    }

    /// One of those that an older frame sends one by one.
    func add(_ image: CGImage, of piece: PieceKey?) {
        guard piece == nil || piece != hung, tiles.count < room else { return }
        tiles.append(image)
    }

    private func goOn() {
        guard drawing == nil else { return }
        let wanted = ReadyWall.count(share, room: room) - tiles.count
        guard wanted > 0 else { return }
        let records = pool.pick(wanted)
        guard !records.isEmpty else {
            // At the end, or when most of the pictures lie across.
            let some = share >= 1 ? wide.count : wide.count - tiles.count
            guard some > 0 else { return }
            let new = Array(wide.prefix(min(some, wanted)))
            wide.removeFirst(new.count)
            tiles += new
            return
        }
        drawing = Task { [weak self] in
            let ready = await ReadyWall.draw(records)
            guard let self else { return }
            let upright = ready.images.filter { $0.width <= $0.height }
            self.wide += ready.images.filter { $0.width > $0.height }
            if !upright.isEmpty { self.tiles += upright }
            self.drawing = nil
            self.goOn()
        }
    }

    private nonisolated static func draw(_ records: [PackNews.Record]) async -> Ready {
        Ready(images: records.compactMap { PictureReader.picture($0.data, longest: 96) })
    }
}

/// The pictures that have come and do not hang. The frame sends one gallery after the other, so whoever takes a few takes them from all
/// over what came since the last time.
struct ReadyPool {
    private var fresh: [PackNews.Record] = []
    private var left: [PackNews.Record] = []

    init() {}

    mutating func take(_ new: [PackNews.Record]) { fresh += new }

    mutating func pick(_ count: Int) -> [PackNews.Record] {
        guard count > 0 else { return [] }
        let picked: [PackNews.Record]
        if fresh.count <= count {
            picked = fresh + ReadyPool.spread(&left, count - fresh.count)
        } else {
            picked = ReadyPool.spread(&fresh, count)
            left += fresh
        }
        fresh = []
        return picked
    }

    /// Takes so many out of the list, each as far from the next as it goes.
    private static func spread(_ list: inout [PackNews.Record], _ count: Int) -> [PackNews.Record] {
        guard count > 0, !list.isEmpty else { return [] }
        let all = list
        guard all.count > count else {
            list = []
            return all
        }
        let places = (0..<count).map { $0 * all.count / count }, chosen = Set(places)
        list = all.enumerated().filter { !chosen.contains($0.offset) }.map { $0.element }
        return places.map { all[$0] }
    }
}
