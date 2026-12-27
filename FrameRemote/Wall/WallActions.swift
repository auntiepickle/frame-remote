import SwiftUI

/// What can be done with the piece that is shown, as the screen's buttons need it.
struct WallDeeds {
    var piece: WallPiece?
    var isLess = false
    var isMore = false
    /// Shown, but not confirmed by the frame yet.
    var isLessWaiting = false
    var isMoreWaiting = false
    /// Another piece is on its way: nothing can be done with this one any more.
    var isResting = false
    /// The frame is silent. The buttons can still be pressed, and then the screen says what was not sent.
    var isLost = false
    /// The frame's screen is off. Next and Previous say so, and offer to turn it on; nothing turns it on by itself.
    var isOff = false
    var canGoBack = true

    var less: @MainActor () -> Void = {}
    var takeDown: @MainActor () -> Void = {}
    var more: @MainActor () -> Void = {}
    var previous: @MainActor () -> Void = {}
    var next: @MainActor () -> Void = {}

    /// How plainly the arrows are to be seen. They can be pressed all the same, and then answer.
    var arrows: Double { isLost || isOff ? 0.45 : 1 }
    /// Previous would do nothing, and has nothing to say either.
    var hasNothingBefore: Bool { !canGoBack && !isLost && !isOff }
}

/// Three things that can be done with a piece, on one piece of glass. In a panel each has a field of its own, for that is glass already.
struct WallActions: View {
    let deeds: WallDeeds
    var isInPanel = false

    var body: some View {
        if isInPanel {
            tiles.frame(height: 64)
        } else {
            tiles.padding(5).frame(maxHeight: .infinity).onGlass(.rect(cornerRadius: 26, style: .continuous))
        }
    }

    private var tiles: some View {
        HStack(spacing: isInPanel ? 6 : 0) {
            Tile(title: Words.less, symbol: Symbols.less, name: "action.less", isOn: deeds.isLess, isWaiting: deeds.isLessWaiting,
                 hasField: isInPanel, deeds: deeds, act: deeds.less)
            Tile(title: Words.takeDown, symbol: Symbols.takeDown, name: "action.takeDown", isOn: nil, isWaiting: false,
                 hasField: isInPanel, deeds: deeds, act: deeds.takeDown)
            Tile(title: Words.heart, symbol: Symbols.more, name: "action.heart", isOn: deeds.isMore, isWaiting: deeds.isMoreWaiting,
                 hasField: isInPanel, deeds: deeds, act: deeds.more)
        }
    }
}

private struct Tile: View {
    let title: String
    let symbol: String
    let name: String
    /// nil: a button that does something, and is not on or off.
    let isOn: Bool?
    let isWaiting: Bool
    let hasField: Bool
    let deeds: WallDeeds
    let act: @MainActor () -> Void

    var body: some View {
        Button(action: act) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).frame(height: 22)
                    .breathing(isWaiting)
                Text(title).font(Styles.small).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(isOn == true ? Colors.onInk : Colors.ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(isOn == true ? Colors.on : hasField ? Colors.fill : Color.clear, in: .rect(cornerRadius: 21, style: .continuous))
            .contentShape(.rect(cornerRadius: 21, style: .continuous))
        }
        .buttonStyle(Pressed())
        .opacity(deeds.isLost ? 0.45 : 1)
        .disabled(deeds.isResting || deeds.piece == nil)
        .accessibilityLabel(deeds.piece.map { "\(title), \($0.title)" } ?? title)
        .accessibilityAddTraits(isOn == true ? .isSelected : [])
        .accessibilityIdentifier(name)
    }
}

private extension View {
    /// The change is on the screen, but not yet confirmed.
    func breathing(_ isWaiting: Bool) -> some View { modifier(Breathing(isWaiting: isWaiting)) }
}

private struct Breathing: ViewModifier {
    let isWaiting: Bool
    @Environment(\.accessibilityReduceMotion) private var isReduced

