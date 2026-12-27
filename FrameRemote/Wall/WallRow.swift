import SwiftUI

/// At the foot of the screen, always in the same place: back, the places, on. On the Duo the two arrows stand in iOS's own column.
struct WallRow: View {
    let places: [Place]
    /// The one that is open, or in which somebody has gone further.
    let open: Place?
    let deeds: WallDeeds
    /// False on the Duo.
    let hasRoomForArrows: Bool
    /// Nothing covers the wall.
    let hasArrows: Bool
    let go: (Place) -> Void

    var body: some View {
        HStack(spacing: 7) {
            if hasRoomForArrows {
                arrow {
                    RoundButton(Words.previous, Symbols.previous, isDim: deeds.arrows < 1) { deeds.previous() }
                        .disabled(deeds.hasNothingBefore)
                        .accessibilityIdentifier("action.previous")
                }
            }
            bar
            if hasRoomForArrows {
                arrow {
                    RoundButton(Words.next, Symbols.next, isDim: deeds.arrows < 1) { deeds.next() }
                        .accessibilityIdentifier("action.next")
                }
            }
        }
    }

    /// Its room stays when it goes, or the places between the two would move under the finger that opens one of them.
    private func arrow<Arrow: View>(@ViewBuilder _ button: () -> Arrow) -> some View {
        ZStack { if hasArrows { button().transition(.opacity) } }.frame(width: 50, height: 50)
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
    let place: Place
    let isOpen: Bool
    let act: () -> Void
    @Environment(\.dynamicTypeSize) private var letters

    var body: some View {
        // The bar keeps its height. Letters too large for it are left out, and iOS shows the word large while the button is held.
        let hasWord = !letters.isAccessibilitySize
        Button(action: act) {
            VStack(spacing: 1) {
                Image(systemName: place.symbol).font(.system(size: hasWord ? 18 : 24, weight: .semibold)).frame(height: hasWord ? 21 : 30)
                if hasWord { Text(place.title).font(Styles.small).lineLimit(1).minimumScaleFactor(0.75) }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .padding(.horizontal, 4)
            .frame(minWidth: 44, maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(isOpen ? 0.15 : 0), in: .capsule)
            .contentShape(.rect)
        }
        .buttonStyle(Pressed())
        .accessibilityLabel(place.title)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { Label(place.title, systemImage: place.symbol) }
        .accessibilityIdentifier("place.\(place.name)")
    }
}

/// Only the three of the row have a button.
private extension Place {
    var symbol: String {
        switch self {
        case .games: return Symbols.games
        case .frame: return Symbols.frame
        default: return Symbols.collection
        }
    }

    /// For tests.
    var name: String {
        switch self {
        case .games: return "games"
        case .frame: return "frame"
        default: return "collection"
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
