import Observation
import UIKit

/// A soft picture of every piece, in memory as long as the app runs: 64 dots on the longer side, about 9 KB each. They stand apart from
/// the sharp ones, which make room for each other. So a tile has a picture in its very first moment, however fast a list runs by.
@MainActor @Observable
final class SoftPictures {
    /// Counted up with every other pack, so that what is on the screen looks again.
    private(set) var edition = 0
    /// Counted up when somebody wants the phone to be up to date: then what is on the screen asks again for what it lacks.
    private(set) var asked = 0
    @ObservationIgnored private(set) var pack = PicturePack()
    @ObservationIgnored private var images: [PicturePack.Name: UIImage] = [:]
    /// Those that are no picture after all.
    @ObservationIgnored private var broken: Set<PicturePack.Name> = []
    @ObservationIgnored private var drawing: Task<Void, Never>?

    /// Made ready off the main thread.
    private struct Ready: @unchecked Sendable {
        var images: [(name: PicturePack.Name, image: CGImage)] = []
    }

    /// Whatever its time: until the new one is here the old one stays.
    func image(of key: PieceKey) -> UIImage? {
        // Whoever asks is told of the next pack.
        guard edition > 0 else { return nil }
        let name = PicturePack.name(of: key)
        if let image = images[name] { return image }
        // Its turn has not come yet. One alone takes less than a thousandth of a second.
        guard !broken.contains(name), let record = pack.records[name] else { return nil }
        guard let read = PictureReader.picture(record.data, longest: SoftPictures.longest) else {
            broken.insert(name)
            return nil
        }
        let image = UIImage(cgImage: read)
        images[name] = image
        return image
    }

    func use(_ new: PicturePack) {
        drawing?.cancel()
        let old = pack
        pack = new
        broken = []
        // Those that are the same stay as they are.
        images = images.filter { name, _ in
            guard let one = old.records[name], let other = new.records[name] else { return false }
            return one.t == other.t && one.data == other.data
        }
        edition += 1
        let left = new.records.filter { images[$0.key] == nil }
        drawing = Task { [weak self] in
            var rest = ArraySlice(left.map { (name: $0.key, data: $0.value.data) })
            while !rest.isEmpty, !Task.isCancelled {
                let some = Array(rest.prefix(100))
                rest = rest.dropFirst(100)
                let ready = await SoftPictures.draw(some)
                guard let self, !Task.isCancelled else { return }
                for one in ready.images where self.images[one.name] == nil { self.images[one.name] = UIImage(cgImage: one.image) }
            }
        }
    }

    func askAgain() { asked += 1 }

    /// Another frame.
    func forget() {
        drawing?.cancel()
        pack = PicturePack()
        images = [:]
        broken = []
        edition += 1
    }

    private nonisolated static let longest = 96

    private nonisolated static func draw(_ records: [(name: PicturePack.Name, data: Data)]) async -> Ready {
        var ready = Ready()
        for record in records {
            if let image = PictureReader.picture(record.data, longest: longest) { ready.images.append((name: record.name, image: image)) }
        }
        return ready
    }
}
