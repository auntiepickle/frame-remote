import CoreGraphics

/// The window without anything taken off: iOS's bars depend on the layout, so a layout that depended on them could swing to and fro. It is
/// measured behind all views, never inside a stack or in a view whose size follows from it.
struct Window: Equatable, Sendable {
    var size: CGSize
    var folds: [Fold] = []

    /// In whole points. A size that trembles by a fraction must not lay everything out again and again.
    var rounded: Window {
        Window(size: CGSize(width: size.width.rounded(), height: size.height.rounded()),
               folds: folds.map { Fold(frame: $0.frame.integral, isActive: $0.isActive) })
    }
}

/// How many pictures stand side by side, upright and with almost no gap: as few as look good, for the picture is the thing.
enum Columns {
    static func tiles(in width: CGFloat) -> Int { width >= 800 ? 4 : width >= 540 ? 3 : 2 }
}
