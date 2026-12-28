import Darwin
import XCTest

/// What every walk through the app needs.
extension XCTestCase {
    @MainActor
    func waitUntil(_ what: String, _ seconds: Double, _ isTrue: @MainActor () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        // On a machine that is held up one look alone may take longer than all the time there is.
        var looks = 1
        while !isTrue() {
            guard Date() < end || looks < 4 else { return XCTFail("Not within \(Int(seconds)) s: \(what)") }
            looks += 1
            pause(0.3)
        }
    }

    func pause(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    @MainActor
    func take(_ name: String, _ app: XCUIApplication) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
        standsInTheWindow(app, name)
    }

    /// The row ends above the window's lower edge, and the round buttons of a page begin below the clock.
    @MainActor
    private func standsInTheWindow(_ app: XCUIApplication, _ name: String) {
        let window = app.frame
        for id in ["place.collection", "place.games", "place.frame", "action.previous", "action.next", "page.back", "page.done"] {
            // A page that lies below another may still be in the list, with buttons of the same names.
            for button in app.buttons.matching(identifier: id).allElementsBoundByIndex where button.exists {
                let place = button.frame
                XCTAssertLessThanOrEqual(place.maxY, window.maxY - 12, "\(name): \(id) ends too low")
                XCTAssertGreaterThanOrEqual(place.minY, window.minY + 16, "\(name): \(id) begins too high")
            }
        }
        // Once iOS took this one for as large as the window, and nothing below it could be pressed.
        for button in app.buttons.matching(identifier: "wall.fill").allElementsBoundByIndex where button.exists {
            XCTAssertLessThanOrEqual(button.frame.height, 60, "\(name): wall.fill is too large")
        }
    }
}

/// The pieces of the pretend frame that have no picture of their own when an app looks at it for the first time: one is torn, the other
/// one the frame draws only when it is asked for.
private let withoutPicture = ["torn-page.png", "weather_board"]

extension XCTestCase {
    /// With "-testEmpty" the app counts the fields of its lists that had no picture in their first moment.
    @MainActor
    func expectNoEmptyTile(_ app: XCUIApplication, _ place: String, file: StaticString = #filePath, line: UInt = #line) {
        let mark = app.descendants(matching: .any)["test.empty"].firstMatch
        XCTAssertTrue(mark.waitForExistence(timeout: 10), "It is counted", file: file, line: line)
        let keys = mark.label.replacingOccurrences(of: "empty:", with: "").components(separatedBy: "|")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { key in !key.isEmpty && !withoutPicture.contains { key.contains($0) } }
        XCTAssertEqual(keys, [], place, file: file, line: line)
    }
}

/// One of the two that ios/ci/pretend.sh starts. Over a plain socket: whether a test may use http is up to Xcode's own runner.
struct PretendFrame {
    let port: UInt16

    enum Problem: Error { case notThere, refused(String) }

    /// Its conditions, by the names that `fakeframe.py --help` lists.
    func set(_ conditions: String) throws { try ask("POST", "/_test", conditions) }

    /// Hangs the piece whose title begins like this.
    func show(_ title: String) throws {
        let library = try JSONSerialization.jsonObject(with: Data(try ask("GET", "/library.json").utf8)) as? [String: Any]
        let files = (library?["albums"] as? [[String: Any]] ?? []).flatMap { $0["files"] as? [[String: Any]] ?? [] }
        guard let key = files.first(where: { ($0["title"] as? String)?.hasPrefix(title) == true })?["key"] as? String,
              let name = key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { throw Problem.refused("no \(title)") }
        try ask("GET", "/show?key=\(name)")
    }

    @discardableResult
    func ask(_ method: String, _ path: String, _ body: String = "") throws -> String {
        let line = socket(AF_INET, SOCK_STREAM, 0)
        guard line >= 0 else { throw Problem.notThere }
        defer { close(line) }
        var patience = timeval(tv_sec: 15, tv_usec: 0)
        setsockopt(line, SOL_SOCKET, SO_RCVTIMEO, &patience, socklen_t(MemoryLayout<timeval>.size))

        var place = sockaddr_in()
        place.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        place.sin_family = sa_family_t(AF_INET)
        place.sin_port = port.bigEndian
        place.sin_addr.s_addr = inet_addr("127.0.0.1")
        let result = withUnsafePointer(to: &place) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(line, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard result == 0 else { throw Problem.notThere }

        let head = ["\(method) \(path) HTTP/1.1", "Host: localhost:\(port)", "X-Requested-With: eo2", "Content-Type: application/json",
                    "Content-Length: \(body.utf8.count)", "Connection: close"].joined(separator: "\r\n")
        let question = Array("\(head)\r\n\r\n\(body)".utf8)
        guard send(line, question, question.count, 0) == question.count else { throw Problem.notThere }

        var answer: [UInt8] = [], part = [UInt8](repeating: 0, count: 65_536)
        while true {
            let count = recv(line, &part, part.count, 0)
            guard count > 0 else { break }
            answer += part[..<count]
        }
        let text = String(decoding: answer, as: UTF8.self)
        guard text.hasPrefix("HTTP/1.1 200"), let start = text.range(of: "\r\n\r\n") else {
            throw Problem.refused("\(method) \(path): \(text.prefix(300))")
        }
        return String(text[start.upperBound...])
    }
}
