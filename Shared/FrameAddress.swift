import Foundation

/// Where a frame answers: a name or a number, and a port. Always plain http, the frame speaks nothing else.
struct FrameAddress: Codable, Hashable, Sendable {
    let host: String
    let port: Int

    init(host: String, port: Int = 8080) {
        self.host = host
        self.port = port
    }

    /// What a person types: "eo2.local", "http://eo2-1a2b.local:8080/app", "eo2-1a2b", a number. A name without a dot gets
    /// ".local". nil: a mistake, or a name that iOS would not open over plain http.
    init?(typed: String) {
        var rest = typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let mark = rest.range(of: "://") {
            guard rest[..<mark.lowerBound] == "http" else { return nil }
            rest = String(rest[mark.upperBound...])
        }
        if let end = rest.firstIndex(where: { "/?#".contains($0) }) {
            rest = String(rest[..<end])
        }

        let halves = rest.split(separator: ":", omittingEmptySubsequences: false).map { String($0) }
        guard halves.count <= 2, var host = halves.first else { return nil }
        var port = 8080
        if halves.count == 2 {
            guard FrameAddress.isDigits(halves[1]), let typedPort = Int(halves[1]),
                  (1...65535).contains(typedPort) else { return nil }
            // On port 80 the frame only sends a browser on to 8080, and a change would get lost on that way.
            port = typedPort == 80 ? 8080 : typedPort
        }
        if host.hasSuffix(".") { host.removeLast() }

        if host.contains(where: { $0 != "." && !FrameAddress.isDigits(String($0)) }) {
            guard let name = FrameAddress.localName(host) else { return nil }
            self.init(host: name, port: port)
        } else {
            guard let number = FrameAddress.privateNumber(host) else { return nil }
            self.init(host: number, port: port)
        }
    }

    /// Without the port when it is 8080.
    var text: String { port == 8080 ? host : "\(host):\(port)" }

    /// Every value is percent-encoded down to letters, digits and "-._~": the frame reads "+" as a space. The path may be one
    /// that the frame sent and have a query of its own already ("/thumb?key=…").
    func url(_ path: String, _ query: [(String, String)] = []) -> URL {
        // The slash is not a nicety: without it "@elsewhere" behind the port would name another host.
        var whole = path.hasPrefix("/") ? path : "/" + path
        whole = whole.replacingOccurrences(of: "#", with: "%23")
        if !query.isEmpty {
            whole += whole.contains("?") ? "&" : "?"
            whole += query.map { FrameAddress.encoded($0.0) + "=" + FrameAddress.encoded($0.1) }.joined(separator: "&")
        }
        return URL(string: "http://\(host):\(port)\(whole)") ?? FrameAddress.nowhere
    }

    // For a host that is none (a kept record gone wrong): a request to it fails.
    private static let nowhere = URL(string: "about:blank")!

    private static let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    private static func encoded(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: plain) ?? ""
    }

    private static func isDigits(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// iOS opens plain http only for names in .local and names without a dot, and the frame knows itself only by the former.
    private static func localName(_ host: String) -> String? {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false).map { String($0) }
        let areFine = labels.allSatisfy { label in
            !label.isEmpty && label.count <= 63 && !label.hasPrefix("-") && !label.hasSuffix("-")
                && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
        guard areFine else { return nil }
        if labels.count == 1 { return host == "localhost" ? host : host + ".local" }
        return labels.last == "local" ? host : nil
    }

    /// The same ranges as in Info.plist: iOS refuses plain http to any other number.
    private static func privateNumber(_ host: String) -> String? {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false).map { String($0) }
        let numbers = parts.compactMap { $0.count <= 3 ? Int($0) : nil }
        guard parts.count == 4, numbers.count == 4, numbers.allSatisfy({ $0 <= 255 }) else { return nil }
        let isPrivate: Bool
        switch numbers[0] {
        case 10: isPrivate = true
        case 100: isPrivate = (64...127).contains(numbers[1])
        case 172: isPrivate = (16...31).contains(numbers[1])
        case 192: isPrivate = numbers[1] == 168
        default: isPrivate = false
        }
        return isPrivate ? numbers.map { String($0) }.joined(separator: ".") : nil
    }
}

extension URLRequest {
    /// What goes to the frame with every request; without the first a frame that has no PIN takes no changes. The PIN only ever
    /// travels here, never in an address.
    mutating func setFrameHeaders(pin: String?) {
        setValue("eo2", forHTTPHeaderField: "X-Requested-With")
        if let pin, !pin.isEmpty { setValue(pin, forHTTPHeaderField: "X-EO2-PIN") }
    }
}
