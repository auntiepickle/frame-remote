/// One button of the system's bars, or one entry of the "More" menu, as plain data. A screen says what it offers and how much
/// that matters; `View.bars(_:more:)` finds the spot for it on each phone and each version of iOS. It draws ten buttons at most.
struct BarItem: Identifiable {
    /// What a button is for, and so where it goes.
    enum Place {
        /// Leaves the screen without doing anything: the leading end of the upper bar.
        case leading
        /// Finishes what the screen is for, such as "Save".
        case confirming
        /// Always in sight in the upper bar, also when others have to go into the overflow menu (before iOS 27 simply at the
        /// trailing end).
        case pinned
        /// Everything else: the lower bar, or the upper one where the screen is too low for two.
        case bottom
    }

    /// Always needed, also where only the symbol is seen: VoiceOver reads it, and a menu shows it.
    let title: String
    /// The name of an SF Symbol. For a button that can be on it must be one that also exists with ".fill".
    let symbol: String
    /// A second line below the title. Only the "More" menu has room for it.
    var detail = ""
    /// Has no meaning in the "More" menu.
    var place = Place.bottom
    /// For a button that switches something: filled, and read as selected. The "More" menu does not show it.
    var isOn = false
    var isEnabled = true
    /// Among the last to go into the overflow menu when the bar is short of room (from iOS 27 on).
    var isImportant = false
    /// With these the button opens a menu, and does nothing by itself.
    var choices: [BarItem] = []
    var act: @MainActor () -> Void = {}

    /// Two entries of one menu never have the same title. When a title changes, the menu draws a new entry, which does no harm.
    var id: String { title }
}
