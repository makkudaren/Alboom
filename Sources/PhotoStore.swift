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
    static let deleteTitle = "Delete"

    var isDeleteAlbum: Bool {
        title.caseInsensitiveCompare(Self.deleteTitle) == .orderedSame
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
        albums.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }

        var items: [PHAsset] = []
        var groups = PhotoGroups(now: Date())
        allItems().enumerateObjects { asset, _, _ in
            items.append(asset)
            groups.add(
                date: asset.creationDate,
                isSorted: memberships[asset.localIdentifier] != nil)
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

    /// Where an item is in an album, or nil if it isn't in it.
    static func index(of photoID: String, inAlbum albumID: String) -> Int? {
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
