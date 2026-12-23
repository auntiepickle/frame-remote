import Foundation

/// A piece's name on the frame: "local:Album/file.jpg", or whatever else the frame calls it.
typealias PieceKey = String

/// What happens when a photo has arrived. Older than 15 minutes, it is saved and not put up: the evening has moved on.
enum PutUp: Codable, Equatable, Sendable { case notNow, oneTurn, until(Date) }

/// A photo or a video on its way to a frame.
struct Outgoing: Codable, Identifiable, Equatable, Sendable {
    enum Step: Codable, Equatable, Sendable {
        case waiting, sending, saved(PieceKey), failed(String)
    }

    /// Also the `once=` of its upload.
    var id = UUID()
    var frame: UUID
    /// The file's name on the frame. The phone makes it, and no two are the same: by it the photo is found again.
    var name: String
    var album: String
    var bytes: Int
    /// `notNow` as soon as it is settled that it was not put up; a saved one can then offer "Hang now".
    var putUp: PutUp
    /// When it was sent off, or tried again by hand.
    var addedAt: Date
    var step: Step = .waiting
    /// It was put up. A saved one that was to be put up and has not been is still open: the app was stopped in between.
    var hasHung = false

    /// "photo-20261223-140805-1a2b3c4d.jpg", in the phone's own time. Twenty photos can be sent in one second, and two of the same
    /// name would be taken for two copies of one: hence so many signs.
    static func name(for file: URL, at date: Date = Date()) -> String {
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "yyyyMMdd-HHmmss"
        let sign = String(format: "%08x", UInt32.random(in: 0...UInt32.max))
        return "photo-\(clock.string(from: date))-\(sign).\(file.pathExtension.lowercased())"
    }
}
