import XCTest

/// Looks at the gray boxes (System/Boxes.swift) both ways up, and says where the buttons ended up. Its pictures are for people; only a tap
/// that does not arrive makes it red.
@MainActor
final class BoxesTests: XCTestCase {
    private var app: XCUIApplication!

    func testBothWaysUp() {
        executionTimeAllowance = 600
        app = XCUIApplication()
        app.launchArguments = ["-testReset", "-testBoxes"]
        for (name, way) in [("upright", UIDeviceOrientation.portrait), ("on-its-side", .landscapeLeft)] {
            app.launch()        // a stack that is still open would not tell how the page begins
            XCUIDevice.shared.orientation = way
            pause(3)
            look("boxes-now-" + name)
            tapThePicture(name)
            open("Collection")
            look("boxes-collection-" + name)
            tap("boxes.tile.4")
            look("boxes-collection-chosen-" + name)
            if app.buttons["boxes.deeper"].exists {
                tap("boxes.deeper")
                look("boxes-collection-deeper-" + name)
            }
            open("Games")
            look("boxes-split-view-" + name)
            open("Frame")
            look("boxes-frame-" + name)
        }
        XCUIDevice.shared.orientation = .portrait
    }

    /// Along its upper edge, where the bar lies over it.
    private func tapThePicture(_ name: String) {
        let picture = app.buttons["boxes.picture"]
        guard picture.waitForExistence(timeout: 10) else { return XCTFail("No picture, " + name) }
        for (count, place) in [(1, CGVector(dx: 0.2, dy: 0.04)), (2, CGVector(dx: 0.8, dy: 0.04)), (3, CGVector(dx: 0.5, dy: 0.5))] {
            let before = picture.label
            picture.coordinate(withNormalizedOffset: place).tap()
            pause(1)
            XCTAssertNotEqual(picture.label, before, "Tap \(count) at \(place.dx), \(place.dy) did not arrive, \(name)")
        }
        look("boxes-now-tapped-" + name)
    }

    private func open(_ tab: String) {
        let button = app.buttons[tab].firstMatch
        guard button.waitForExistence(timeout: 10) else { return XCTFail("No tab " + tab) }
        button.tap()
        pause(2)
    }

    private func tap(_ name: String) {
        let button = app.buttons[name].firstMatch
        guard button.waitForExistence(timeout: 10) else { return XCTFail("No " + name) }
        button.tap()
        pause(2)
    }

    /// A picture of the whole screen, and the places of all buttons as text.
    private func look(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
        let buttons = app.buttons.allElementsBoundByIndex.prefix(30).map { "\($0.label) [\($0.identifier)] \($0.frame)" }
        let text = XCTAttachment(string: buttons.joined(separator: "\n"))
        text.name = name + "-buttons"
        text.lifetime = .keepAlways
        add(text)
    }

    private func pause(_ seconds: Double) {
        Thread.sleep(forTimeInterval: seconds)
    }
}
