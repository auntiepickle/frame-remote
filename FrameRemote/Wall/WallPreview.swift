import SwiftUI

/// What the screen is filled with: always the picture that is in front.
enum WallFill: Equatable {
    /// What hangs, or is about to.
    case wall
    /// A piece that somebody looks at, and that does not hang.
    case piece(PieceKey)

    /// `viewed`: the piece whose panel is open. `held`: the one that is held in front of the wall; nil: none yet. While another one is on
    /// its way to the wall, that one is held there.
    static func of(viewed: PieceKey?, hanging: PieceKey?, held: PieceKey?) -> WallFill {
        guard let viewed, viewed != hanging, held == nil || held == viewed else { return .wall }
        return .piece(viewed)
    }

    /// Which piece is held in front of the wall: the one that is on its way there, or the one whose panel is open. `full`: the one that
    /// fills the screen. It stays there whatever anybody else sends to the wall meanwhile.
    static func held(full: PieceKey?, viewed: PieceKey?, _ going: Going?) -> PieceKey? {
        if let full { return full }
        return going == nil ? viewed : going?.key
    }
}

/// On the picture of a piece that fills the screen and does not hang: what it is, the way to hang it, and the way back.
struct PreviewCover: View {
    let piece: WallPiece
    /// "Preview", or what has to be said.
    let line: String
    let isWaiting: Bool
    /// nil: it is on its way already.
    let button: String?
    let link: LinkState
    /// nil: the way back stands in the column.
    let corner: CGRect?
    let foot: CGRect
    /// For the tests: whose picture is shown.
    var shown = ""
    let hang: () -> Void
    let back: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .contentShape(.rect)
                .onTapGesture(perform: back)
                .gesture(DragGesture(minimumDistance: 24).onEnded { if $0.translation.height > 60 { back() } })
                .accessibilityElement()
                .accessibilityLabel("\(piece.title), preview, not on the wall")
                .accessibilityAddTraits([.isImage, .isButton])
                .accessibilityHint("Goes back")
                .accessibilityAction { back() }
                .accessibilityIdentifier("preview.picture")
            if let corner {
                RoundButton("Close the preview", Symbols.smaller, size: 44, act: back)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("preview.close")
                    .at(corner)
            }
            label.at(foot, .bottom)
            #if DEBUG
            if TestArguments().countsEmpty { TestMark(id: "test.preview", text: "shows: \(shown)") }
            #endif
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, back)
    }

    private var label: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 7) {
                    if isWaiting { LineMark(mark: .wait) }
                    Text(line).font(Styles.small).foregroundStyle(Colors.faint).lineLimit(1).minimumScaleFactor(0.7)
                        .accessibilityIdentifier("preview.line")
                }
                Text(piece.title.unbroken).font(Styles.name).lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityLabel(piece.title)
                    .accessibilityIdentifier("preview.title")
            }
            Spacer(minLength: 0)
            if let button {
                Button(action: hang) {
                    Text(button)
                        .font(Styles.second.weight(.semibold))
                        .foregroundStyle(Colors.onAccent)
                        .lineLimit(1)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 44)
                        .background(Colors.accent, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(Pressed())
                .pale(link)
                .fixedSize()
                .accessibilityLabel("\(button), \(piece.title)")
                .accessibilityIdentifier("preview.hang")
            }
        }
        .padding(.leading, 22)
        .padding(.trailing, button == nil ? 22 : 9)
        .frame(minHeight: 62)
        .onGlass(.capsule)
        // It grows with the letters as far as it has room.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}
