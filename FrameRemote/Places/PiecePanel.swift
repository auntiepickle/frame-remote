import SwiftUI

/// One piece: hang it, and what else can be done with it.
struct PiecePanel: View {
    let store: FrameStore
    let piece: WallPiece
    let deeds: WallDeeds
    @State private var taps = 0
    @Environment(AppModel.self) private var model

    var body: some View {
        let now = WallNow(link: store.link, state: store.state, stateAt: store.stateAt, going: store.going)
        let step = PieceStep.of(piece.key, store.pieces[piece.key], now, isOff: deeds.isOff)
        VStack(alignment: .leading, spacing: 0) {
            first(step)
            if step != .putBack {
                WallActions(deeds: deeds, isInPanel: true).padding(.top, 10)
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
            HStack(spacing: 8) {
                Circle().fill(Colors.accent).frame(width: 8, height: 8)
                Text(Words.hanging).font(Styles.second.weight(.semibold)).foregroundStyle(Colors.ink)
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
