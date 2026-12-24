import SwiftUI

/// Where everything stands on the way to a frame, and on the page for its PIN. All sizes come from here, and nothing on the screen is
/// measured. Whether words stand below a picture or beside it, and where the column and the folds are, the wall's own places say: so
/// beside its words the picture hangs already where the wall will have it.
struct FindPlaces: Equatable {
    enum Page: Equatable {
        /// The picture of a frame, words, and at most two buttons.
        case frame(FindPage)
        /// The field for the address.
        case address
        case pin
    }

    /// 9:16. nil: there is no room for it, or it stands in the list.
    var picture: CGRect? = nil
    /// Title and points; on the page for the PIN title, dots and one line.
    var words = CGRect.zero
    /// The field with its button and one line, or the keys.
    var entry: CGRect? = nil
    /// The buttons stand at its lower edge, so that each kind keeps its place from step to step. For the PIN: Unlock and the link.
    var buttons = CGRect.zero
    /// The way back; nil also where it stands in the column.
    var done: CGRect? = nil
    /// The letters are too large, or the window too small: everything stands in one list that scrolls.
    var list: CGRect? = nil
    /// The keyboard leaves no room for the points, or not even for the title.
    var isWithoutPoints = false
    var isWithoutTitle = false

    static let gap: CGFloat = 10
    static let main: CGFloat = 50, quiet: CGFloat = 44, field: CGFloat = 54
    static let keyGap: CGFloat = 8
    private static let both = main + gap + quiet

    /// `keyboard`: how much of the window it covers.
    static func at(_ space: WallSpace, _ page: Page, hasDone: Bool, keyboard: CGFloat = 0) -> FindPlaces {
        let room = FindRoom(space)
        var places = FindPlaces()
        if hasDone, space.column == nil { places.done = rect(room.content.maxX - 56, room.top + 4, 44, 44) }
        // Without a clock above, as on a phone on its side, the keyboard may push everything a little higher.
        let visible = keyboard > 0 ? space.size.height - keyboard - 8 : room.foot
        var isDone = false
        if !space.isLargeText {
            switch page {
            case .frame(let words): isDone = places.putFrame(room, words, space.letters)
            case .address: isDone = places.putAddress(room, space.letters, min(room.foot, visible), isTyping: keyboard > 0)
            case .pin: isDone = places.putPin(room, space.letters)
            }
        }
        if isDone {
            places.makeWay()
        } else {
            places.makeList(room, page, keyboard > 0 ? space.size.height - keyboard : space.size.height)
        }
        return places
    }

    // MARK: Is this your frame?

    /// False: there is no room. The same for the two below.
    private mutating func putFrame(_ room: FindRoom, _ page: FindPage, _ letters: CGFloat) -> Bool {
        switch room.form {
        case .upright:
            return putUpright(room, page, letters)
        case .beside, .above:
            var area = room.beside
            if let done, area.height < 460, area.maxX > done.minX - 8 { area.size.width = done.minX - 8 - area.minX }
            // Not less than the first steps need, or title and buttons would jump between them.
            let wanted = max(FindPlaces.usual(area.width), page.height(in: area.width)) * letters
            let free = area.height - FindPlaces.both
            let between: CGFloat = wanted + 20 > free ? 8 : 20
            let need = min(wanted, free - between)
            // The words can become a little smaller.
            guard need >= wanted * 0.85 else { return false }
            let height = need + between + FindPlaces.both
            let top = area.minY + (area.height - height) / 2
            picture = room.picture
            words = FindPlaces.rect(area.minX, top, area.width, need)
            buttons = FindPlaces.rect(area.minX, top + need + between, area.width, FindPlaces.both)
            return true
        }
    }

    private mutating func putUpright(_ room: FindRoom, _ page: FindPage, _ letters: CGFloat) -> Bool {
        let area = room.calm(1000), isLow = area.height < 600
        let foot = area.maxY - (isLow ? 4 : 18), first = area.minY + (isLow ? 8 : 26)
        let end = foot - FindPlaces.both - 12
        buttons = FindPlaces.rect(area.minX, foot - FindPlaces.both, area.width, FindPlaces.both)

        // The first steps have it in the same place and size.
        let free = end - 28 - FindPlaces.usual(area.width) * letters - first
        let height = min((foot - first) * 0.4, free)
        // Nor does it reach the way back in the corner.
        let width = min((height * 9 / 16 - 0.1).rounded(), room.content.width - 128)
        let need = page.height(in: area.width) * letters
        let below = first + (width * 16 / 9).rounded() + 28
        if width >= 50, end - below >= need {
            picture = FindPlaces.rect(room.content.midX - width / 2, first, width, width * 16 / 9)
            words = FindPlaces.rect(area.minX, below, area.width, end - below)
            return true
        }
        let top = area.minY + max(8, min(70, end - area.minY - need))
        guard end - top >= need else { return false }
        words = FindPlaces.rect(area.minX, top, area.width, end - top)
        return true
    }

