import XCTest
@testable import FrameRemote

final class OutboxFilesTests: XCTestCase {
    private let place = URL.temporaryDirectory.appending(path: "OutboxFilesTests-" + UUID().uuidString,
                                                         directoryHint: .isDirectory)
    private var folder: URL { place.appending(path: "outbox", directoryHint: .isDirectory) }
    private var photo: URL { place.appending(path: "Chosen.JPG", directoryHint: .notDirectory) }

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        try Data("photo".utf8).write(to: photo)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: place)
    }

    private func makeItem(_ seconds: TimeInterval = 0) -> Outgoing {
        Outgoing(frame: UUID(), name: "photo.jpg", album: "Photos", bytes: 5, putUp: .until(Date(timeIntervalSince1970: 99)),
                 addedAt: Date(timeIntervalSince1970: 1000 + seconds))
    }

    func testAnItemComesBackAsItWas() throws {
        let files = OutboxFiles(folder: folder)
        XCTAssertEqual(files.items(), [])
        let later = makeItem(10), first = makeItem()
        try files.add(later, file: photo)
        try files.add(first, file: photo)
        XCTAssertEqual(OutboxFiles(folder: folder).items(), [first, later])

        let file = try XCTUnwrap(files.file(of: first.id))
        XCTAssertEqual(file.lastPathComponent, "file.jpg")
        XCTAssertEqual(try Data(contentsOf: file), Data("photo".utf8))
        XCTAssertTrue(FileManager.default.fileExists(atPath: photo.path(percentEncoded: false)))
    }

    func testEveryStepIsKept() throws {
        let files = OutboxFiles(folder: folder)
        var item = makeItem()
        try files.add(item, file: photo)
        for step in [Outgoing.Step.sending, .saved("local:Photos/photo.jpg"), .failed("No room"), .waiting] {
            item.step = step
            try files.update(item)
            XCTAssertEqual(files.items(), [item])
        }
        files.removeFile(of: item.id)
        XCTAssertNil(files.file(of: item.id))
        XCTAssertEqual(files.items(), [item])
    }

    func testARemovedOneDoesNotComeBack() throws {
        let files = OutboxFiles(folder: folder)
        let item = makeItem()
        try files.add(item, file: photo)
        files.remove(item.id)
        XCTAssertThrowsError(try files.update(item))
        XCTAssertEqual(files.items(), [])
        XCTAssertNil(files.file(of: item.id))
    }

    /// With one list for both, the later writer takes away what the other one added.
    func testTwoWritersInOneOutboxLoseNothing() throws {
        let app = OutboxFiles(folder: folder), sheet = OutboxFiles(folder: folder)
        let items = (0..<40).map { makeItem(TimeInterval($0)) }
        let photo = self.photo
        let wrong = Wrong()
        DispatchQueue.concurrentPerform(iterations: 40) { number in
            let files = number % 2 == 0 ? app : sheet
            do {
                try files.add(items[number], file: photo)
                // Whoever looks in between finds only whole ones.
                for item in files.items() where files.file(of: item.id) == nil { wrong.add("\(item.id) has no file") }
            } catch {
                wrong.add("\(error)")
            }
        }
        XCTAssertEqual(wrong.list, [])
        XCTAssertEqual(app.items(), items)
        XCTAssertEqual(sheet.items(), items)
    }

    func testAnUnfinishedOneIsNotSeenAndGoes() throws {
        let files = OutboxFiles(folder: folder)
        let half = folder.appending(path: "new-" + UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: half, withIntermediateDirectories: true)
        XCTAssertEqual(files.items(), [])
        files.removeUnfinished()
        XCTAssertTrue(FileManager.default.fileExists(atPath: half.path(percentEncoded: false)))
        files.removeUnfinished(olderThan: -60)
        XCTAssertFalse(FileManager.default.fileExists(atPath: half.path(percentEncoded: false)))
    }

    private final class Wrong: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [String] = []
        var list: [String] { lock.withLock { all } }
        func add(_ text: String) { lock.withLock { all.append(text) } }
    }
}
