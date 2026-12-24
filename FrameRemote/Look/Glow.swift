import CoreGraphics
import CoreImage
import Foundation

/// The picture's own light, for the ground behind it: a small copy, out of focus. Made once for each picture and then drawn like any other,
/// because a blur that iOS makes anew for every frame costs far more.
enum Glow {
    private static let size = CGSize(width: 108, height: 192)
    private static let context = CIContext()

    /// Not on the main thread, wherever it is called from. nil: Core Graphics had no room for it.
    static func light(of image: CGImage) async -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let small = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                    space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let whole = CGRect(origin: .zero, size: size)
        small.interpolationQuality = .medium
        small.draw(image, in: whole)
        guard let copy = small.makeImage() else { return nil }
        // Continued beyond its rim first, or the rim would turn dark.
        let soft = CIImage(cgImage: copy).clampedToExtent().applyingGaussianBlur(sigma: 9)
        return context.createCGImage(soft, from: whole)
    }
}
