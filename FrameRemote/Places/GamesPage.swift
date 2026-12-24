import SwiftUI

/// What the frame can play by itself.
struct GamesPage: View {
    let store: FrameStore
    let room: PlaceRoom

    var body: some View {
        ScrollView {
            PageTitle(Place.games.title, room).frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentMargins(.bottom, room.foot, for: .scrollContent)
    }
}
