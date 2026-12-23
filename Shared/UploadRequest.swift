import Foundation

/// How a photo goes to the frame, from the app and from its share sheet.
enum UploadRequest {
    /// Of the app's bundle, also when the share sheet asks, whose own identifier is a longer one.
    static let appSession: String = {
        let group = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String
        let app = group.map { $0.hasPrefix("group.") ? String($0.dropFirst(6)) : $0 } ?? Bundle.main.bundleIdentifier ?? "app"
        return app + ".outbox"
    }()

    /// A background session belongs to one program at a time, so the share sheet has its own.
    static let shareSession = appSession + ".share"

    /// The look in the background whether the frame is back. The same name stands in Info.plist, or iOS refuses it.
    static let look = appSession + ".look"

    /// One connection: the photos go one after the other, which the slow link needs. An hour and no more, because a task keeps its
    /// address and its PIN: a frame that has been silent for so long may be another one's by now, and is asked for its name anew.
    static func configuration(_ sessionID: String) -> URLSessionConfiguration {
        let settings = URLSessionConfiguration.background(withIdentifier: sessionID)
        settings.sharedContainerIdentifier = Places.group
        settings.httpMaximumConnectionsPerHost = 1
        settings.timeoutIntervalForResource = 3600
        settings.isDiscretionary = false
        settings.sessionSendsLaunchEvents = true
        settings.httpCookieStorage = nil
        settings.httpShouldSetCookies = false
        settings.urlCache = nil
        return settings
    }

    /// The file is the body as it is. `once` lets a frame that has "uploadonce" give a repeat the first answer; an older one does
    /// not look at it.
    static func make(to address: FrameAddress, pin: String?, for item: Outgoing) -> URLRequest {
        let query = [("album", item.album), ("name", item.name), ("once", item.id.uuidString)]
        var request = URLRequest(url: address.url("/upload", query))
        request.httpMethod = "POST"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.setFrameHeaders(pin: pin)
        return request
    }

    /// The frame looks at these before it reads the body, and the phone may then see only a lost connection and try again for a
    /// day. So they are looked at before the photo sets out. nil: it can go.
    static func objection(to item: Outgoing) -> String? {
        if item.bytes <= 0 { return "The photo is empty." }
        if item.bytes > largest { return "It is larger than the 200 MB that the frame takes." }
        let ending = item.name.split(separator: ".").last.map { $0.lowercased() } ?? ""
        return endings.contains(ending) ? nil : "The frame cannot show this kind of file."
    }

    /// The frame's limit, unless its owner has set another one, which it tells only when it refuses.
    private static let largest = 200 * 1024 * 1024
    private static let endings: Set<String> = ["jpg", "jpeg", "png", "webp", "bmp", "gif", "mp4", "mov", "m4v", "webm"]
}
