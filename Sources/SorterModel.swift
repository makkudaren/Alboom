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
        case added(PHAsset, albumID: String, position: Int)
        case removed(PHAsset, albumID: String, index: Int?, position: Int)
        case favorited(PHAsset, wasFavorite: Bool)

        var photo: PHAsset {
            switch self {
            case .added(let photo, _, _), .removed(let photo, _, _, _), .favorited(let photo, _):
                return photo
            }
        }
    }

    /// A short message that goes away by itself.
    struct Notice: Equatable {
        let id = UUID()
        let text: String
    }

    @Published var tab = Tab.home
    @Published var notice: Notice?
    @Published private(set) var phase: Phase = .loading

    /// The batch being sorted: what's unsorted in the open group, or everything
    /// in it when `includeSorted` is on.
    @Published private(set) var queue: [PHAsset] = []
    /// Where the user is in the batch. Equal to `queue.count` at the end.
    @Published private(set) var position = 0

    @Published private(set) var includeSorted = false

    @Published private(set) var groups = PhotoGroups()
    /// True while the library is being read or changed. Other changes wait.
    @Published private(set) var isWorking = false
    /// Goes up with every load, so grids know to fetch again.
    @Published private(set) var loadCount = 0
    /// Goes up when a change that showed at once has been saved, so that an open
    /// album fetches what's in it again.
    @Published private(set) var savedCount = 0
    /// Goes up when a favorite has been saved, for the list of favorites.
    @Published private(set) var favoriteSaveCount = 0

    @Published private var allAlbums: [Album] = []
    @Published private var openGroupID = PhotoGroup.everythingID
    @Published private var history: [Step] = []
    /// PHAsset values don't change after a fetch, so newer favorites are kept here.
    @Published private var favoriteChanges: [String: Bool] = [:]

    /// The identifiers of the albums the user has put in order. Empty until then.
    private var albumOrder = UserDefaults.standard.stringArray(
        forKey: SorterModel.albumOrderKey) ?? []
    private static let albumOrderKey = "albumOrder"
    /// Set once Delete albums with an older name have been replaced. After that, an
    /// album with such a name is like any other.
    static let replacedDeleteAlbumsKey = "replacedDeleteAlbums"

    /// Every photo and video as of the last load, newest first.
    private var items: [PHAsset] = []
    /// The albums each item is in, kept up to date as items are filed.
    private var memberships: [String: Set<String>] = [:]

    @Published var isShowingError = false
    private(set) var errorMessage = ""

    var group: PhotoGroup { groups.group(withID: openGroupID) ?? groups.everything }
    var current: PHAsset? { queue.indices.contains(position) ? queue[position] : nil }
    var canUndo: Bool { !history.isEmpty && !isWorking }

    /// The albums to sort into. The Delete album has its own button.
    var albums: [Album] { allAlbums.filter { $0.isEditable && !$0.isDeleteAlbum } }
    var albumsWithDelete: [Album] { allAlbums.filter(\.isEditable) }
    var deleteAlbum: Album? { allAlbums.first { $0.isEditable && $0.isDeleteAlbum } }
    var deleteCount: Int { deleteAlbum?.count ?? 0 }

    var batchTitle: String {
        includeSorted && group.id == PhotoGroup.everythingID ? "Everything" : group.title
    }

    func isSorted(_ photo: PHAsset) -> Bool {
        memberships[photo.localIdentifier] != nil
    }

    func isMember(_ photo: PHAsset, of album: Album?) -> Bool {
        guard let album else { return false }
        return memberships[photo.localIdentifier]?.contains(album.id) == true
    }

    func isDeleted(_ photo: PHAsset) -> Bool {
        isMember(photo, of: deleteAlbum)
    }

    /// The identifiers of everything in the Delete album.
    var deletedIDs: Set<String> {
        guard let id = deleteAlbum?.id else { return [] }
        return Set(memberships.filter { $0.value.contains(id) }.keys)
    }

    /// Looks up what previews show. Finds the Delete album only once, because grids
    /// have many previews. `marksDeleted` is false inside the Delete album.
    func marker(marksDeleted: Bool = true) -> (PHAsset) -> PhotoMark {
        let deleteID = deleteAlbum?.id
        return { photo in
            guard let ids = self.memberships[photo.localIdentifier] else { return .plain }
            guard let deleteID, ids.contains(deleteID) else { return .inAlbum }
            if marksDeleted { return .deleted }
            return ids.count > 1 ? .inAlbum : .plain
        }
    }

    /// The albums an item is in, without the Delete album.
    func albums(of photo: PHAsset) -> [Album] {
        guard let ids = memberships[photo.localIdentifier] else { return [] }
        return allAlbums.filter { ids.contains($0.id) && !$0.isDeleteAlbum }
    }

    /// The names of the albums an item is in, or nil if it isn't in any.
    func albumNames(of photo: PHAsset) -> String? {
        guard let ids = memberships[photo.localIdentifier] else { return nil }
        return allAlbums.filter { ids.contains($0.id) }.map(\.title).joined(separator: ", ")
    }

    /// Everything in the open group, sorted or not.
    func itemsInGroup() -> [PHAsset] {
        let group = self.group
        return items.filter { group.contains($0.creationDate) }
    }

    init() {
        #if targetEnvironment(simulator)
        // Opens a tab when launched from the command line, e.g. "--tab=albums".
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

        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .notDetermined:
            phase = .needsPermission
        case .authorized:
            isWorking = true
            defer { isWorking = false }
            var snapshot = await PhotoStore.load()
            if await replaceOldDeleteAlbums(in: snapshot.albums) {
                snapshot = await PhotoStore.load()
            }
            items = snapshot.items
            memberships = snapshot.memberships
            // An open photo keeps its old values, so its own changes are kept up to
            // date instead of cleared.
            if !favoriteChanges.isEmpty {
                for item in items where favoriteChanges[item.localIdentifier] != nil {
                    favoriteChanges[item.localIdentifier] = item.isFavorite
                }
            }
            allAlbums = snapshot.albums
            sortAlbums()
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

    /// Only does something the first time. Returns whether to load again.
    private func replaceOldDeleteAlbums(in albums: [Album]) async -> Bool {
        guard !UserDefaults.standard.bool(forKey: Self.replacedDeleteAlbumsKey) else { return false }
        do {
            let changed = try await PhotoStore.replaceOldDeleteAlbums(in: albums)
            UserDefaults.standard.set(true, forKey: Self.replacedDeleteAlbumsKey)
            return changed
        } catch {
            // Nothing is lost. It's tried again at the next load.
            return true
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

    /// Shows a photo if it's in the batch.
    func jump(to photo: PHAsset) {
        if let index = queue.firstIndex(of: photo) { position = index }
    }

    func setIncludeSorted(_ isOn: Bool) {
        guard !isWorking else { return }
        let wasAtEnd = current == nil
        includeSorted = isOn
        rebuildQueue()
        if wasAtEnd { position = 0 }
    }

    // MARK: - Changing photos

    /// Adds the current item to an album. It stays in the albums it's already in.
    func add(to album: Album) async {
        guard let photo = current else { return }
        guard !isMember(photo, of: album) else {
            notice = Notice(text: "Already in \(album.title)")
            return
        }
        await perform {
            let isNew = try await PhotoStore.add(
                photoID: photo.localIdentifier, toAlbum: album.id)
            self.finishAdding(photo, albumID: album.id, isNew: isNew)
        }
    }

    /// Takes the current item out of one album. The item itself isn't touched. Shows at
    /// once, and `perform` loads the library again if it couldn't be saved.
    func remove(from album: Album) async {
        guard let photo = current, isMember(photo, of: album) else { return }
        let id = photo.localIdentifier
        let oldPosition = position
        await perform {
            self.setMembership(photo, albumID: album.id, isMember: false)
            self.updateAlbum(album.id, countBy: -1)
            let index = await PhotoStore.index(of: id, inAlbum: album.id)
            try await PhotoStore.remove(photoIDs: [id], fromAlbum: album.id)
            self.updateAlbum(album.id, countBy: 0)
            self.savedCount += 1
            self.history.append(.removed(
                photo, albumID: album.id, index: index, position: oldPosition))
            self.notice = Notice(text: "Removed from \(album.title)")
        }
    }

    func add(toAlbumTitled rawTitle: String) async {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let photo = current else { return }

        if let existing = album(titled: title) {
            await add(to: existing)
            return
        }
        await perform {
            let id = try await PhotoStore.createAlbum(
                titled: title, photoID: photo.localIdentifier)
            self.insertAlbum(id: id, title: title)
            self.finishAdding(photo, albumID: id, isNew: true)
        }
    }

    /// Puts the current item in the Delete album. Nothing is deleted. Returns
    /// false if nothing changed, so the item can slide back into place.
    @discardableResult
    func moveToDeleteAlbum() async -> Bool {
        guard let photo = current, !isMember(photo, of: deleteAlbum) else {
            notice = Notice(text: "Already in \(Album.deleteTitle)")
            return false
        }
        await add(toAlbumTitled: Album.deleteTitle)
        return isMember(photo, of: deleteAlbum)
    }

    // MARK: - Changing any photo

    // For an open photo, which doesn't have to be in the batch. These return what
    // went wrong, or nil. They aren't part of Undo, because the same button
    // reverses them.

    func setDeleted(_ isDeleted: Bool, _ photo: PHAsset) async -> String? {
        if let deleteAlbum { return await setMember(isDeleted, photo, of: deleteAlbum) }
        guard isDeleted else { return nil }
        return await add(photo, toAlbumTitled: Album.deleteTitle)
    }

    func setMember(_ isMember: Bool, _ photo: PHAsset, of album: Album) async -> String? {
        guard self.isMember(photo, of: album) != isMember else { return nil }
        let id = photo.localIdentifier
        return await change(photo) {
            var isChanged = true
            if isMember {
                isChanged = try await PhotoStore.add(photoID: id, toAlbum: album.id)
            } else {
                try await PhotoStore.remove(photoIDs: [id], fromAlbum: album.id)
            }
            self.setMembership(photo, albumID: album.id, isMember: isMember)
            self.updateAlbum(album.id, countBy: isChanged ? (isMember ? 1 : -1) : 0)
        }
    }

    /// Shows at once. `change` loads the library again if it couldn't be saved.
    func setFavorite(_ isFavorite: Bool, _ photo: PHAsset) async -> String? {
        guard self.isFavorite(photo) != isFavorite else { return nil }
        let id = photo.localIdentifier
        return await change(photo) {
            self.favoriteChanges[id] = isFavorite
            try await PhotoStore.setFavorite(isFavorite, photoID: id)
            self.favoriteSaveCount += 1
        }
    }

    /// Creates the album if there is none with that name.
    func add(_ photo: PHAsset, toAlbumTitled rawTitle: String) async -> String? {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return "An album needs a name." }
        if let existing = album(titled: title) {
            return await setMember(true, photo, of: existing)
        }
        return await change(photo) {
            let id = try await PhotoStore.createAlbum(
                titled: title, photoID: photo.localIdentifier)
            self.insertAlbum(id: id, title: title)
            self.setMembership(photo, albumID: id, isMember: true)
            self.updateAlbum(id, countBy: 1)
        }
    }

    private func change(_ photo: PHAsset, _ change: () async throws -> Void) async -> String? {
        guard !isWorking else { return "Another change is still being saved. Try again." }
        isWorking = true
        do {
            try await change()
        } catch {
            isWorking = false
            history.removeAll()
            await reload()
            return error.localizedDescription
        }
        isWorking = false
        // Undoing an older step for this photo would no longer be right.
        history.removeAll { $0.photo == photo }
        rebuildQueue()
        return nil
    }

    // MARK: - Albums

    func putBack(photoIDs: Set<String>) async {
        guard let album = deleteAlbum, !photoIDs.isEmpty else { return }
        // Shows at once instead of loading the whole library again, which takes
        // seconds if it's large. `perform` does that only if it couldn't be saved.
        await perform {
            self.history.removeAll()
            for photo in self.items
            where photoIDs.contains(photo.localIdentifier) && self.isMember(photo, of: album) {
                self.setMembership(photo, albumID: album.id, isMember: false)
            }
            self.updateAlbum(album.id, countBy: -photoIDs.count)
            self.rebuildQueue()
            try await PhotoStore.remove(photoIDs: Array(photoIDs), fromAlbum: album.id)
            self.updateAlbum(album.id, countBy: 0)
            self.savedCount += 1
        }
    }

    func createAlbum(titled rawTitle: String) async {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, album(titled: title) == nil else { return }
        await perform {
            let id = try await PhotoStore.createAlbum(titled: title, photoID: nil)
            self.insertAlbum(id: id, title: title)
        }
    }

    /// Shows the albums in this order everywhere in the app. It's only kept in the
    /// app, so the order in Photos stays as it is.
    func setAlbumOrder(_ newOrder: [String]) {
        var ids = newOrder
        // The Organize screen leaves out the Delete album, so it keeps its place.
        if !ids.isEmpty, let deleteAlbum, !ids.contains(deleteAlbum.id),
           let index = albumsWithDelete.firstIndex(of: deleteAlbum) {
            ids.insert(deleteAlbum.id, at: min(index, ids.count))
        }
        albumOrder = ids
        UserDefaults.standard.set(ids, forKey: Self.albumOrderKey)
        sortAlbums()
    }

    /// Returns what's wrong, or nil if the album was renamed.
    func rename(_ album: Album, to rawTitle: String) async -> String? {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty { return "An album needs a name." }
        if Album.isDeleteTitle(title) {
            return "The name \u{201C}\(Album.deleteTitle)\u{201D} is used for things you want to delete. Choose another one."
        }
        if let existing = self.album(titled: title), existing.id != album.id {
            return "There's already an album called \u{201C}\(existing.title)\u{201D}."
        }
        guard !isWorking else { return "Another change is still being saved. Try again." }

        isWorking = true
        defer { isWorking = false }
        do {
            try await PhotoStore.renameAlbum(album.id, to: title)
        } catch {
            return error.localizedDescription
        }
        if let index = allAlbums.firstIndex(where: { $0.id == album.id }) {
            allAlbums[index].title = title
            sortAlbums()
        }
        return nil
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
            self.favoriteSaveCount += 1
            self.history.append(.favorited(photo, wasFavorite: wasFavorite))
        }
    }

    func undo() async {
        guard let step = history.last else { return }
        await perform {
            switch step {
            case .favorited(let photo, let wasFavorite):
                try await PhotoStore.setFavorite(wasFavorite, photoID: photo.localIdentifier)
                self.favoriteChanges[photo.localIdentifier] = wasFavorite
                self.favoriteSaveCount += 1
                self.finishUndo(photo, near: self.position)

            case .added(let photo, let albumID, let oldPosition):
                try await PhotoStore.remove(photoIDs: [photo.localIdentifier], fromAlbum: albumID)
                self.setMembership(photo, albumID: albumID, isMember: false)
                self.updateAlbum(albumID, countBy: -1)
                self.finishUndo(photo, near: oldPosition)

            case .removed(let photo, let albumID, let index, let oldPosition):
                let isNew = try await PhotoStore.add(
                    photoID: photo.localIdentifier, toAlbum: albumID, at: index)
                self.setMembership(photo, albumID: albumID, isMember: true)
                self.updateAlbum(albumID, countBy: isNew ? 1 : 0)
                self.finishUndo(photo, near: oldPosition)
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

    /// `isNew` is false if the item turned out to be in the album already. Undo
    /// isn't offered then, because it would take out something the user put there.
    private func finishAdding(_ photo: PHAsset, albumID: String, isNew: Bool) {
        setMembership(photo, albumID: albumID, isMember: true)
        updateAlbum(albumID, countBy: isNew ? 1 : 0)

        // The user may have swiped on while the change was being saved.
        guard let index = queue.firstIndex(of: photo) else { return }
        if includeSorted {
            if index == position { position += 1 }
        } else {
            queue.remove(at: index)
            if index < position { position -= 1 }
        }
        if isNew {
            history.append(.added(photo, albumID: albumID, position: index))
        }
    }

    /// Records that an item was added to or taken out of an album. Progress only
    /// moves when an item gets its first album or loses its last one.
    private func setMembership(_ photo: PHAsset, albumID: String, isMember: Bool) {
        let id = photo.localIdentifier
        let wasSorted = isSorted(photo)
        var albumIDs = memberships[id] ?? []
        if isMember { albumIDs.insert(albumID) } else { albumIDs.remove(albumID) }
        memberships[id] = albumIDs.isEmpty ? nil : albumIDs

        let isNowSorted = isSorted(photo)
        if isNowSorted != wasSorted {
            groups.changeSorted(date: photo.creationDate, by: isNowSorted ? 1 : -1)
        }
    }

    /// Makes the photo the current one again, adding it back to the batch if needed.
    private func finishUndo(_ photo: PHAsset, near index: Int) {
        history.removeLast()
        withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .easeOut(duration: 0.25)) {
            if !includeSorted && isSorted(photo) {
                // It's back in an album, so it isn't part of an unsorted batch.
                rebuildQueue()
            } else if let existing = queue.firstIndex(of: photo) {
                position = existing
            } else {
                position = min(index, queue.count)
                queue.insert(photo, at: position)
            }
        }
    }

    /// Refills the batch, staying on the same photo if it's still there and
    /// otherwise going to the next one after it.
    private func rebuildQueue() {
        let photo = current
        let group = self.group
        queue = items.filter {
            group.contains($0.creationDate) && (includeSorted || !isSorted($0))
        }
        if let photo {
            let date = photo.creationDate ?? .distantPast
            position = queue.firstIndex(of: photo)
                ?? queue.firstIndex { ($0.creationDate ?? .distantPast) <= date }
                ?? queue.count
        } else {
            position = min(position, queue.count)
        }
    }

    private func album(titled title: String) -> Album? {
        if Album.isDeleteTitle(title) { return deleteAlbum }
        return allAlbums.first {
            $0.isEditable && $0.title.localizedCaseInsensitiveCompare(title) == .orderedSame
        }
    }

    private func insertAlbum(id: String, title: String) {
        allAlbums.append(Album(id: id, title: title, count: 0, cover: nil))
        sortAlbums()
    }

    /// The user's own order first, then the other albums by name.
    private func sortAlbums() {
        let places = Dictionary(
            albumOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        allAlbums.sort { one, other in
            let place = places[one.id] ?? Int.max
            let otherPlace = places[other.id] ?? Int.max
            if place != otherPlace { return place < otherPlace }
            return one.title.localizedStandardCompare(other.title) == .orderedAscending
        }
    }

    private func updateAlbum(_ id: String, countBy amount: Int) {
        guard let index = allAlbums.firstIndex(where: { $0.id == id }) else { return }
        allAlbums[index].count = max(0, allAlbums[index].count + amount)
        allAlbums[index].cover = PhotoStore.items(inAlbum: id).lastObject
    }
}
