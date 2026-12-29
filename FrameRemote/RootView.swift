import SwiftUI

/// What the window shows: the way to a frame, the wait for its pictures, or the frame's wall.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var isReduced

    var body: some View {
        @Bindable var model = model
        // One over the other while they change.
        ZStack {
            if let store = model.store, let ready = model.ready {
                ReadyView(store: store, ready: ready).id(store.record.id)
                    .transition(.opacity)
                    .zIndex(1)
            } else if let store = model.store, model.isOpening {
                // A moment, and it looks as iOS's own first screen does.
                Colors.ground.ignoresSafeArea().task(id: ObjectIdentifier(store)) { await model.finishOpening() }
            } else if let store = model.store {
                // Another frame is another wall: nothing of the last one stays on the screen.
                WallView(store: store).fillsQuietly(store).id(store.record.id)
                    // After the wait it is there whole at once, and the page of the wait fades away over it: nothing gets dark between.
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
            } else {
                FindView()
            }
        }
        .animation(Motion.change(isReduced), value: model.ready == nil)
        .fullScreenCover(item: $model.sheet) { sheet in
            switch sheet {
            case .find: FindView()
            case .findAnother: FindView(isAnother: true)
            case .pin: if let store = model.store { UnlockView(store: store) }
            case .sending, .note: EmptyView()       // not opened by anything yet
            }
        }
        #if DEBUG
        .tellsOfEmptyTiles()
        #endif
        .foregroundStyle(Colors.ink)
        // White symbols in menus and in the column too. The accent is given by name to the few things that have it.
        .tint(Colors.ink)
        .preferredColorScheme(.dark)
    }
}
