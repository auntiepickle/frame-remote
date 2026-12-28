import SwiftUI
import XCTest
@testable import FrameRemote

@MainActor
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

    func testWhichPieceIsHeld() {
        let other = Going(key: "c", title: "C", step: .onItsWay), nameless = Going(key: nil, title: nil, step: .asking)
        XCTAssertEqual(WallFill.held(full: nil, viewed: "b", nil), "b")
        XCTAssertEqual(WallFill.held(full: nil, viewed: "b", other), "c")
        XCTAssertNil(WallFill.held(full: nil, viewed: "b", nameless))
        for going in [nil, other, nameless, Going(key: "b", title: "B", step: .asking)] {
            XCTAssertEqual(WallFill.held(full: "b", viewed: "b", going), "b")
        }
    }

    /// Another phone sends something to the wall while a piece fills the screen here: it stays, with its own picture and its own name,
    /// while that is on its way, when it fails, and when it hangs.
    func testSomebodyElsesMoveDuringAPreview() async {
        let place = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: place) }
        let pictures = PictureStore(folder: place), frame = FrameAPIOnlyPack(), screen = WallScreen()
        frame.answer = Picture(data: PicturesOnly.png(9, 16))
        pictures.api = { frame }
        let looked = Piece(key: "b", title: "B", mtime: 1)
        await screen.hang(WallWanted(piece: WallPiece(key: "a", title: "A")), pictures, isReduced: true)
        await screen.hold(nil, "b", looked, pictures, hanging: "a", isReduced: true)
        XCTAssertEqual(screen.picture(of: "b")?.key, "b")

        for going in [Going(key: "c", title: "C", step: .onItsWay), Going(key: nil, title: nil, step: .asking),
                      Going(key: "c", title: "C", step: .failed("No"))] {
            await screen.hold(going, "b", looked, pictures, hanging: "a", isReduced: true)
            XCTAssertEqual(screen.coming?.title, "B")
            XCTAssertEqual(screen.picture(of: "b")?.key, "b")
            XCTAssertNil(screen.picture(of: "c"))
        }
        await screen.hang(WallWanted(piece: WallPiece(key: "c", title: "C")), pictures, isReduced: true)
        XCTAssertEqual(screen.piece?.key, "c")
        XCTAssertEqual(screen.coming?.key, "b")
        XCTAssertEqual(screen.picture(of: "b")?.key, "b")

        // Its own: it grows into the wall.
        await screen.hold(Going(key: "b", title: "B", step: .onItsWay), "b", looked, pictures, hanging: "c", isReduced: true)
        await screen.hang(WallWanted(piece: WallPiece(key: "b", title: "B")), pictures, isReduced: true)
        XCTAssertEqual(screen.piece?.key, "b")
        XCTAssertNil(screen.coming)
        XCTAssertEqual(screen.picture(of: "b")?.key, "b")
    }

    /// A new scene that the frame is still drawing: no picture of it is on the phone. It is let go all the same when it hangs, after "Hang
    /// now" and by the wall's own clock, or the wall would stay dim and its buttons at rest.
    func testOneWithoutAPictureIsLetGoWhenItHangs() async {
        let place = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: place) }
        let pictures = PictureStore(folder: place), frame = FrameAPIOnlyPack(), looked = Piece(key: "b", title: "B", mtime: 1)
        pictures.api = { frame }
        for isFromHere in [true, false] {
            let screen = WallScreen()
            await screen.hang(WallWanted(piece: WallPiece(key: "a", title: "A")), pictures, isReduced: true)
            await screen.hold(nil, "b", looked, pictures, hanging: "a", isReduced: true)
            XCTAssertEqual(screen.coming?.key, "b")
            XCTAssertNil(screen.comingImage)
            if isFromHere {
                await screen.hold(Going(key: "b", title: "B", step: .onItsWay), "b", looked, pictures, hanging: "a", isReduced: true)
                XCTAssertTrue(screen.isWaiting)
                // The store is through with it before the wall is.
                await screen.hold(nil, "b", looked, pictures, hanging: "b", isReduced: true)
            }
            await screen.hang(WallWanted(piece: WallPiece(key: "b", title: "B")), pictures, isReduced: true)
            XCTAssertEqual(screen.piece?.key, "b")
            XCTAssertNil(screen.coming, "\(isFromHere)")
            XCTAssertFalse(screen.isWaiting)
        }
    }

    /// Somebody else deletes it while it is looked at.
    func testADeletedOneKeepsItsName() async {
        let place = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: place) }
        let pictures = PictureStore(folder: place), frame = FrameAPIOnlyPack(), screen = WallScreen()
        pictures.api = { frame }
        await screen.hold(nil, "b", Piece(key: "b", title: "B", mtime: 1), pictures, hanging: "a", isReduced: true)
        await screen.hold(nil, "b", nil, pictures, hanging: "a", isReduced: true)
        XCTAssertEqual(screen.coming?.title, "B")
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