    func body(content: Content) -> some View {
        content.symbolEffect(.pulse, isActive: isWaiting && !isReduced)
    }
}

/// Where the letters are very large, or the window very small: words and actions one below the other. The only thing on this screen that
/// scrolls.
struct WallList: View {
    let piece: WallPiece?
    let line: WallLine?
    let deeds: WallDeeds
    /// To what else there is about the piece. nil: nothing now.
    let open: (() -> Void)?
    let act: (WallLine.Act) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                words.padding(.bottom, 8)
                ListRow(title: Words.next, symbol: Symbols.next, name: "list.next", isOn: true, isAbout: false, deeds: deeds,
                        act: deeds.next)
                ListRow(title: Words.previous, symbol: Symbols.previous, name: "list.previous", isAbout: false, deeds: deeds,
                        act: deeds.previous)
                    .disabled(deeds.hasNothingBefore)
                Group {
                    ListRow(title: Words.less, symbol: Symbols.less, name: "action.less", isOn: deeds.isLess, isSwitch: true,
                            deeds: deeds, act: deeds.less)
                    ListRow(title: Words.takeDown, symbol: Symbols.takeDown, name: "action.takeDown", deeds: deeds, act: deeds.takeDown)
                    ListRow(title: Words.heart, symbol: Symbols.more, name: "action.heart", isOn: deeds.isMore, isSwitch: true,
                            deeds: deeds, act: deeds.more)
                }
                .disabled(deeds.isResting || deeds.piece == nil)
                if let open {
                    ListRow(title: "Time and galleries", symbol: Symbols.next, name: "list.piece", deeds: deeds, act: open)
                }
            }
            .padding(18)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(.rect(cornerRadius: 34, style: .continuous))
        .onGlass(.rect(cornerRadius: 34, style: .continuous), isTouched: false)
    }

    @ViewBuilder private var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let piece {
                Text(piece.title.unbroken).font(Styles.title).accessibilityAddTraits(.isHeader)
                    .accessibilityLabel(piece.title)
                    .accessibilityIdentifier("wall.title")
                if !piece.second.isEmpty {
                    Text(piece.second).font(Styles.row).foregroundStyle(Colors.faint).accessibilityIdentifier("wall.second")
                }
            }
            if let line {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    LineMark(mark: line.mark)
                    Text(line.text).font(Styles.running).foregroundStyle(Colors.faint).accessibilityIdentifier("wall.line")
                }
                if let button = line.button, let action = line.act {
                    Button { act(action) } label: {
                        Text(button).font(Styles.button).padding(.horizontal, 18).padding(.vertical, 10).frame(minHeight: 44)
                            .background(Colors.fill, in: .rect(cornerRadius: 20, style: .continuous))
                            .contentShape(.rect)
                    }
                    .buttonStyle(Pressed())
                    .accessibilityLabel(line.spoken ?? button)
                    .accessibilityIdentifier("notice.button")
                }
            }
        }
    }
}

private struct ListRow: View {
    let title: String
    let symbol: String
    let name: String
    var isOn = false
    var isSwitch = false
    /// It acts on the piece that is shown, and VoiceOver says on which.
    var isAbout = true
    let deeds: WallDeeds
    let act: @MainActor () -> Void

    var body: some View {
        Button(action: act) {
            HStack(spacing: 16) {
                Image(systemName: symbol).font(Styles.button).frame(minWidth: 36).accessibilityHidden(true)
                Text(title).font(Styles.button).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .foregroundStyle(isOn ? Colors.onInk : Colors.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
            .background(isOn ? Colors.on : Colors.fill, in: .rect(cornerRadius: 20, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(Pressed())
        .opacity(isAbout ? (deeds.isLost ? 0.45 : 1) : deeds.arrows)
        .accessibilityLabel(isAbout ? deeds.piece.map { "\(title), \($0.title)" } ?? title : title)
        .accessibilityAddTraits(isSwitch && isOn ? .isSelected : [])
        .accessibilityIdentifier(name)
    }
}
