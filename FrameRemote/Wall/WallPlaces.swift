import SwiftUI

/// What the wall's screen has to go by, in whole points of the window.
struct WallSpace: Equatable {
    var size: CGSize
    var safe = EdgeInsets()
    /// The side on which iOS stacks the bars' buttons; how wide its column is, the safe area says.
    var column: HorizontalEdge? = nil
    var isLargeText = false
    /// How much the words have grown against iOS's ordinary letters.
    var letters: CGFloat = 1
    var folds: [Fold] = []
}

/// Where everything stands on the wall's screen. All sizes come from here, and nothing on the screen is measured.
///
/// Upright, the picture stands above its words, or takes the whole window. Beside: the words stand at its right, and everything is always
/// shown. Above: the same on a screen that is bent like a laptop.
struct WallPlaces: Equatable {
    enum Form { case upright, beside, above }

    /// What is asked for. Only the upright form knows the first two; the others are "touched" always.
    enum Step: Equatable {
        /// The picture alone, as large as the window.
        case rest
        /// The picture alone, with nothing of it cut.
        case whole
        case touched
        /// A panel stands below the picture, or in the place of its words.
        case panel(Panel)
    }

    var form: Form
    /// The window without the column.
    var content: CGRect
    /// The picture, always 9:16 but at rest.
    var wall = CGRect.zero
    /// What comes next, held in front of the wall, and the thin line below it.
    var held = CGRect.zero
    var running = CGRect.zero
    var row: CGRect
    var label: CGRect? = nil
    var actions: CGRect? = nil
    /// Beside or above the words there is room for what else there is about the piece. It scrolls, if it has to.
    var details: CGRect? = nil
    /// Takes the place of label and actions where those have no room, or the letters are too large for them.
    var list: CGRect? = nil
    /// The round button that fills the screen; nil also where it stands in the column.
    var fill: CGRect? = nil
    var panel: CGRect? = nil
    /// At rest: where the capsule goes that says what has to be said, and the small line below a whole picture.
    var capsule: CGRect? = nil
    var small: CGRect? = nil
    /// Where a page opens, as Collection and Games.
    var page: CGRect
    /// A page takes no place from anything else, so one is always open there.
    var hasPlaceForPage = false
    /// While a page lies over the words: what has to be said all the same, in the page's lower end.
    var message = CGRect.zero
    /// The label has a little less height than its lines would like.
    var isTight = false

    /// The upright form has two states, the others one.
    var canRest: Bool { form == .upright }

    static let least: CGFloat = 140
    /// At the left and right of everything that floats above or below the picture, so that their edges are in one line.
    private static let side: CGFloat = 12
    private static let rowHeight: CGFloat = 50
    private static let tiles: CGFloat = 64
    /// What a line of words with its buttons needs.
    private static let words: CGFloat = 300
    private static let gap: CGFloat = 24

    static func at(_ space: WallSpace, _ step: Step) -> WallPlaces {
        let area = Area(space)
        var panel: Panel?
        if case .panel(let wanted) = step {
            panel = wanted
            panel?.height *= space.letters
        }
        if let lying = area.lyingFold { return above(area, space, lying, panel) }
        if let upright = area.uprightFold { return beside(area, space, upright, panel) }

        let label = (area.hasColumn ? 124 : 133) * space.letters
        let picture = fitted(area, top: area.top + 4, bottom: area.rowTop - 10 - tiles - 8 - label.rounded() - 12, most: area.width - 116)
        let canStand = !space.isLargeText && picture.width >= least
        let canBeBeside = area.width - area.margin - 16 - words - gap >= least && area.rowTop >= 226
        // An upright window only when it is too low for a picture above ordinary words.
        let isBeside = canBeBeside && (!area.isUpright || (!canStand && !space.isLargeText))
        if isBeside { return beside(area, space, nil, panel) }
        return upright(area, space, step, picture: canStand ? picture : nil, labelHeight: label)
    }

