import UIKit
import XCTest

/// What moves is shown moving, and stands still for whoever wants that. Looks at the same place some moments apart.
final class MovingTests: XCTestCase {
    private let frame = PretendFrame(port: 8081)

    override func setUpWithError() throws {
        continueAfterFailure = false
        try frame.set(#"{"reset": true}"#)
    }

    override func tearDownWithError() throws {
        try frame.set(#"{"reset": true}"#)
    }

    @MainActor
    func testATileMoves() throws {
        let app = launch(["-testOpen", "collection"]), tile = openWaves(app)
        try expectMotion(app) { tile.frame }
        take("moving-tile", app)
        XCTAssertTrue(tile.label.hasPrefix("Paper waves"), "It keeps its name")
    }

    /// Its clip is on the phone from the start before: it stands still because it must, and not because nothing has come yet.
    @MainActor
    func testATileStandsStill() throws {
        let app = launch(["-testOpen", "collection"]), before = openWaves(app)
        try expectMotion(app) { before.frame }
        app.terminate()
        app.launchArguments = ["-testOpen", "collection", "-testStill"]
        app.launch()
        let tile = openWaves(app)
        pause(6)
        let looks = try (0..<5).map { _ in try look(app, tile.frame) }
        for (one, other) in zip(looks, looks.dropFirst()) { XCTAssertLessThan(MovingTests.difference(one, other), 0.7) }
        take("moving-not", app)
    }

    /// After a scroll, after the background, and after a panel that lay over it.
    @MainActor
    func testATileMovesAgain() throws {
        let app = launch(["-testOpen", "collection"]), tile = openWaves(app)
        try expectMotion(app) { tile.frame }
        app.swipeUp()
        app.swipeDown()
        scroll(to: tile, app)
        try expectMotion(app) { tile.frame }

        XCUIDevice.shared.press(.home)
        pause(2)
        app.activate()
        XCTAssertTrue(tile.waitForExistence(timeout: 20))
        try expectMotion(app) { tile.frame }

        tile.tap()
        XCTAssertTrue(app.buttons["piece.hang"].waitForExistence(timeout: 10))
        pause(1)
        let back = app.buttons.matching(identifier: "page.back").allElementsBoundByIndex.last { $0.exists && $0.isHittable }
        try XCTUnwrap(back).tap()
        waitUntil("the panel is closed", 10) { !app.buttons["piece.hang"].exists }
        try expectMotion(app) { tile.frame }
    }

    /// Each cartridge has a clip of its own.
    @MainActor
    func testACartridgeMoves() throws {
        let app = launch(["-testOpen", "games"])
        let words = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Kite Season'")).firstMatch
        scroll(to: words, app)
        // Its picture stands before its words, and before the button, which may stand below them.
        let button = app.buttons["game.Kite Season.play"].firstMatch
        try expectMotion(app) {
            CGRect(x: words.frame.minX - 66, y: words.frame.union(button.frame).midY - 48, width: 54, height: 96)
        }
        take("moving-cartridge", app)
    }

    // MARK: Steps

    @MainActor
    private func launch(_ more: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-testReset", "-testHost", "localhost:8081"] + more
        app.launch()
        return app
    }

    @MainActor
    private func openWaves(_ app: XCUIApplication) -> XCUIElement {
        let band = app.buttons["gallery.Slow water"]
        scroll(to: band, app)
        band.tap()
        let isWaves = NSPredicate(format: "identifier BEGINSWITH 'piece.local:' AND label BEGINSWITH 'Paper waves'")
        let tile = app.buttons.matching(isWaves).firstMatch
        scroll(to: tile, app)
        return tile
    }

    @MainActor
    private func scroll(to thing: XCUIElement, _ app: XCUIApplication) {
        _ = thing.waitForExistence(timeout: 20)
        for _ in 0..<12 {
            if thing.exists, thing.isHittable { return }
            app.swipeUp()
            pause(0.5)
        }
        XCTFail("Not found by scrolling: \(thing)")
    }

    /// One change alone may be the still that got sharper: here it is another one at least three times out of four.
    @MainActor
    private func expectMotion(_ app: XCUIApplication, _ place: @MainActor () -> CGRect) throws {
        for _ in 0..<12 {
            pause(2)
            var looks: [[Double]] = []
            for _ in 0..<5 {
                looks.append(try look(app, place()))
                pause(0.35)
            }
            let changes = zip(looks, looks.dropFirst()).filter { MovingTests.difference($0, $1) > 1.5 }
            if changes.count >= 3 { return }
        }
        take("moving-failed", app)
        XCTFail("It does not move")
    }

    /// This part of the screen in 18 by 32 greys, 0 to 255.
    @MainActor
    private func look(_ app: XCUIApplication, _ place: CGRect) throws -> [Double] {
        let picture = try XCTUnwrap(app.screenshot().image.cgImage), scale = CGFloat(picture.width) / app.frame.width
        let part = place.applying(CGAffineTransform(scaleX: scale, y: scale)).integral
        let cut = try XCTUnwrap(picture.cropping(to: part)), width = 18, height = 32
        var greys = [UInt8](repeating: 0, count: width * height)
        try greys.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                                  bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                                  bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.interpolationQuality = .high
            context.draw(cut, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return greys.map { Double($0) }
    }

    /// Of one grey, on the average.
    private static func difference(_ one: [Double], _ other: [Double]) -> Double {
        zip(one, other).reduce(0) { $0 + abs($1.0 - $1.1) } / Double(max(1, one.count))
    }
}
