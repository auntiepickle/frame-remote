import XCTest
@testable import FrameRemote

final class GalleryTests: XCTestCase {
    // MARK: A gallery's picture

    func testTheLargeOneOnlyWhereTheFrameMakesItSmall() {
        let cover = Gallery.Cover(key: "a", t: 7), picture = Piece(key: "a", type: "image", mtime: 7)
        let soft: [PictureRef] = [.small("a", t: 7), .tile("a", t: 7)]
        XCTAssertEqual(GalleryCover.refs(cover, picture, can: ["large"], isSparing: false), soft + [.page("a", t: 7)])
        XCTAssertEqual(GalleryCover.refs(cover, picture, can: [], isSparing: false), soft, "The whole file would come")
        XCTAssertEqual(GalleryCover.refs(cover, picture, can: ["large"], isSparing: true), soft)
        XCTAssertEqual(GalleryCover.refs(cover, Piece(key: "a", type: "scene"), can: ["large"], isSparing: false), soft)
        XCTAssertEqual(GalleryCover.refs(cover, nil, can: ["large"], isSparing: false), soft, "Before the library is there")
    }

    func testStorageHasTheFirstPieceForACover() {
        let piece = Piece(key: "b", type: "scene", mtime: 3)
        XCTAssertEqual(GalleryCover.refs(nil, piece, can: [], isSparing: false), [.small("b", t: 3), .tile("b", t: 3)])
        XCTAssertEqual(GalleryCover.refs(nil, nil, can: [], isSparing: false), [])
    }

    // MARK: What stands where nothing is

    func testNotes() {
        func kind(_ link: LinkState, hasLists: Bool = false, hasFailed: Bool = false) -> GalleryNote.Kind {
            GalleryNote.Kind.of(link, hasLists: hasLists, hasFailed: hasFailed, empty: "Nothing")
        }
        XCTAssertEqual(kind(.asking), .waiting(isAsking: true))
        XCTAssertEqual(kind(.fresh), .waiting(isAsking: true))
        XCTAssertEqual(kind(.fresh, hasFailed: true), .failed)
        XCTAssertEqual(kind(.fresh, hasLists: true), .empty("Nothing"))
        XCTAssertEqual(kind(.silent(since: Date()), hasLists: true), .empty("Nothing"), "What the phone has kept counts")
        XCTAssertEqual(kind(.silent(since: Date()), hasFailed: true), .waiting(isAsking: false), "The line at the foot says why")
        XCTAssertEqual(kind(.pinNeeded), .waiting(isAsking: false))
    }

    func testWhatLessOftenAnswers() {
        XCTAssertEqual(GalleryDeeds.answer(isLess: true, isInOrder: false), "You'll see this half as often.")
        XCTAssertEqual(GalleryDeeds.answer(isLess: false, isInOrder: false), "You'll see this as often as the others.")
        XCTAssertEqual(GalleryDeeds.answer(isLess: true, isInOrder: true), "The wall plays in order; this changes nothing now.")
    }

    func testWhenTheFrameIsLost() {
        for link in [LinkState.silent(since: Date()), .networkRefused, .unknownName] { XCTAssertTrue(link.isLost) }
        for link in [LinkState.asking, .fresh, .starting(phase: nil), .pinNeeded] { XCTAssertFalse(link.isLost) }
    }
}
