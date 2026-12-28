import XCTest
@testable import FrameRemote

/// The documents of ci/fixtures, as a frame has sent them. A property whose name is misspelt stays nil and says nothing, so here
/// each has to have a value in one of them. Which value does not matter.
final class FixturesTests: XCTestCase {
    /// "FrameState.Media.move"
    private var known: Set<String> = []
    private var filled: Set<String> = []

    private struct CartridgeList: Decodable {
        @SoftList var cartridges: [Cartridge]? = nil
    }

    func testEveryPropertyHasAValueInOneOfThem() throws {
        let folder = try XCTUnwrap(Bundle(for: FixturesTests.self).url(forResource: "fixtures", withExtension: nil))
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        for file in files where file.pathExtension == "json" {
            let name = file.deletingPathExtension().lastPathComponent
            do {
                look(at: try document(name, Data(contentsOf: file)))
            } catch {
                XCTFail("\(name): \(error)")
            }
        }
        // One of each kind, or a list that lost its documents would pass.
        for type in ["FrameState.Move.id", "Answer.ok", "ArcadeNow.playing", "Cartridge.title", "ClipAnswer.clip", "ClipEntry.version",
                     "CollectionList.groups", "Filters.filters", "Library.pieces", "NoteStyles.styles", "FrameSettings.name",
                     "Uploaded.saved"] {
            XCTAssertTrue(known.contains(type), type)
        }
        XCTAssertEqual(known.subtracting(filled).sorted(), [])
    }

    /// The word before the first "-" is its kind.
    private func document(_ name: String, _ data: Data) throws -> Any {
        let reader = JSONDecoder()
        switch name.split(separator: "-").first.map({ String($0) }) ?? name {
        case "state": return try reader.decode(FrameState.self, from: data)
        case "answer": return try reader.decode(Answer.self, from: data)
        case "arcade": return try reader.decode(ArcadeNow.self, from: data)
        case "cartridges": return try reader.decode(CartridgeList.self, from: data).cartridges ?? []
        case "clip": return try reader.decode(ClipAnswer.self, from: data)
        case "clips": return try reader.decode(ClipList.self, from: data)
        case "collection": return try reader.decode(CollectionList.self, from: data)
        case "filters": return try reader.decode(Filters.self, from: data)
        case "library": return try reader.decode(Library.self, from: data)
        case "notes": return try reader.decode(NoteStyles.self, from: data)
        case "settings": return FrameSettings(try reader.decode([String: JSONValue].self, from: data))
        case "upload": return try reader.decode(Uploaded.self, from: data)
        default: throw FrameError.unreadable
        }
    }

    /// Whether there is a value; an empty list is none. Notes the properties of the app's own types on the way.
    @discardableResult
    private func look(at value: Any) -> Bool {
        let mirror = Mirror(reflecting: value)
        let type = String(reflecting: Swift.type(of: value))
        switch mirror.displayStyle {
        case .optional?:
            guard let inside = mirror.children.first else { return false }
            return look(at: inside.value)
        case .collection?, .dictionary?, .tuple?:
            var isThere = false
            for child in mirror.children where look(at: child.value) { isThere = true }
            return isThere
        case .struct? where type.hasPrefix("FrameRemote.Soft"):
            guard let inside = mirror.children.first else { return false }
            return look(at: inside.value)
        case .struct? where type.hasPrefix("FrameRemote."):
            let owner = type.replacingOccurrences(of: "FrameRemote.", with: "")
            for child in mirror.children {
                // A wrapped property is stored under its name with "_" before it.
                let label = child.label ?? ""
                let name = owner + "." + (label.hasPrefix("_") ? String(label.dropFirst()) : label)
                known.insert(name)
                if look(at: child.value) { filled.insert(name) }
            }
            return true
        default:
            return true
        }
    }
}
