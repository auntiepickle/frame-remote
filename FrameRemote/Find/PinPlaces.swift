import SwiftUI

/// The page for the PIN: title, dots and one line, below them the keys, and Unlock. In a wide window the keys stand beside the words.
extension FindPlaces {
    /// False: there is no room.
    mutating func putPin(_ room: FindRoom, _ letters: CGFloat) -> Bool {
        let foot = FindPlaces.main + 2 + FindPlaces.quiet
        // Title, dots and line; the dots stand freer where there is room.
        let least = 104 * letters, most = 150 * letters
        switch room.form {
        case .beside:
            let (left, right) = room.halves
            guard least + 8 + foot <= left.height else { return false }
            let above = min(most, left.height - 8 - foot), between = min(12, left.height - above - foot)
            let top = left.minY + (left.height - above - between - foot) / 2
            words = FindPlaces.rect(left.minX, top, left.width, above)
            buttons = FindPlaces.rect(left.minX, top + above + between, left.width, foot)
            // Below the way back, which stands in the same corner.
            let first = done.map { max(right.minY, $0.maxY + 6) } ?? right.minY
            return putKeys(right.minX, right.width, first, right.maxY, isAtFoot: false)
        case .above:
            let above = room.above, below = room.beside
            guard least <= above.height, foot + 12 < below.height else { return false }
            let height = min(most, above.height)
            words = FindPlaces.rect(above.minX, above.minY + (above.height - height) / 2, above.width, height)
            buttons = FindPlaces.rect(below.minX, below.maxY - foot, below.width, foot)
            return putKeys(below.minX, below.width, below.minY, below.maxY - foot - 12, isAtFoot: true)
        case .upright:
            let area = room.calm(790), end = area.maxY - 14
            // First the keys become larger, then the words stand lower, and then freer.
            var spare = end - area.minY - 8 - least - FindPlaces.keys(44) - 8 - foot
            guard spare >= 0 else { return false }
            func take(_ most: CGFloat) -> CGFloat {
                let part = min(most, spare)
                spare -= part
                return part
            }
            let key = 44 + (take(56) / 4).rounded(.down)
            let top = area.minY + 8 + take(done == nil ? 20 : 52), height = least + take(most - least), between = 8 + take(4)
            words = FindPlaces.rect(area.minX, top, area.width, height)
            buttons = FindPlaces.rect(area.minX, end - foot, area.width, foot)
            entry = FindPlaces.rect(area.minX, end - foot - between - FindPlaces.keys(key), area.width, FindPlaces.keys(key))
            return true
        }
    }

    private mutating func putKeys(_ left: CGFloat, _ width: CGFloat, _ top: CGFloat, _ end: CGFloat, isAtFoot: Bool) -> Bool {
        let height = min(FindPlaces.keys(58), end - top)
        guard height >= FindPlaces.keys(44) else { return false }
        entry = FindPlaces.rect(left, isAtFoot ? end - height : top + (end - top - height) / 2, width, height)
        return true
    }

    /// Four rows of keys of this height.
    static func keys(_ height: CGFloat) -> CGFloat { 4 * height + 3 * keyGap }
}
