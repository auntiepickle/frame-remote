import Network
import XCTest
@testable import FrameRemote

@MainActor
final class AppModelTests: XCTestCase {
    private let suite = "AppModelTests"

    override func tearDown() async throws {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    }

    private func makeModel() throws -> AppModel {
        AppModel(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
    }

    func testFramesComeAndGo() throws {
        let model = try makeModel()
        XCTAssertNil(model.store)
        let hall = FrameRecord(name: "Hall", home: FrameAddress(host: "192.0.2.1"))
        let kitchen = FrameRecord(name: "Kitchen", home: FrameAddress(host: "192.0.2.2"))
        model.use(hall, pin: nil)
        model.open(.storage)
        model.use(kitchen, pin: nil)
        XCTAssertEqual(model.store?.record.id, kitchen.id)
        XCTAssertEqual(model.way, [])
        XCTAssertEqual(try makeModel().store?.record.id, kitchen.id, "The same after the next start")
        model.forget(kitchen.id)
        XCTAssertEqual(model.store?.record.id, hall.id)
        model.forget(hall.id)
        XCTAssertNil(model.store)
    }

    func testToTheWall() throws {
        let model = try makeModel()
        model.go(to: .collection)
        model.open(.gallery("One"))
        model.sheet = .note
        model.goToWall()
        XCTAssertEqual(model.way, [])
        XCTAssertNil(model.sheet)
    }

    func testTheWay() throws {
        let model = try makeModel()
        model.go(to: .collection)
        model.open(.gallery("One"))
        model.open(.piece("a"))
        model.open(.piece("a"))
        XCTAssertEqual(model.way, [.collection, .gallery("One"), .piece("a")], "A second tap opens nothing twice")
        model.back()
        XCTAssertEqual(model.way, [.collection, .gallery("One")])
        model.go(to: .collection)
        XCTAssertEqual(model.way, [.collection], "To its beginning")
        model.go(to: .games)
        XCTAssertEqual(model.way, [.games])
        model.go(to: .games)
        XCTAssertEqual(model.way, [])
        model.back()
        XCTAssertEqual(model.way, [])
    }
}
