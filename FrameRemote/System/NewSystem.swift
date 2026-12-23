import SwiftUI

// What iOS has only since a version after 17, in one place, each with what the app does without it. Nothing else in the app asks
// for a version. The bars are drawn from plain data (`BarItem`), because a toolbar's builder takes "if #available" only since iOS
// 17.5, and the app starts at 17.0: a view's builder takes it, so the choice is made there.

// OLD_SDK is set by .github/workflows/compile.yml alone, which looks for mistakes with an older Xcode. An app built with it does not
// know the iPhone Duo, so nothing that is handed out may have it.

extension EnvironmentValues {
    /// The side on which iOS stacks the bars' buttons (the iPhone Duo), or nil where bars lie across the screen.
    var columnEdge: HorizontalEdge? {
        #if !OLD_SDK
        if #available(iOS 27.1, *) { return toolbarVerticalEdge }
        #endif
        return nil
    }
}

extension GeometryProxy {
    /// Where the screen folds, in the coordinates of this view; empty when nothing folds here, and before iOS 27.1. Also while the phone
    /// lies flat: iOS counts the fold as inactive then, and gives it only to somebody who asks for those, too.
    var folds: [Fold] {
        #if !OLD_SDK
        if #available(iOS 27.1, *) {
            let bent = reservedRegions(kind: .division).map { $0.frame }
            return reservedRegions(kind: .division, options: .includeInactive).map {
                Fold(frame: $0.frame, isActive: bent.contains($0.frame))
            }
        }
        #endif
        return []
    }
}

extension View {
    /// The buttons of the bars, in their order, and what is always behind "More".
    func bars(_ items: [BarItem], more: [BarItem] = []) -> some View { modifier(Bars(items: items, more: more)) }

    /// In the iPhone Duo's column the buttons of this view stay, and the tabs shrink to the one that is open. By itself iOS does it the
    /// other way round.
    @ViewBuilder
    func buttonsBeforeTabs() -> some View {
        #if OLD_SDK
        self
        #else
        if #available(iOS 27.1, *) { toolbarVerticalCompressionBehavior(.prefersToolbarItems) } else { self }
        #endif
    }

    /// Above the tab bar, on the screens of every tab: what is under way. Goes on the TabView.
    @ViewBuilder
    func aboveTheTabs(isShown: Bool, @ViewBuilder _ content: () -> some View) -> some View {
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: isShown, content: content)
        } else {
            // Before that an inset would lie under the bar: each screen puts it at its own foot, see `atTheFoot`.
            self
        }
    }

    /// For each screen of a tab: the same before iOS 26.1.
    @ViewBuilder
    func atTheFoot(isShown: Bool, @ViewBuilder _ content: () -> some View) -> some View {
        if #available(iOS 26.1, *) {
            self
        } else {
            safeAreaInset(edge: .bottom) { if isShown { content() } }
        }
    }

    /// Search as a button of the bar that opens the field. Before iOS 26 the field stands under the title.
    @ViewBuilder
    func smallSearch() -> some View {
        if #available(iOS 26.0, *) { searchToolbarBehavior(.minimize) } else { self }
    }

    /// A large title in the serif of the labels. Before iOS 26 the title is iOS's own letters.
    @ViewBuilder
    func serifTitle(_ title: String) -> some View {
        if #available(iOS 26.0, *) {
            navigationTitle(title).toolbar {
                ToolbarItem(placement: .largeTitle) {
                    Text(title).font(.largeTitle).fontDesign(.serif).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } else {
            navigationTitle(title)
        }
    }

    /// A cover that grows out of the view marked by `growthStart`, and can be pulled back into it. Before iOS 18 it slides up.
    @ViewBuilder
    func growing(from id: String, in places: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) { navigationTransition(.zoom(sourceID: id, in: places)) } else { self }
    }

    @ViewBuilder
    func growthStart(_ id: String, in places: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) { matchedTransitionSource(id: id, in: places) } else { self }
    }
}

private struct Bars: ViewModifier {
    let items: [BarItem]
    let more: [BarItem]
    @Environment(\.columnEdge) private var columnEdge
    @Environment(\.verticalSizeClass) private var height

