import XCTest
@testable import FrameRemote

final class PictureFolderTests: XCTestCase {
    private var place = URL.temporaryDirectory

    override func setUp() {
        place = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: place)
    }

    func testThereAndBackAlsoAfterAStart() async {
        let folder = PictureFolder(place), bytes = Data([1, 2, 3])
        await folder.write(bytes, "tile a/ü #1", .pictures)
        let there = await folder.read("tile a/ü #1", .pictures)
        XCTAssertEqual(there, bytes)
        let other = await folder.read("tile a/ü #1", .clips)
        XCTAssertNil(other)

        let again = PictureFolder(place)
        let kept = await again.read("tile a/ü #1", .pictures), size = await again.bytes()
        XCTAssertEqual(kept, bytes)
        XCTAssertEqual(size, 3)
    }

    func testTheOldestUseGoesFirst() async {
        let folder = PictureFolder(place, limits: .init(pictures: 100, clips: 100, walls: 2)), bytes = Data(count: 40)
        await folder.write(bytes, "a", .pictures)
        await folder.write(bytes, "b", .pictures)
        _ = await folder.read("a", .pictures)
        await folder.write(bytes, "c", .pictures)
        let a = await folder.read("a", .pictures), b = await folder.read("b", .pictures), c = await folder.read("c", .pictures)
        XCTAssertNotNil(a)
        XCTAssertNil(b)
        XCTAssertNotNil(c)

        for name in ["1", "2", "3"] { await folder.write(bytes, name, .walls) }
        let first = await folder.read("1", .walls), last = await folder.read("3", .walls)
        XCTAssertNil(first)
        XCTAssertNotNil(last)
    }

    func testClearedByUsOrByIOS() async {
        let folder = PictureFolder(place)
        await folder.write(Data([1]), "a", .pictures)
        await folder.removeAll()
        let size = await folder.bytes(), gone = await folder.read("a", .pictures)
        XCTAssertEqual(size, 0)
        XCTAssertNil(gone)

        await folder.write(Data([1]), "b", .pictures)
        try? FileManager.default.removeItem(at: place)
        let cleared = await folder.read("b", .pictures)
        XCTAssertNil(cleared)
        await folder.write(Data([2]), "b", .pictures)
        let new = await folder.read("b", .pictures)
        XCTAssertEqual(new, Data([2]))
    }
}
