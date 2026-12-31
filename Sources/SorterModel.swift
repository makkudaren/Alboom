import Photos
import SwiftUI

@MainActor
final class SorterModel: ObservableObject {
    enum Phase: Equatable {
        case loading
        case needsPermission
        case noAccess(isLimited: Bool)
        case ready
    }

    enum Tab: String {
        case home, organize, photos, albums
    }

    private enum Step {
        case filed(PHAsset, albumID: String, position: Int)
        case favorited(PHAsset, wasFavorite: Bool)
    }

    @Published var tab = Tab.home
    @Published private(set) var phase: Phase = .loading

    /// The batch being sorted: the unsorted photos of the open group.
    @Published private(set) var queue: [PHAsset] = []
    /// Where the user is in the batch. Equal to `queue.count` at the end.
    @Published private(set) var position = 0

    @Published private(set) var groups = PhotoGroups()
    @Published private(set) var goal = DailyGoal()
    /// True while the library is being read or changed. Other changes wait.
    @Published private(set) var isWorking = false
    /// Goes up with every load, so grids know to fetch again.
    @Published private(set) var loadCount = 0

    @Published private var allAlbums: [Album] = []
    @Published private var openGroupID = PhotoGroup.everythingID
    @Published private var history: [Step] = []
    /// PHAsset values don't change after a fetch, so newer favorites are kept here.
    @Published private var favoriteChanges: [String: Bool] = [:]

    /// Every unsorted photo as of the last load, newest first.
    private var unsorted: [PHAsset] = []
    /// Photos filed since the last load. Tracked separately so that filing
    /// doesn't have to search the whole library.
    private var filedIDs = Set<String>()

    @Published var isShowingError = false
    private(set) var errorMessage = ""

    var group: PhotoGroup { groups.group(withID: openGroupID) ?? groups.everything }
    var current: PHAsset? { queue.indices.contains(position) ? queue[position] : nil }
    var canUndo: Bool { !history.isEmpty && !isWorking }

    var albums: [Album] { allAlbums.filter { !$0.isDeleteAlbum } }
    var deleteAlbum: Album? { allAlbums.first { $0.isDeleteAlbum } }
    var deleteCount: Int { deleteAlbum?.count ?? 0 }

    init() {
        #if targetEnvironment(simulator)
        // Lets the build take a screenshot of each tab, e.g. "--tab=albums".
        for argument in ProcessInfo.processInfo.arguments where argument.hasPrefix("--tab=") {
            tab = Tab(rawValue: String(argument.dropFirst("--tab=".count))) ?? .home
        }
        #endif
    }

    // MARK: - Loading

    func requestAccess() async {
        _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        await reload()
    }