    func body(content: Content) -> some View {
        // Across an upright screen the buttons spread over the lower bar. An iPhone on its side is too low for two bars: all
        // of them go to the upper one, the most important one at the end. In the column iOS stacks them by itself.
        let isOneBar = columnEdge == nil && height == .compact
        let isSpread = (columnEdge == nil && !isOneBar)
        #if OLD_SDK
        content.toolbar { OldBar(items: items, more: more, isSpread: isSpread, isOneBar: isOneBar) }
        #else
        if #available(iOS 27.0, *) {
            content.toolbar { NewBar(items: items, more: more, isSpread: isSpread, isOneBar: isOneBar) }
        } else {
            content.toolbar { OldBar(items: items, more: more, isSpread: isSpread, isOneBar: isOneBar) }
        }
        #endif
    }
}

private struct BarButton: View {
    let item: BarItem

    var body: some View {
        // Only a plain button with a title and a symbol: iOS leaves any other view lying across.
        Button(item.title, systemImage: item.isOn ? item.symbol + ".fill" : item.symbol, action: item.act)
            .disabled(!item.isEnabled)
            .accessibilityAddTraits(item.isOn ? .isSelected : [])
    }
}

private struct MoreItems: View {
    let items: [BarItem]

    var body: some View {
        ForEach(items) { item in
            Button(action: item.act) {
                Text(item.title)
                if !item.detail.isEmpty { Text(item.detail) }       // a menu shows it below the title
                Image(systemName: item.symbol)
            }
            .disabled(!item.isEnabled)
        }
    }
}

private extension [BarItem] {
    /// Between two buttons of the lower bar.
    func hasSpacer(before at: Int) -> Bool {
        at > 0 && at < count && self[at].place == .bottom && self[at - 1].place == .bottom
    }
}

// Ten places, not a loop: ForEach in a toolbar is newer than the oldest iOS that the app runs on.

#if !OLD_SDK
@available(iOS 27.0, *)
private struct NewBar: ToolbarContent {
    let items: [BarItem]
    let more: [BarItem]
    let isSpread: Bool
    let isOneBar: Bool

    var body: some ToolbarContent {
        firstHalf
        secondHalf
        if !more.isEmpty {
            ToolbarOverflowMenu { MoreItems(items: more) }
        }
    }

    @ToolbarContentBuilder
    private var firstHalf: some ToolbarContent {
        place(0)
        place(1)
        place(2)
        place(3)
        place(4)
    }

    @ToolbarContentBuilder
    private var secondHalf: some ToolbarContent {
        place(5)
        place(6)
        place(7)
        place(8)
        place(9)
    }

    @ToolbarContentBuilder
    private func place(_ at: Int) -> some ToolbarContent {
        if isSpread, items.hasSpacer(before: at) {
            ToolbarSpacer(.flexible, placement: .bottomBar)
        }
        if at < items.count {
            ToolbarItem(placement: placement(items[at].place)) { BarButton(item: items[at]) }
                .visibilityPriority(items[at].isImportant ? .high : .automatic)
        }
    }

    private func placement(_ place: BarItem.Place) -> ToolbarItemPlacement {
        switch place {
        case .leading: .cancellationAction
        case .confirming: .confirmationAction
        case .pinned: .topBarPinnedTrailing
        case .bottom: isOneBar ? .topBarTrailing : .bottomBar
        }
    }
}
#endif

private struct OldBar: ToolbarContent {
    let items: [BarItem]
    let more: [BarItem]
    let isSpread: Bool
    let isOneBar: Bool

    var body: some ToolbarContent {
        firstHalf
        secondHalf
        if !more.isEmpty {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis") { MoreItems(items: more) }
            }
        }
    }

    @ToolbarContentBuilder
    private var firstHalf: some ToolbarContent {
        place(0)
        place(1)
        place(2)
        place(3)
        place(4)
    }

    @ToolbarContentBuilder
    private var secondHalf: some ToolbarContent {
        place(5)
        place(6)
        place(7)
        place(8)
        place(9)
    }

    @ToolbarContentBuilder
    private func place(_ at: Int) -> some ToolbarContent {
        if isSpread, items.hasSpacer(before: at) {
            ToolbarItem(placement: .bottomBar) { Spacer() }
        }
        if at < items.count {
            ToolbarItem(placement: placement(items[at].place)) { BarButton(item: items[at]) }
        }
    }

    private func placement(_ place: BarItem.Place) -> ToolbarItemPlacement {
        switch place {
        case .leading: .cancellationAction
        case .confirming: .confirmationAction
        case .pinned: .topBarTrailing
        case .bottom: isOneBar ? .topBarTrailing : .bottomBar
        }
    }
}
