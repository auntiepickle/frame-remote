import XCTest

/// Goes through the games in front of the pretend frame: one that is drawn, and a cabinet with five cartridges, whose names are made up.
/// Takes a picture of each state. Buttons are looked for by name and never by place.
final class GamesTests: XCTestCase {
    private let frame = PretendFrame(port: 8081)
    private let drawn = "Marble run", runner = "Moss Runner", well = "The Copper Well"

    override func setUpWithError() throws {
        continueAfterFailure = false
        try frame.set(#"{"reset": true}"#)
    }

    override func tearDownWithError() throws {
        try frame.set(#"{"reset": true}"#)
    }

    /// A cartridge answers where it stands, and the page stays. A double tap asks for it once.
    @MainActor
    func testCartridge() throws {
        try frame.set(#"{"build": 6}"#)
        let app = start()
        take("games", app)
        XCTAssertFalse(app.staticTexts["The cabinet in the corner"].exists, "Its cartridges stand in its place")
        XCTAssertFalse(play("Harbor Nine", app).exists, "One that cannot run has no button")

        scroll(to: play(runner, app), app)
        play(runner, app).doubleTap()
        waitUntil("it is asked for", 5) { self.sign(self.runner, "asking", app).exists }
        take("games-asking", app)
        waitUntil("it plays", 40) { self.sign(self.runner, "wall", app).exists }
        XCTAssertFalse(play(runner, app).exists)
        XCTAssertEqual(try picks(), 1)
        // The state has been asked for again, and says the same.
        pause(3)
        XCTAssertTrue(sign(runner, "wall", app).exists)
        take("games-wall", app)
    }

    @MainActor
    func testAnotherPhonesPick() throws {
        let app = start()
        scroll(to: play(runner, app), app)
        play(runner, app).tap()
        waitUntil("it plays", 40) { self.sign(self.runner, "wall", app).exists }
        try pick(well)
        waitUntil("the other one plays", 40) { !self.sign(self.runner, "wall", app).exists }
        scroll(to: sign(well, "wall", app), app)
        XCTAssertTrue(play(runner, app).exists)
    }

    /// The frame's own words stand in the row.
    @MainActor
    func testCartridgeThatFails() throws {
        let app = start()
        scroll(to: play(runner, app), app)
        try frame.set(#"{"failShow": "The cabinet has lost its fuse."}"#)
        play(runner, app).tap()
        waitUntil("it says why", 40) { app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'lost its fuse'")).count > 0 }
        take("games-failed", app)
        XCTAssertTrue(play(runner, app).waitForExistence(timeout: 5), "It can be tried again")
    }

    /// A drawn game leads to the wall, where it is held in front until it hangs.
    @MainActor
    func testDrawnGame() throws {
        try frame.set(#"{"build": 6}"#)
        let app = start()
        play(drawn, app).tap()
        pause(3)
        take("games-coming", app)
        waitUntil("it hangs", 40) { app.descendants(matching: .any)["wall.picture"].firstMatch.label.contains(self.drawn) }
    }

    /// Nothing turns the screen on without saying so.
    @MainActor
    func testScreenOff() throws {
        try frame.ask("GET", "/control?action=screen&on=0")
        let app = start()
        waitUntil("the button says it", 20) { self.play(self.drawn, app).label.hasPrefix("Turn on and play") }
        take("games-off", app)
        scroll(to: play(runner, app), app)
        play(runner, app).tap()
        waitUntil("it plays", 60) { self.sign(self.runner, "wall", app).exists }
    }

    @MainActor
    func testNoGames() throws {
        try frame.set(#"{"empty": true}"#)
        let app = launch()
        let note = app.staticTexts["lists.note"]
        XCTAssertTrue(note.waitForExistence(timeout: 30))
        XCTAssertEqual(note.label, "No games on this frame.")
        take("games-none", app)
    }

    @MainActor
    func testLostLink() throws {
        let app = start()
        scroll(to: play(runner, app), app)
        try frame.set(#"{"gone": 90}"#)
        let line = app.staticTexts["wall.line"].firstMatch
        waitUntil("the link is lost", 60) { line.exists && line.label.hasPrefix("Can't reach") }
        play(runner, app).tap()
        waitUntil("it says what was not sent", 10) { line.label.contains("wasn't sent") }
        take("games-lost", app)
        XCTAssertFalse(sign(runner, "asking", app).exists)
    }

    @MainActor
    func testLargestLetters() {
        let app = start(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        take("games-largest", app)
        scroll(to: play(runner, app), app)
        take("games-largest-cartridges", app)
    }

    // MARK: Steps

    @MainActor
    private func launch(_ more: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-testReset", "-testHost", "localhost:8081", "-testOpen", "games"] + more
        app.launch()
        return app
    }

    /// Opens the games, and waits for their pictures.
    @MainActor
    private func start(_ more: [String] = []) -> XCUIApplication {
        let app = launch(more)
        waitUntil("the games are there", 60) { self.play(self.drawn, app).exists }
        pause(3)
        return app
    }

    @MainActor
    private func play(_ name: String, _ app: XCUIApplication) -> XCUIElement { app.buttons["game.\(name).play"].firstMatch }

    /// What has become of a game: "asking", or "wall".
    @MainActor
    private func sign(_ name: String, _ what: String, _ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["game.\(name).\(what)"].firstMatch
    }

    /// The list builds only what is in sight.
    @MainActor
    private func scroll(to thing: XCUIElement, _ app: XCUIApplication) {
        for _ in 0..<12 {
            if thing.exists, thing.isHittable { return }
            app.swipeUp()
            pause(0.5)
        }
        XCTFail("Not found by scrolling: \(thing)")
    }

    /// As another phone does it.
    private func pick(_ title: String) throws {
        let all = try JSONSerialization.jsonObject(with: Data(try frame.ask("GET", "/arcade/cartridges").utf8)) as? [String: Any]
        let list = all?["cartridges"] as? [[String: Any]] ?? []
        let id = try XCTUnwrap(list.first { $0["title"] as? String == title }?["id"] as? String)
        try frame.ask("POST", "/arcade/play?id=\(id)")
    }

    /// How often a cartridge was asked for.
    private func picks() throws -> Int {
        let log = try JSONSerialization.jsonObject(with: Data(try frame.ask("GET", "/_test/log").utf8)) as? [String: Any]
        let requests = log?["requests"] as? [[String: Any]] ?? []
        return requests.filter { $0["path"] as? String == "/arcade/play" && $0["method"] as? String == "POST" }.count
    }
}
