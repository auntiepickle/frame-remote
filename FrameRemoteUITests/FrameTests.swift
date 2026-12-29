import XCTest

/// Goes through Frame, More settings and Connection in front of the pretend frame, takes a picture of each, and asks the frame afterwards
/// what it has been told.
final class FrameTests: XCTestCase {
    private let frame = PretendFrame(port: 8081)

    override func setUpWithError() throws {
        continueAfterFailure = false
        try frame.set(#"{"reset": true}"#)
    }

    override func tearDownWithError() throws {
        try frame.set(#"{"reset": true}"#)
    }

    // MARK: Frame

    @MainActor
    func testScreen() {
        let app = start()
        let screen = app.switches["frame.screen"].firstMatch
        XCTAssertTrue(isOn(screen))
        take("frame", app)
        screen.tap()
        waitUntil("the screen is off", 15) { !self.isOn(screen) && self.media("screenOn") as? Bool == false }
        pause(1)
        take("frame-off", app)
        screen.tap()
        waitUntil("the screen is on", 15) { self.isOn(screen) && self.media("screenOn") as? Bool == true }
    }

    /// The value follows the finger, goes out once, and nothing else on the panel moves.
    @MainActor
    func testBrightness() {
        let app = start()
        let track = app.descendants(matching: .any)["frame.brightness"].firstMatch, screen = app.switches["frame.screen"].firstMatch
        XCTAssertTrue(said(track).hasPrefix("Automatic"))
        let place = screen.frame
        // Between the two keys.
        let from = track.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: track.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.2)))
        waitUntil("the frame has a value of its own", 15) { !self.said(track).hasPrefix("Automatic") && self.brightness < 60 }
        XCTAssertEqual(screen.frame, place)
        XCTAssertEqual(said(track), "\(brightness) percent")
        take("frame-brightness", app)