    func reload() async {
        guard !isWorking else { return }
        goal.startNewDayIfNeeded()

        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .notDetermined:
            phase = .needsPermission
        case .authorized:
            isWorking = true
            defer { isWorking = false }
            let snapshot = await PhotoStore.load()
            unsorted = snapshot.unsorted
            filedIDs.removeAll()
            favoriteChanges.removeAll()
            allAlbums = snapshot.albums
            groups = snapshot.groups
            rebuildQueue()
            loadCount += 1
            phase = .ready
        case .limited:
            phase = .noAccess(isLimited: true)
        default:
            phase = .noAccess(isLimited: false)
        }
    }

    // MARK: - Moving through the batch

    func open(_ group: PhotoGroup) {
        guard !isWorking else { return }
        openGroupID = group.id
        history.removeAll()
        position = 0
        queue = []
        rebuildQueue()
        tab = .organize
    }

    func move(to newPosition: Int) {
        position = min(max(0, newPosition), queue.count)
    }

    func setDailyGoal(_ target: Int) {
        goal.setTarget(target)
    }

    // MARK: - Changing photos

    func file(into album: Album) async {
        guard let photo = current else { return }
        await perform {
            let isNew = try await PhotoStore.add(
                photoID: photo.localIdentifier, toAlbum: album.id)
            self.finish(photo, albumID: album.id, isNew: isNew)
        }
    }

    func fileIntoAlbum(titled rawTitle: String) async {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let photo = current else { return }

        if let existing = album(titled: title) {
            await file(into: existing)
            return
        }
        await perform {
            let id = try await PhotoStore.createAlbum(
                titled: title, photoID: photo.localIdentifier)
            self.insertAlbum(id: id, title: title)
            self.finish(photo, albumID: id, isNew: true)
        }
    }

    /// Puts the current photo in the Delete album. Nothing is deleted.
    func moveToDeleteAlbum() async {
        await fileIntoAlbum(titled: Album.deleteTitle)
    }

    func putBack(photoIDs: Set<String>) async {
        guard let album = deleteAlbum, !photoIDs.isEmpty else { return }
        await perform {
            try await PhotoStore.remove(photoIDs: Array(photoIDs), fromAlbum: album.id)
        }
        history.removeAll()
        await reload()
    }

    func createAlbum(titled rawTitle: String) async {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, album(titled: title) == nil else { return }
        await perform {
            let id = try await PhotoStore.createAlbum(titled: title, photoID: nil)
            self.insertAlbum(id: id, title: title)
        }
    }

    func isFavorite(_ photo: PHAsset) -> Bool {
        favoriteChanges[photo.localIdentifier] ?? photo.isFavorite
    }

    func toggleFavorite() async {
        guard let photo = current else { return }
        let wasFavorite = isFavorite(photo)
        await perform {
            try await PhotoStore.setFavorite(!wasFavorite, photoID: photo.localIdentifier)
            self.favoriteChanges[photo.localIdentifier] = !wasFavorite
            self.history.append(.favorited(photo, wasFavorite: wasFavorite))
        }
    }

    func undo() async {
        guard let step = history.last else { return }
        switch step {
        case .favorited(let photo, let wasFavorite):
            await perform {
                try await PhotoStore.setFavorite(wasFavorite, photoID: photo.localIdentifier)
                self.favoriteChanges[photo.localIdentifier] = wasFavorite
                self.history.removeLast()
                self.show(photo, near: self.position)
            }
        case .filed(let photo, let albumID, let oldPosition):
            await perform {
                try await PhotoStore.remove(photoIDs: [photo.localIdentifier], fromAlbum: albumID)
                self.history.removeLast()
                self.filedIDs.remove(photo.localIdentifier)
                self.updateAlbum(albumID, countBy: -1)
                self.groups.changeSorted(date: photo.creationDate, by: -1)
                self.goal.change(by: -1)
                self.show(photo, near: oldPosition)
            }
        }
    }

    // MARK: - Helpers

    private func perform(_ change: () async throws -> Void) async {
        guard !isWorking else { return }
        isWorking = true
        var failed = false
        do {
            try await change()
        } catch {
            failed = true
            errorMessage = error.localizedDescription
            isShowingError = true
        }
        isWorking = false

        // The photo or album may be gone, so what's on screen is out of date.
        if failed {
            history.removeAll()
            await reload()
        }
    }

    /// `isNew` is false if the photo turned out to be in the album already. Undo
    /// isn't offered then, because it would take out something the user put there.
    private func finish(_ photo: PHAsset, albumID: String, isNew: Bool) {
        filedIDs.insert(photo.localIdentifier)
        updateAlbum(albumID, countBy: isNew ? 1 : 0)
        groups.changeSorted(date: photo.creationDate, by: 1)
        goal.change(by: 1)

        // The user may have swiped on while the change was being saved.
        guard let index = queue.firstIndex(of: photo) else { return }
        queue.remove(at: index)
        if index < position { position -= 1 }
        if isNew {
            history.append(.filed(photo, albumID: albumID, position: index))
        }
    }

    /// Makes a photo the current one, adding it back to the batch if needed.
    private func show(_ photo: PHAsset, near index: Int) {
        if let existing = queue.firstIndex(of: photo) {
            position = existing
        } else {
            position = min(index, queue.count)
            queue.insert(photo, at: position)
        }
    }

    /// Refills the batch, staying on the same photo if it's still there.
    private func rebuildQueue() {
        let photo = current
        let group = self.group
        queue = unsorted.filter {
            group.contains($0.creationDate) && !filedIDs.contains($0.localIdentifier)
        }
        if let photo, let index = queue.firstIndex(of: photo) {
            position = index
        } else {
            position = min(position, queue.count)
        }
    }

    private func album(titled title: String) -> Album? {
        allAlbums.first { $0.title.localizedCaseInsensitiveCompare(title) == .orderedSame }
    }

    private func insertAlbum(id: String, title: String) {
        allAlbums.append(Album(id: id, title: title, count: 0, cover: nil))
        allAlbums.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private func updateAlbum(_ id: String, countBy amount: Int) {
        guard let index = allAlbums.firstIndex(where: { $0.id == id }) else { return }
        allAlbums[index].count += amount
        allAlbums[index].cover = PhotoStore.items(inAlbum: id).lastObject
    }
}
