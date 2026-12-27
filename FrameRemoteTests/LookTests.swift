import UIKit
import XCTest
@testable import FrameRemote

final class LookTests: XCTestCase {
    func testEachSymbolIsThere() {
        for name in Symbols.all + [Symbols.website] { XCTAssertNotNil(UIImage(systemName: name), name) }
    }

    /// The colors of the catalog have to be called there as they are here, or iOS shows nothing.
    func testEachColorIsThere() {
        for name in ["Ground", "Accent"] { XCTAssertNotNil(UIColor(named: name), name) }
    }

    /// The mark after the hyphen keeps both parts of the word on one line.
    func testANameBreaksBetweenItsWords() {
        XCTAssertEqual("Over Shin-Ōhashi Bridge".unbroken, "Over Shin-\u{2060}Ōhashi Bridge")
        for name in ["", "-", "Sea - Sky", "1889-90", "Blue-", "Quiet shores"] { XCTAssertEqual(name.unbroken, name) }
    }

    /// The source is there only where the tests run on the machine that built them. Swift's own code never has this sign, so outside a
    /// comment it always stands in a text.
    func testNoTextHasATypewritersApostrophe() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        var count = 0
        for part in ["FrameRemote", "Shared"] {
            let files = FileManager.default.enumerator(at: folder.appendingPathComponent(part), includingPropertiesForKeys: nil)
            while let file = files?.nextObject() as? URL {
                guard file.pathExtension == "swift", let source = try? String(contentsOf: file, encoding: .utf8) else { continue }
                count += 1
                for line in source.components(separatedBy: "\n") where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                    let code = line.components(separatedBy: " // ")[0]
                    XCTAssertFalse(code.contains("'"), "\(file.lastPathComponent): \(code)")
                }
            }
        }
        if count == 0 { throw XCTSkip("The source is not on this machine") }
    }

    func testTheLightIsSmallAndKeepsItsRim() async throws {
        let side = CGSize(width: 1080, height: 1920)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let white = UIGraphicsImageRenderer(size: side, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: side))
        }
        let picture = try XCTUnwrap(white.cgImage)
        let made = await Glow.light(of: picture)
        let light = try XCTUnwrap(made)
        XCTAssertEqual(light.width, 108)
        XCTAssertEqual(light.height, 192)

        // A white picture stays white up to its edge.
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let corner = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        corner.draw(light, in: CGRect(x: 0, y: 0, width: 108, height: 192))
        let red = try XCTUnwrap(corner.data).load(as: UInt8.self)
        XCTAssertGreaterThan(red, 245)
    }
}
