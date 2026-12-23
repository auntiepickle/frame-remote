import XCTest
@testable import FrameRemote

final class KeptTests: XCTestCase {
    private let caches = URL.temporaryDirectory.appending(path: "KeptTests-" + UUID().uuidString, directoryHint: .isDirectory)

    override func tearDown() {
        try? FileManager.default.removeItem(at: caches)
    }

    func testWhatWasWrittenComesBack() throws {
        let kept = Kept(frame: UUID(), in: caches)
        XCTAssertNil(kept.read([Int].self, "list"))
        kept.write([1, 2], etag: "\"j-1\"", "list")
        kept.write([3], etag: nil, "a/long name?.png")
        let found = try XCTUnwrap(kept.read([Int].self, "list"))
        XCTAssertEqual(found.value, [1, 2])
        XCTAssertEqual(found.etag, "\"j-1\"")
        XCTAssertLessThan(abs(found.at.timeIntervalSinceNow), 60)
        XCTAssertEqual(kept.read([Int].self, "a/long name?.png")?.value, [3])
        XCTAssertNil(kept.read([String].self, "list"))
    }

    func testTwoFramesNeverMix() throws {
        let one = Kept(frame: UUID(), in: caches), two = Kept(frame: UUID(), in: caches)
        one.write([1], etag: nil, "list")
        XCTAssertNil(two.read([Int].self, "list"))

        // Not even when the files of one end up in the folder of the other.
        try FileManager.default.copyItem(at: one.folder, to: two.folder)
        XCTAssertNil(two.read([Int].self, "list"))

        two.write([2], etag: nil, "list")
        one.removeAll()
        XCTAssertNil(one.read([Int].self, "list"))
        XCTAssertEqual(two.read([Int].self, "list")?.value, [2])
    }

    func testTheFolderStaysOutOfBackups() throws {
        let kept = Kept(frame: UUID(), in: caches)
        kept.write([1], etag: nil, "list")
        let values = try kept.folder.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true)
    }

    func testACopyOfAnOlderFormatIsNotRead() throws {
        let kept = Kept(frame: UUID(), in: caches)
        kept.write([1], etag: "\"j-1\"", "list")
        let files = try FileManager.default.contentsOfDirectory(at: kept.folder, includingPropertiesForKeys: nil)
        let file = try XCTUnwrap(files.first)
        var entry = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil)
                                  as? [String: Any])
        entry["format"] = Kept.format - 1
        try PropertyListSerialization.data(fromPropertyList: entry, format: .binary, options: 0).write(to: file)
        XCTAssertNil(kept.read([Int].self, "list"))
    }

    func testTheFramesOwnDocumentsComeBack() throws {
        let kept = Kept(frame: UUID(), in: caches)
        let library = Library(pieces: [Piece(key: "local:A/a.png", when: .object(["parts": .array([.string("evening")])]),
                                             size: 7)], albums: ["A"])
        kept.write(library, etag: nil, "library")
        XCTAssertEqual(kept.read(Library.self, "library")?.value, library)

        let list = CollectionList(groups: [GalleryGroup(id: "g", name: "G", galleries: [Gallery(name: "One")])])
        kept.write(list, etag: nil, "collection")
        XCTAssertEqual(kept.read(CollectionList.self, "collection")?.value, list)

        let state = FrameState(app: FrameState.App(version: "9.9"),
                               media: FrameState.Media(screenOn: true, move: FrameState.Move(id: 4, state: .up)))
        kept.write(state.forKeeping, etag: nil, "state")
        let found = try XCTUnwrap(kept.read(FrameState.self, "state")?.value)
        XCTAssertEqual(found.app?.version, "9.9")
        XCTAssertEqual(found.media?.move?.id, 4)
        XCTAssertEqual(found.media?.move?.state, .up)
    }

    func testAFileThatWentWrongIsNone() throws {
        let kept = Kept(frame: UUID(), in: caches)
        kept.write([1], etag: nil, "list")
        for file in try FileManager.default.contentsOfDirectory(at: kept.folder, includingPropertiesForKeys: nil) {
            try Data("rubbish".utf8).write(to: file)
        }
        XCTAssertNil(kept.read([Int].self, "list"))
    }
}
