import Photos
import SwiftUI

/// The Photos tab: the whole library, only videos or only favorites.
struct LibraryView: View {
    private enum Filter: String, CaseIterable {
        case timeline = "Timeline"
        case videos = "Videos"
        case favorites = "Favorites"
    }

    @ObservedObject var model: SorterModel
    @State private var filter = Filter.timeline
    @State private var photos = PHFetchResult<PHAsset>()

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(
                title: "Photos",
                subtitle: photos.count == 1 ? "1 item" : "\(photos.count.formatted()) items")
            Picker("Show", selection: $filter) {
                ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .padding(12)

            if photos.count == 0 {
                Text(emptyText)
                    .font(.footnote)
                    .foregroundColor(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                BrowsableGrid(photos: photos, albumNames: { model.albumNames(of: $0) })
                    .id(filter)
            }
        }
        .background(Theme.page.ignoresSafeArea())
        .onAppear { fetch() }
        .onChange(of: filter) { _ in fetch() }
        .onChange(of: model.loadCount) { _ in fetch() }
    }

    private func fetch() {
        switch filter {
        case .timeline: photos = PhotoStore.allItems()
        case .videos: photos = PhotoStore.videos()
        case .favorites: photos = PhotoStore.favorites()
        }
    }

    private var emptyText: String {
        switch filter {
        case .timeline: return "Photos and videos you take or save will show up here."
        case .videos: return "Videos you take or save will show up here."
        case .favorites: return "Pull a photo or video down while sorting to make it a favorite."
        }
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
            AlbumDetail(model: model, album: album)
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
    @ObservedObject var model: SorterModel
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
                Text("This album is empty. Add to it from the Organize tab.")
                    .font(.footnote)
                    .foregroundColor(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                BrowsableGrid(photos: photos, albumNames: { model.albumNames(of: $0) })
            }
        }
        .background(Theme.page.ignoresSafeArea())
        .onAppear { photos = PhotoStore.items(inAlbum: album.id) }
    }
}
