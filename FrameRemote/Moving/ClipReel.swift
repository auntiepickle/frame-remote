import CoreGraphics
import Foundation
import ImageIO

/// One picture of a clip, ready to be drawn.
struct ClipPicture: @unchecked Sendable {
    let index: Int
    let image: CGImage
    let seconds: Double
}

/// A clip that is being played: its file, still folded up. Its pictures are drawn a few at a time and one after the other: a file mostly
/// has one whole picture, at its start, and iOS may have to begin there again for one that is asked for by itself.
final class ClipReel: @unchecked Sendable {
    let count: Int
    /// Of one picture, undone.
    let bytes: Int
    /// Pictures a second, on the average.
    let rate: Double
    /// Only `ClipDesk` touches it, one at a time. nil: all pictures are drawn, and nobody asks again.
    fileprivate var source: CGImageSource?
    fileprivate let times: [Double]

    /// Larger ones are nobody's preview, and would fill the memory.
    private static let largest = 540 * 960

    /// nil: this is no film.
    fileprivate init?(_ data: Data) {
        // The pictures are kept here and nowhere else.
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options) else { return nil }
        let count = min(CGImageSourceGetCount(source), 400)
        guard count > 0, let about = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = about[kCGImagePropertyPixelWidth] as? Int, let height = about[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 4000, height <= 4000, width * height <= ClipReel.largest else { return nil }
        self.source = source
        self.count = count
        bytes = width * height * 4
        let times = (0..<count).map { PictureReader.time(of: $0, in: source) }
        self.times = times
        rate = Double(count) / times.reduce(0, +)
    }

    /// In the form in which the screen takes it as it is, so that nothing is left to do on the main thread.
    fileprivate func picture(_ at: Int) -> CGImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source, let image = CGImageSourceCreateImageAtIndex(source, at, options),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()
    }
}

/// Where the pictures of all clips are drawn, off the main thread and one after the other: so all of them together never take more than
/// one of the phone's processors.
actor ClipDesk {
    struct Strip: Sendable {
        var pictures: [ClipPicture] = []
        /// How long it took, for each picture.
        var cost = 0.0
    }

    func open(_ data: Data) -> ClipReel? { ClipReel(data) }

    /// The file has given all that it has.
    func close(_ reel: ClipReel) { reel.source = nil }

    /// So many, and from the last one on to the first again. Fewer: one cannot be read.
    func draw(_ reel: ClipReel, from: Int, count: Int) -> Strip {
        var strip = Strip()
        let clock = ContinuousClock(), began = clock.now
        for at in from..<(from + max(0, count)) {
            let index = at % reel.count
            guard let image = reel.picture(index) else { break }
            strip.pictures.append(ClipPicture(index: index, image: image, seconds: reel.times[index]))
        }
        let took = (clock.now - began).components
        strip.cost = (Double(took.seconds) + Double(took.attoseconds) / 1e18) / Double(max(1, strip.pictures.count))
        return strip
    }
}
