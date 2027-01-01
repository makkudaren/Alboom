import AVFoundation
import Photos

struct Album: Identifiable, Equatable {
    let id: String
    var title: String
    var count: Int
    var cover: PHAsset?
    /// False for albums synced from a computer, which apps can't change.
    var isEditable = true

    /// Photos the user wants gone are collected in an ordinary album with this
    /// name. Deleting them is left to the user, in the Photos app.
    static let deleteTitle = "[DELETE]"
    /// What it was called before.
    static let oldDeleteTitles = ["[ TO DELETE ]", "Delete"]

    var isDeleteAlbum: Bool { Self.isDeleteTitle(title) }

    static func isDeleteTitle(_ title: String) -> Bool {
        isSameTitle(title, deleteTitle)
    }

    /// Ignores spaces and capitals, so "[ delete ]" is the same as "[DELETE]".
    static func isSameTitle(_ one: String, _ other: String) -> Bool {
        func plain(_ text: String) -> String { text.filter { !$0.isWhitespace }.lowercased() }
        return plain(one) == plain(other)
    }
}

enum PhotoStoreError: LocalizedError {
    case albumMissing
    case photoMissing
    case notSaved

    var errorDescription: String? {
        switch self {
        case .albumMissing: return "That album no longer exists or can't be changed."
        case .photoMissing: return "That item is no longer in your library."
        case .notSaved: return "Photos didn't save that change. Your photos and videos are not affected. Try again."
        }
    }
}

/// All reads and writes to the photo library.
///
/// Kept off the main actor because Photos runs change blocks on its own queue.
/// The only changes made are album membership, album names, new albums and favorites. Photos
/// and videos are never deleted or edited: `remove` only takes them out of an
/// album. Each change is read back, so a failed one is never shown as done.
enum PhotoStore {
    struct Snapshot {
        /// Every photo and video, newest first.
        let items: [PHAsset]
        /// The albums each item is in, by identifier. Unsorted items have no entry.
        let memberships: [String: Set<String>]
        let albums: [Album]
        let groups: PhotoGroups
    }

    static func load() async -> Snapshot {
        await Task.detached(priority: .userInitiated) { makeSnapshot() }.value
    }

    private static func makeSnapshot() -> Snapshot {
        var memberships: [String: Set<String>] = [:]
        var albums: [Album] = []

        let collections = PHAssetCollection.fetchAssetCollections(
            with: .album, subtype: .any, options: nil)
        collections.enumerateObjects { collection, _, _ in
            // Being in a shared album doesn't mean the photo has been filed.
            guard collection.assetCollectionSubtype != .albumCloudShared else { return }

            let albumID = collection.localIdentifier
            let assets = PHAsset.fetchAssets(in: collection, options: nil)
            assets.enumerateObjects { asset, _, _ in
                memberships[asset.localIdentifier, default: []].insert(albumID)
            }
            albums.append(Album(
                id: albumID,
                title: collection.localizedTitle ?? "Untitled",
                count: assets.count,
                cover: assets.lastObject,
                isEditable: collection.canPerform(.addContent)))
        }

        var items: [PHAsset] = []
        var groups = PhotoGroups(now: Date())
        let deleteID = albums.first { $0.isEditable && $0.isDeleteAlbum }?.id
        allItems().enumerateObjects { asset, _, _ in
            items.append(asset)
            let albumIDs = memberships[asset.localIdentifier]
            groups.add(
                asset,
                isSorted: albumIDs != nil,
                isDeleted: deleteID.map { albumIDs?.contains($0) == true } ?? false)
        }
        return Snapshot(items: items, memberships: memberships, albums: albums, groups: groups)
    }

    private static let isPhotoOrVideo = NSPredicate(
        format: "mediaType == %d || mediaType == %d",
        PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)

    /// Every photo and video, newest first.
    static func allItems() -> PHFetchResult<PHAsset> {
        PHAsset.fetchAssets(with: newestFirst(matching: isPhotoOrVideo))
    }

    static func videos() -> PHFetchResult<PHAsset> {
        PHAsset.fetchAssets(with: .video, options: newestFirst())
    }

    static func favorites() -> PHFetchResult<PHAsset> {
        let isFavorite = NSPredicate(format: "favorite == YES")
        return PHAsset.fetchAssets(with: newestFirst(matching: NSCompoundPredicate(
            andPredicateWithSubpredicates: [isPhotoOrVideo, isFavorite])))
    }

    /// Everything in an album, in the album's own order unless sorted by date.
    static func items(
        inAlbum id: String, sortedByDate: Bool = false
    ) -> PHFetchResult<PHAsset> {
        guard let collection = PHAssetCollection.fetchAssetCollections(
            withLocalIdentifiers: [id], options: nil).firstObject
        else { return PHFetchResult<PHAsset>() }
        return PHAsset.fetchAssets(in: collection, options: sortedByDate ? newestFirst() : nil)
    }

    /// Everything in an album, starting with what was added last. Photos adds to the end
    /// of an album.
    static func newestAdded(inAlbum id: String) -> PhotoList {
        PhotoList(items(inAlbum: id), reversed: true)
    }

