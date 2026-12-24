import Darwin
import XCTest

/// Goes through the wall's screen in front of the pretend frame with the four paintings, and takes a picture of each state. Buttons are
/// looked for by name and never by place: the same tests run on an iPhone, on the Duo and on an iPad, where nothing is ever at rest.
final class WallTests: XCTestCase {
    private let frame = PretendFrame(port: 8081)

    override func setUpWithError() throws {
        continueAfterFailure = false
        try frame.set(#"{"reset": true}"#)
    }

    override func tearDownWithError() throws {
        try frame.set(#"{"reset": true}"#)
    }

    // MARK: The states

    @MainActor
    func testRestAndTouched() {
        let app = start(showing: "Sudden Shower")
        take("wall-rest", app)
        let canRest = !less(app).exists
        touch(app)
        XCTAssertEqual(app.staticTexts["wall.title"].label, "Sudden Shower over Shin-Ōhashi Bridge")
        take("wall-touched", app)
        if canRest {
            button("wall.fill", or: "Fill the screen", app).tap()
            waitUntil("the actions are gone", 10) { !self.less(app).exists }
        }
    }

    @MainActor
    func testNext() throws {
        try frame.set(#"{"build": 8}"#)
        let app = start(showing: "Sudden Shower")
        let first = wall(app).label
        button("action.next", or: "Next", app).tap()
        pause(3)
        take("wall-next-rest", app)
        waitUntil("the next one hangs", 40) { self.wall(app).label != first }

        touch(app)
        let second = wall(app).label
        button("action.next", or: "Next", app).tap()
        pause(3)
        take("wall-next", app)
        waitUntil("the one after it hangs", 40) { self.wall(app).label != second }
    }

    @MainActor
    func testLessOften() {
        let app = start(showing: "Sudden Shower")
        touch(app)
        less(app).tap()
        waitUntil("less often is on", 10) { self.less(app).isSelected }
        take("wall-less", app)
        less(app).tap()
        waitUntil("less often is off", 10) { !self.less(app).isSelected }
    }

    @MainActor
    func testTakeDownAndPutBack() {
        let app = start(showing: "Sudden Shower")
        touch(app)
        app.buttons["action.takeDown"].tap()
        let back = app.buttons["notice.button"]
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        pause(1)
        take("wall-down", app)
        waitUntil("another one hangs", 40) { !self.wall(app).label.contains("Sudden Shower") }
        XCTAssertTrue(back.exists, "The way back stays while the next piece hangs")
        back.tap()
        waitUntil("it hangs again", 40) { self.wall(app).label.contains("Sudden Shower") }
    }

    @MainActor
    func testLostLink() throws {
        let app = start(showing: "Sudden Shower")
        try frame.set(#"{"gone": 90}"#)
        let again = app.buttons["notice.button"]
        XCTAssertTrue(again.waitForExistence(timeout: 45))
        pause(1)
        take("wall-lost-rest", app)
        touch(app)
        take("wall-lost", app)

        button("action.next", or: "Next", app).tap()
        waitUntil("it says what was not sent", 10) { app.staticTexts["wall.line"].label.contains("wasn't sent") }
        try frame.set(#"{"reset": true}"#)
        waitUntil("the frame is there again", 45) { !again.exists }
    }

    @MainActor
    func testScreenOff() throws {
        // Dark in this hour and in the next one.
        let hour = Calendar.current.component(.hour, from: Date())
        try frame.ask("POST", "/settings.json", #"{"quietHours": ["* \#(hour),\#((hour + 1) % 24) * * *"]}"#)
        try frame.ask("GET", "/control?action=screen&on=0")
        let app = start(showing: "Sudden Shower")
        let on = app.buttons["wall.turnOn"]
        XCTAssertTrue(on.waitForExistence(timeout: 20))
        let reason = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Off until")).firstMatch
        XCTAssertTrue(reason.waitForExistence(timeout: 15))
        take("wall-off", app)
        on.tap()
        waitUntil("the screen is on", 15) { !on.exists }
    }

    @MainActor
    func testNote() throws {
        try frame.set(#"{"note": "Back at six"}"#)
        let app = start(showing: "Sudden Shower")
        let down = app.buttons["notice.button"]
        XCTAssertTrue(down.waitForExistence(timeout: 20))
        pause(2)
        take("wall-note", app)
        down.tap()
        waitUntil("the note is gone", 15) { !down.exists }
    }

    @MainActor
    func testGame() throws {
        try frame.set(#"{"game": true}"#)
        let app = start(showing: "Marble run")
        take("wall-game", app)
    }

    /// White words and glass over an almost white picture.
    @MainActor
    func testWhitePicture() throws {
        try frame.show("Drum Bridge")
        let app = start(showing: "Drum Bridge")
        take("wall-white-rest", app)
        touch(app)
        take("wall-white", app)
    }

    @MainActor
    func testLargestLetters() {
        let app = start(showing: "Sudden Shower", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        touch(app)
        XCTAssertTrue(app.buttons["list.next"].exists)
        take("wall-largest", app)
    }

    /// Takes no picture: the pages have nothing on them yet.
    @MainActor
    func testPlacesOpenAndClose() {
        let app = start(showing: "Sudden Shower")
        let title = app.staticTexts["page.title"]
        for (name, word) in [("collection", "Collection"), ("games", "Games"), ("frame", "Frame")] {
            app.buttons["place.\(name)"].tap()
            waitUntil("\(word) is open", 10) { title.exists && title.label == word }
        }
        button("page.done", or: "Done", app).tap()
        waitUntil("the page is closed", 10) { !title.exists }
    }

    // MARK: Steps

    @MainActor
    private func start(showing title: String, _ more: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-testReset", "-testHost", "localhost:8081"] + more
        app.launch()
        waitUntil("the wall shows \(title)", 60) { self.wall(app).exists && self.wall(app).label.contains(title) }
        // For the sharp picture, and the light behind it.
        pause(3)
        return app
    }

    /// Shows the words and the actions, where they are not there anyway.
    @MainActor
    private func touch(_ app: XCUIApplication) {
        if !less(app).exists { wall(app).tap() }
        XCTAssertTrue(less(app).waitForExistence(timeout: 10))
        pause(1)
    }

    @MainActor
    private func wall(_ app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any)["wall.picture"].firstMatch }

    @MainActor
    private func less(_ app: XCUIApplication) -> XCUIElement { app.buttons["action.less"] }

    /// On the Duo some buttons stand in iOS's column, which knows only their titles.
    @MainActor
    private func button(_ name: String, or title: String, _ app: XCUIApplication) -> XCUIElement {
        let own = app.buttons[name]
        return own.exists ? own : app.buttons[title].firstMatch
    }

    @MainActor
    private func waitUntil(_ what: String, _ seconds: Double, _ isTrue: @MainActor () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while !isTrue() {
            guard Date() < end else { return XCTFail("Not within \(Int(seconds)) s: \(what)") }
            pause(0.3)
        }
    }

    private func pause(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    @MainActor
    private func take(_ name: String, _ app: XCUIApplication) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}

/// One of the two that ios/ci/pretend.sh starts. Over a plain socket: whether a test may use http is up to Xcode's own runner.
private struct PretendFrame {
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
