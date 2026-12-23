import XCTest

final class StartTests: XCTestCase {
    @MainActor
    func testItStarts() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "start"
        picture.lifetime = .keepAlways
        add(picture)
    }
}
