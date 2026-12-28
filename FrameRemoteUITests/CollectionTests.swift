import XCTest

/// Goes through the galleries, Storage, what hangs and a piece in front of the pretend frame with the four paintings, of which the first
/// hangs, and takes a picture of each. Buttons are looked for by name and never by place.
final class CollectionTests: XCTestCase {
    private let frame = PretendFrame(port: 8081)
    private let hung = "Quiet shores", other = "Night skies"

    override func setUpWithError() throws {
        continueAfterFailure = false
        try frame.set(#"{"reset": true}"#)
    }

    override func tearDownWithError() throws {
        try frame.set(#"{"reset": true}"#)
    }

    // MARK: The Collection

    /// A double tap on Hang hangs, and does not open the menu that stands there afterwards.
    @MainActor
    func testHangAndPutBack() {
        let app = start()
        take("collection", app)
        let mark = app.buttons["gallery.\(other).wall"], back = app.buttons["formerWall.putBack"]
        XCTAssertFalse(back.exists, "Nothing has been hung here yet")
        scroll(to: app.buttons["gallery.\(other).hang"], app)
        app.buttons["gallery.\(other).hang"].doubleTap()
        XCTAssertTrue(mark.waitForExistence(timeout: 10))
        pause(1)
        XCTAssertFalse(app.buttons["Hang everything"].exists)
        XCTAssertTrue(back.exists)
        XCTAssertTrue(app.buttons["collection.wall"].label.contains(other))
        take("collection-hung", app)

        back.tap()
        waitUntil("the other one is gone", 10) { !mark.exists && !back.exists }
        XCTAssertTrue(app.buttons["collection.wall"].label.contains(hung))
    }

    @MainActor
    func testHangAsWellAndTakeOff() {
        let app = start()
        scroll(to: app.buttons["gallery.\(other)"], app)
        app.buttons["gallery.\(other)"].press(forDuration: 1.2)
        let join = app.buttons["Hang as well"]
        XCTAssertTrue(join.waitForExistence(timeout: 5))
        pause(1)
        take("collection-menu", app)
        join.tap()
        XCTAssertTrue(app.buttons["gallery.\(other).wall"].waitForExistence(timeout: 10))

        app.buttons["collection.wall"].tap()
        let off = app.buttons["hanging.\(other).takeOff"], last = app.buttons["hanging.\(hung).takeOff"]
        XCTAssertTrue(off.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["hanging.time.own"].waitForExistence(timeout: 10), "One of them has a time of its own")
        pause(1)
        take("hanging", app)
        off.tap()
        waitUntil("only one hangs", 10) { !off.exists && !last.exists }
        XCTAssertTrue(app.buttons["hanging.\(hung)"].exists, "The last one stays")
        XCTAssertTrue(app.buttons["formerWall.putBack"].exists)
        take("hanging-one", app)
    }

    // MARK: A gallery and Storage

    @MainActor
    func testGallery() {
        let app = start()
        open(hung, app)
        XCTAssertTrue(tile("Sudden Shower", app).waitForExistence(timeout: 20))
        pause(3)
        take("gallery", app)
        XCTAssertTrue(tile("Sudden Shower", app).label.contains("On the wall"))

        tile("Moonlight", app).press(forDuration: 1.2)
        let down = app.buttons["Take down"].firstMatch
        XCTAssertTrue(down.waitForExistence(timeout: 5))
        pause(1)
        take("gallery-menu", app)
        down.tap()
        let back = app.buttons["notice.button"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        waitUntil("the tile is gone", 10) { !self.tile("Moonlight", app).exists }
        take("gallery-down", app)
        back.tap()
        waitUntil("the tile is there again", 10) { self.tile("Moonlight", app).exists }
    }

    @MainActor
    func testStorage() {
        let app = start()
        openStorage(app)
        let stored = tile("Foggy field", app)
        XCTAssertTrue(stored.waitForExistence(timeout: 20))
        pause(3)
        take("storage", app)

        stored.press(forDuration: 1.2)
        let delete = app.buttons["Delete from the frame"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        let question = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Delete “Foggy field”")).firstMatch
        XCTAssertTrue(question.waitForExistence(timeout: 5), "Nothing is deleted without a question")
        take("storage-delete", app)
    }

    /// What was deleted leaves its panel, and nothing goes without a question.
    @MainActor
    func testDeleteWhereItIsOpen() {
        let app = start()
        openStorage(app)
        let stored = tile("Foggy field", app)
        XCTAssertTrue(stored.waitForExistence(timeout: 20))
        stored.tap()
        let delete = app.buttons["piece.delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        // What has just opened is deaf for a moment.
        pause(1)
        delete.tap()
        let yes = app.buttons.matching(NSPredicate(format: "label == 'Delete from the frame' AND identifier != 'piece.delete'")).firstMatch
        XCTAssertTrue(yes.waitForExistence(timeout: 5))
        pause(1)
        take("piece-delete", app)
        yes.tap()
        waitUntil("the panel is closed, and the piece is gone", 10) { !delete.exists && !stored.exists }
    }

    /// Hang now takes the place of Put back, and a double tap must not press both.
    @MainActor
    func testPutBackFromStorage() {
        let app = start()
        openStorage(app)
        let stored = tile("Foggy field", app)
        XCTAssertTrue(stored.waitForExistence(timeout: 20))
        stored.tap()
        let back = app.buttons["piece.putBack"]
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        pause(2)
        XCTAssertFalse(app.buttons["piece.hang"].exists, "From Storage it first goes back to its galleries")
        XCTAssertTrue(app.buttons["piece.delete"].exists)
        take("piece-stored", app)
        back.doubleTap()
        XCTAssertTrue(app.buttons["piece.hang"].waitForExistence(timeout: 10))
        pause(1)
        XCTAssertTrue(app.buttons["piece.hang"].exists)
    }

    // MARK: A piece

    @MainActor
    func testPiece() {
        let app = start()
        open(hung, app)
        tile("Moonlight", app).tap()
        let hang = app.buttons["piece.hang"], five = app.buttons["piece.time.5 min"]
        XCTAssertTrue(hang.waitForExistence(timeout: 10))
        XCTAssertTrue(hang.label.hasPrefix("Hang now"))
        pause(3)
        take("piece", app)
        five.tap()
        waitUntil("5 min are chosen", 10) { five.isSelected && !app.staticTexts["piece.time.now"].exists }
        take("piece-time", app)
        XCTAssertTrue(app.buttons["piece.gallery.\(hung)"].exists)

        hang.tap()
        waitUntil("it hangs", 40) { self.wall(app).label.contains("Moonlight") }
        if !app.buttons["wall.title"].exists { wall(app).tap() }
        XCTAssertTrue(app.buttons["wall.title"].waitForExistence(timeout: 10))
        app.buttons["wall.title"].tap()
        let line = app.descendants(matching: .any)["piece.hangs"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 20))
        pause(2)
        take("piece-hangs", app)
    }

    /// The button fills the screen with the piece that is in front, and not with the one that hangs. The way back leads to its panel.
    @MainActor
    func testPreviewOnTheWholeScreen() throws {
        let app = start(["-testEmpty"])
        // In a window that is hardly higher than wide the picture stands beside its words, and cannot be larger.
        try XCTSkipIf(app.frame.height < 1.2 * app.frame.width, "Not in this window")
        open(hung, app)
        let moonlight = tile("Moonlight", app), key = String(moonlight.identifier.dropFirst("piece.".count))
        XCTAssertTrue(key.hasPrefix("local:"))
        moonlight.tap()
        XCTAssertTrue(app.buttons["piece.hang"].waitForExistence(timeout: 10))
        pause(2)
        let fill = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Fill the screen with'")).firstMatch
        XCTAssertTrue(fill.waitForExistence(timeout: 5))
        XCTAssertTrue(fill.label.contains("Moonlight"), fill.label)
        fill.tap()
        let name = app.staticTexts["preview.title"], hang = app.buttons["preview.hang"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        XCTAssertTrue(name.label.hasPrefix("Moonlight"))
        XCTAssertEqual(app.staticTexts["preview.line"].label, "Preview")
        XCTAssertTrue(hang.exists)
        pause(2)
        take("preview-full", app)
        // The key of the piece whose picture lies there.
        let shown = app.descendants(matching: .any)["test.preview"].firstMatch
        XCTAssertEqual(shown.label, "shows: \(key)")

        // Somebody else sends another piece to the wall.
        try frame.set(#"{"build": 5}"#)
        try frame.show("Drum Bridge")
        for _ in 0..<6 {
            pause(1)
            XCTAssertEqual(shown.label, "shows: \(key)")
            XCTAssertTrue(name.label.hasPrefix("Moonlight"))
        }
        take("preview-other-move", app)
        try frame.set(#"{"build": null}"#)
        waitUntil("the other one hangs", 30) { self.hangs("Drum Bridge") }
        pause(3)
        XCTAssertEqual(shown.label, "shows: \(key)")

        app.buttons["Close the preview"].firstMatch.tap()
        waitUntil("the preview is gone", 10) { !name.exists }
        pause(1)
        XCTAssertTrue(app.buttons["piece.hang"].isHittable, "The panel is still there")
        XCTAssertTrue(panel("Moonlight", app).exists, "Its title is there, and not \(titles(app))")
        take("preview-back", app)

        // A double tap opens it, and does not close it again. From there it can be hung as well.
        fill.doubleTap()
        XCTAssertTrue(hang.waitForExistence(timeout: 10))
        pause(1)
        hang.tap()
        waitUntil("it hangs, and the label is gone", 40) { !name.exists && self.wall(app).label.contains("Moonlight") }
        pause(1)
        XCTAssertFalse(hangs(app).exists || app.buttons["piece.hang"].exists, "Nothing is open")
        take("preview-hung", app)
    }

    /// It comes to the wall while somebody looks at it, but not from here: the panel stays.
    @MainActor
    func testPreviewThatIsHungElsewhere() throws {
        let app = start(["-testEmpty"])
        try XCTSkipIf(app.frame.height < 1.2 * app.frame.width, "Not in this window")
        open(hung, app)
        tile("Moonlight", app).tap()
        let fill = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Fill the screen with'")).firstMatch
        XCTAssertTrue(fill.waitForExistence(timeout: 10))
        pause(2)
        fill.tap()
        let name = app.staticTexts["preview.title"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        try frame.show("Moonlight")
        waitUntil("the preview is over", 40) { !name.exists }
        XCTAssertTrue(app.descendants(matching: .any)["piece.hangs"].firstMatch.waitForExistence(timeout: 20))
        XCTAssertTrue(panel("Moonlight", app).exists, "The panel is still open, and not \(titles(app))")
    }

    // MARK: Without the frame, and behind a dark screen

    @MainActor
    func testLostLink() throws {
        let app = start()
        try frame.set(#"{"gone": 90}"#)
        let line = app.staticTexts["wall.line"].firstMatch
        waitUntil("the link is lost", 60) { line.exists && line.label.hasPrefix("Can’t reach") }
        app.buttons["gallery.\(other).hang"].tap()
        waitUntil("it says what was not sent", 10) { line.label.contains("wasn’t sent") }
        take("collection-lost", app)
        XCTAssertFalse(app.buttons["gallery.\(other).wall"].exists)
    }

    @MainActor
    func testScreenOff() throws {
        try frame.ask("GET", "/control?action=screen&on=0")
        let app = start()
        open(hung, app)
        tile("Moonlight", app).tap()
        let hang = app.buttons["piece.hang"]
        XCTAssertTrue(hang.waitForExistence(timeout: 10))
        waitUntil("the key says that it turns the screen on", 20) { hang.label.hasPrefix("Turn on and hang") }
        // What has just opened is deaf for a moment.
        pause(1)
        take("piece-off", app)
        hang.tap()
        waitUntil("it hangs", 60) { self.wall(app).label.contains("Moonlight") }
        XCTAssertFalse(app.buttons["wall.turnOn"].exists)
    }

    // MARK: The largest letters

    @MainActor
    func testLargestLetters() {
        let app = start(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        take("collection-largest", app)
        app.buttons["collection.wall"].tap()
        waitUntil("what hangs is open", 10) { self.title(app) == "On the wall" }
        pause(1)
        take("hanging-largest", app)
        app.buttons["hanging.\(hung)"].tap()
        waitUntil("the gallery is open", 10) { self.title(app) == self.hung }
        pause(2)
        take("gallery-largest", app)
        scroll(to: tile("Sudden Shower", app), app)
        tile("Sudden Shower", app).tap()
        pause(2)
        take("piece-largest", app)
    }

    // MARK: Steps

    /// What the frame itself says.
    private func hangs(_ title: String) -> Bool {
        guard let text = try? frame.ask("GET", "/state"),
              let state = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              let current = (state["media"] as? [String: Any])?["current"] as? [String: Any] else { return false }
        return (current["title"] as? String)?.hasPrefix(title) == true
    }

    /// Opens the Collection, and waits for its pictures.
    @MainActor
    private func start(_ more: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-testReset", "-testHost", "localhost:8081", "-testOpen", "collection"] + more
        app.launch()
        let bands = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'gallery.'"))
        waitUntil("the galleries are there", 60) { bands.firstMatch.exists }
        waitUntil("it is known what hangs", 20) { app.buttons["collection.wall"].label.contains(self.hung) }
        pause(3)
        return app
    }

    /// The list builds only what is in sight.
    @MainActor
    private func scroll(to button: XCUIElement, _ app: XCUIApplication) {
        for _ in 0..<12 {
            if button.exists, button.isHittable { return }
            app.swipeUp()
            pause(0.5)
        }
        XCTFail("Not found by scrolling: \(button)")
    }

    @MainActor
    private func open(_ gallery: String, _ app: XCUIApplication) {
        let band = app.buttons["gallery.\(gallery)"]
        scroll(to: band, app)
        band.tap()
        waitUntil("\(gallery) is open", 10) { self.title(app) == gallery }
    }

    @MainActor
    private func openStorage(_ app: XCUIApplication) {
        let row = app.buttons["collection.storage"]
        scroll(to: row, app)
        row.tap()
        waitUntil("Storage is open", 10) { self.title(app) == "Storage" }
    }

    /// Of the page in front: the one that a finger would reach. The others lie below it.
    @MainActor
    private func title(_ app: XCUIApplication) -> String {
        let titles = app.staticTexts.matching(identifier: "page.title").allElementsBoundByIndex
        return titles.last { $0.exists && $0.isHittable }?.label ?? ""
    }

    /// The title of the panel of this piece. Below it may lie the page from which it was opened, with a title of its own.
    @MainActor
    private func panel(_ title: String, _ app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "identifier == 'page.title' AND label BEGINSWITH %@", title)).firstMatch
    }

    /// For the message of a test that fails.
    @MainActor
    private func titles(_ app: XCUIApplication) -> [String] {
        app.staticTexts.matching(identifier: "page.title").allElementsBoundByIndex.map { $0.label }
    }

    /// The line of the open panel that says that its piece hangs.
    @MainActor
    private func hangs(_ app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any)["piece.hangs"].firstMatch }

    @MainActor
    private func tile(_ title: String, _ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'piece.local:' AND label BEGINSWITH %@", title)).firstMatch
    }

    @MainActor
    private func wall(_ app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any)["wall.picture"].firstMatch }
}