        // The key at the right end leads to the next full ten.
        let before = brightness
        track.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.5)).tap()
        waitUntil("it is brighter", 15) { self.brightness == (before / 10 + 1) * 10 }

        // The way back stands where the automatic was lost, and the track does not move for it.
        let stands = track.frame
        app.buttons["frame.automatic"].tap()
        waitUntil("the frame goes by the light again", 15) { self.said(track).hasPrefix("Automatic") && self.isAutomatic }
        XCTAssertFalse(app.buttons["frame.automatic"].exists)
        XCTAssertEqual(track.frame, stands)
    }

    @MainActor
    func testNight() throws {
        // With 24 hours the wheel's 10 would be another one.
        let app = start(["-AppleLocale", "en_US", "-testEmpty"])
        let night = app.switches["night.switch"].firstMatch, from = app.buttons["night.from"]
        XCTAssertFalse(isOn(night))
        XCTAssertFalse(from.isEnabled)
        night.tap()
        waitUntil("it goes dark at night", 15) { self.isOn(night) && self.rules == ["* 23 * * *", "* 0-6 * * *"] }
        XCTAssertTrue(from.isEnabled)
        take("frame-night", app)

        from.tap()
        let hour = app.pickerWheels.element(boundBy: 0)
        XCTAssertTrue(hour.waitForExistence(timeout: 10))
        pause(1)
        take("frame-time", app)
        hour.adjust(toPickerWheelValue: "10")
        XCTAssertEqual(rules, ["* 23 * * *", "* 0-6 * * *"], "Nothing is sent while the wheels turn")
        // The same time again closes them.
        from.tap()
        waitUntil("an hour earlier", 15) { self.rules == ["* 22-23 * * *", "* 0-6 * * *"] }
        XCTAssertFalse(hour.exists)
        pause(1)

        app.buttons["frame.more"].tap()
        let nights = app.buttons["night.Sunday to Thursday"]
        XCTAssertTrue(nights.waitForExistence(timeout: 10))
        // What has just opened is deaf for a moment, and for no longer.
        let mark = app.descendants(matching: .any)["test.deaf"].firstMatch
        waitUntil("the panel was deaf once and can be pressed", 5) { mark.exists && mark.label == "hears 1" }
        take("frame-more", app)
        XCTAssertEqual(mark.label, "hears 1")
        nights.tap()
        waitUntil("not at the weekend", 15) { nights.isSelected && self.rules == ["* 22-23 * * 0-4", "* 0-6 * * 1-5"] }

        app.buttons["page.back"].firstMatch.tap()
        XCTAssertTrue(night.waitForExistence(timeout: 10))
        pause(1)
        night.tap()
        waitUntil("no more dark hours", 15) { !self.isOn(night) && self.rules == [] }
        night.tap()
        waitUntil("the same hours again", 15) { self.rules == ["* 22-23 * * 0-4", "* 0-6 * * 1-5"] }
    }

    /// What the app cannot read it does not touch.
    @MainActor
    func testRulesOfAnotherKind() throws {
        let own = "* 13 * * 1"
        try frame.ask("POST", "/settings.json", #"{"quietHours": ["\#(own)"]}"#)
        let app = start()
        XCTAssertTrue(app.descendants(matching: .any)["night.byHand"].firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(app.switches["night.switch"].firstMatch.exists)
        take("frame-by-hand", app)
        XCTAssertEqual(rules, [own])
    }

    @MainActor
    func testLostLink() throws {
        let app = start()
        try frame.set(#"{"gone": 90}"#)
        let line = app.staticTexts["wall.line"].firstMatch
        let screen = app.switches["frame.screen"].firstMatch, night = app.switches["night.switch"].firstMatch
        waitUntil("the link is lost", 60) { line.exists && line.label.contains("Can’t reach") }
        screen.tap()
        waitUntil("it says what was not sent", 10) { line.label.contains("“Screen” wasn’t sent") }
        waitUntil("the switch has gone back", 5) { self.isOn(screen) }
        night.tap()
        waitUntil("that, too", 10) { line.label.contains("“Off at night” wasn’t sent") }
        waitUntil("this one has gone back as well", 5) { !self.isOn(night) }
        take("frame-lost", app)
    }

    /// The frame had no pictures when the app was opened, and has them now.
    @MainActor
    func testSync() throws {
        try frame.set(#"{"pendingThumbs": true}"#)
        let app = start()
        let sync = app.buttons["frame.sync"]
        XCTAssertTrue(sync.waitForExistence(timeout: 10))
        pause(4)
        try frame.set(#"{"pendingThumbs": 0, "packSpeed": 800}"#)
        sync.tap()
        waitUntil("they are on their way", 20) { self.said(sync).hasPrefix("Getting") && self.said(sync).hasSuffix("new pictures") }
        take("sync-running", app)
        try frame.set(#"{"packSpeed": 0}"#)
        waitUntil("they are here", 40) { self.said(sync).first?.isNumber == true && self.said(sync).contains(" new pictures") }
        take("sync-done", app)
        // One the frame draws only when it is asked for, and it takes some seconds.
        pause(5)
        sync.tap()
        waitUntil("the last one is here", 30) { ["Up to date", "1 new picture"].contains(self.said(sync)) }
        waitUntil("it says when that was", 30) { self.said(sync) == "Synced just now" }
        sync.tap()
        waitUntil("there is nothing more", 30) { self.said(sync) == "Up to date" }
    }

    /// The frame has new pictures and still sends its old pack, as it does for some minutes: they come by themselves, and what is said is
    /// true.
    @MainActor
    func testSyncBeforeTheFrameHasANewPack() throws {
        try frame.set(#"{"pendingThumbs": true, "packStays": true}"#)
        let app = start()
        let sync = app.buttons["frame.sync"]
        XCTAssertTrue(sync.waitForExistence(timeout: 10))
        pause(4)
        try frame.set(#"{"pendingThumbs": 0}"#)
        sync.tap()
        waitUntil("some have come, and some have not", 60) {
            self.said(sync).contains(" new pictures, ")
        }
        take("sync-waiting", app)
    }

    // MARK: More settings, and Connection

    @MainActor
    func testConnection() {
        let app = start()
        app.buttons["frame.more"].tap()
        let connection = app.buttons["frame.connection"]
        XCTAssertTrue(connection.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["frame.website"].exists)
        // What has just opened is deaf for a moment.
        pause(1)
        connection.tap()
        let home = app.descendants(matching: .any)["connection.At home"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 10))
        XCTAssertTrue(home.label.contains("localhost:8081") && home.label.contains("Answers"), home.label)
        pause(1)
        take("connection", app)

        let forget = app.buttons["connection.forget"]
        if !forget.isHittable { app.swipeUp() }
        forget.tap()
        let question = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Forget “'")).firstMatch
        XCTAssertTrue(question.waitForExistence(timeout: 5), "Nothing is forgotten without a question")
        pause(1)
        take("connection-forget", app)
        app.buttons.matching(NSPredicate(format: "label == 'Forget this frame' AND identifier != 'connection.forget'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Find it"].waitForExistence(timeout: 10), "As at the first start")
    }

    /// The one that hangs here answers first, and is left out.
    @MainActor
    func testAnotherFrame() throws {
        // It sends no id, and is another one by its name.
        let second = PretendFrame(port: 8080)
        try second.set(#"{"reset": true}"#)
        try second.ask("POST", "/settings.json", #"{"name": "Kitchen"}"#)
        defer { _ = try? second.set(#"{"reset": true}"#) }
        let app = start(["-testFind", "localhost:8081", "-testNetwork", "localhost:8080"])
        look(for: "Is this your frame?", app)
        XCTAssertTrue(app.staticTexts["find.text"].firstMatch.label.hasPrefix("Kitchen"))
        pause(2)
        take("find-another", app)
    }

    @MainActor
    func testNoOtherFrame() {
        let app = start(["-testFind", "localhost:8081"])
        look(for: "No other frame found", app)
        XCTAssertTrue(app.buttons["Type its address"].exists)
        pause(1)
        take("find-no-other", app)
    }

    @MainActor
    private func look(for title: String, _ app: XCUIApplication) {
        app.buttons["frame.more"].tap()
        let connection = app.buttons["frame.connection"], add = app.buttons["connection.add"]
        XCTAssertTrue(connection.waitForExistence(timeout: 10))
        // What has just opened is deaf for a moment.
        pause(1)
        connection.tap()
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        pause(1)
        if !add.isHittable { app.swipeUp() }
        add.tap()
        let page = app.staticTexts["find.title"].firstMatch
        waitUntil("the page is there", 10) { page.exists && page.label == "Find another frame" }
        pause(1)
        app.buttons["Find it"].tap()
        waitUntil(title, 25) { page.exists && page.label == title }
    }

    // MARK: Letters and windows

    @MainActor
    func testLargestLetters() {
        let app = start(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        take("frame-largest", app)
        let more = app.buttons["frame.more"]
        for _ in 0..<8 where !(more.exists && more.isHittable) {
            app.swipeUp()
            pause(0.5)
        }
        take("frame-largest-below", app)
        more.tap()
        pause(1)
        take("frame-more-largest", app)
    }

    @MainActor
    func testAWideWindow() {
        let app = start(["-testWindow", "951x669"])
        take("frame-wide", app)
        app.buttons["frame.more"].tap()
        pause(1)
        take("frame-more-wide", app)
    }

    // MARK: Steps

    @MainActor
    private func start(_ more: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-testReset", "-testHost", "localhost:8081", "-testOpen", "frame"] + more
        app.launch()
        waitUntil("the frame has answered", 60) { app.switches["frame.screen"].firstMatch.exists }
        pause(2)
        return app
    }

    @MainActor
    private func isOn(_ one: XCUIElement) -> Bool { one.value as? String == "1" }

    @MainActor
    private func said(_ one: XCUIElement) -> String { one.value as? String ?? "" }

    // MARK: What the frame says

    private func block(_ name: String) -> [String: Any] {
        guard let text = try? frame.ask("GET", "/state"),
              let state = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return [:] }
        return state[name] as? [String: Any] ?? [:]
    }

    private func media(_ name: String) -> Any? { block("media")[name] }
    private var rules: [String] { block("config")["quietHours"] as? [String] ?? ["not known"] }
    private var brightness: Int { block("ambient")["panelBrightness"] as? Int ?? -1 }
    private var isAutomatic: Bool { (block("ambient")["settings"] as? [String: Any])?["autoBrightness"] as? Bool ?? true }
}
