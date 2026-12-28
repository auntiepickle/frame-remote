import SwiftUI

/// Where everything stands on the page of the wait. The words, the bar and the buttons are one block: at the foot, or on their own side of
/// a fold or of a window that lies across. All the rest is the wall, with what hangs now in its middle. Wall and picture stay where they are
/// when a button comes: then the block grows, and the lowest rows lie below its ground.
struct ReadyPlaces: Equatable {
    /// Where the small pictures hang.
    var wall = CGRect.zero
    /// 9:16. nil: there is no room for it.
    var picture: CGRect? = nil
    /// They stand at its lower edge, right above the buttons.
    var words = CGRect.zero
    /// The buttons stand at its lower edge.
    var buttons = CGRect.zero
    /// The letters are too large, or the window too small: words and buttons in one list that scrolls.
    var list: CGRect? = nil
    /// From here on down there is only ground, and the wall fades into it. nil: the block stands beside the wall, or below a fold.
    var ground: CGFloat? = nil

    static let fade: CGFloat = 64
    /// The large picture has 300 dots on its longer side, and is soft and not coarse up to so many dots of the screen for each.
    static let dots: CGFloat = 300, most: CGFloat = 3.5
    private static let both = FindPlaces.main + FindPlaces.gap + FindPlaces.quiet

    /// `scale`: dots per point. `listHeight`: what the words need in a list, as measured.
    static func at(_ space: WallSpace, _ page: FindPage, scale: CGFloat, listHeight: CGFloat = 0) -> ReadyPlaces {
        let room = FindRoom(space)
        switch room.form {
        case .upright: return upright(space, room, page, scale, listHeight)
        case .beside, .above: return halves(space, room, page, scale)
        }
    }

    /// What the buttons need that are there.
    private static func keys(_ page: FindPage) -> CGFloat {
        switch (page.main != nil, page.second != nil) {
        case (true, true): return both
        case (true, false): return FindPlaces.main
        case (false, true): return FindPlaces.quiet
        case (false, false): return 0
        }
    }

    /// Title, one line and the bar.
    private static func usual(_ letters: CGFloat) -> CGFloat { 86 * letters }

    private static func upright(_ space: WallSpace, _ room: FindRoom, _ page: FindPage, _ scale: CGFloat,
                                _ listHeight: CGFloat) -> ReadyPlaces {
        var places = ReadyPlaces()
        let area = room.calm(.greatestFiniteMagnitude), foot = area.maxY - 4, first = room.top + 10
        let keys = ReadyPlaces.keys(page), need = page.height(in: area.width) * space.letters
        let top = foot - keys - (keys > 0 ? 18 : 0) - need
        // Not less than the title and both buttons need: which of them are there changes on the way.
        let isList = space.isLargeText || foot - both - 18 - need < first
        if isList {
            let most = space.size.height - room.top, height = min(most, max(listHeight, 200))
            let list = FindPlaces.rect(room.content.minX, space.size.height - height, room.content.width, height)
            places.list = list
            places.ground = list.minY
            // The words need the room of the large picture, and the list grows over the wall.
            places.wall = FindPlaces.rect(room.content.minX, room.content.minY, room.content.width, (room.content.height * 0.6).rounded())
            return places
        }
        places.words = FindPlaces.rect(area.minX, top, area.width, need)
        places.buttons = FindPlaces.rect(area.minX, foot - both, area.width, both)
        places.ground = places.words.minY - 16
        // As if there were no button and one line: so it does not change on the way.
        let end = foot - usual(space.letters) - 16
        places.wall = FindPlaces.rect(room.content.minX, room.content.minY, room.content.width, end - room.content.minY)
        places.picture = picture(in: places.wall, from: first, to: end - fade, scale, lowest: end - both - 18)
        return places
    }

    /// Words on one side, the wall on the other.
    private static func halves(_ space: WallSpace, _ room: FindRoom, _ page: FindPage, _ scale: CGFloat) -> ReadyPlaces {
        var places = ReadyPlaces()
        let area = room.beside, content = room.content
        if room.form == .above {
            let fold = space.folds.first { !$0.isUpright && $0.isActive && $0.frame.minY > content.minY && $0.frame.maxY < content.maxY }
            places.wall = FindPlaces.rect(content.minX, content.minY, content.width, (fold?.frame.minY ?? area.minY - 12) - content.minY)
        } else {
            // Up to the rim, where nothing of iOS's own stands.
            let left = space.column != .leading && content.minX <= space.safe.leading ? 0 : content.minX
            let fold = space.folds.first { $0.isUpright && $0.isActive && $0.frame.minX > content.minX && $0.frame.maxX < content.maxX }
            places.wall = FindPlaces.rect(left, content.minY, min(area.minX - 24, fold?.frame.minX ?? area.minX) - left, content.height)
        }
        places.picture = picture(in: places.wall, from: max(places.wall.minY, room.top - 8), to: places.wall.maxY - 8, scale)

        let need = max(page.height(in: area.width), 86) * space.letters, height = need + 18 + both
        guard !space.isLargeText, height <= area.height else {
            places.list = FindPlaces.rect(area.minX - 12, area.minY, area.width + 24, space.size.height - area.minY)
            return places
        }
        // The place of the buttons is kept, for beside the wall there is nothing else.
        let top = area.minY + (area.height - height) / 2
        places.words = FindPlaces.rect(area.minX, top, area.width, need)
        places.buttons = FindPlaces.rect(area.minX, top + need + 18, area.width, both)
        return places
    }

    /// In the middle, between two heights. `lowest`: where it ends in any case, because words come there later.
    private static func picture(in wall: CGRect, from top: CGFloat, to end: CGFloat, _ scale: CGFloat,
                                lowest: CGFloat? = nil) -> CGRect? {
        let room = end - top, bottom = min(lowest ?? end, end)
        let height = min(room * 0.66, wall.width * 0.56 * 16 / 9, dots * most / max(1, scale), bottom - top)
        guard height >= 100 else { return nil }
        let width = (height * 9 / 16).rounded(), middle = min(top + room / 2, bottom - height / 2)
        return FindPlaces.rect(wall.midX - width / 2, middle - height / 2, width, width * 16 / 9)
    }
}
