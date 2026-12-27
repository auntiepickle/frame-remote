import XCTest
@testable import FrameRemote

final class ChangesTests: XCTestCase {
    private let key = "local:A/a.png"
    private let start = Date(timeIntervalSince1970: 1000)
    private var changes = Changes()

    override func setUp() {
        changes = Changes()
    }

    /// What the frame says: a piece that hangs and stands in the library.
    private func seen(heartInState: Bool = false, heartInLibrary: Bool = false, screen: Bool = false) -> Changes.Seen {
        let current = FrameState.Current(key: key, favourite: heartInState)
        return Changes.Seen(state: FrameState(media: FrameState.Media(screenOn: screen, current: current)),
                            pieces: [key: Piece(key: key, favourite: heartInLibrary)])
    }

    private func setHeart(_ on: Bool) -> UUID {
        let key = self.key
        return changes.add(.heart(key), in: Mark.heart(key).documents, isIn: { seen in
            if let current = seen.state?.media?.current, current.key == key, (current.favourite ?? false) != on { return false }
            if let piece = seen.pieces[key], (piece.favourite ?? false) != on { return false }
            return true
        }, apply: { seen in
            if seen.state?.media?.current?.key == key { seen.state?.media?.current?.favourite = on }
            seen.pieces[key]?.favourite = on
        })
    }

    private func setScreen(_ on: Bool) -> UUID {
        changes.add(.screen, in: Mark.screen.documents, isIn: { $0.state?.media?.screenOn == on },
                    apply: { $0.state?.media?.screenOn = on })
    }

    private func confirm(_ id: UUID) { changes.confirmed(id, at: start) }

    private func isOnTile(_ seen: Changes.Seen) -> Bool? { changes.over(seen).pieces[key]?.favourite }
    private func isOnWall(_ seen: Changes.Seen) -> Bool? { changes.over(seen).state?.media?.current?.favourite }
    private func isScreenOn(_ seen: Changes.Seen) -> Bool? { changes.over(seen).state?.media?.screenOn }

    func testAHeartShowsAtOnceAndGoesBackWhenItIsRefused() {
        let id = setHeart(true)
        XCTAssertTrue(changes.isWaiting(.heart(key)))
        XCTAssertFalse(changes.isWaiting(.heart("another")))
        XCTAssertEqual(isOnTile(seen()), true)
        XCTAssertEqual(isOnWall(seen()), true)
        changes.takenBack(id)
        XCTAssertFalse(changes.isWaiting(.heart(key)))
        XCTAssertEqual(isOnTile(seen()), false)
    }

    /// The library that the tiles are drawn from is older than the state.
    func testTheHeartIsStillOnTheTileAfterTheNextState() {
        confirm(setHeart(true))
        XCTAssertFalse(changes.isWaiting(.heart(key)))

        let afterState = seen(heartInState: true)
        changes.settle(.state, askedAt: start + 1, seen: afterState)
        XCTAssertEqual(isOnTile(afterState), true)

        let afterLibrary = seen(heartInState: true, heartInLibrary: true)
        changes.settle(.library, askedAt: start + 3, seen: afterLibrary)
        XCTAssertEqual(isOnTile(afterLibrary), true)

        // And now it is the frame's again: somebody else takes the heart back.
        XCTAssertEqual(isOnTile(seen()), false)
        XCTAssertEqual(isOnWall(seen()), false)
    }

    /// The new library must not be held against a change because the state is still an old one, nor the other way round.
    func testEachDocumentIsAskedForItself() {
        confirm(setHeart(true))
        changes.settle(.library, askedAt: start + 1, seen: seen(heartInLibrary: true))
        changes.settle(.state, askedAt: start + 2, seen: seen(heartInState: true))
        XCTAssertEqual(isOnTile(seen()), false)
    }

    func testAnAnswerThatWasAskedForBeforeCountsForNothing() {
        let id = setHeart(true)
        changes.settle(.state, askedAt: start + 60, seen: seen())
        XCTAssertEqual(isOnWall(seen()), true, "It was not even confirmed")
        changes.confirmed(id, at: start + 61)
        changes.settle(.state, askedAt: start + 60, seen: seen())
        changes.settle(.library, askedAt: start + 60, seen: seen())
        XCTAssertEqual(isOnWall(seen()), true)
    }

