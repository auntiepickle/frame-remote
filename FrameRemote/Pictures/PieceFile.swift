import CoreGraphics
import CoreTransferable
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A piece for ShareLink: fetched only when somebody has chosen where it goes. Always drawn anew, because the file may still say where a
/// photo was taken.
struct PieceFile: Transferable {
    private let piece: Piece
    private let source: LargeSource
    private let pictures: PictureStore

    init(_ piece: Piece, _ source: LargeSource, _ pictures: PictureStore) {
        self.piece = piece
        self.source = source
        self.pictures = pictures
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .jpeg) { (file: PieceFile) in
            SentTransferredFile(try await file.make())
        }
    }

    /// The JPEG, in a folder of its own, because its name is what the other app shows.
    func make() async throws -> URL {
        let data = try await pictures.large(piece, source)
        guard let jpeg = await PictureReader.jpeg(data, longest: 4096) else { throw FrameError.unreadable }
        let all = URL.temporaryDirectory.appending(path: "shared", directoryHint: .isDirectory)
        PieceFile.tidy(all)
        let folder = all.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: PieceFile.name(piece.title ?? ""), directoryHint: .notDirectory)
        try jpeg.write(to: file)
        return file
    }

    /// A title may hold anything, a file's name may not.
    static func name(_ title: String) -> String {
        let strange = CharacterSet(charactersIn: "/\\:").union(.controlCharacters).union(.newlines)
        let words = title.components(separatedBy: strange).joined(separator: " ")
        let trimmed = words.trimmingCharacters(in: CharacterSet(charactersIn: ".").union(.whitespaces))
        return (trimmed.isEmpty ? "Picture" : String(trimmed.prefix(60))) + ".jpg"
    }

    /// Nobody says when a file has been read. After an hour it has.
    private static func tidy(_ folder: URL) {
        let made: Set<URLResourceKey> = [.creationDateKey]
        for url in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(made))) ?? [] {
            guard let date = try? url.resourceValues(forKeys: made).creationDate, date.timeIntervalSinceNow < -3600 else { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }
}

extension PictureReader {
    /// Upright, in sRGB, and with nothing but the picture. What was clear becomes white.
    static func jpeg(_ data: Data, longest: Int) async -> Data? {
        guard let image = await still(data, longest: longest), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let place = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(place)
        context.draw(image, in: place)
        let bytes = NSMutableData()
        guard let drawn = context.makeImage(),
              let target = CGImageDestinationCreateWithData(bytes as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        let options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.9]
        CGImageDestinationAddImage(target, drawn, options as CFDictionary)
        return CGImageDestinationFinalize(target) ? bytes as Data : nil
    }
}
