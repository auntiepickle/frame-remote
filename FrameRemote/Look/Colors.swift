import SwiftUI

/// The app is always dark: the picture is the light in the room. There is one color, the accent, for the one main button, for what is on,
/// and for what is on its way. Everything else is white, in two strengths, on glass or on the picture's own light.
enum Colors {
    /// Behind everything, the launch screen too.
    static let ground = Color("Ground")
    static let ink = Color.white
    /// The second line of a text.
    static let faint = Color.white.opacity(0.74)
    /// A button that stands on glass or on the ground, and is not glass itself: glass never lies on glass.
    static let fill = Color.white.opacity(0.13)
    static let line = Color.white.opacity(0.16)
    static let accent = Color("Accent")
    static let onAccent = Color(red: 27 / 255, green: 11 / 255, blue: 6 / 255)
    /// Chosen, or switched on: a white field with dark words.
    static let on = Color.white.opacity(0.94)
    static let onInk = Color(red: 23 / 255, green: 19 / 255, blue: 13 / 255)
    /// In the glass itself, below what stands on it. Not a color: it only takes light away.
    static let glass = Color.black.opacity(0.4)
    /// In place of glass where somebody wants no transparency.
    static let solid = Color(red: 38 / 255, green: 34 / 255, blue: 30 / 255)
}