    /// The frame answers first and switches the screen then.
    func testTheScreenDoesNotJumpBackWhileTheFrameSwitchesIt() {
        confirm(setScreen(true))
        changes.settle(.state, askedAt: start + 0.5, seen: seen(screen: false))
        XCTAssertEqual(isScreenOn(seen(screen: false)), true)
        changes.settle(.state, askedAt: start + 1.5, seen: seen(screen: true))
        XCTAssertEqual(isScreenOn(seen(screen: false)), false)
    }

    /// It said yes, started again before it had switched, and shows the old for good.
    func testAScreenOfAFrameThatRestartedIsBelievedAfterFiveSeconds() {
        confirm(setScreen(true))
        changes.settle(.state, askedAt: start + 4.9, seen: seen(screen: false))
        XCTAssertEqual(isScreenOn(seen(screen: false)), true)
        changes.settle(.state, askedAt: start + 5, seen: seen(screen: false))
        XCTAssertEqual(isScreenOn(seen(screen: false)), false)
    }

    func testTheLastOfTwoTapsWins() {
        let first = setHeart(true)
        let second = setHeart(false)
        XCTAssertEqual(isOnTile(seen()), false)
        changes.confirmed(first, at: start)
        changes.confirmed(second, at: start + 1)
        changes.settle(.state, askedAt: start + 2, seen: seen())
        changes.settle(.library, askedAt: start + 2, seen: seen())
        XCTAssertEqual(isOnTile(seen()), false, "The first one has come back")
        XCTAssertEqual(isOnWall(seen()), false)
    }

    func testARefusedSecondTapLeavesTheFirst() {
        confirm(setHeart(true))
        let second = setHeart(false)
        changes.takenBack(second)
        XCTAssertEqual(isOnTile(seen()), true)
    }

    func testLessTakesTheHeartsPlace() {
        let key = self.key
        confirm(setHeart(true))
        let less = changes.add(.less(key), in: Mark.less(key).documents, isIn: { _ in true }, apply: { seen in
            seen.pieces[key]?.less = true
            seen.pieces[key]?.favourite = false
        })
        changes.confirmed(less, at: start + 1)
        changes.settle(.state, askedAt: start + 2, seen: seen())
        changes.settle(.library, askedAt: start + 2, seen: seen())
        XCTAssertEqual(isOnTile(seen()), false)
    }

    /// Automatic, and a moment later the finger on the track: the state then never says "automatic" any more.
    func testABrightnessEndsTheAutomatic() {
        func set(_ mark: Mark, _ isAutomatic: Bool) -> UUID {
            changes.add(mark, in: mark.documents, isIn: { $0.state?.ambient?.settings?.autoBrightness == isAutomatic },
                        apply: { $0.state?.ambient?.settings?.autoBrightness = isAutomatic })
        }
        var said = Changes.Seen(state: FrameState())
        said.state?.ambient = FrameState.Ambient(settings: FrameState.Ambient.Settings(autoBrightness: false))
        confirm(set(.automatic, true))
        XCTAssertEqual(changes.over(said).state?.ambient?.settings?.autoBrightness, true)
        confirm(set(.brightness, false))
        changes.settle(.state, askedAt: start + 1, seen: said)
        XCTAssertEqual(changes.over(said).state?.ambient?.settings?.autoBrightness, false)
    }

    func testEachChangeKnowsItsDocuments() {
        XCTAssertEqual(Mark.heart("a").documents, [.state, .library])
        XCTAssertEqual(Mark.filter(.piece("a")).documents, [.state, .library])
        XCTAssertEqual(Mark.filter(.wall).documents, [.state])
        XCTAssertEqual(Mark.takenDown("a").documents, [.state, .library, .collection])
        XCTAssertEqual(Mark.hang.documents, [.state, .collection])
        XCTAssertEqual(Mark.note.documents, [.state])
    }
}
