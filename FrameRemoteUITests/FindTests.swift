import XCTest

/// From the first start to the wall of the pretend frame with the four paintings, and a picture of each step. "-testFind" says where the
/// search looks: nothing here has a frame's name, and the simulator has no question for the home network.
final class FindTests: XCTestCase {
    private let frame = PretendFrame(port: 8081)
    /// Nothing listens there.
    private let nowhere = "localhost:8099"

    override func setUpWithError() throws {
        continueAfterFailure = false
        try frame.set(#"{"reset": true}"#)
    }

    override func tearDownWithError() throws {
        try frame.set(#"{"reset": true}"#)
    }

    @MainActor
    func testFirstStart() throws {
        let app = start(["-testFind", "localhost:8081"])
        XCTAssertFalse(app.buttons["Done"].exists, "There is nothing to go back to")
        take("find-begin", app)

        try frame.set(#"{"delay": 3}"#)
        app.buttons["Find it"].tap()
        waitUntil("it looks", 5) { self.title(app) == "Looking for your frame" }
        take("find-looking", app)
        try frame.set(#"{"reset": true}"#)
        waitForFrame(app)
        take("find-found", app)

        app.buttons["Yes"].tap()
        waitForWall(app)
        // Where the picture fills the screen, and is cut by that.
        if !app.buttons["action.less"].exists {
            XCTAssertTrue(app.staticTexts["wall.line"].firstMatch.label.hasPrefix("Tap the picture"))
        }
        take("find-wall", app)
    }

    @MainActor
    func testNotFoundAndTyped() {
        let app = start(["-testFind", nowhere])
        app.buttons["Find it"].tap()
        waitUntil("it gives up", 20) { self.title(app) == "Can’t find your frame" }
        take("find-not-found", app)
        app.buttons["Try again"].tap()
        waitUntil("it looks again", 5) { self.title(app) == "Looking for your frame" }
        app.buttons["Type its address"].tap()
        let field = app.textFields["find.address"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        pause(1)
        take("find-typing", app)

        field.tap()
        field.typeText(nowhere)
        pause(1)
        take("find-keyboard", app)
        app.buttons["Connect"].tap()
        let line = app.staticTexts["find.line"].firstMatch
        waitUntil("nothing answers", 20) { line.exists && line.label.hasPrefix("Nothing answers there") }
        XCTAssertEqual(field.value as? String, nowhere, "What was typed stays")
        take("find-typed-wrong", app)

        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2) + "81\n")
        waitForFrame(app)
        app.buttons["Yes"].tap()
        waitForWall(app)
    }

    /// Nobody answers to the name, and the frame is somewhere in the network. The next start knows where.
    @MainActor
    func testFoundByItsNumber() {
        let app = start(["-testFind", nowhere, "-testNetwork", "localhost:8081"])
        app.buttons["Find it"].tap()
        waitForFrame(app)
        take("find-by-number", app)
        app.buttons["Yes"].tap()
        waitForWall(app)
        app.terminate()
        app.launchArguments = []
        app.launch()
        waitForWall(app)
    }

    @MainActor
    func testFirstStartWithAPIN() throws {
        try frame.set(#"{"pin": "4711"}"#)
        let app = start(["-testFind", "localhost:8081"])
        app.buttons["Find it"].tap()
        waitForFrame(app)
        app.buttons["Yes"].tap()
        let page = app.staticTexts["pin.title"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 15))
        pause(1)
        take("find-pin", app)

        enter("1234", app)
        XCTAssertEqual(digits(app), "4 digits typed")
        app.buttons["pin.unlock"].tap()
        let line = app.staticTexts["find.line"].firstMatch
        waitUntil("the PIN is wrong", 15) { line.exists && line.label.hasPrefix("That PIN isn’t right") }
        XCTAssertTrue(page.exists)
        XCTAssertEqual(digits(app), "No digits typed")
        take("find-pin-wrong", app)

        enter("4711", app)
        take("find-pin-typed", app)
        app.buttons["pin.unlock"].tap()
        waitUntil("the page is closed", 15) { !page.exists }
        waitForWall(app)
        take("find-pin-wall", app)
    }

    /// On the wall a tap asks for the PIN, Done forgets it, and the right PIN does what was wanted.
    @MainActor
    func testWhatWasWantedGoesOn() throws {
        try frame.set(#"{"pin": "4711"}"#)
        let app = start(["-testHost", "localhost:8081"], waits: false)
        waitForWall(app)
        let less = app.buttons["action.less"]
        if !less.exists { app.descendants(matching: .any)["wall.picture"].firstMatch.tap() }
        XCTAssertTrue(less.waitForExistence(timeout: 10))
        less.tap()
        let page = app.staticTexts["pin.title"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 15))
        app.buttons["Done"].firstMatch.tap()
        waitUntil("the page is closed", 10) { !page.exists }

        less.tap()
        XCTAssertTrue(page.waitForExistence(timeout: 15))
        enter("4711", app)
        app.buttons["pin.unlock"].tap()
        waitUntil("the page is closed", 15) { !page.exists }
        waitUntil("less often is on", 15) { less.isSelected }
    }

    @MainActor
    func testLargestLetters() throws {
        try frame.set(#"{"pin": "4711"}"#)
        let app = start(["-testFind", "localhost:8081", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        take("find-largest", app)
        app.buttons["Find it"].tap()
        waitForFrame(app)
        take("find-largest-found", app)
        app.buttons["Yes"].tap()
        XCTAssertTrue(app.staticTexts["pin.title"].firstMatch.waitForExistence(timeout: 15))
        pause(1)
        take("find-largest-pin", app)
        enter("4711", app)
        app.buttons["pin.unlock"].tap()
        waitForWall(app)
    }

    // MARK: Steps

    @MainActor
    private func start(_ more: [String], waits: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-testReset"] + more
        app.launch()
        if waits {
            waitUntil("the first page is there", 60) { self.title(app) == "Find your frame" }
            pause(1)
        }
        return app
    }

    @MainActor
    private func title(_ app: XCUIApplication) -> String? {
        // For a moment there are two of them, one going and one coming.
        let title = app.staticTexts["find.title"].firstMatch
        return title.exists ? title.label : nil
    }

    @MainActor
    private func waitForFrame(_ app: XCUIApplication) {
        waitUntil("the frame is found", 20) { self.title(app) == "Is this your frame?" }
        XCTAssertTrue(app.staticTexts["find.text"].firstMatch.label.contains("Sudden Shower"))
        // For its picture.
        pause(2)
    }

    @MainActor
    private func waitForWall(_ app: XCUIApplication) {
        let wall = app.descendants(matching: .any)["wall.picture"].firstMatch
        waitUntil("the wall is there", 30) { wall.exists && wall.label.contains("Sudden Shower") }
        pause(2)
    }

    @MainActor
    private func enter(_ pin: String, _ app: XCUIApplication) {
        for digit in pin { app.buttons["pin.\(digit)"].tap() }
    }

    @MainActor
    private func digits(_ app: XCUIApplication) -> String? {
        app.descendants(matching: .any)["pin.field"].firstMatch.value as? String
    }
}
