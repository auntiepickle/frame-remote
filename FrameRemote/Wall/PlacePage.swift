import SwiftUI

/// Collection, Games or Frame, over the picture: a title and the way back. What stands on the page comes from `Places/`.
struct PlacePage: View {
    let place: AppTab
    /// It covers the whole window, so it has a ground of its own; else it stands on the picture's light.
    let isWhole: Bool
    /// Kept free above, for the clock, and below, for the bar.
    let top: CGFloat
    let foot: CGFloat
    /// On the Duo the button stands in iOS's column.
    let hasDone: Bool
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Text(place.word).font(Styles.page).lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("page.title")
                Spacer(minLength: 0)
                if hasDone {
                    RoundButton(Words.done, Symbols.done, size: 44, act: done).accessibilityIdentifier("page.done")
                }
            }
            .frame(minHeight: 44)
            .padding(.top, top + 4)
            .padding(.leading, isWhole ? 20 : 8)
            .padding(.trailing, isWhole ? 12 : 0)
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            if isWhole { Colors.ground }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, done)
    }

    /// A list there ends `foot` above the lower edge: `.contentMargins(.bottom, foot, for: .scrollContent)`.
    @ViewBuilder private var content: some View {
        switch place {
        case .wall, .collection, .games, .frame: Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
