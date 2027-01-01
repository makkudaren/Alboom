import Photos
import SwiftUI

/// Switches every timeline between days and one unbroken grid. Shows the layout
/// it switches to.
private struct LayoutButton: View {
    @AppStorage(PhotoLayout.storageKey) private var layout = PhotoLayout.days

    var body: some View {
        Button {
            layout = layout == .days ? .grid : .days
        } label: {
            Image(systemName: layout == .days ? "square.grid.2x2" : "calendar")
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(layout == .days ? "Show as a grid" : "Separate by date")
    }
}

/// Shows or hides what's in the Delete album, in every timeline.
private struct ShowDeletedToggle: View {
    @AppStorage(PhotoList.showsDeletedKey) private var showsDeleted = true

    var body: some View {
        Toggle(isOn: $showsDeleted) {
            Label("Show deleted items", systemImage: "trash")
        }
    }
}

/// The three dots that open a menu.
private struct MoreMenu<Items: View>: View {
    @ViewBuilder let items: () -> Items

    var body: some View {
        Menu(content: items) {
            Image(systemName: "ellipsis.circle")
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("More")
    }
}

/// The Photos tab: the whole library, only videos or only favorites.
struct LibraryView: View {
    private enum Filter: String, CaseIterable {
        case timeline = "Timeline"
        case videos = "Videos"
        case favorites = "Favorites"
    }

    private struct Contents {
        let filter: Filter
        let timeline: PhotoTimeline

        init(_ filter: Filter, hiding hiddenIDs: Set<String>) {
            self.filter = filter
            let result: PHFetchResult<PHAsset>
            switch filter {
            case .timeline: result = PhotoStore.allItems()
            case .videos: result = PhotoStore.videos()
            case .favorites: result = PhotoStore.favorites()
            }
            timeline = PhotoTimeline(PhotoList(result, hiding: hiddenIDs))
        }
    }