    // MARK: The forms

    /// `picture` nil: label and actions have no room, so they are a list.
    private static func upright(_ area: Area, _ space: WallSpace, _ step: Step, picture: CGRect?, labelHeight: CGFloat) -> WallPlaces {
        let words = area.words
        var places = WallPlaces(form: .upright, content: area.content,
                                row: rect(words.minX + side, area.rowTop, words.width - 2 * side, rowHeight),
                                page: area.content, isTight: area.hasColumn)
        places.message = rect(words.minX + side, area.rowTop - 12 - 52, words.width - 2 * side, 52)
        switch step {
        case .rest:
            places.capsule = places.message
            places.wall = area.content
            let room = area.rowTop - 26 - (area.top + 6)
            let width = min((area.width * 0.78).rounded(), (room * 9 / 16).rounded(.down)), height = (width * 16 / 9).rounded()
            places.held = rect(area.left + (area.width - width) / 2, max(area.top + 6, (area.rowTop - 78 - height) / 2 + area.top / 2),
                               width, height)
        case .whole:
            places.capsule = places.message
            places.wall = fitted(area, top: area.top, bottom: area.rowTop - 44, most: area.width - 16)
            places.small = rect(area.left + side, places.wall.maxY + 6, area.width - 2 * side, 30)
            places.held = inner(places.wall)
        case .touched, .panel:
            if !area.hasColumn { places.fill = rect(area.right - 56, area.top + 4, 44, 44) }
            if case .panel(let panel) = step, picture != nil {
                let room = area.rowTop - area.top
                // The picture keeps 178, as long as the panel keeps 200. A short panel is shown whole down to a picture of 150.
                let usual = min((room * panel.share).rounded(), max(200, room - 206))
                let most = panel.isShort ? max(usual, room - 178) : usual
                let height = min((panel.height * space.letters).rounded(), most)
                let place = rect(words.minX + side, area.rowTop - 10 - height, words.width - 2 * side, height)
                places.panel = place
                places.wall = fitted(area, top: area.top + 4, bottom: place.minY - 14, most: area.width - 116)
            } else if let picture {
                places.wall = picture
                places.label = rect(words.minX + 24, picture.maxY + 12, words.width - 48, labelHeight)
                places.actions = rect(words.minX + side, area.rowTop - 10 - tiles, words.width - 2 * side, tiles)
            } else {
                // The list wants 200; the picture gives way as far as it can.
                let top = area.top + 4
                let height = min(284, max(249, area.rowTop - 10 - 200 - 14 - top))
                places.wall = fitted(area, top: top, bottom: top + height, most: 160)
                let below = places.wall.maxY + 14
                let rest = rect(words.minX + side, below, words.width - 2 * side, area.rowTop - 10 - below)
                if case .panel = step { places.panel = rest } else { places.list = rest }
            }
            places.held = inner(places.wall)
        }
        places.running = running(places)
        return places
    }

