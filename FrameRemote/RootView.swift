import SwiftUI

/// What the window shows: the way to a frame, or the frame's wall.
struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            if let store = model.store {
                // Another frame is another wall: nothing of the last one stays on the screen.
                WallView(store: store).id(store.record.id)
            } else {
                FindView()
            }
        }
        .fullScreenCover(item: $model.sheet) { sheet in
            switch sheet {
            case .find: FindView()
            case .pin: if let store = model.store { UnlockView(store: store) }
            case .sending, .note: EmptyView()       // not opened by anything yet
            }
        }
        .foregroundStyle(Colors.ink)
        .tint(Colors.accent)
        .preferredColorScheme(.dark)
    }
}
