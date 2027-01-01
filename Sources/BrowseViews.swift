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

/// Stops selecting.
private struct CancelButton: View {
    let action: () -> Void

    var body: some View {
        Button("Cancel", action: action)
            .font(.subheadline.weight(.medium))
            .frame(minWidth: 44, minHeight: 44)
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

        func fetch() -> PHFetchResult<PHAsset> {
            switch self {
            case .timeline: return PhotoStore.allItems()
            case .videos: return PhotoStore.videos()
            case .favorites: return PhotoStore.favorites()
            }
        }
    }

    private struct Contents {
        let filter: Filter
        let version: String
        let hiddenIDs: Set<String>
        let timeline: PhotoTimeline
    }

    @ObservedObject var model: SorterModel
    @AppStorage(PhotoList.showsDeletedKey) private var showsDeleted = true
    @State private var filter = Filter.timeline
    @State private var selection: PhotoSelection?
    /// What's on screen. Nil until the first load is done.
    @State private var contents: Contents?
    @State private var cache = PhotoIndexCache()

    var body: some View {
        VStack(spacing: 0) {
            header
            Picker("Show", selection: $filter) {
                ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .disabled(selection != nil)
            .padding(12)

            // Layered, so one grid can fade into the other.
            ZStack {
                if let contents, contents.timeline.photos.count > 0 {
                    BrowsableTimeline(
                        model: model, timeline: contents.timeline, selection: $selection)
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

    private var header: some View {
        ScreenHeader(
            title: selection?.title ?? "Photos",
            subtitle: selection == nil ? subtitle : PhotoSelection.hint,
            actions: {
                if selection != nil {
                    HStack(spacing: 16) {
                        SelectAllButton(
                            photos: contents?.timeline.photos, selection: $selection)
                        CancelButton { selection = nil }
                    }
                } else {
                    HStack(spacing: 0) {
                        LayoutButton()
                        MoreMenu {
                            SelectButton(
                                selection: $selection,
                                isEnabled: (contents?.timeline.photos.count ?? 0) > 0)
                            ShowDeletedToggle()
                        }
                    }
                }
            })
    }

    /// Loads again when the filter or the library changes. Deleting something only
    /// matters here when it has to disappear.
    private var loadID: String {
        let deleted = showsDeleted ? "shown" : "\(model.deleteCount) hidden"
        return "\(filter.rawValue) \(version) \(deleted)"
    }

    /// Changes when the library has to be gone through again.
    private var version: String {
        "\(model.loadCount) \(filter == .favorites ? model.favoriteSaveCount : 0)"
    }

    private var subtitle: String {
        guard let count = contents?.timeline.photos.count else { return "Loading" }
        return count == 1 ? "1 item" : "\(count.formatted()) items"
    }

    /// Going through a large library takes a moment, so it's done in the background while
    /// the previous grid stays on screen. Hiding something afterwards is immediate.
    private func load() async {
        let filter = self.filter
        let version = self.version
        let index = await cache.index(of: filter.rawValue, version: version) { filter.fetch() }
        if Task.isCancelled { return }
        let hiddenIDs = showsDeleted ? [] : model.deletedIDs
        // Coming back to this tab shouldn't draw everything again.
        if let contents, contents.filter == filter, contents.version == version,
           contents.hiddenIDs == hiddenIDs { return }
        let loaded = Contents(
            filter: filter, version: version, hiddenIDs: hiddenIDs,
            timeline: index.timeline(hiding: hiddenIDs))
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
    /// The albums picked to combine. Nil while not selecting.
    @State private var selectedIDs: Set<String>?
    @State private var showsCombine = false

    private var selectedAlbums: [Album] {
        model.albums.filter { selectedIDs?.contains($0.id) == true }
    }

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
        .sheet(isPresented: $showsCombine) {
            CombineView(model: model, albums: selectedAlbums) { isDone in
                showsCombine = false
                if isDone { selectedIDs = nil }
            }
        }
    }

    private var title: String {
        guard let count = selectedIDs?.count else { return "Albums" }
        return count == 0 ? "Select albums" : "\(count.formatted()) selected"
    }

    private var subtitle: String {
        if selectedIDs != nil { return "Tap the albums to combine" }
        let count = model.albumsWithDelete.count
        guard count > 1 else { return count == 1 ? "1 album" : "0 albums" }
        return "\(count.formatted()) albums \u{00B7} Hold and drag to reorder"
    }

    private var albumList: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: title, subtitle: subtitle, actions: {
                if selectedIDs != nil {
                    CancelButton { selectedIDs = nil }
                } else if model.albums.count > 1 {
                    MoreMenu {
                        Button {
                            selectedIDs = []
                        } label: {
                            Label("Select", systemImage: "checkmark.circle")
                        }
                    }
                }
            })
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
                    // The Delete album can't be combined with others.
                    albums: selectedIDs == nil ? model.albumsWithDelete : model.albums,
                    checkedIDs: selectedIDs ?? [],
                    checkedText: "Selected",
                    onTap: tap,
                    onMove: { model.setAlbumOrder($0) })
                footer
            }
        }
        .frame(maxWidth: .infinity)
        .background(Theme.page.ignoresSafeArea())
    }

