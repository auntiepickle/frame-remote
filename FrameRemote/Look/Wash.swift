import CoreGraphics
import Foundation

/// A color in sRGB, 0 to 1 each.
struct RGB: Equatable, Sendable {
    var r, g, b: Double

    /// From 1 to 21, as the accessibility guidelines count it (WCAG 2).
    func contrast(to other: RGB) -> Double {
        let (one, two) = (luminance, other.luminance)
        return (max(one, two) + 0.05) / (min(one, two) + 0.05)
    }

    private var luminance: Double {
        0.2126 * RGB.linear(r) + 0.7152 * RGB.linear(g) + 0.0722 * RGB.linear(b)
    }

    fileprivate static func linear(_ value: Double) -> Double {
        value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }

    fileprivate static func encoded(_ value: Double) -> Double {
        value <= 0.0031308 ? 12.92 * value : 1.055 * pow(value, 1 / 2.4) - 0.055
    }
}

/// The wall that a picture hangs on: it takes on the light of the picture's own rim, as a wall does beside a lit frame, so that no
/// picture ever stands on black bars. With Increase Contrast the plain ground is used instead.
enum Wash {
    /// The mean color of the outer 4 % of a picture. It can lie a little outside 0 to 1, because the mean is taken in OKLab: it is there
    /// for `ground`, and is not to be shown itself. Best called off the main thread.
    static func rim(of image: CGImage) -> RGB {
        guard let small = pixels(of: image) else { return RGB(r: 0.5, g: 0.5, b: 0.5) }
        var sum = Lab(l: 0, a: 0, b: 0)
        var count = 0.0
        for y in 0..<height {
            let isRow = y < 6 || y >= height - 6
            for x in 0..<width where isRow || x < 4 || x >= width - 4 {
                let at = (y * width + x) * 4
                let color = Lab(RGB(r: Double(small[at]) / 255, g: Double(small[at + 1]) / 255, b: Double(small[at + 2]) / 255))
                sum.l += color.l
                sum.a += color.a
                sum.b += color.b
                count += 1
            }
        }
        return Lab(l: sum.l / count, a: sum.a / count, b: sum.b / count).rgb
    }

    /// Hue and some chroma of the rim. The lightness follows the rim, too, but only between bounds within which ink and the second line
    /// keep a contrast of 4.5 to 1.
    static func ground(rim: RGB, isDark: Bool) -> RGB {
        let color = Lab(rim)
        let light = min(1, max(0, color.l))
        let chroma = (color.a * color.a + color.b * color.b).squareRoot()
        // A gray rim has no hue to take.
        let share = chroma > 0.0001 ? min(chroma * 1.4, 0.026) / chroma : 0
        let made = Lab(l: isDark ? 0.20 + 0.08 * light : 0.89 + 0.06 * light, a: color.a * share, b: color.b * share).rgb
        return RGB(r: min(1, max(0, made.r)), g: min(1, max(0, made.g)), b: min(1, max(0, made.b)))
    }

    // Small enough to be read at once, and upright as the frame is.
    private static let width = 90
    private static let height = 160

    /// Four bytes a pixel: red, green, blue, and one without meaning. Core Graphics brings the memory, and what is in it is copied.
    private static func pixels(of image: CGImage) -> [UInt8]? {
        let row = width * 4
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let small = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: row, space: space,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        small.interpolationQuality = .medium
        small.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return withExtendedLifetime(small) {
            small.data.map { [UInt8](UnsafeRawBufferPointer(start: $0, count: row * height)) }
        }
    }
}

/// OKLab (Björn Ottosson, 2020): equal steps look equal, and a hue stays the same hue when it gets lighter.
private struct Lab {
    var l, a, b: Double

    init(l: Double, a: Double, b: Double) {
        self.l = l
        self.a = a
        self.b = b
    }

    init(_ color: RGB) {
        let light = (RGB.linear(color.r), RGB.linear(color.g), RGB.linear(color.b))
        let eye = (cbrt(Lab.sum(light, 0.4122214708, 0.5363325363, 0.0514459929)),
                   cbrt(Lab.sum(light, 0.2119034982, 0.6806995451, 0.1073969566)),
                   cbrt(Lab.sum(light, 0.0883024619, 0.2817188376, 0.6299787005)))
        l = Lab.sum(eye, 0.2104542553, 0.793617785, -0.0040720468)
        a = Lab.sum(eye, 1.9779984951, -2.428592205, 0.4505937099)
        b = Lab.sum(eye, 0.0259040371, 0.7827717662, -0.808675766)
    }

    /// Not held within 0 to 1, so that the way there and back changes nothing.
    var rgb: RGB {
        let own = (l, a, b)
        let eye = (Lab.cube(Lab.sum(own, 1, 0.3963377774, 0.2158037573)),
                   Lab.cube(Lab.sum(own, 1, -0.1055613458, -0.0638541728)),
                   Lab.cube(Lab.sum(own, 1, -0.0894841775, -1.291485548)))
        return RGB(r: RGB.encoded(Lab.sum(eye, 4.0767416621, -3.3077115913, 0.2309699292)),
                   g: RGB.encoded(Lab.sum(eye, -1.2684380046, 2.6097574011, -0.3413193965)),
                   b: RGB.encoded(Lab.sum(eye, -0.0041960863, -0.7034186147, 1.707614701)))
    }

    private static func sum(_ values: (Double, Double, Double), _ first: Double, _ second: Double, _ third: Double) -> Double {
        values.0 * first + values.1 * second + values.2 * third
    }

    private static func cube(_ value: Double) -> Double { value * value * value }
}
