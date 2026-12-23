import UIKit
import XCTest
@testable import FrameRemote

final class WashTests: XCTestCase {
    private let ink = (light: RGB(hex: 0x1F2B1C), dark: RGB(hex: 0xF1EDE4))
    private let faint = (light: RGB(hex: 0x56634F), dark: RGB(hex: 0x9DA894))

    /// A picture of one color with a middle of another.
    private func picture(rim: RGB, middle: RGB, width: Int = 270, height: Int = 480) throws -> CGImage {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: rim.r, green: rim.g, blue: rim.b, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(red: middle.r, green: middle.g, blue: middle.b, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height)
            .insetBy(dx: CGFloat(width) * 0.08, dy: CGFloat(height) * 0.08))
        return try XCTUnwrap(context.makeImage())
    }

    private func assertNear(_ one: RGB, _ two: RGB, _ accuracy: Double, line: UInt = #line) {
        XCTAssertEqual(one.r, two.r, accuracy: accuracy, line: line)
        XCTAssertEqual(one.g, two.g, accuracy: accuracy, line: line)
        XCTAssertEqual(one.b, two.b, accuracy: accuracy, line: line)
    }

    func testContrast() {
        let black = RGB(r: 0, g: 0, b: 0), white = RGB(r: 1, g: 1, b: 1)
        XCTAssertEqual(black.contrast(to: white), 21, accuracy: 0.001)
        XCTAssertEqual(white.contrast(to: black), 21, accuracy: 0.001)
        XCTAssertEqual(white.contrast(to: white), 1, accuracy: 0.001)
    }

    /// Computed with the formula that the drawings of the screens were made with.
    func testTheGroundIsThatOfTheDrawings() {
        let red = RGB(r: 1, g: 0, b: 0), blue = RGB(r: 0.2, g: 0.4, b: 0.6)
        assertNear(Wash.ground(rim: red, isDark: false), RGB(r: 0.97311, g: 0.88281, b: 0.86737), 0.0001)
        assertNear(Wash.ground(rim: red, isDark: true), RGB(r: 0.17671, g: 0.11372, b: 0.10360), 0.0001)
        assertNear(Wash.ground(rim: blue, isDark: false), RGB(r: 0.84765, g: 0.90325, b: 0.96388), 0.0001)
        assertNear(Wash.ground(rim: blue, isDark: true), RGB(r: 0.08555, g: 0.12635, b: 0.16966), 0.0001)
    }

    func testAGrayRimGivesAGrayGround() {
        assertNear(Wash.ground(rim: RGB(r: 0, g: 0, b: 0), isDark: false), RGB(r: 0.85699, g: 0.85699, b: 0.85699), 0.0001)
        assertNear(Wash.ground(rim: RGB(r: 1, g: 1, b: 1), isDark: true), RGB(r: 0.15988, g: 0.15988, b: 0.15988), 0.0001)
    }

    func testLettersCanBeReadOnEveryGround() {
        var least = 21.0
        for red in 0..<16 {
            for green in 0..<16 {
                for blue in 0..<16 {
                    let rim = RGB(r: Double(red) / 15, g: Double(green) / 15, b: Double(blue) / 15)
                    let light = Wash.ground(rim: rim, isDark: false), dark = Wash.ground(rim: rim, isDark: true)
                    least = min(least, light.contrast(to: ink.light), light.contrast(to: faint.light),
                                dark.contrast(to: ink.dark), dark.contrast(to: faint.dark))
                }
            }
        }
        XCTAssertGreaterThanOrEqual(least, 4.5)
    }

    func testTheRimIsTheOuterPart() throws {
        let sea = RGB(r: 0.2, g: 0.4, b: 0.6)
        let upright = try picture(rim: sea, middle: RGB(r: 1, g: 0.2, b: 0))
        assertNear(Wash.rim(of: upright), sea, 0.01)
        let wide = try picture(rim: sea, middle: RGB(r: 1, g: 0.2, b: 0), width: 900, height: 300)
        assertNear(Wash.rim(of: wide), sea, 0.01)
    }

    /// The catalog's colors by their names: a misspelt one would be clear, without a word.
    @MainActor
    func testTheCatalogHasEveryColor() throws {
        let light = UITraitCollection(userInterfaceStyle: .light), dark = UITraitCollection(userInterfaceStyle: .dark)
        func value(_ name: String, _ traits: UITraitCollection) throws -> RGB {
            let color = try XCTUnwrap(UIColor(named: name, in: .main, compatibleWith: traits), name).resolvedColor(with: traits)
            var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
            XCTAssertTrue(color.getRed(&red, green: &green, blue: &blue, alpha: &alpha), name)
            return RGB(r: Double(red), g: Double(green), b: Double(blue))
        }
        for (letters, behind) in [("Ink", "Ground"), ("Ink", "Surface"), ("Ink", "Raised"), ("Faint", "Ground"), ("Faint", "Surface"),
                                  ("Faint", "Raised"), ("OnKey", "Key"), ("OnAccent", "Accent"), ("AccentInk", "Ground"),
                                  ("AccentInk", "Surface")] {
            for traits in [light, dark] {
                let contrast = try value(letters, traits).contrast(to: value(behind, traits))
                XCTAssertGreaterThanOrEqual(contrast, 4.5, "\(letters) on \(behind)")
            }
        }
        assertNear(try value("Ink", light), ink.light, 0.005)
        assertNear(try value("Ink", dark), ink.dark, 0.005)
        assertNear(try value("SwitchOn", light), try value("SwitchOn", dark), 0.005)
    }
}

private extension RGB {
    init(hex: Int) {
        self.init(r: Double(hex >> 16 & 0xFF) / 255, g: Double(hex >> 8 & 0xFF) / 255, b: Double(hex & 0xFF) / 255)
    }
}
