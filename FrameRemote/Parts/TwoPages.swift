import SwiftUI

/// A list, and beside it (or above it, on a phone that stands like a laptop) what was chosen in it. The list is the same view in every
/// form, so it keeps its place and its pictures when the window changes. Fills the part of the window that iOS's bars leave free.
struct TwoPages<List: View, Other: View>: View {
    private let pages: Pages
    private let list: List
    private let other: Other

    init(_ pages: Pages, @ViewBuilder list: () -> List, @ViewBuilder other: () -> Other) {
        self.pages = pages
        self.list = list()
        self.other = other()
    }

    var body: some View {
        GeometryReader { proxy in
            PagesLayout(pages: pages, leading: proxy.safeAreaInsets.leading, top: proxy.safeAreaInsets.top) {
                list
                if pages.areTwo { other }
            }
        }
    }
}

/// The borders are places in the window; the bars before this view are taken off them.
private struct PagesLayout: Layout {
    let pages: Pages
    let leading: CGFloat
    let top: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var list = bounds, other = bounds
        switch pages {
        case .one:
            break
        case .beside(let end, let start):
            list.size.width = max(0, end - leading)
            other.origin.x = bounds.minX + max(0, start - leading)
            other.size.width = max(0, bounds.maxX - other.minX)
        case .stacked(let end, let start):
            other.size.height = max(0, end - top)
            list.origin.y = bounds.minY + max(0, start - top)
            list.size.height = max(0, bounds.maxY - list.minY)
        }
        for (view, place) in zip(subviews, [list, other]) {
            view.place(at: place.origin, proposal: ProposedViewSize(place.size))
        }
    }
}