    /// The words of the first steps.
    private static func usual(_ width: CGFloat) -> CGFloat { width >= 300 ? 140 : 175 }

    // MARK: The address

    private mutating func putAddress(_ room: FindRoom, _ letters: CGFloat, _ visible: CGFloat, isTyping: Bool) -> Bool {
        let typed = FindPlaces.field + FindPlaces.gap + FindPlaces.main + (isTyping ? 36 : 44) * letters
        if room.form == .beside {
            let (left, right) = room.halves
            let need = FindPlaces.address(left.width) * letters
            let below = typed + 12 + FindPlaces.quiet
            guard max(need, below) <= left.height else { return false }
            // The keyboard pushes both up, as far as there is room.
            var top = left.minY + (left.height - max(need, below)) / 2
            if isTyping { top = max(left.minY > 16 ? left.minY : 8, min(top, visible - max(need, typed))) }
            guard top + typed <= visible else { return false }
            isWithoutPoints = top + need > visible
            words = FindPlaces.rect(left.minX, top, left.width, min(need, visible - top))
            entry = FindPlaces.rect(right.minX, top, right.width, typed)
            buttons = FindPlaces.rect(right.minX, top + typed + 12, right.width, isTyping ? 0 : FindPlaces.quiet)
            return true
        }

        // On a phone that is bent like a laptop the keyboard has the lower half.
        let area = room.form == .above ? room.above : room.calm(1000)
        let foot = area.maxY - (area.height < 600 ? 4 : 18), end = min(visible, isTyping ? foot : foot - FindPlaces.quiet - 12)
        let all: [CGFloat] = [FindPlaces.address(area.width) * letters + 16, 40 * letters + 12, 0]
        for (at, need) in all.enumerated() where at == 0 || isTyping {
            let free = end - area.minY - need - typed
            guard free >= 8 else { continue }
            let top = area.minY + min(70, free)
            isWithoutPoints = at > 0
            isWithoutTitle = at > 1
            words = FindPlaces.rect(area.minX, top, area.width, max(0, need - 12))
            entry = FindPlaces.rect(area.minX, top + need, area.width, typed)
            buttons = FindPlaces.rect(area.minX, foot - FindPlaces.quiet, area.width, isTyping ? 0 : FindPlaces.quiet)
            return true
        }
        return false
    }

    /// Title and two points.
    private static func address(_ width: CGFloat) -> CGFloat { width >= 300 ? 135 : width >= 240 ? 162 : 184 }

    // MARK: Parts

    /// Nothing lies below the round button in the corner.
    private mutating func makeWay() {
        guard let done else { return }
        func narrowed(_ place: CGRect) -> CGRect {
            guard place.maxX > done.minX - 8, place.minY < done.maxY + 4, place.height > 0 else { return place }
            return CGRect(x: place.minX, y: place.minY, width: max(0, done.minX - 8 - place.minX), height: place.height)
        }
        words = narrowed(words)
        buttons = narrowed(buttons)
        guard let field = entry else { return }
        let place = narrowed(field)
        entry = place
        // What stands below each other is of one width.
        if buttons.minX == place.minX { buttons.size.width = place.width }
    }

    /// `end`: down to where one can see.
    private mutating func makeList(_ room: FindRoom, _ page: Page, _ end: CGFloat) {
        picture = nil
        words = .zero
        entry = nil
        buttons = .zero
        isWithoutPoints = false
        isWithoutTitle = false
        var place = room.content
        // The clock and the way back stay free.
        var top = room.top
        if let done { top = done.maxY + 4 }
        if case .frame = page, room.form != .upright { picture = room.picture }
        if room.form == .above, page == .address {
            // The keyboard has the lower half.
            place.size.height = room.above.maxY - place.minY
        } else if room.form == .above {
            top = room.beside.minY
        } else if room.isFolded || picture != nil {
            place = CGRect(x: room.beside.minX - 12, y: place.minY, width: room.beside.width + 24, height: place.height)
        } else if place.width > 600 {
            place = CGRect(x: place.midX - 300, y: place.minY, width: 600, height: place.height)
        }
        list = FindPlaces.rect(place.minX, top, place.width, max(60, min(place.maxY, end) - top))
    }

    static func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(x: x.rounded(), y: y.rounded(), width: width.rounded(), height: height.rounded())
    }
}
