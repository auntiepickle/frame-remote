import XCTest
@testable import FrameRemote

final class WallFillTests: XCTestCase {
    /// Never another picture than the one in front.
    func testWhichPieceFillsTheScreen() {
        XCTAssertEqual(WallFill.of(viewed: nil, hanging: "a", held: nil), .wall)
        XCTAssertEqual(WallFill.of(viewed: "a", hanging: "a", held: nil), .wall, "It hangs")
        XCTAssertEqual(WallFill.of(viewed: "b", hanging: "a", held: "b"), .piece("b"))
        XCTAssertEqual(WallFill.of(viewed: "b", hanging: "a", held: nil), .piece("b"), "Its picture is not here yet")
        XCTAssertEqual(WallFill.of(viewed: "b", hanging: nil, held: "b"), .piece("b"), "Nothing hangs")
        XCTAssertEqual(WallFill.of(viewed: "b", hanging: "a", held: "c"), .wall, "Another one is on its way, and held in front")
        XCTAssertEqual(WallFill.of(viewed: nil, hanging: "a", held: "c"), .wall)
    }

    /// It lies there as it will when it hangs.
    func testHowMuchOfItIsSeen() {
        XCTAssertTrue(WallWords.isWhole(Piece(key: "a", type: "image")), "One's own photo is not cut")
        XCTAssertFalse(WallWords.isWhole(Piece(key: "a", type: "image", credit: Credit(artist: "Somebody"))))
        XCTAssertFalse(WallWords.isWhole(Piece(key: "a", type: "scene")))
        XCTAssertTrue(WallWords.isWhole(Piece(key: "a", type: "scene", games: true)))
        XCTAssertTrue(WallWords.isWhole(nil))
    }
}
