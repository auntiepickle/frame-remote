#if DEBUG
import Observation
import SwiftUI

/// For the tests: which pictures of a list had nothing to show in their first moment. An eye sees that, and a test that looks a few times
/// a second does not.
@MainActor @Observable
final class EmptyTiles {
    static let shared = EmptyTiles()
    private(set) var keys: [PieceKey] = []
    @ObservationIgnored private let isOn = TestArguments().countsEmpty

    func saw(_ ref: PictureRef) {
        guard isOn, let key = ref.piece, !keys.contains(key) else { return }
        // Not while the list is being laid out.
        Task { keys.append(key) }
    }
}

extension View {
    /// An element that nobody sees, with the keys in its label.
    func tellsOfEmptyTiles() -> some View {
        overlay(alignment: .topLeading) {
            if TestArguments().countsEmpty { EmptyTilesMark() }
        }
    }
}

private struct EmptyTilesMark: View {
    var body: some View { TestMark(id: "test.empty", text: "empty: " + EmptyTiles.shared.keys.joined(separator: " | ")) }
}

/// How many small pictures hang on the page of the wait: in their places, and not only decoded.
struct ReadyTilesMark: View {
    let wall: ReadyWall
    var body: some View { TestMark(id: "test.tiles", text: "tiles: \(wall.hanging)") }
}

/// An element that nobody sees and only a test reads.
struct TestMark: View {
    let id: String
    let text: String

    var body: some View {
        Color.white.opacity(0.02)
            .frame(width: 2, height: 2)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel(text)
            .accessibilityIdentifier(id)
    }
}
#endif
