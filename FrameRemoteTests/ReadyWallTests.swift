import XCTest
@testable import FrameRemote

/// The small pictures on the page of the wait: out of the pack while it comes, and each in one place.
@MainActor
final class ReadyWallTests: XCTestCase {
    private func records(_ count: Int, from first: Int = 0, wide: Bool = false) -> [PackNews.Record] {
        let picture = wide ? PicturesOnly.png(16, 9) : PicturesOnly.png(9, 16)
        return (first..<(first + count)).map { PackNews.Record(name: UInt64($0), data: picture) }
    }

    private func wait(_ isTrue: () -> Bool) async {
        for _ in 0..<400 where !isTrue() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    // MARK: Out of the pack

    /// Cut anywhere, in two or in many: each record comes once, whole, and not before its last byte.
    func testRecordsComeOutOfAPackThatIsCut() {
        let bytes = MadePack.bytes([(key: "x", t: 1, data: Data([1, 2, 3])), (key: "y", t: 2, data: Data([4, 5])),
                                    (key: "z", t: 3, data: Data([6]))])
        let names = ["x", "y", "z"].map { PicturePack.name(of: $0) }
        for cut in 0...bytes.count {
            var reader = PackReader()
            let first = reader.take(bytes.prefix(cut)), have = cut < 29 ? 0 : cut < 45 ? 1 : cut < 60 ? 2 : 3
            XCTAssertEqual(first.count, have, "\(cut)")
            XCTAssertEqual(reader.have, have)
            XCTAssertEqual(reader.total, cut < 12 ? nil : 3)
            let all = first + reader.take(bytes.dropFirst(cut))
            XCTAssertEqual(all.map { $0.name }, names)
            XCTAssertEqual(all.map { $0.data }, [Data([1, 2, 3]), Data([4, 5]), Data([6])])
        }
        var reader = PackReader(), all: [PackNews.Record] = []
        for byte in bytes { all += reader.take(Data([byte])) }
        XCTAssertEqual(all.map { $0.name }, names)
        XCTAssertEqual(reader.take(Data([9, 9, 9])).count, 0, "What follows is for apps to come")
    }

    func testSomethingElseIsNoPack() {
        var reader = PackReader()
        XCTAssertEqual(reader.take(Data("<html>not a pack at all</html>".utf8)).count, 0)
        XCTAssertEqual(reader.take(MadePack.bytes([(key: "x", t: 1, data: Data([1]))])).count, 0)
        XCTAssertNil(reader.total)
    }

    /// The part on the phone, as after a new start of the app: what came before the link broke is told again.
    func testAPartThatGoesOn() async throws {
        let place = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: place) }
        let bytes = MadePack.bytes([(key: "x", t: 1, data: Data([1, 2, 3])), (key: "y", t: 2, data: Data([4, 5]))])
        let before = PackFile(place), first = await before.open().turn
        _ = try await before.begin("one", from: 0, size: bytes.count, first)
        _ = try await before.append(bytes.prefix(31), first)
        let unwatched = try await before.news(first)
        XCTAssertNil(unwatched)
        await before.close()

