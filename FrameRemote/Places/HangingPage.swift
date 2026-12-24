import SwiftUI

/// The galleries that hang, and how long each piece stays.
struct HangingPage: View {
    let store: FrameStore
    let room: PlaceRoom

    var body: some View {
        ScrollView {
            PageTitle(Place.hanging.title, room).frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentMargins(.bottom, room.foot, for: .scrollContent)
    }
}
