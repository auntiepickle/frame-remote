import UIKit
import XCTest
@testable import FrameRemote

final class FramesTests: XCTestCase {
    /// An animated WebP of 4 by 4 dots: red for 0.1 s, then blue for 0.25 s.
    static let film = Data(base64Encoded: "UklGRoQAAABXRUJQVlA4WAoAAAACAAAAAwAAAwAAQU5JTQYAAAAAAAAAAABBTk1GKAAAAAAAAAAAAAMAAAMAAGQAAAJWUDhMDwAAAC8D"
        + "wAAABxD9j/4HIqL/AQBBTk1GKAAAAAAAAAAAAAMAAAMAAPoAAABWUDhMDwAAAC8DwAAABxDR//4HIqL/AQA=")

    /// Red, green and blue of one dot, counted from the top left.
    private func dot(_ image: CGImage, _ x: Int, _ y: Int) throws -> [Int] {
        var bytes = [UInt8](repeating: 0, count: 4)
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        }
        return bytes.prefix(3).map { Int($0) }
    }

    private func assertNear(_ one: [Int], _ two: [Int], line: UInt = #line) {
        XCTAssertTrue(zip(one, two).allSatisfy { abs($0 - $1) <= 8 }, "\(one) is not \(two)", line: line)
    }

    func testAnAnimatedWebP() async throws {
        let read = await PictureReader.frames(try XCTUnwrap(FramesTests.film), mask: nil)
        let frames = try XCTUnwrap(read)
        XCTAssertEqual(frames.images.map { $0.width }, [4, 4])
        XCTAssertEqual(frames.seconds.count, 2)
        XCTAssertEqual(frames.seconds[0], 0.1, accuracy: 0.001)
        XCTAssertEqual(frames.seconds[1], 0.25, accuracy: 0.001)
        assertNear(try dot(frames.images[0], 1, 1), [255, 0, 0])
        assertNear(try dot(frames.images[1], 1, 1), [0, 0, 255])
    }

    func testTheMaskIsInThePictures() async throws {
        let mask = await PicturesOnly.png(16, 16, left: .white, right: .black)
        let read = await PictureReader.frames(try XCTUnwrap(FramesTests.film), mask: mask)
        let frames = try XCTUnwrap(read)
        XCTAssertEqual(frames.images.map { $0.width }, [16, 16])
        assertNear(try dot(frames.images[0], 2, 8), [255, 0, 0])
        assertNear(try dot(frames.images[0], 13, 8), [0, 0, 0])
        assertNear(try dot(frames.images[1], 2, 8), [0, 0, 255])
    }

    func testWhatCannotBeRead() async throws {
        let none = await PictureReader.frames(Data("no picture".utf8), mask: nil)
        XCTAssertNil(none)
        let unmasked = await PictureReader.frames(try XCTUnwrap(FramesTests.film), mask: Data("no picture".utf8))
        XCTAssertNil(unmasked)
    }

    func testDataURLs() {
        XCTAssertEqual(PictureReader.bytes(ofDataURL: "data:image/png;base64,AQID"), Data([1, 2, 3]))
        XCTAssertNil(PictureReader.bytes(ofDataURL: "data:image/png,AQID"))
        XCTAssertNil(PictureReader.bytes(ofDataURL: "http://eo2.local/mask.png"))
    }
}