    private static func beside(_ area: Area, _ space: WallSpace, _ fold: Fold?, _ panel: Panel?) -> WallPlaces {
        // On the Duo the picture stands free, else it is as high as the window.
        let margin = fold == nil ? area.margin : 20
        let isLow = space.size.height < 500
        let top = area.content.minY + (area.hasColumn || isLow ? 16 : max(40, space.safe.top + 8))
        let wall: CGRect
        let left: CGFloat
        if let fold {
            // One half each. While the phone lies flat the words may come up to the picture's half.
            let half = Area(left: area.left, right: fold.frame.minX, of: area)
            wall = fitted(half, top: area.content.minY + margin, bottom: area.content.maxY - margin, most: half.width - 16, isCentred: true)
            left = (fold.isActive ? fold.frame.maxX : fold.frame.minX) + 16
        } else {
            let most = area.width - margin - 16 - words - gap
            let centred = fitted(area, top: area.content.minY + margin, bottom: area.content.maxY - margin, most: most, isCentred: true)
            wall = rect(area.left + margin, centred.minY, centred.width, centred.height)
            left = wall.maxX + max(gap, min(48, area.right - 16 - words - wall.maxX))
        }
        let widest: CGFloat = space.isLargeText ? 560 : area.hasColumn || isLow ? 400 : 340
        let width = min(widest, area.right - 16 - left)
        let label = (133 * space.letters).rounded()

        var places = WallPlaces(form: .beside, content: area.content, wall: wall, row: rect(left, area.rowTop, width, rowHeight),
                                page: rect(left - 8, top, width + 16, area.rowTop - 8 - top))
        if space.isLargeText || top + label + 6 + tiles + 10 > area.rowTop {
            places.list = rect(left, top, width, area.rowTop - 10 - top)
        } else {
            places.label = rect(left, top, width, label)
            places.actions = rect(left, top + label + 6, width, tiles)
        }
        // What hangs keeps its name while a page is open, where there is room for both.
        if let name = places.label, area.rowTop - 8 - name.maxY >= 300 {
            places.page = rect(left - 8, name.maxY + 4, width + 16, area.rowTop - 12 - name.maxY)
        }
        // On a wide iPad a page has a place of its own, beside the words.
        let free = left + width + 36
        if area.right - 32 - free >= 300 {
            places.page = rect(free, top, area.right - 32 - free, area.content.maxY - top)
            places.hasPlaceForPage = true
        }
        // On a phone on its side the name leads to a panel instead: what is left there is a strip at best.
        places.details = isLow ? nil : below(places.actions, area)
        if let panel {
            places.panel = instead(of: places.label, panel, rect(left - 8, top, width + 16, area.rowTop - 12 - top))
        }
        places.message = foot(of: places.page)
        places.held = inner(wall)
        places.running = running(places)
        return places
    }

    private static func above(_ area: Area, _ space: WallSpace, _ fold: Fold, _ panel: Panel?) -> WallPlaces {
        let words = area.words, top = fold.frame.maxY + 12, room = area.rowTop - 10 - top
        let label = (133 * space.letters).rounded()
        var places = WallPlaces(form: .above, content: area.content,
                                row: rect(words.minX + side, area.rowTop, words.width - 2 * side, rowHeight),
                                page: rect(words.minX + side, top, words.width - 2 * side, area.rowTop - 8 - top))
        places.wall = fitted(area, top: area.top, bottom: fold.frame.minY - 20, most: area.width - 116, isCentred: true)
        if space.isLargeText || room < label + 6 + tiles {
            places.list = rect(words.minX + side, top, words.width - 2 * side, room)
        } else {
            places.label = rect(words.minX + 24, top, words.width - 48, label)
            places.actions = rect(words.minX + side, top + label + 6, words.width - 2 * side, tiles)
            places.details = below(places.actions, area)
        }
        if let panel { places.panel = instead(of: places.label, panel, rect(words.minX + side, top, words.width - 2 * side, room)) }
        places.message = foot(of: places.page, side: 0)
        places.held = inner(places.wall)
        places.running = running(places)
        return places
    }

    // MARK: Parts

    /// Between the actions and the row, where at least the piece's time can be seen whole.
    private static func below(_ actions: CGRect?, _ area: Area) -> CGRect? {
        guard let actions else { return nil }
        let place = rect(actions.minX, actions.maxY + 14, actions.width, area.rowTop - 12 - actions.maxY - 14)
        return place.height >= 90 ? place : nil
    }

    /// The panel in the room of the words. The name of what hangs stays above it, if there is room for both.
    private static func instead(of label: CGRect?, _ panel: Panel, _ room: CGRect) -> CGRect {
        var place = room
        if let label, !panel.hidesName, room.maxY - label.maxY - 6 >= min(panel.height, 300) {
            place = rect(room.minX, label.maxY + 6, room.width, room.maxY - label.maxY - 6)
        }
        place.size.height = min(place.height, panel.height.rounded())
        return place
    }

