import SwiftUI

/// The way to a frame. It fills the window at the first start, and covers the wall when somebody adds or looks for another one.
struct FindView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Colors.ground.ignoresSafeArea()
    }
}
