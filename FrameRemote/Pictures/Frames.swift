import CoreGraphics
import Foundation
import ImageIO

/// The few moving seconds of a piece, each picture ready to be drawn, with the time that it stays. There is always one at least.
struct Frames: @unchecked Sendable {
    let images: [CGImage]
    let seconds: [Double]
}

/// From the bytes of a file to pictures that are ready to be drawn. All of it takes a while and runs off the main thread, which the
/// functions see to by themselves: they are async and belong to no actor.
enum PictureReader {
    /// Upright, and no larger than `longest` dots on the longer side; a smaller one stays as it is. nil: this is no picture.
    static func still(_ data: Data, longest: Int) async -> CGImage? { picture(data, longest: longest) }

    /// The same at once, where the caller is: for the smallest ones, and for whoever is off the main thread already.
    static func picture(_ data: Data, longest: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        // Never the picture in full first: a small file may hold a very large one.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: longest
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// All pictures of an animated WebP. With a mask, which is what makes dots of the cells of a dot picture, they get the mask's
    /// size, with hard edges, and are multiplied with it: so they look like the picture of the wall that they are laid over.
    static func frames(_ data: Data, mask: Data?) async -> Frames? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        var dots: CGImage?
        if let mask {
            // Without its mask the clip would change the look of the picture when it starts. Rather none.
            guard let found = await still(mask, longest: 2048) else { return nil }
            dots = found
        }
        var images: [CGImage] = []
        var seconds: [Double] = []
        for at in 0..<min(CGImageSourceGetCount(source), 120) {
            guard !Task.isCancelled, let image = CGImageSourceCreateImageAtIndex(source, at, nil),
                  let ready = drawn(image, dots) else { return nil }
            images.append(ready)
            seconds.append(time(of: at, in: source))
        }
        return images.isEmpty ? nil : Frames(images: images, seconds: seconds)
    }

    /// The bytes behind "data:image/png;base64,".
    static func bytes(ofDataURL text: String) -> Data? {
        guard text.hasPrefix("data:"), let comma = text.firstIndex(of: ","), text[..<comma].hasSuffix(";base64") else { return nil }
        return Data(base64Encoded: String(text[text.index(after: comma)...]))
    }

    /// Drawn once here, so that nothing is left to do when it is shown.
    private static func drawn(_ image: CGImage, _ dots: CGImage?) -> CGImage? {
        let width = dots?.width ?? image.width, height = dots?.height ?? image.height
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let place = CGRect(x: 0, y: 0, width: width, height: height)
        context.interpolationQuality = .none
        context.draw(image, in: place)
        if let dots {
            context.setBlendMode(.multiply)
            context.draw(dots, in: place)
        }
        return context.makeImage()
    }

    private static func time(of at: Int, in source: CGImageSource) -> Double {
        let all = CGImageSourceCopyPropertiesAtIndex(source, at, nil) as? [CFString: Any]
        let webp = all?[kCGImagePropertyWebPDictionary] as? [CFString: Any]
        let told = webp?[kCGImagePropertyWebPUnclampedDelayTime] as? Double ?? webp?[kCGImagePropertyWebPDelayTime] as? Double
        guard let seconds = told, seconds > 0 else { return 0.1 }
        return max(0.02, seconds)
    }
}
