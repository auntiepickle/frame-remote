import SwiftUI

/// The styles of type, all of them iOS's own, so that they grow with the letters that somebody has chosen. The serif is for the names
/// of what hangs, as on a museum's label; what can be pressed, and what reports, is in the plain letters.
enum Styles {
    /// The title of the piece that a screen is about.
    static let title = Font.system(.title, design: .serif).weight(.medium)
    /// The name of a piece or a gallery among others.
    static let name = Font.system(.title3, design: .serif).weight(.medium)
    /// A page's own title, and a question to somebody.
    static let page = Font.title.weight(.bold)
    static let row = Font.body.weight(.medium)
    static let button = Font.body.weight(.semibold)
    /// The second line: an artist, a count, the line of time.
    static let second = Font.subheadline.weight(.medium)
    /// The same with numbers that run: the others keep their places.
    static let running = Font.subheadline.weight(.medium).monospacedDigit()
    /// Below a symbol. The smallest there is.
    static let small = Font.footnote.weight(.semibold)
}

extension View {
    /// Its place in the window, counted from the upper left corner.
    func at(_ place: CGRect, _ alignment: Alignment = .center) -> some View {
        frame(width: place.width, height: place.height, alignment: alignment).offset(x: place.minX, y: place.minY)
    }
}
