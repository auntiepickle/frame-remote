import SwiftUI

// iOS's own glass since iOS 26, and what stands for it before. Glass is only for what floats over a picture; never glass on glass, and
// few pieces of it: what belongs together lies on one. From iOS 26 on the system itself does what somebody
// asked for who wants less transparency or more contrast, and keeps words readable over a white picture.

/// Around pieces of glass that stand close to each other, so that iOS draws them as one and lets them flow together when they move.
struct GlassTogether<Content: View>: View {
    var spacing: CGFloat? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing, content: content)
        } else {
            content()
        }
    }
}

extension View {
    /// Puts the view on a piece of glass of this shape. `isTouched`: something on it can be pressed, and the glass answers the finger.
    @ViewBuilder
    func onGlass(_ shape: some InsettableShape, isTouched: Bool = true) -> some View {
        if #available(iOS 26.0, *) {
            // Lighter in one version of iOS than in another: with the shade white words stand out in all of them.
            let glass = Glass.regular.tint(Colors.glass)
            glassEffect(isTouched ? glass.interactive() : glass, in: shape)
        } else {
            modifier(PlainGlass(shape: shape))
        }
    }

    /// Two pieces of the same name, one going and one coming, are one that changes its shape. Within one `GlassTogether`.
    @ViewBuilder
    func glassName(_ name: String, in places: Namespace.ID) -> some View {
        if #available(iOS 26.0, *) { glassEffectID(name, in: places) } else { self }
    }

    /// The one main button of a screen.
    @ViewBuilder
    func mainButton() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glassProminent).tint(Colors.accent)
        } else {
            buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(Colors.accent)
        }
    }
}

/// Before iOS 26.
private struct PlainGlass<Form: InsettableShape>: ViewModifier {
    let shape: Form
    @Environment(\.accessibilityReduceTransparency) private var isSolid
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let isPlain = isSolid || contrast == .increased
        content
            .background {
                if isPlain {
                    shape.fill(Colors.solid)
                } else {
                    // The shade below the material, or white words would not stand out over a white picture.
                    shape.fill(.black.opacity(0.4))
                    shape.fill(.ultraThinMaterial)
                }
            }
            .overlay {
                shape.strokeBorder(.white.opacity(isPlain ? 0.42 : 0.18), lineWidth: isPlain ? 1.5 : 1).allowsHitTesting(false)
            }
    }
}

/// A round button on a piece of glass of its own, with a symbol; VoiceOver reads the title.
struct RoundButton: View {
    let title: String
    let symbol: String
    var size: CGFloat = 50
    /// It can be pressed, but would not do now what it says.
    var isDim = false
    let act: () -> Void

    init(_ title: String, _ symbol: String, size: CGFloat = 50, isDim: Bool = false, act: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.size = size
        self.isDim = isDim
        self.act = act
    }

    var body: some View {
        Button(action: act) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .font(.system(size: size * 0.38, weight: .bold))
                .frame(width: size, height: size)
        }
        .buttonStyle(PressedGlass(isDim: isDim))
    }
}

/// The glass belongs to the button itself: a finger on the glass is a finger on the button. Only the symbol gets dim, never the glass:
/// a button whose glass was half transparent let a tap through to the picture behind it.
private struct PressedGlass: ButtonStyle {
    let isDim: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity((isEnabled && !isDim ? 1 : 0.45) * (configuration.isPressed ? 0.6 : 1))
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
            .onGlass(.circle)
            .contentShape(.circle)
    }
}

/// For everything that is drawn by the app itself and can be pressed: it answers the finger at once, also where there is no glass.
struct Pressed: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.45)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}
