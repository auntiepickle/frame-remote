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
        XCTAssertEqual(model.others, [hall])
        XCTAssertEqual(try makeModel().store?.record.id, kitchen.id, "The same after the next start")
        // To and fro, as Connection does it.
        for frame in model.others { model.use(frame, pin: nil) }
        XCTAssertEqual(model.store?.record.id, hall.id)
        XCTAssertEqual(model.others.map { $0.id }, [kitchen.id])
        for frame in model.others { model.use(frame, pin: nil) }
        model.forget(kitchen.id)
        XCTAssertEqual(model.store?.record.id, hall.id)
        model.forget(hall.id)
        XCTAssertNil(model.store)
    }

    /// The wait before the wall comes after a first connection only, and once more when the app was closed during it.
    func testTheWaitForThePictures() throws {
        let model = try makeModel()
        let hall = FrameRecord(name: "Hall", home: FrameAddress(host: "192.0.2.1"))
        model.use(hall, pin: nil)
        XCTAssertNil(model.ready, "A frame that is known, or a test, does not wait")
        model.getReady(nil)
        let ready = try XCTUnwrap(model.ready)
        XCTAssertNotNil(try makeModel().ready)
        model.use(FrameRecord(name: "Kitchen", home: FrameAddress(host: "192.0.2.2")), pin: nil)
        XCTAssertNil(model.ready)
        model.goOn(after: ready)
        model.use(hall, pin: nil)
        model.getReady(nil)
        model.goOn(after: ready)
        XCTAssertNotNil(model.ready, "That was the last one")
        try model.goOn(after: XCTUnwrap(model.ready))
        XCTAssertNil(model.ready)
        for frame in model.others { model.forget(frame.id) }
        model.forget(hall.id)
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

    /// Beside the wall a page stays when something is sent to it, and only a panel closes.
    func testLookingAtTheWall() throws {
        let model = try makeModel()
        model.go(to: .collection)
        model.open(.gallery("One"))
        model.open(.piece("a"))
        model.pagesStandBeside = true
        model.lookAtWall()
        XCTAssertEqual(model.way, [.collection, .gallery("One")])
        model.pagesStandBeside = false
        model.lookAtWall()
        XCTAssertEqual(model.way, [])
    }

    func testWhereAPageHasAPlaceOfItsOwn() {
        func shown(_ way: [Place]) -> [Place] { Place.shown(way, hasPlaceForPage: true) }
        XCTAssertEqual(shown([]), [.collection])
        XCTAssertEqual(shown([.frame, .more]), [.collection, .frame, .more])
        XCTAssertEqual(shown([.hanging]), [.collection, .hanging])
        XCTAssertEqual(shown([.games]), [.games])
        XCTAssertEqual(shown([.collection, .storage]), [.collection, .storage])
        XCTAssertEqual(Place.shown([], hasPlaceForPage: false), [])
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
