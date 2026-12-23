import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import FrameRemote

final class PieceFileTests: XCTestCase {
    /// A photo that lies on its side, and says where it was taken.
    @MainActor
    private func photo(_ width: Int, _ height: Int) throws -> Data {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(PicturesOnly.png(width, height) as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let bytes = NSMutableData()
        let target = try XCTUnwrap(CGImageDestinationCreateWithData(bytes as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil))
        let place: [CFString: Any] = [kCGImagePropertyGPSLatitude: 12.5, kCGImagePropertyGPSLatitudeRef: "N"]
        let about: [CFString: Any] = [kCGImagePropertyGPSDictionary: place, kCGImagePropertyOrientation: 6]
        CGImageDestinationAddImage(target, image, about as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(target))
        return bytes as Data
    }

    private func about(_ data: Data) throws -> [CFString: Any] {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        return try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }

    @MainActor
    func testTheCopyIsUprightAndDoesNotSayWhere() async throws {
        let frame = PicturesOnly(), store = PictureStore(folder: URL.temporaryDirectory.appending(path: UUID().uuidString))
        store.api = { frame }
        let taken = try photo(40, 20)
        XCTAssertNotNil(try about(taken)[kCGImagePropertyGPSDictionary])
        frame.answer = { _, _ in Picture(data: taken) }

        let file = try await PieceFile(Piece(key: "a", title: "Sea / Sky", type: "image"), .file(bytes: taken.count), store).make()
        XCTAssertEqual(file.lastPathComponent, "Sea   Sky.jpg")
        let made = try about(Data(contentsOf: file))
        XCTAssertNil(made[kCGImagePropertyGPSDictionary])
        XCTAssertEqual(made[kCGImagePropertyPixelWidth] as? Int, 20)
        XCTAssertEqual(made[kCGImagePropertyPixelHeight] as? Int, 40)
        XCTAssertEqual(made[kCGImagePropertyOrientation] as? Int ?? 1, 1)
        try FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    func testNoLargerThan4096() async throws {
        let png = await PicturesOnly.png(5000, 50)
        let jpeg = await PictureReader.jpeg(png, longest: 4096)
        XCTAssertEqual(try about(XCTUnwrap(jpeg))[kCGImagePropertyPixelWidth] as? Int, 4096)
        let none = await PictureReader.jpeg(Data("no picture".utf8), longest: 4096)
        XCTAssertNil(none)
    }

    func testNames() {
        XCTAssertEqual(PieceFile.name("Moonlight"), "Moonlight.jpg")
        XCTAssertEqual(PieceFile.name(""), "Picture.jpg")
        XCTAssertEqual(PieceFile.name("../.."), "Picture.jpg")
        XCTAssertEqual(PieceFile.name("One\nTwo"), "One Two.jpg")
        XCTAssertEqual(PieceFile.name(String(repeating: "a", count: 90)).count, 64)
    }
}