    /// `side`: a page beside the picture reaches that much further than the row.
    private static func foot(of page: CGRect, side: CGFloat = 8) -> CGRect {
        rect(page.minX + side, page.maxY - 60, page.width - 2 * side, 52)
    }

    /// The largest picture of 9:16 between two heights. One that would end on half a point is a little narrower, not wider.
    private static func fitted(_ area: Area, top: CGFloat, bottom: CGFloat, most: CGFloat, isCentred: Bool = false) -> CGRect {
        let width = max(0, min((bottom - top) * 9 / 16, most)), height = width * 16 / 9
        let whole = (width - 0.1).rounded()
        return rect(area.left + (area.width - whole) / 2, isCentred ? top + (bottom - top - height) / 2 : top, whole, height)
    }

    private static func inner(_ wall: CGRect) -> CGRect {
        rect(wall.minX + wall.width * 0.07, wall.minY + wall.height * 0.07, wall.width * 0.86, wall.height * 0.86)
    }

    /// Below what is held in front; where the capsule would lie over it, between that and the row.
    private static func running(_ places: WallPlaces) -> CGRect {
        var line = rect(places.held.minX, places.held.maxY + 7, places.held.width, 2)
        if let capsule = places.capsule, line.maxY > capsule.minY, line.minY < capsule.maxY { line.origin.y = capsule.maxY + 5 }
        return line
    }

    private static func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(x: x.rounded(), y: y.rounded(), width: width.rounded(), height: height.rounded())
    }
}

/// The window without what iOS keeps for itself, and without the part behind a fold at its rim.
private struct Area {
    var left: CGFloat
    var right: CGFloat
    /// From the window's upper edge to its lower one.
    var content: CGRect
    /// Below the clock.
    var top: CGFloat
    var rowTop: CGFloat
    var hasColumn: Bool
    var isUpright: Bool
    /// The one that divides the window, if any. A lying one only while it is bent: over a flat screen nothing has to stop there.
    var uprightFold: Fold? = nil
    var lyingFold: Fold? = nil

    var width: CGFloat { right - left }
    /// Around the picture, where words stand beside it.
    var margin: CGFloat { hasColumn ? 20 : 0 }
    /// In a wider window words and buttons keep the measure of a phone.
    var words: CGRect {
        let wide = min(width, 500)
        return CGRect(x: left + (width - wide) / 2, y: content.minY, width: wide, height: content.height)
    }

    init(_ space: WallSpace) {
        var left = space.safe.leading, right = space.size.width - space.safe.trailing
        var top: CGFloat = 0, bottom = space.size.height
        for fold in space.folds {
            let place = fold.frame
            if fold.isUpright {
                if fold.isActive, place.maxX > right - WallPlaces.least {
                    right = min(right, place.minX)
                } else if fold.isActive, place.minX < left + WallPlaces.least {
                    left = max(left, place.maxX)
                } else if place.minX > left, place.maxX < right {
                    uprightFold = fold
                }
            } else if fold.isActive {
                if place.maxY > bottom - WallPlaces.least {
                    bottom = min(bottom, place.minY)
                } else if place.minY < WallPlaces.least {
                    top = max(top, place.maxY)
                } else {
                    lyingFold = fold
                }
            }
        }
        self.left = left
        self.right = right
        content = CGRect(x: left, y: top, width: right - left, height: bottom - top)
        self.top = max(20, space.safe.top, top > 0 ? top + 20 : 0)
        hasColumn = space.column != nil
        // The row may stand a little lower than iOS's own margin: the home bar runs below it.
        let least: CGFloat = hasColumn || space.safe.bottom == 0 ? 16 : 26
        rowTop = bottom - max(least, space.safe.bottom - 8) - 50
        isUpright = space.size.height >= 1.2 * (right - left)
    }

    /// One half of another.
    init(left: CGFloat, right: CGFloat, of other: Area) {
        self = other
        self.left = left
        self.right = right
    }
}