    @ViewBuilder
    private var footer: some View {
        if let count = selectedIDs?.count {
            Button {
                showsCombine = true
            } label: {
                Text(count < 2 ? "Combine" : "Combine \(count.formatted()) albums")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(count < 2 || model.isWorking)
            .opacity(count < 2 ? 0.45 : 1)
            .padding(16)
        } else {
            VStack(spacing: 12) {
                if let combination = model.combination {
                    CombinedCard(model: model, combination: combination)
                }
                Button {
                    nameNewAlbum()
                } label: {
                    Label("New album", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            .padding(16)
        }
    }

    private func tap(_ album: Album) {
        guard var ids = selectedIDs else {
            path = [album.id]
            return
        }
        if ids.remove(album.id) == nil { ids.insert(album.id) }
        selectedIDs = ids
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
    @State private var cache = PhotoIndexCache()
    @State private var selection: PhotoSelection?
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
        .navigationBarBackButtonHidden(selection != nil)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 2) {
                    Text(selection?.title ?? title)
                        .font(.subheadline.weight(.semibold))
                    Text(selection == nil ? subtitle : PhotoSelection.hint)
                        .font(.caption)
                        .foregroundColor(Theme.secondaryText)
                        .monospacedDigit()
                }
                .lineLimit(1)
                .accessibilityElement(children: .combine)
            }
            // In place of the back button.
            ToolbarItem(placement: .navigationBarLeading) {
                if selection != nil {
                    SelectAllButton(photos: timeline?.photos, selection: $selection)
                }
            }
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if selection != nil {
                    CancelButton { selection = nil }
                } else {
                    if let timeline, timeline.isByDate, timeline.photos.count > 0 { LayoutButton() }
                    moreMenu
                }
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
        return "\(version) \(deleted)"
    }

    /// Changes when the album has to be gone through again.
    private var version: String {
        "\(model.loadCount) \(model.albumVersions[albumID] ?? 0)"
    }

    private var moreMenu: some View {
        MoreMenu {
            SelectButton(
                selection: $selection, isEnabled: (timeline?.photos.count ?? 0) > 0)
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
                model: model, timeline: timeline, album: album, selection: $selection)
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
        if album?.isDeleteAlbum == true {
            // What was deleted last comes first there.
            timeline = PhotoTimeline(inOrder: PhotoStore.newestAdded(inAlbum: id))
            return
        }
        let index = await cache.index(of: id, version: version) {
            PhotoStore.items(inAlbum: id, sortedByDate: true)
        }
        if Task.isCancelled { return }
        timeline = index.timeline(hiding: hidesDeleted ? model.deletedIDs : [])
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
