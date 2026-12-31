import Photos
import SwiftUI

/// The Photos tab: the whole library or only favorites.
struct LibraryView: View {
    private enum Filter: String, CaseIterable {
        case timeline = "Timeline"
        case favorites = "Favorites"
    }

    @ObservedObject var model: SorterModel
    @State private var filter = Filter.timeline
    @State private var photos = PHFetchResult<PHAsset>()

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(
                title: "Photos",
                subtitle: photos.count == 1 ? "1 photo" : "\(photos.count.formatted()) photos")
            Picker("Show", selection: $filter) {
                ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .padding(12)

            if photos.count == 0 {
                Text(filter == .timeline
                    ? "Photos you take or save will show up here."
                    : "Pull a photo down while sorting to make it a favorite.")
                    .font(.footnote)
                    .foregroundColor(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                BrowsableGrid(photos: photos)
                    .id(filter)
            }
        }
        .background(Theme.page.ignoresSafeArea())
        .onAppear { fetch() }
        .onChange(of: filter) { _ in fetch() }
        .onChange(of: model.loadCount) { _ in fetch() }
    }

    private func fetch() {
        photos = filter == .timeline ? PhotoStore.allPhotos() : PhotoStore.favorites()
    }
}

/// The Albums tab: every album as a cover.
struct AlbumsView: View {
    @ObservedObject var model: SorterModel
    @State private var opened: Album?
    @State private var isNamingAlbum = false
    @State private var newAlbumTitle = ""

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(
                title: "Albums",
                subtitle: model.albums.count == 1 ? "1 album" : "\(model.albums.count.formatted()) albums")
            if model.albums.isEmpty {
                MessageView(
                    icon: "folder",
                    title: "No albums yet",
                    message: "Albums you create here also show up in the Photos app.",
                    actionTitle: "New album"
                ) {
                    nameNewAlbum()
                }
                .frame(maxHeight: .infinity)
            } else {
                AlbumGrid(albums: model.albums) { opened = $0 }
                Button {
                    nameNewAlbum()
                } label: {
                    Label("New album", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())
                .padding(16)
            }
        }
        .frame(maxWidth: .infinity)
        .background(Theme.page.ignoresSafeArea())
        .sheet(item: $opened) { album in
            AlbumDetail(album: album)
        }
        .alert("New album", isPresented: $isNamingAlbum) {
            TextField("Album name", text: $newAlbumTitle)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                let title = newAlbumTitle
                Task { await model.createAlbum(titled: title) }
            }
        }
    }

    private func nameNewAlbum() {
        newAlbumTitle = ""
        isNamingAlbum = true
    }
}

private struct AlbumDetail: View {
    let album: Album
    @Environment(\.dismiss) private var dismiss
    @State private var photos = PHFetchResult<PHAsset>()

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(
                title: album.title,
                subtitle: photos.count == 1 ? "1 item" : "\(photos.count.formatted()) items",
                onClose: { dismiss() })
            if photos.count == 0 {
                Text("This album is empty. Add photos to it from the Organize tab.")
                    .font(.footnote)
                    .foregroundColor(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                BrowsableGrid(photos: photos)
            }
        }
        .background(Theme.page.ignoresSafeArea())
        .onAppear { photos = PhotoStore.photos(inAlbum: album.id) }
    }
}
