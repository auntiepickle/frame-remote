/// The way that somebody went inside a tab. It is the same in every size of the window; only what is seen of it differs: with two pages
/// what was chosen in a list stands beside the list, else it lies over it.
struct Trail: Equatable, Sendable {
    /// Without the tab's first page.
    private(set) var steps: [Place] = []
    /// The tab's first page is a list. Not so on Now.
    let beginsWithList: Bool

    init(beginsWithList: Bool) { self.beginsWithList = beginsWithList }

    // MARK: What is seen

    /// What lies in the stack over the tab's first page.
    func stack(areTwo: Bool) -> [Place] {
        steps.indices.filter { !(areTwo && isBeside($0)) }.map { steps[$0] }
    }

    /// What stands beside a list with two pages; `list` nil: beside the tab's first page. nil: nothing was chosen, so the wall.
    func beside(_ list: Place?) -> Place? {
        guard let next = position(after: list), next < steps.count, isBeside(next) else { return nil }
        return steps[next]
    }

    // MARK: Going on, and back

    mutating func open(_ place: Place) { steps.append(place) }

    /// What was chosen in this list before, and everything after it, goes.
    mutating func choose(_ place: Place, in list: Place?) {
        steps.removeSubrange((position(after: list) ?? steps.count)...)
        steps.append(place)
    }

    /// The stack is another one now. What stands beside a list stays when a page that lay over both goes; it goes with its list.
    mutating func stackIs(_ shown: [Place], areTwo: Bool) {
        let before = stack(areTwo: areTwo)
        var same = 0
        while same < min(shown.count, before.count), shown[same] == before[same] { same += 1 }
        if same < before.count {
            var seen = 0
            for index in steps.indices where !(areTwo && isBeside(index)) {
                if seen == same {
                    steps.removeSubrange(index...)
                    break
                }
                seen += 1
            }
        }
        steps += shown[same...]
    }

    private func position(after list: Place?) -> Int? {
        guard let list else { return 0 }
        return steps.lastIndex(of: list).map { $0 + 1 }
    }

    /// It can stand beside a list, and it was opened from one.
    private func isBeside(_ index: Int) -> Bool {
        steps[index].fitsBesideAList && (index == 0 ? beginsWithList : steps[index - 1].isList)
    }
}

extension Place {
    /// Tiles or cards from which one goes on. With two pages the wall, or what was chosen, stands beside it.
    var isList: Bool {
        switch self {
        case .gallery, .storage: return true
        case .piece, .hanging, .filter, .night, .connection, .appSettings: return false
        }
    }

    fileprivate var fitsBesideAList: Bool {
        switch self {
        case .piece, .hanging, .night, .connection, .appSettings: return true
        case .gallery, .storage, .filter: return false
        }
    }
}