    private static func newestFirst(matching predicate: NSPredicate? = nil) -> PHFetchOptions {
        let options = PHFetchOptions()
        options.predicate = predicate
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        return options
    }

    /// Opens a video for playing. Returns nil if it can't be loaded.
    static func playerItem(for asset: PHAsset) async -> AVPlayerItem? {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { item, _ in
                continuation.resume(returning: item)
            }
        }
    }

    /// Adds an item at the end of an album, or at `index` to put it back where it
    /// was. Returns false if the item was already in the album.
    static func add(
        photoID: String, toAlbum albumID: String, at index: Int? = nil
    ) async throws -> Bool {
        let asset = try findPhoto(photoID)
        let collection = try findAlbum(albumID)
        if isItem(asset, inAlbum: albumID) { return false }
        let contents = PHAsset.fetchAssets(in: collection, options: nil)
        try await PHPhotoLibrary.shared().performChanges {
            if let index, index < contents.count {
                PHAssetCollectionChangeRequest(for: collection, assets: contents)?
                    .insertAssets([asset] as NSArray, at: IndexSet(integer: index))
            } else {
                PHAssetCollectionChangeRequest(for: collection)?.addAssets([asset] as NSArray)
            }
        }
        guard isItem(asset, inAlbum: albumID) else { throw PhotoStoreError.notSaved }
        return true
    }

    /// Adds items at the end of an album, in this order. Returns how many were added,
    /// without the ones that were in it already or are no longer in the library.
    static func add(photoIDs: [String], toAlbum albumID: String) async throws -> Int {
        let collection = try findAlbum(albumID)
        let missing = Set(photoIDs).subtracting(ids(inAlbum: albumID))
        var found: [String: PHAsset] = [:]
        PHAsset.fetchAssets(withLocalIdentifiers: Array(missing), options: nil)
            .enumerateObjects { asset, _, _ in found[asset.localIdentifier] = asset }
        let assets = photoIDs.compactMap { found.removeValue(forKey: $0) }
        guard !assets.isEmpty else { return 0 }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest(for: collection)?.addAssets(assets as NSArray)
        }
        guard Set(assets.map(\.localIdentifier)).isSubset(of: ids(inAlbum: albumID)) else {
            throw PhotoStoreError.notSaved
        }
        return assets.count
    }

    // MARK: - Combining albums

    /// Looks up what has to move, without changing anything. Undo needs this too.
    static func planCombination(
        of albums: [Album], into target: Album
    ) async throws -> AlbumCombination {
        _ = try findAlbum(target.id)
        var sources: [AlbumCombination.Source] = []
        var dates: [String: Date] = [:]
        for album in albums where album.id != target.id {
            guard try findAlbum(album.id).canPerform(.removeContent) else {
                throw PhotoStoreError.albumMissing
            }
            var photoIDs: [String] = []
            items(inAlbum: album.id).enumerateObjects { photo, _, _ in
                photoIDs.append(photo.localIdentifier)
                dates[photo.localIdentifier] = photo.creationDate ?? .distantPast
            }
            sources.append(AlbumCombination.Source(
                id: album.id, title: album.title, photoIDs: photoIDs))
        }
        for id in ids(inAlbum: target.id) { dates[id] = nil }
        // Oldest first, like photos that are added as they're taken.
        let added = dates.sorted { ($0.value, $0.key) < ($1.value, $1.key) }.map(\.key)
        return AlbumCombination(
            targetID: target.id, targetTitle: target.title, sources: sources, addedIDs: added)
    }

    /// Nothing leaves an album until all of it is in the combined one. If this stops
    /// halfway, photos are in both.
    static func combine(_ combination: AlbumCombination) async throws {
        _ = try await add(photoIDs: combination.addedIDs, toAlbum: combination.targetID)
        let combined = Set(ids(inAlbum: combination.targetID))
        guard combination.sources.allSatisfy({ combined.isSuperset(of: $0.photoIDs) }) else {
            throw PhotoStoreError.notSaved
        }
        for source in combination.sources where !source.photoIDs.isEmpty {
            try await remove(photoIDs: source.photoIDs, fromAlbum: source.id)
        }
    }

    /// Puts photos back in the albums they came from, and only then takes them out of
    /// the combined one. Also works if combining stopped halfway.
    static func undo(_ combination: AlbumCombination) async throws {
        var returned = Set<String>()
        for source in combination.sources {
            var id = source.id
            if (try? findAlbum(id)) == nil {
                // The empty album was deleted in Photos in the meantime.
                id = try await createAlbum(titled: source.title, photoID: nil)
            }
            _ = try await add(photoIDs: source.photoIDs, toAlbum: id)
            returned.formUnion(ids(inAlbum: id))
        }
        let leaving = combination.addedIDs.filter { returned.contains($0) }
        guard !leaving.isEmpty, (try? findAlbum(combination.targetID)) != nil else { return }
        try await remove(photoIDs: leaving, fromAlbum: combination.targetID)
    }

    /// Where an item is in an album, or nil if it isn't in it.
    static func index(of photoID: String, inAlbum albumID: String) async -> Int? {
        let contents = items(inAlbum: albumID)
        return (0..<contents.count).first {
            contents.object(at: $0).localIdentifier == photoID
        }
    }

    static func remove(photoIDs: [String], fromAlbum albumID: String) async throws {
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: photoIDs, options: nil)
        let collection = try findAlbum(albumID)
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest(for: collection)?.removeAssets(assets)
        }
        // Much faster than going through a large album.
        if assets.count <= 10 {
            for index in 0..<assets.count
            where isItem(assets.object(at: index), inAlbum: albumID) {
                throw PhotoStoreError.notSaved
            }
            return
        }
        let removedIDs = Set(photoIDs)
        let remaining = items(inAlbum: albumID)
        for index in 0..<remaining.count
        where removedIDs.contains(remaining.object(at: index).localIdentifier) {
            throw PhotoStoreError.notSaved
        }
    }

    static func setFavorite(_ isFavorite: Bool, photoID: String) async throws {
        let asset = try findPhoto(photoID)
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest(for: asset).isFavorite = isFavorite
        }
        guard try findPhoto(photoID).isFavorite == isFavorite else {
            throw PhotoStoreError.notSaved
        }
    }

    /// Creates an album, with a photo in it if given, and returns its identifier.
    static func createAlbum(titled title: String, photoID: String?) async throws -> String {
        let asset = try photoID.map(findPhoto)
        let created = CreatedAlbum()
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCollectionChangeRequest
                .creationRequestForAssetCollection(withTitle: title)
            if let asset {
                request.addAssets([asset] as NSArray)
            }
            created.id = request.placeholderForCreatedAssetCollection.localIdentifier
        }
        if let asset, !isItem(asset, inAlbum: created.id) {
            throw PhotoStoreError.notSaved
        }
        return created.id
    }

    /// Changes an album's name. What's in the album stays as it is.
    static func renameAlbum(_ id: String, to title: String) async throws {
        let collection = try findAlbum(id)
        guard collection.canPerform(.rename) else { throw PhotoStoreError.albumMissing }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest(for: collection)?.title = title
        }
        guard try findAlbum(id).localizedTitle == title else { throw PhotoStoreError.notSaved }
    }

    /// Gives a Delete album with an older name the new one. If there already is an
    /// album with the new name, moves everything into it instead and leaves the old
    /// one empty. Returns whether anything changed.
    static func replaceOldDeleteAlbums(in albums: [Album]) async throws -> Bool {
        var newID = albums.first { $0.isEditable && $0.isDeleteAlbum }?.id
        var isChanged = false
        for title in Album.oldDeleteTitles {
            for old in albums where old.isEditable && Album.isSameTitle(old.title, title) {
                if let id = newID {
                    let hasMoved = try await moveItems(from: old.id, to: id)
                    isChanged = isChanged || hasMoved
                } else {
                    try await renameAlbum(old.id, to: Album.deleteTitle)
                    newID = old.id
                    isChanged = true
                }
            }
        }
        return isChanged
    }

    /// Returns false if there was nothing to move.
    private static func moveItems(from oldID: String, to newID: String) async throws -> Bool {
        let moving = ids(inAlbum: oldID)
        guard !moving.isEmpty else { return false }
        let collection = try findAlbum(newID)
        let missing = Array(Set(moving).subtracting(ids(inAlbum: newID)))
        if !missing.isEmpty {
            let assets = PHAsset.fetchAssets(withLocalIdentifiers: missing, options: nil)
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCollectionChangeRequest(for: collection)?.addAssets(assets)
            }
        }
        // Nothing leaves the old album until all of it is in the new one.
        guard Set(moving).isSubset(of: ids(inAlbum: newID)) else {
            throw PhotoStoreError.notSaved
        }
        try await remove(photoIDs: moving, fromAlbum: oldID)
        return true
    }

    private static func ids(inAlbum id: String) -> [String] {
        let contents = items(inAlbum: id)
        return (0..<contents.count).map { contents.object(at: $0).localIdentifier }
    }

    /// Carries the new identifier out of the change block, which finishes
    /// before `performChanges` returns.
    private final class CreatedAlbum: @unchecked Sendable {
        var id = ""
    }

    private static func isItem(_ asset: PHAsset, inAlbum id: String) -> Bool {
        let albums = PHAssetCollection.fetchAssetCollectionsContaining(
            asset, with: .album, options: nil)
        return (0..<albums.count).contains { albums.object(at: $0).localIdentifier == id }
    }

    private static func findPhoto(_ id: String) throws -> PHAsset {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
        else { throw PhotoStoreError.photoMissing }
        return asset
    }

    private static func findAlbum(_ id: String) throws -> PHAssetCollection {
        guard let collection = PHAssetCollection.fetchAssetCollections(
            withLocalIdentifiers: [id], options: nil).firstObject,
            collection.canPerform(.addContent)
        else { throw PhotoStoreError.albumMissing }
        return collection
    }
}
