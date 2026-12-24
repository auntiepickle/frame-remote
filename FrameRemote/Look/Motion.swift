import SwiftUI

/// How things move. With "Reduce Motion" nothing travels: places change at once, and only light fades.
enum Motion {
    /// A picture or a piece of glass goes to another place. nil: it is there at once.
    static func place(_ isReduced: Bool) -> Animation? { isReduced ? nil : .spring(duration: 0.52, bounce: 0) }
    /// One picture takes the place of another.
    static func change(_ isReduced: Bool) -> Animation { .easeInOut(duration: isReduced ? 0.2 : 0.55) }
    /// Words and buttons come and go.
    static func words(_ isReduced: Bool) -> Animation { .easeOut(duration: isReduced ? 0.2 : 0.3) }
}
