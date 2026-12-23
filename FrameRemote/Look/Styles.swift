import SwiftUI

/// The styles of type, all of them iOS's own, so that they grow with the letters that somebody has chosen. The serif is for the names
/// of what hangs, as on a museum's label; what can be pressed, and what reports, is in the plain letters.
enum Styles {
    /// The title of the piece that a screen is about.
    static let title = Font.system(.title2, design: .serif)
    /// A group of galleries, and every other heading.
    static let heading = Font.system(.title3, design: .serif)
    /// The name of a piece or a gallery among others.
    static let name = Font.system(.body, design: .serif)
    static let row = Font.body
    /// The second line: an artist, a count, the line of time.
    static let second = Font.subheadline
    /// The second line with numbers that run: the others keep their places.
    static let running = Font.subheadline.monospacedDigit()
}
