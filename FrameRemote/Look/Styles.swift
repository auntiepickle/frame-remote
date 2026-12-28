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

    /// A list that goes on below is seen to do so.
    func fadesBelow() -> some View {
        mask {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 16)
            }
        }
    }
}

extension String {
    /// For names in the serif letters, which may take more than one line: they break between words, and not at a hyphen inside one. Only
    /// to be drawn, VoiceOver gets the name as it is.
    var unbroken: String {
        let all = Array(self)
        var result = ""
        for (at, one) in all.enumerated() {
            result.append(one)
            if one == "-", at > 0, at + 1 < all.count, all[at - 1].isLetter, all[at + 1].isLetter { result.append("\u{2060}") }
        }
        return result
    }
}

extension UnitPoint {
    /// A point of a view that stands `at` a place, for what makes that view larger or smaller: for iOS it still lies where it was before.
    static func of(_ place: CGRect, _ point: UnitPoint) -> UnitPoint {
        guard place.width > 0, place.height > 0 else { return point }
        return UnitPoint(x: place.minX / place.width + point.x, y: place.minY / place.height + point.y)
    }
}
