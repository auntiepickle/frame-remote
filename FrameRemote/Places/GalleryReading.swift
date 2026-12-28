import SwiftUI

/// Whether the frame's lists can be read, as far as a page has tried.
struct GalleryReading: Equatable {
    var tries = 0
    var hasFailed = false
}

extension View {
    /// Asks for the lists when the page opens and when the frame answers again. They stay as they are if they are younger than a minute;
    /// the page's list can be pulled down to ask in any case. `isPulled`: false where it cannot, or where the page does that by itself.
    func readsLists(_ store: FrameStore, _ reading: Binding<GalleryReading>, isPulled: Bool = true) -> some View {
        modifier(ReadsLists(store: store, reading: reading, isPulled: isPulled))
    }
}

private struct ReadsLists: ViewModifier {
    let store: FrameStore
    @Binding var reading: GalleryReading
    let isPulled: Bool
    @Environment(AppModel.self) private var model

    private struct Wish: Equatable {
        var isFresh: Bool
        var tries: Int
    }

    @ViewBuilder func body(content: Content) -> some View {
        if isPulled {
            // The same as "Sync" in the frame's panel. The pictures come when the list has gone up again.
            reads(content).refreshable { [model] in await model.sync?.pulled() }
        } else {
            reads(content)
        }
    }

    private func reads(_ content: Content) -> some View {
        content.task(id: Wish(isFresh: store.link == .fresh, tries: reading.tries)) {
            reading.hasFailed = false
            guard store.link == .fresh else { return }
            await store.refreshLists()
            if !Task.isCancelled { reading.hasFailed = store.listsAt == nil }
        }
    }
}

/// In place of what is not there: why, and at most one button. Above it a small wait, if something is being waited for.
struct GalleryNote: View {
    /// What a page without anything to show has to say.
    enum Kind: Equatable {
        /// `isAsking`: the frame is being asked. Else the line at the foot says why not.
        case waiting(isAsking: Bool)
        case failed
        case empty(String)

        /// `empty`: what to say if the lists are there, and hold nothing for this page.
        static func of(_ link: LinkState, hasLists: Bool, hasFailed: Bool, empty: String) -> Kind {
            if hasLists { return .empty(empty) }
            if hasFailed, link == .fresh { return .failed }
            return .waiting(isAsking: link == .asking || link == .fresh)
        }
    }

    let kind: Kind
    let again: () -> Void

    var body: some View {
        Group {
            switch kind {
            case .waiting(let isAsking):
                if isAsking { ProgressView().controlSize(.regular).tint(Colors.faint).accessibilityLabel("Asking the frame") }
            case .failed:
                VStack(spacing: 14) {
                    words("The list could not be read.")
                    GalleryButton(title: Words.tryAgain, act: again).accessibilityIdentifier("lists.again")
                }
            case .empty(let text):
                words(text)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, 28)
    }

    private func words(_ text: String) -> some View {
        Text(text)
            .font(Styles.row)
            .foregroundStyle(Colors.faint)
            .multilineTextAlignment(.center)
            .accessibilityIdentifier("lists.note")
    }
}
