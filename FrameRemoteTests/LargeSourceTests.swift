import XCTest
@testable import FrameRemote

final class LargeSourceTests: XCTestCase {
    private func state(_ key: PieceKey, screenOn: Bool = true) -> FrameState {
        FrameState(media: FrameState.Media(screenOn: screenOn, current: FrameState.Current(key: key)))
    }

    func testAPictureHasItsFile() {
        let piece = Piece(key: "a", type: "image", size: 812)
        XCTAssertEqual(LargeSource(piece, nil, can: []), .file(bytes: 812))
        XCTAssertEqual(LargeSource(piece, state("a"), can: ["sharp"]), .file(bytes: 812), "It has more than the wall, and no filter")
        XCTAssertEqual(LargeSource(Piece(key: "a", type: "image"), nil, can: []), .file(bytes: 0))
    }

    func testEverythingElseOnlyWhileItHangs() {
        for type in ["scene", "gif", "video", "web"] {
            let piece = Piece(key: "a", type: type, size: 812)
            XCTAssertNil(LargeSource(piece, nil, can: ["sharp"]), type)
            XCTAssertNil(LargeSource(piece, state("b"), can: ["sharp"]), type)
            XCTAssertNil(LargeSource(piece, state("a"), can: []), type)
            XCTAssertNil(LargeSource(piece, state("a", screenOn: false), can: ["sharp"]), type)
            XCTAssertEqual(LargeSource(piece, state("a"), can: ["sharp"]), .wall, type)
        }
    }

    func testWhatMovesHasNoneAlsoWhileItHangs() {
        for medium in ["moving", "live"] {
            XCTAssertNil(LargeSource(Piece(key: "a", type: "scene", medium: medium), state("a"), can: ["sharp"]), medium)
        }
        XCTAssertEqual(LargeSource(Piece(key: "a", type: "scene", medium: "still"), state("a"), can: ["sharp"]), .wall)
    }

    func testALargeOneIsAskedAboutFirst() {
        XCTAssertFalse(LargeSource.wall.needsAsking)
        XCTAssertFalse(LargeSource.file(bytes: 8_000_000).needsAsking)
        XCTAssertTrue(LargeSource.file(bytes: 14_000_000).needsAsking)
    }

    @MainActor
    func testWhatIsAskedFor() async throws {
        let frame = PicturesOnly(), store = PictureStore(folder: URL.temporaryDirectory.appending(path: UUID().uuidString))
        store.api = { frame }
        let piece = Piece(key: "a", type: "image"), bytes = Data([1, 2, 3])
        frame.answer = { _, _ in Picture(data: bytes, key: "a") }
        let file = try await store.large(piece, .file(bytes: 3)), wall = try await store.large(piece, .wall)
        XCTAssertEqual([file, wall], [bytes, bytes])
        XCTAssertEqual(frame.asked, ["/file key=a", "/preview.png f=webp w=1080"])

        frame.answer = { _, _ in Picture(data: bytes, key: "b") }
        do {
            _ = try await store.large(piece, .wall)
            XCTFail("Another piece hangs")
        } catch {
            XCTAssertEqual(error as? PictureError, .anotherPiece)
        }
    }
}
