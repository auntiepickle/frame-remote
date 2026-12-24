import XCTest
@testable import FrameRemote

final class CollectionWallTests: XCTestCase {
    private let night = Gallery(name: "Night", count: 4, keys: ["a", "b", "c", "d"], intervalMinutes: 30)
    private let shores = Gallery(name: "Shores", count: 3, onWall: true, keys: ["d", "e", "f"])
    private let hills = Gallery(name: "Hills", count: 2, keys: ["g", "h"])
    private let empty = Gallery(name: "Empty", count: 0, keys: [])

    private func made(_ hanging: [String]?, minutes: Double? = 15, isNew: Bool = false) -> CollectionWall {
        CollectionWall(hanging: hanging, galleries: [night, shores, hills, empty], minutes: minutes, isNew: isNew)
    }

    // MARK: What a band offers

    func testOneGalleryHangs() {
        let wall = made(["Shores"])
        XCTAssertEqual(wall.choice(for: shores), .hangs(canLeave: false), "Without a name everything would hang")
        XCTAssertEqual(wall.choice(for: night), .hang(canJoin: true))
        XCTAssertEqual(wall.choice(for: empty), .nothing)
    }

    func testTwoGalleriesHang() {
        let wall = made(["Shores", "Night"])
        XCTAssertEqual(wall.choice(for: shores), .hangs(canLeave: true))
        XCTAssertEqual(wall.choice(for: night), .hangs(canLeave: true))
        XCTAssertEqual(wall.choice(for: hills), .hang(canJoin: true))
    }

    func testEverythingHangs() {
        let wall = made([])
        XCTAssertEqual(wall.choice(for: shores), .hang(canJoin: false), "Beside everything there is nothing to be added")
        XCTAssertEqual(wall.choice(for: hills), .hang(canJoin: false))
    }

    /// The list says it, and nobody else yet.
    func testWhatHangsIsNotKnown() {
        let wall = made(nil)
        XCTAssertEqual(wall.choice(for: shores), .hangs(canLeave: false))
        XCTAssertEqual(wall.choice(for: hills), .hang(canJoin: false))
        XCTAssertNil(wall.row(former: nil))
        XCTAssertNil(wall.row(former: ["Night"]))
    }

    func testAnEmptyGalleryThatHangsIsSaidToHang() {
        XCTAssertEqual(made(["Empty"]).choice(for: empty), .hangs(canLeave: false))
    }

    // MARK: The row

    func testTheRowCountsEachPieceOnce() {
        XCTAssertEqual(made(["Shores"]).row(former: nil), CollectionWall.Row(names: "Shores", second: "3 pieces, 15 min each"))
        XCTAssertEqual(made(["Shores", "Hills"]).row(former: nil), CollectionWall.Row(names: "Shores, Hills", second: "5 pieces, 15 min each"))
        XCTAssertEqual(made(["Shores", "Night"]).count, 6, "One piece is in both")
        XCTAssertEqual(made([]).row(former: nil), CollectionWall.Row(names: "Everything on the frame", second: "8 pieces, 15 min each"))
    }

    func testAGallerysOwnTimeCounts() {
        XCTAssertEqual(made(["Shores", "Night"]).timeSetter, night)
        XCTAssertEqual(made(["Shores", "Night"]).row(former: nil)?.second, "6 pieces, 30 min each")
        XCTAssertNil(made([]).timeSetter)
    }

    /// The frame has said its time of the wall before.
    func testAfterAHangTheOldTimeIsNotSaid() {
        XCTAssertEqual(made(["Hills"], minutes: 30, isNew: true).row(former: nil)?.second, "2 pieces")
        XCTAssertEqual(made(["Night"], minutes: 15, isNew: true).row(former: nil)?.second, "4 pieces, 30 min each")
    }

    func testWhatIsNotKnownIsNotSaid() {
        XCTAssertEqual(made(["Gone"]).row(former: nil), CollectionWall.Row(names: "Gone", second: ""))
        XCTAssertNil(made(["Shores", "Gone"]).count)
        XCTAssertEqual(CollectionWall(hanging: ["Shores"]).row(former: nil)?.second, "", "Before the lists are there")
        XCTAssertEqual(made(["Shores"], minutes: nil).row(former: nil)?.second, "3 pieces")
    }

    func testTheWayBack() {
        XCTAssertEqual(made(["Night"]).row(former: ["Shores", "Hills"]),
                       CollectionWall.Row(names: "Night", second: "Before: Shores, Hills", canPutBack: true))
        XCTAssertEqual(made(["Night"]).row(former: [])?.second, "Before: Everything on the frame")
    }

    func testCounts() {
        XCTAssertEqual(CollectionWall.pieces(0), "No pieces")
        XCTAssertEqual(CollectionWall.pieces(1), "1 piece")
        XCTAssertEqual(CollectionWall.pieces(46), "46 pieces")
    }

    // MARK: The galleries of a piece

    func testGalleriesOfAPiece() {
        XCTAssertEqual(made([]).galleries(with: "d").map { $0.name }, ["Night", "Shores"])
        XCTAssertEqual(made([]).galleries(with: "x"), [])
    }

    /// Under more than one heading a gallery is still one.
    @MainActor
    func testFromTheStoreEachGalleryComesOnce() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = UUID(), kept = Kept(frame: id, in: folder)
        kept.write(CollectionList(groups: [GalleryGroup(id: "1", name: "1", galleries: [night, shores]),
                                           GalleryGroup(id: "2", name: "2", galleries: [shores, hills])]), etag: nil, "collection")
        var state = FrameState()
        state.media = FrameState.Media(playlist: FrameState.Hanging(selected: ["Hills"], intervalMinutes: 20))
        kept.write(state, etag: nil, "state")
        let address = try XCTUnwrap(FrameAddress(typed: "10.0.0.7"))
        let store = FrameStore(record: FrameRecord(id: id, name: "Frame", home: address), pin: nil, kept: kept,
                               makeAPI: { FrameClient(address: $0, pin: $1) })
        let wall = CollectionWall(store)
        XCTAssertEqual(wall.galleries.map { $0.name }, ["Night", "Shores", "Hills"])
        XCTAssertEqual(wall.hanging, ["Hills"])
        XCTAssertEqual(wall.minutes, 20)
        XCTAssertFalse(wall.isNew)
    }
}
