import UIKit
import XCTest
@testable import FrameRemote

final class LookTests: XCTestCase {
    func testEachSymbolIsThere() {
        for name in Symbols.all { XCTAssertNotNil(UIImage(systemName: name), name) }
    }

    /// The colors of the catalog have to be called there as they are here, or iOS shows nothing.
    func testEachColorIsThere() {
        for name in ["Ground", "Accent"] { XCTAssertNotNil(UIColor(named: name), name) }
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
