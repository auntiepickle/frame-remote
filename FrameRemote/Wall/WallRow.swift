import SwiftUI

/// At the foot of the screen, always in the same place: back, the places, on. On the Duo the two arrows stand in iOS's own column.
struct WallRow: View {
    let places: [AppTab]
    /// `.wall`: none of them.
    let open: AppTab
    let deeds: WallDeeds
    let hasArrows: Bool
    let go: (AppTab) -> Void

    var body: some View {
        HStack(spacing: 7) {
            if hasArrows {
                RoundButton(Words.previous, Symbols.previous) { deeds.previous() }
                    .disabled(!deeds.canGoBack && !deeds.isLost)
                    .opacity(deeds.isLost ? 0.45 : 1)
                    .accessibilityIdentifier("action.previous")
                    .transition(.opacity)
            }
            bar
            if hasArrows {
                RoundButton(Words.next, Symbols.next) { deeds.next() }
                    .opacity(deeds.isLost ? 0.45 : 1)
                    .accessibilityIdentifier("action.next")
                    .transition(.opacity)
            }
        }
    }

    private var bar: some View {
        Shares {
            ForEach(places, id: \.self) { place in
                PlaceButton(place: place, isOpen: place == open) { go(place) }
            }
        }
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGlass(.capsule)
    }
}

private struct PlaceButton: View {
    let place: AppTab
    let isOpen: Bool
    let act: () -> Void
    @Environment(\.dynamicTypeSize) private var letters

    var body: some View {
        // The bar keeps its height. Letters too large for it are left out, and iOS shows the word large while the button is held.
        let hasWord = !letters.isAccessibilitySize
        Button(action: act) {
            VStack(spacing: 1) {
                Image(systemName: place.symbol).font(.system(size: hasWord ? 18 : 24, weight: .semibold)).frame(height: hasWord ? 21 : 30)
                if hasWord { Text(place.word).font(Styles.small).lineLimit(1).minimumScaleFactor(0.75) }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .padding(.horizontal, 4)
            .frame(minWidth: 44, maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(isOpen ? 0.15 : 0), in: .capsule)
            .contentShape(.rect)
        }
        .buttonStyle(Pressed())
        .accessibilityLabel(place.word)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { Label(place.word, systemImage: place.symbol) }
        .accessibilityIdentifier("place.\(place.name)")
    }
}

extension AppTab {
    var word: String {
        switch self {
        case .wall: return Words.wall
        case .collection: return Words.collection
        case .games: return Words.games
        case .frame: return Words.frame
        }
    }

    /// `.wall` has no button: its screen lies below the others.
    var symbol: String {
        switch self {
        case .wall: return Symbols.whole
        case .collection: return Symbols.collection
        case .games: return Symbols.games
        case .frame: return Symbols.frame
        }
    }

    /// For tests.
    fileprivate var name: String {
        switch self {
        case .wall: return "wall"
        case .collection: return "collection"
        case .games: return "games"
        case .frame: return "frame"
        }
    }
}

/// Side by side over the whole width: each as wide as its word, and what is left over goes to all alike. With three buttons of one width
/// the longest word would have no room on a small phone.
struct Shares: Layout {
    /// The widths for words that want `wanted`. If they want too much, each gives way by the same share.
    static func widths(_ wanted: [CGFloat], in width: CGFloat) -> [CGFloat] {
        guard !wanted.isEmpty else { return [] }
        let sum = wanted.reduce(0, +)
        if sum >= width, sum > 0 { return wanted.map { $0 * width / sum } }
        let more = (width - sum) / CGFloat(wanted.count)
        return wanted.map { $0 + more }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let width = sizes.reduce(0) { $0 + $1.width }, height = sizes.map { $0.height }.max() ?? 0
        // An endless offer is answered with what is wanted.
        func answer(_ offer: CGFloat?, _ own: CGFloat) -> CGFloat {
            guard let offer, offer.isFinite else { return own }
            return offer
        }
        return CGSize(width: answer(proposal.width, width), height: answer(proposal.height, height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widths = Shares.widths(subviews.map { $0.sizeThatFits(.unspecified).width }, in: bounds.width)
        var left = bounds.minX
        for (subview, width) in zip(subviews, widths) {
            subview.place(at: CGPoint(x: left, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            left += width
        }
    }
}
