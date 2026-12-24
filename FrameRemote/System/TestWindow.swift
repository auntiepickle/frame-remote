#if DEBUG
import SwiftUI

extension View {
    /// "-testWindow 400x834" puts the whole app into a box of this size, on a large iPad: no program can drag a window there. The box has
    /// neither the bars nor the folds of the device whose size it takes.
    @ViewBuilder
    func inTestWindow() -> some View {
        if let size = TestArguments().window {
            environment(\.horizontalSizeClass, size.width < 600 ? .compact : .regular)
                .frame(width: size.width, height: size.height)
                .clipped()
                .border(.pink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
        } else {
            self
        }
    }
}
#endif
