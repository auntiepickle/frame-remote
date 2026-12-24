import SwiftUI

/// Every gallery of the frame, and what hangs.
struct CollectionPage: View {
    let store: FrameStore
    let room: PlaceRoom

    var body: some View {
        ScrollView {
            PageTitle(Place.collection.title, room).frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentMargins(.bottom, room.foot, for: .scrollContent)
    }
}
