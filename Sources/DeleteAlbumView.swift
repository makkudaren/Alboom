import Photos
import SwiftUI

/// The photos and videos waiting in the Delete album. They can be put back here, but only
/// deleted in the Photos app.
struct DeleteAlbumView: View {
    let albumID: String?
    let onPutBack: (Set<String>) -> Void
    let onClose: () -> Void

    @State private var photos = PHFetchResult<PHAsset>()
    @State private var selectedIDs = Set<String>()

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(
                title: Album.deleteTitle,
                subtitle: photos.count == 1 ? "1 item" : "\(photos.count.formatted()) items",
                onClose: onClose)
            if photos.count == 0 {
                VStack(spacing: 8) {
                    Text("Nothing to delete")
                        .font(.subheadline.weight(.semibold))
                    Text("Swipe a photo or video up to put it here. It stays in your library until you delete it yourself.")
                        .font(.footnote)
                        .foregroundColor(Theme.secondaryText)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320, maxHeight: .infinity)
            } else {
                PhotoGrid(
                    count: photos.count,
                    photo: { photos.object(at: $0) },
                    selectedIDs: selectedIDs,
                    // The ones to put back light up again.
                    mark: { selectedIDs.contains($0.localIdentifier) ? .plain : .deleted }
                ) { index in
                    toggle(photos.object(at: index).localIdentifier)
                }
                footer
            }
        }
        .frame(maxWidth: .infinity)
        .background(Theme.page.ignoresSafeArea())
        .onAppear {
            if let albumID { photos = PhotoStore.items(inAlbum: albumID) }
        }
    }

    private var footer: some View {
        VStack(spacing: 12) {
            if selectedIDs.isEmpty {
                Text("To delete these, open the \u{201C}\(Album.deleteTitle)\u{201D} album in Photos, select them, tap the trash and choose Delete, not Remove from Album. To keep any, select them here.")
                    .font(.caption)
                    .foregroundColor(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    PhotosApp.open()
                } label: {
                    Text("Open Photos")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())
            } else {
                Button {
                    onPutBack(selectedIDs)
                } label: {
                    Text("Put back \(selectedIDs.count.formatted())")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(16)
        .background(Theme.surface.ignoresSafeArea(edges: .bottom))
    }

    private func toggle(_ id: String) {
        if selectedIDs.remove(id) == nil {
            selectedIDs.insert(id)
        }
    }
}
