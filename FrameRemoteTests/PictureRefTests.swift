import XCTest
@testable import FrameRemote

final class PictureRefTests: XCTestCase {
    private func gallery(_ times: Double?...) -> Gallery {
        Gallery(name: "One", covers: times.enumerated().map { Gallery.Cover(key: "k\($0.offset)", t: $0.element) })
    }

    private func query(_ ref: PictureRef) -> [String] {
        ref.request.query.map { $0.0 + "=" + $0.1 }
    }

    func testTheCoverOfAGallery() {
        let row: Set<String> = ["coverrow", "large"]
        XCTAssertNil(PictureRef(cover: gallery(), can: row))
        XCTAssertNil(PictureRef(cover: Gallery(name: "One"), can: row))
        XCTAssertEqual(PictureRef(cover: gallery(5, 6), can: row), .tile("k0", t: 5))
        XCTAssertEqual(PictureRef(cover: gallery(5, 6, 7), can: []), .tile("k0", t: 5))

        let three = PictureRef(cover: gallery(5, 6, 7, 8), can: row)
        XCTAssertEqual(three, .cover([.init(key: "k0", t: 5), .init(key: "k1", t: 6), .init(key: "k2", t: 7)], isRow: true))
        let four = PictureRef(cover: gallery(5, 6, 7, 8, 9), can: [])
        XCTAssertEqual(four, .cover([.init(key: "k0", t: 5), .init(key: "k1", t: 6), .init(key: "k2", t: 7), .init(key: "k3", t: 8)],
                                    isRow: false))
    }

    func testRequests() throws {
        XCTAssertEqual(PictureRef.small("a/1.png", t: 5).request.path, "/thumb")
        XCTAssertEqual(query(.small("a/1.png", t: 5)), ["key=a/1.png", "t=5", "f=webp", "s=160"])
        XCTAssertEqual(query(.tile("web:1", t: nil)), ["key=web:1", "f=webp"])
        XCTAssertEqual(query(.page("a", t: 5)), ["key=a", "t=5", "f=webp", "s=960"])

        let row = try XCTUnwrap(PictureRef(cover: gallery(5, 9, 7), can: ["coverrow"]))
        XCTAssertEqual(row.request.path, "/cover")
        XCTAssertEqual(query(row), ["k0=k0", "k1=k1", "k2=k2", "shape=row", "t=9", "f=webp"])
        let square = try XCTUnwrap(PictureRef(cover: gallery(5, nil, 7, 8), can: []))
        XCTAssertEqual(query(square), ["k0=k0", "k1=k1", "k2=k2", "k3=k3", "f=webp"])

        XCTAssertEqual(PictureRef.wall("a", stamp: "1", width: nil).request.path, "/preview.png")
        XCTAssertEqual(query(.wall("a", stamp: "1", width: nil)), ["f=webp", "w=270"])
        XCTAssertEqual(query(.wall("a", stamp: "1", width: 1080)), ["f=webp", "w=1080"])
        XCTAssertEqual(query(.filter("mat", "a")), ["id=mat", "w=160", "k=a"])
        XCTAssertEqual(query(.filter("mat", nil)), ["id=mat", "w=160"])
        XCTAssertEqual(query(.note(text: "Back at 6", style: "s", effect: "e")), ["text=Back at 6", "style=s", "effect=e", "w=360"])
    }

    func testOnlyWhatHasATimeIsForGood() {
        XCTAssertTrue(PictureRef.tile("a", t: 5).isForGood)
        XCTAssertFalse(PictureRef.tile("web:1", t: nil).isForGood)
        XCTAssertTrue(PictureRef.cover([.init(key: "a", t: 5)], isRow: true).isForGood)
        XCTAssertFalse(PictureRef.cover([.init(key: "a", t: 5), .init(key: "web:1")], isRow: true).isForGood)
        XCTAssertFalse(PictureRef.wall("a", stamp: "1", width: nil).isForGood)
        XCTAssertFalse(PictureRef.note(text: "a", style: "", effect: "").isForGood)
    }

    func testNames() {
        XCTAssertNotEqual(PictureRef.tile("a", t: 5).name, PictureRef.tile("a", t: 6).name)
        XCTAssertNotEqual(PictureRef.tile("a", t: 5).name, PictureRef.small("a", t: 5).name)
        XCTAssertNotEqual(PictureRef.filter("a", "bc").name, PictureRef.filter("ab", "c").name)
        XCTAssertEqual(PictureRef.wall("a", stamp: "1", width: nil).name, PictureRef.wall("a", stamp: "2", width: 1080).name)
    }

    func testTimes() {
        XCTAssertEqual(PictureRef.stamp(1_766_500_000), 1_766_500_000)
        XCTAssertEqual(PictureRef.stamp(5.7), 5)
        XCTAssertNil(PictureRef.stamp(nil))
        XCTAssertNil(PictureRef.stamp(.infinity))
        XCTAssertEqual(Piece(key: "a", mtime: 5).tile, .tile("a", t: 5))
    }
}
