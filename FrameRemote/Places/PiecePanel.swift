import SwiftUI

/// One piece: hang it, and what else can be done with it.
struct PiecePanel: View {
    let store: FrameStore
    let piece: WallPiece
    let deeds: WallDeeds
    @State private var taps = 0
    @State private var isAsking = false
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var letters

    var body: some View {
        let now = WallNow(link: store.link, state: store.state, stateAt: store.stateAt, going: store.going)
        let step = PieceStep.of(piece.key, store.pieces[piece.key], now, isOff: deeds.isOff)
        VStack(alignment: .leading, spacing: 0) {
            first(step)
            if step == .putBack {
                if store.pieces[piece.key]?.isOneOfSeveral != true { delete }
            } else {
                actions.padding(.top, 10)
                PieceDetails(store: store, piece: piece).padding(.top, 14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .deaf(after: taps, isNew: true)
    }

    @ViewBuilder private func first(_ step: PieceStep) -> some View {
        switch step {
        case .nothing:
            EmptyView()
        case .hangs(let until):
            let layout = letters.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                HStack(spacing: 8) {
                    Circle().fill(Colors.accent).frame(width: 8, height: 8)
                    Text(Words.hanging).font(Styles.second.weight(.semibold)).foregroundStyle(Colors.ink)
                }
                Text(until).font(Styles.running).foregroundStyle(Colors.faint)
            }
            .frame(minHeight: 44)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("piece.hangs")
        case .putBack:
            key(Words.putBack, "piece.putBack") {
                store.putBack(piece.key, onTheWall: false)
                // Hang now takes its place.
                if store.isWaiting(.takenDown(piece.key)) { taps += 1 }
            }
        case .hang(let title):
            key(title, "piece.hang") {
                store.show(piece.key)
                // What could not be sent has not begun, and the panel says why.
                if store.going?.key == piece.key { model.lookAtWall() }
            }
        }
    }

    /// Beside each other; with the largest letters a word would be cut there, so each has a row of its own.
    @ViewBuilder private var actions: some View {
        if letters.isAccessibilitySize {
            VStack(spacing: 8) {
                PieceRow(title: Words.less, symbol: Symbols.less, name: "action.less", isOn: deeds.isLess, deeds: deeds, act: deeds.less)
                PieceRow(title: Words.takeDown, symbol: Symbols.takeDown, name: "action.takeDown", deeds: deeds, act: deeds.takeDown)
                PieceRow(title: Words.heart, symbol: Symbols.more, name: "action.heart", isOn: deeds.isMore, deeds: deeds, act: deeds.more)
            }
        } else {
            WallActions(deeds: deeds, isInPanel: true)
        }
    }

    private var delete: some View {
        Button { isAsking = true } label: {
            Text(Words.delete)
                .font(Styles.button)
                .foregroundStyle(Colors.ink)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(Pressed())
        .pale(store.link)
        .accessibilityLabel("\(Words.delete), \(piece.title)")
        .accessibilityIdentifier("piece.delete")
        .padding(.top, 8)
        .confirmationDialog("Delete “\(piece.title)” from the frame?", isPresented: $isAsking, titleVisibility: .visible) {
            Button(Words.delete, role: .destructive) {
                store.delete(piece.key)
                // What could not be sent has not begun. Else there is no piece any more that this panel could be about.
                if store.isWaiting(.deleted(piece.key)), model.way.last == .piece(piece.key) { model.back() }
            }
        } message: {
            Text("It can’t be brought back.")
        }
    }

    /// The panel's main button.
    private func key(_ title: String, _ name: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(title)
                .font(Styles.button)
                .foregroundStyle(Colors.onAccent)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Colors.accent, in: .rect(cornerRadius: 25, style: .continuous))
                .contentShape(.rect)
        }
        .buttonStyle(Pressed())
        .pale(store.link)
        .accessibilityLabel("\(title), \(piece.title)")
        .accessibilityIdentifier(name)
        .padding(.top, 10)
    }
}

/// With the largest letters: one thing that can be done with the piece, in a row as wide as the panel.
private struct PieceRow: View {
    let title: String
    let symbol: String
    let name: String
    /// nil: a button that does something, and is not on or off.
    var isOn: Bool? = nil
    let deeds: WallDeeds
    let act: @MainActor () -> Void

    var body: some View {
        Button(action: act) {
            HStack(spacing: 16) {
                Image(systemName: symbol).font(Styles.button).frame(minWidth: 36).accessibilityHidden(true)
                Text(title).font(Styles.button).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .foregroundStyle(isOn == true ? Colors.onInk : Colors.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
            .background(isOn == true ? Colors.on : Colors.fill, in: .rect(cornerRadius: 20, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(Pressed())
        .opacity(deeds.isLost ? 0.45 : 1)
        .disabled(deeds.isResting || deeds.piece == nil)
        .accessibilityLabel(deeds.piece.map { "\(title), \($0.title)" } ?? title)
        .accessibilityAddTraits(isOn == true ? .isSelected : [])
        .accessibilityIdentifier(name)
    }
}