    @ObservedObject var model: SorterModel
    @AppStorage(PhotoList.showsDeletedKey) private var showsDeleted = true
    @State private var filter = Filter.timeline
    /// What's on screen. Nil until the first load is done.
    @State private var contents: Contents?

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "Photos", subtitle: subtitle, actions: {
                HStack(spacing: 0) {
                    LayoutButton()
                    MoreMenu { ShowDeletedToggle() }
                }
            })
            Picker("Show", selection: $filter) {
                ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .padding(12)

            // Layered, so one grid can fade into the other.
            ZStack {
                if let contents, contents.timeline.photos.count > 0 {
                    BrowsableTimeline(model: model, timeline: contents.timeline)
                        .id(contents.filter)
                        .transition(.opacity)
                } else if contents != nil {
                    Text(emptyText)
                        .font(.footnote)
                        .foregroundColor(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                        .padding(16)
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.page.ignoresSafeArea())
        .task(id: loadID) { await load() }
    }

    /// Loads again when the filter or the library changes. Deleting something only
    /// matters here when it has to disappear.
    private var loadID: String {
        let deleted = showsDeleted ? "shown" : "\(model.deleteCount) hidden"
        let favorites = filter == .favorites ? model.favoriteSaveCount : 0
        return "\(filter.rawValue) \(model.loadCount) \(favorites) \(deleted)"
    }

    private var subtitle: String {
        guard let count = contents?.timeline.photos.count else { return "Loading" }
        return count == 1 ? "1 item" : "\(count.formatted()) items"
    }

    /// Splitting a large library into days takes a moment, so it's done in the
    /// background while the previous grid stays on screen.
    private func load() async {
        let filter = self.filter
        let hiddenIDs = showsDeleted ? [] : model.deletedIDs
        let loaded = await Task.detached(priority: .userInitiated) {
            Contents(filter, hiding: hiddenIDs)
        }.value
        if Task.isCancelled { return }
        withAnimation(.easeOut(duration: 0.2)) { contents = loaded }
    }

    private var emptyText: String {
        if !showsDeleted && model.deleteCount > 0 {
            return "Nothing to show. Deleted items are hidden."
        }
        switch filter {
        case .timeline: return "Photos and videos you take or save will show up here."
        case .videos: return "Videos you take or save will show up here."
        case .favorites: return "Pull a photo or video down while sorting to make it a favorite."
        }
    }
}

/// The Albums tab: every album as a cover. An album opens as its own page.
struct AlbumsView: View {
    @ObservedObject var model: SorterModel
    /// The identifier of the open album, if any.
    @State private var path: [String] = []
    @State private var isNamingAlbum = false
    @State private var newAlbumTitle = ""

    var body: some View {
        NavigationStack(path: $path) {
            albumList
                .navigationTitle("Albums")
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: String.self) { id in
                    AlbumPage(model: model, albumID: id)
                }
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

    private var subtitle: String {
        let count = model.albumsWithDelete.count
        guard count > 1 else { return count == 1 ? "1 album" : "0 albums" }
        return "\(count.formatted()) albums \u{00B7} Hold and drag to reorder"
    }

    private var albumList: some View {
        VStack(spacing: 0) {
            ScreenHeader(
                title: "Albums",
                subtitle: subtitle)
            if model.albumsWithDelete.isEmpty {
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
                AlbumGrid(
                    albums: model.albumsWithDelete,
                    onTap: { path = [$0.id] },
                    onMove: { model.setAlbumOrder($0) })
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
    }

    private func nameNewAlbum() {
        newAlbumTitle = ""
        isNamingAlbum = true
    }
}

/// One album, shown like the Photos tab.
private struct AlbumPage: View {
    @ObservedObject var model: SorterModel
    let albumID: String
    @AppStorage(PhotoList.showsDeletedKey) private var showsDeleted = true
    /// Nil until the first load is done.
    @State private var timeline: PhotoTimeline?
    @State private var isRenaming = false
    @State private var newTitle = ""
    /// Why the last rename didn't work.
    @State private var problem: String?

    private var album: Album? {
        model.albumsWithDelete.first { $0.id == albumID }
    }

    private var title: String { album?.title ?? "Album" }

    private var subtitle: String {
        guard let count = timeline?.photos.count else { return "Loading" }
        return count == 1 ? "1 item" : "\(count.formatted()) items"
    }

    var body: some View {
        VStack(spacing: 0) {
            if let problem {
                Text(problem)
                    .font(.footnote)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Theme.danger.opacity(0.25))
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.page.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                    Text(subtitle)
                        .font(.caption)
                        .foregroundColor(Theme.secondaryText)
                        .monospacedDigit()
                }
                .lineLimit(1)
                .accessibilityElement(children: .combine)
            }
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if let timeline, timeline.photos.count > 0 { LayoutButton() }
                moreMenu
            }
        }
        .toolbarBackground(Theme.surface, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .task(id: loadID) { await load() }
        .alert("Rename album", isPresented: $isRenaming) {
            TextField("Album name", text: $newTitle)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { rename() }
        }
    }

    /// The Delete album itself always shows everything.
    private var hidesDeleted: Bool { !showsDeleted && album?.isDeleteAlbum != true }

    /// Loads again when something is added to the album or taken out.
    private var loadID: String {
        let deleted = hidesDeleted ? "\(model.deleteCount) hidden" : "shown"
        return "\(model.loadCount) \(model.savedCount) \(album?.count ?? 0) \(deleted)"
    }

    private var moreMenu: some View {
        MoreMenu {
            if album?.isDeleteAlbum != true { ShowDeletedToggle() }
            // iOS has no link to an album, so this says where to find it.
            Section("In Photos, look for \u{201C}\(title)\u{201D} under Albums") {
                Button {
                    PhotosApp.open()
                } label: {
                    Label("Open Photos", systemImage: "photo.on.rectangle")
                }
            }
            Button {
                problem = nil
                newTitle = title
                isRenaming = true
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            // The app finds the Delete album by its name.
            .disabled(album?.isDeleteAlbum ?? true)
        }
    }

    @ViewBuilder
    private var content: some View {
        if let timeline, timeline.photos.count > 0 {
            BrowsableTimeline(
                model: model, timeline: timeline,
                marksDeleted: album?.isDeleteAlbum != true)
        } else if timeline != nil {
            Text(hidesDeleted && (album?.count ?? 0) > 0
                ? "Nothing to show. Deleted items are hidden."
                : "This album is empty. Add to it from the Organize tab.")
                .font(.footnote)
                .foregroundColor(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .padding(16)
        } else {
            ProgressView()
        }
    }

    private func load() async {
        let id = albumID
        let hiddenIDs = hidesDeleted ? model.deletedIDs : []
        let loaded = await Task.detached(priority: .userInitiated) {
            PhotoTimeline(PhotoList(
                PhotoStore.items(inAlbum: id, sortedByDate: true), hiding: hiddenIDs))
        }.value
        if !Task.isCancelled { timeline = loaded }
    }

    private func rename() {
        guard let album else { return }
        let title = newTitle
        Task {
            problem = await model.rename(album, to: title)
            if let problem {
                UIAccessibility.post(notification: .announcement, argument: problem)
            }
        }
    }
}
