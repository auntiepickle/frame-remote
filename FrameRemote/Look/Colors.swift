import SwiftUI

/// The colors of the app, from the asset catalog, each with its light and its dark value. In a type of their own and not in
/// `Color`: Xcode can write such members for the catalog's names by itself, and two of one name would not compile.
enum Colors {
    /// Behind everything, the launch screen too. On Now the picture's own takes its place, see `Wash`.
    static let ground = Color("Ground")
    /// Rows and cards.
    static let surface = Color("Surface")
    /// Quiet buttons.
    static let raised = Color("Raised")
    static let ink = Color("Ink")
    /// The second line of a text.
    static let faint = Color("Faint")
    /// The one main button of a screen, what stands on it, and progress.
    static let key = Color("Key")
    static let onKey = Color("OnKey")
    /// Filled: "On the wall" and the heart. Nothing else is pink.
    static let accent = Color("Accent")
    static let onAccent = Color("OnAccent")
    /// The same two as text or symbol.
    static let accentInk = Color("AccentInk")
    /// iOS's own switch while it is on. It has a white knob, so it stays dark in both.
    static let switchOn = Color("SwitchOn")
}

extension Color {
    init(_ rgb: RGB) {
        self.init(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b, opacity: 1)
    }
}