        let after = PackFile(place), again = await after.open(isWatched: true)
        XCTAssertEqual(again.from, 31)
        _ = try await after.begin("one", from: 31, size: bytes.count, again.turn)
        var news = try await after.news(again.turn)
        XCTAssertEqual(news?.total, 2)
        XCTAssertEqual(news?.have, 1)
        XCTAssertEqual(news?.records.map { $0.name }, [PicturePack.name(of: "x")])
        _ = try await after.append(bytes.dropFirst(31), again.turn)
        news = try await after.news(again.turn)
        XCTAssertEqual(news?.have, 2)
        XCTAssertEqual(news?.records.map { $0.name }, [PicturePack.name(of: "y")])
    }

    // MARK: Which ones hang

    func testItGrowsAllTheTime() {
        XCTAssertEqual(ReadyWall.count(0, room: 100), 0)
        XCTAssertEqual(ReadyWall.count(1, room: 100), 100)
        XCTAssertEqual(ReadyWall.count(0.05, room: 0), 0)
        let counts = (1...100).map { ReadyWall.count(Double($0) / 100, room: 100) }
        XCTAssertEqual(counts, counts.sorted())
        XCTAssertGreaterThan(counts[2], 20, "A shape already at 3 percent")
        XCTAssertLessThan(counts[89], 100)
    }

    func testThePoolTakesThemFromAllOver() {
        var pool = ReadyPool()
        XCTAssertEqual(pool.pick(3).count, 0)
        pool.take(records(100))
        XCTAssertEqual(pool.pick(4).map { $0.name }, [0, 25, 50, 75])
        pool.take(records(2, from: 200))
        let next = pool.pick(5).map { $0.name }
        XCTAssertEqual(Array(next.prefix(2)), [200, 201], "The new ones first")
        XCTAssertEqual(next.count, 5)
        XCTAssertEqual(Set(next).intersection([0, 25, 50, 75]), [])
        XCTAssertEqual(pool.pick(1000).count, 93)
    }

    /// Only as many are made as there is room for, what hangs in large is not among them, and none comes twice.
    func testTheWallFills() async {
        let wall = ReadyWall()
        wall.room = 20
        wall.hung = "hung"
        let own = PackNews.Record(name: PicturePack.name(of: "hung"), data: PicturesOnly.png(9, 16))
        wall.take(PackNews(total: 200, have: 10, records: [own] + records(9)))
        await wait { wall.tiles.count >= 7 }
        XCTAssertEqual(wall.tiles.count, ReadyWall.count(0.05, room: 20))
        let first = wall.tiles.first
        // The link broke, and they come once more.
        wall.take(PackNews(total: 200, have: 10, records: [own] + records(9)))
        wall.take(PackNews(total: 200, have: 200, records: records(190, from: 9)))
        await wait { wall.tiles.count >= 20 }
        XCTAssertEqual(wall.tiles.count, 20)
        XCTAssertTrue(wall.tiles.first === first, "What hangs stays")
        // The phone was opened, and there is more room.
        wall.room = 30
        await wait { wall.tiles.count >= 30 }
        XCTAssertEqual(wall.tiles.count, 30)
    }

    func testThoseThatLieAcrossComeLast() async {
        let wall = ReadyWall()
        wall.room = 6
        wall.take(PackNews(total: 6, have: 6, records: records(2, wide: true) + records(4, from: 10)))
        await wait { wall.tiles.count >= 6 }
        XCTAssertEqual(wall.tiles.map { $0.width > $0.height }, [false, false, false, false, true, true])
    }

    // MARK: Where they hang

    private let space = ReadySpace(size: CGSize(width: 393, height: 852), scale: 3, wall: CGRect(x: 0, y: 0, width: 393, height: 720),
                                   clock: 59, picture: CGRect(x: 98, y: 187, width: 197, height: 350))

    func testTheTilesAreSmallEnoughForTheirPictures() {
        for (size, scale) in [(CGSize(width: 393, height: 720), 3.0), (CGSize(width: 604, height: 740), 3.0),
                              (CGSize(width: 1024, height: 1230), 2.0), (CGSize(width: 430, height: 393), 3.0)] {
            let grid = ReadyGrid(ReadySpace(size: size, scale: scale, wall: CGRect(origin: .zero, size: size)))
            XCTAssertGreaterThan(grid.order.count, 40)
            XCTAssertLessThan(grid.order.count, 280)
            for frame in grid.frames {
                XCTAssertLessThanOrEqual(frame.height * scale, 64 * 3 + 0.5)
                XCTAssertLessThanOrEqual(frame.width * scale, 36 * 3 + 0.5)
                XCTAssertTrue(CGRect(origin: .zero, size: size).contains(frame), "None is cut")
            }
            for (at, one) in grid.frames.enumerated() {
                XCTAssertFalse(grid.frames.dropFirst(at + 1).contains { $0.intersects(one) })
            }
        }
    }

    /// At every moment the free place that is nearest to the large picture is the next one, so there are no holes.
    func testItGrowsOutwardsWithoutHoles() throws {
        let grid = ReadyGrid(space), picture = try XCTUnwrap(space.picture)
        XCTAssertEqual(Set(grid.order).count, grid.order.count)
        func distance(_ at: Int) -> CGFloat {
            let frame = grid.frames[at]
            let x = max(picture.minX - frame.midX, 0, frame.midX - picture.maxX)
            let y = max(picture.minY - frame.midY, 0, frame.midY - picture.maxY)
            return (x * x + y * y).squareRoot()
        }
        var most: CGFloat = 0
        for at in grid.order {
            XCTAssertGreaterThan(distance(at), most - 12)
            most = max(most, distance(at))
        }
        for (at, frame) in grid.frames.enumerated() {
            XCTAssertEqual(grid.order.contains(at), !picture.insetBy(dx: -2, dy: -2).contains(frame), "Only behind it nothing hangs")
        }
    }

    func testBehindTheClock() {
        let grid = ReadyGrid(space)
        XCTAssertEqual(Set(zip(grid.frames, grid.lights).filter { $0.0.minY < 49 }.map { $0.1 }), [ReadyGrid.dim])
        var plain = space
        plain.isPlain = true
        XCTAssertFalse(ReadyGrid(plain).order.contains { grid.frames[$0].minY < 49 })
    }

    func testWhoeverHasAPlaceKeepsIt() {
        var hanging = ReadyHanging()
        hanging.hang(2, in: [5, 3, 1])
        XCTAssertEqual(hanging.places, [5, 3])
        hanging.hang(3, in: [7, 3, 5, 1])
        XCTAssertEqual(hanging.places, [5, 3, 7])
        hanging.hang(1, in: [1])
        XCTAssertEqual(hanging.places, [5, 3, 7])
        hanging.hang(9, in: [7, 1])
        XCTAssertEqual(hanging.places, [5, 3, 7, 1])
    }
}
