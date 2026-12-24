import Foundation

/// What is known about the way to the frame, in words. Everything here is a plain function of what it is given.
enum ConnectionWords {
    struct Way: Equatable, Identifiable {
        var title: String
        var address: String
        var answer: String
        var id: String { title }
    }

    /// The address at home, and the one for elsewhere if there is one. Of the two only one is in use at a time.
    static func ways(_ record: FrameRecord, _ link: LinkState, _ current: FrameAddress?, _ roundTrip: Duration?) -> [Way] {
        func way(_ title: String, _ address: FrameAddress) -> Way {
            Way(title: title, address: address.text, answer: answer(address, link, current, roundTrip))
        }
        var ways = [way("At home", record.home)]
        if let away = record.away, away != record.home { ways.append(way("Away", away)) }
        return ways
    }

    static func answer(_ address: FrameAddress, _ link: LinkState, _ current: FrameAddress?, _ roundTrip: Duration?) -> String {
        switch link {
        case .asking: return "Asking…"
        case .silent: return "No answer"
        case .networkRefused: return "Local Network is off"
        case .unknownName: return "Address not accepted"
        case .fresh, .starting, .pinNeeded:
            guard address == current else { return "Not in use" }
            return roundTrip.map { "Answers in \(time($0))" } ?? "Answers"
        }
    }

    /// "0.3 s". Never "0.0 s": it did take a moment.
    static func time(_ duration: Duration) -> String {
        let parts = duration.components
        let seconds = max(0.1, Double(parts.seconds) + Double(parts.attoseconds) / 1e18)
        return "\(seconds.formatted(.number.precision(.fractionLength(seconds < 9.95 ? 1 : 0)))) s"
    }

    /// "Picture Rail 0.1.0", by the names in Info.plist.
    static func version(_ info: [String: Any]?) -> String {
        [Words.app, info?["CFBundleShortVersionString"] as? String ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
    }
}
