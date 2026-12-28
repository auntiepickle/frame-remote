import SwiftUI

/// How things move. With "Reduce Motion" nothing travels: places change at once, and only light fades.
enum Motion {
    /// A picture or a piece of glass goes to another place. nil: it is there at once.
    static func place(_ isReduced: Bool) -> Animation? { isReduced ? nil : .spring(duration: 0.52, bounce: 0) }
    /// One picture takes the place of another.
    static func change(_ isReduced: Bool) -> Animation { .easeInOut(duration: isReduced ? 0.2 : 0.55) }
    /// Words and buttons come and go.
    static func words(_ isReduced: Bool) -> Animation { .easeOut(duration: isReduced ? 0.2 : 0.3) }

    /// Words take the place of others: the old ones are gone before the new ones can be read.
    static var swap: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.22).delay(0.1)),
                    removal: .opacity.animation(.easeOut(duration: 0.12)))
    }
    /// Words come where the picture has been, so not before it has left; and they are gone before it is back.
    static func besidePicture(_ isReduced: Bool) -> AnyTransition {
        if isReduced { return .opacity.animation(words(true)) }
        return .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.24)),
                           removal: .opacity.animation(.easeOut(duration: 0.12)))
    }
    /// A panel grows out of the row and goes back into it. Its light is quicker than its way: nothing on it is read over the picture.
    static func panel(_ isReduced: Bool, from anchor: UnitPoint) -> AnyTransition {
        if isReduced { return .opacity.animation(words(true)) }
        let size = AnyTransition.scale(scale: 0.92, anchor: anchor)
        return .asymmetric(insertion: size.combined(with: .opacity.animation(.easeOut(duration: 0.25).delay(0.12))),
                           removal: size.combined(with: .opacity.animation(.easeOut(duration: 0.15))))
    }
    /// A page that another one slides over stays until it is covered.
    static let covered = Animation.linear(duration: 0.01).delay(0.6)
}
