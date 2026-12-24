import SwiftUI

/// The pieces of one gallery, or of Storage.
struct GalleryPage: View {
    let store: FrameStore
    let room: PlaceRoom
    /// nil: Storage.
    let name: String?

    var body: some View {
        ScrollView {
            PageTitle(name ?? Place.storage.title, room).frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentMargins(.bottom, room.foot, for: .scrollContent)
    }
}
