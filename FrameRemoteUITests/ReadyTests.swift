import XCTest

/// The wait between a first connection and the wall, and that after it no list has an empty field: in front of the pretend frame that can
/// send all soft pictures in one answer.
final class ReadyTests: XCTestCase {
    private let frame = PretendFrame(port: 8081)

    override func setUpWithError() throws {
        continueAfterFailure = false
        try frame.set(#"{"reset": true}"#)
    }

    override func tearDownWithError() throws {
        try frame.set(#"{"reset": true}"#)
    }

    /// The whole way of a new owner.
    @MainActor
    func testNothingIsEmptyAfterTheFirstConnection() throws {
        let app = start(["-testFind", "localhost:8081"])
        waitUntil("the first page is there", 60) { app.buttons["Find it"].exists }
        app.buttons["Find it"].tap()
        waitUntil("the frame is found", 20) { app.buttons["Yes"].exists }
        app.buttons["Yes"].tap()
        waitForWall(app)

        app.buttons["place.collection"].firstMatch.tap()
        let first = app.buttons["gallery.Quiet shores"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        take("ready-collection", app)
        for _ in 0..<4 { app.swipeUp(velocity: .fast) }
        expectNoEmptyTile(app, "Collection")
        for _ in 0..<6 where !first.isHittable { app.swipeDown(velocity: .fast) }

        first.tap()
        XCTAssertTrue(app.staticTexts["page.title"].firstMatch.waitForExistence(timeout: 10))
        for _ in 0..<3 { app.swipeUp(velocity: .fast) }
        for _ in 0..<3 { app.swipeDown(velocity: .fast) }
        expectNoEmptyTile(app, "a gallery")
        take("ready-gallery", app)
    }

    /// The app knows the frame, and the frame can send the pictures since its update. Its answers take some seconds: the page is there
    /// before the first one, and not the wall.
    @MainActor
    func testAKnownFrameAfterItsUpdate() throws {
        try frame.set(#"{"can": "sharp,anyhost,screen,showfor,uploadonce,large,coverrow"}"#)
        let first = start(["-testHost", "localhost:8081", "-testOpen", "collection"])
        waitUntil("the lists are there", 60) { first.buttons["gallery.Quiet shores"].exists }
        pause(2)
        first.terminate()

        try frame.set(#"{"reset": true}"#)
        try frame.set(#"{"delay": 3}"#)
        let app = XCUIApplication()
        app.launchArguments = ["-testEmpty"]
        app.launch()
        let wall = app.descendants(matching: .any)["wall.picture"].firstMatch
        waitUntil("the page is there", 30) { self.title(app).exists || wall.exists }
        XCTAssertFalse(wall.exists, "The wall flashed up before it")
        take("ready-update", app)
        try frame.set(#"{"reset": true}"#)
        waitForWall(app)

        // Once is enough.
        app.terminate()
        app.launch()
        waitUntil("the wall is there again", 30) { self.title(app).exists || wall.exists }
        XCTAssertFalse(title(app).exists)
    }

    @MainActor
    func testGamesAreThere() {
        let app = start(["-testHost", "localhost:8081", "-testReady", "-testOpen", "games"])
        waitUntil("the page is there", 60) { app.buttons["game.Marble run.play"].exists }
        take("ready-games", app)
        expectNoEmptyTile(app, "Games")
        XCTAssertFalse(app.descendants(matching: .any)["Asking the frame"].firstMatch.exists, "The cartridges have been read before")
        let cartridge = app.staticTexts["Moss Runner"].firstMatch
        for _ in 0..<4 where !cartridge.exists { app.swipeUp() }
        XCTAssertTrue(cartridge.exists)
    }

    /// The pictures come slowly, and somebody does not want to wait for the last ones.
    @MainActor
    func testOpenNow() throws {
        try frame.set(#"{"delay": 2.5}"#)
        let app = start(["-testHost", "localhost:8081", "-testReady"])
        XCTAssertTrue(title(app).waitForExistence(timeout: 30))
        let open = app.buttons["Open now"]
        XCTAssertFalse(open.exists)
        waitUntil("one can go on", 60) { open.exists }
        take("ready-open-now", app)
        try frame.set(#"{"reset": true}"#)
        if open.exists { open.tap() }
        waitForWall(app)
    }

    /// The frame has just got its update, and is still making the pack.
    @MainActor
    func testTheFrameIsNotReadyYet() throws {
        try frame.set(#"{"busy": {"path": "/pictures.pack", "times": 5}}"#)
        let app = start(["-testHost", "localhost:8081", "-testReady"])
        XCTAssertTrue(title(app).waitForExistence(timeout: 30))
        let line = app.staticTexts["Your frame is getting them ready."]
        waitUntil("the page says why", 20) { line.exists }
        take("ready-building", app)
        waitForWall(app)
    }

    /// The answer with the pictures breaks off twice, and goes on where it was. What is shown never goes back.
    @MainActor
    func testACutLink() throws {
        try frame.set(#"{"packSpeed": 900, "packCut": {"after": 3000, "times": 2}}"#)
        let app = start(["-testHost", "localhost:8081", "-testReady"])
        XCTAssertTrue(title(app).waitForExistence(timeout: 30))
        let bar = app.descendants(matching: .any)["ready.progress"].firstMatch
        var last = 0
        let end = Date().addingTimeInterval(60)
        while title(app).exists, Date() < end {
            guard bar.exists, let value = (bar.value as? String).flatMap({ Int($0.prefix { $0.isNumber }) }) else { continue }
            XCTAssertGreaterThanOrEqual(value, last)
            if last == 0 { take("ready", app) }
            last = value
            pause(0.4)
        }
        XCTAssertGreaterThan(last, 0)
        waitForWall(app)

        let log = try JSONSerialization.jsonObject(with: Data(try frame.ask("GET", "/_test/log").utf8)) as? [String: Any]
        let asked = (log?["requests"] as? [[String: Any]] ?? []).filter { $0["path"] as? String == "/pictures.pack" }
        let starts = asked.map { Int(($0["query"] as? [String: String])?["from"] ?? "") ?? 0 }
        XCTAssertGreaterThanOrEqual(starts.count, 3)
        XCTAssertTrue(zip(starts, starts.dropFirst()).allSatisfy { $0 < $1 }, "\(starts)")
    }

    /// Nothing answers any more: one is not held there.
    @MainActor
    func testTheFrameIsGone() throws {
        try frame.set(#"{"packSpeed": 400, "packCut": 2400}"#)
        let app = start(["-testHost", "localhost:8081", "-testReady"])
        XCTAssertTrue(app.descendants(matching: .any)["ready.progress"].firstMatch.waitForExistence(timeout: 30))
        pause(1)
        // What is under way breaks off by itself after six seconds.
        try frame.set(#"{"gone": 90}"#)
        let open = app.buttons.matching(NSPredicate(format: "label IN %@", ["Open anyway", "Open now"])).firstMatch
        waitUntil("one can go on", 60) { open.exists }
        take("ready-gone", app)
        XCTAssertTrue(app.buttons["Try again"].exists)
        open.tap()
        waitUntil("the page is gone", 10) { !self.title(app).exists }
    }

    @MainActor
    func testLargestLetters() throws {
        try frame.set(#"{"packSpeed": 300}"#)
        let app = start(["-testHost", "localhost:8081", "-testReady", "-UIPreferredContentSizeCategoryName",
                         "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(title(app).waitForExistence(timeout: 30))
        pause(3)
        take("ready-largest", app)
        try frame.set(#"{"packSpeed": 0}"#)
        waitForWall(app)
    }

    // MARK: Steps

    @MainActor
    private func start(_ more: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-testReset", "-testEmpty"] + more
        app.launch()
        return app
    }

    @MainActor
    private func title(_ app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "identifier == 'find.title' AND label == 'Getting your pictures'")).firstMatch
    }

    @MainActor
    private func waitForWall(_ app: XCUIApplication) {
        let wall = app.descendants(matching: .any)["wall.picture"].firstMatch
        waitUntil("the wall is there", 60) { wall.exists && wall.label.contains("Sudden Shower") }
        pause(1)
    }
}
