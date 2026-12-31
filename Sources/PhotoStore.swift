import Photos

struct Album: Identifiable, Equatable {
    let id: String
    let title: String
    var count: Int
}

enum PhotoStoreError: LocalizedError {
    case albumMissing
    case photoMissing

    var errorDescription: String? {
        switch self {
        case .albumMissing: return "That album no longer exists or can't be changed."
        case .photoMissing: return "That photo is no longer in your library."
        }
    }
}

/// All reads and writes to the photo library.
///
/// Kept off the main actor because Photos runs change blocks on its own queue.
/// Nothing here deletes a photo: `remove` only takes it out of an album.
enum PhotoStore {
    struct Snapshot {
        let unsorted: [PHAsset]
        let albums: [Album]
        let groups: PhotoGroups
    }

    static func load() async -> Snapshot {
        await Task.detached(priority: .userInitiated) { makeSnapshot() }.value
    }

    private static func makeSnapshot() -> Snapshot {
        var sortedIDs = Set<String>()
        var albums: [Album] = []

        let collections = PHAssetCollection.fetchAssetCollections(
            with: .album, subtype: .any, options: nil)
        collections.enumerateObjects { collection, _, _ in
            // Being in a shared album doesn't mean the photo has been filed.
            guard collection.assetCollectionSubtype != .albumCloudShared else { return }

            let assets = PHAsset.fetchAssets(in: collection, options: nil)
            assets.enumerateObjects { asset, _, _ in
                sortedIDs.insert(asset.localIdentifier)
            }
            if collection.canPerform(.addContent) {
                albums.append(Album(
                    id: collection.localIdentifier,
                    title: collection.localizedTitle ?? "Untitled",
                    count: assets.count))
            }
        }
        albums.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }

        let newestFirst = PHFetchOptions()
        newestFirst.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        var unsorted: [PHAsset] = []
        var groups = PhotoGroups(now: Date())
        PHAsset.fetchAssets(with: .image, options: newestFirst).enumerateObjects { asset, _, _ in
            let isSorted = sortedIDs.contains(asset.localIdentifier)
            groups.add(date: asset.creationDate, isSorted: isSorted)
            if !isSorted {
                unsorted.append(asset)
            }
        }
        return Snapshot(unsorted: unsorted, albums: albums, groups: groups)
    }

    static func add(photoID: String, toAlbum albumID: String) async throws {
        let asset = try findPhoto(photoID)
        let collection = try findAlbum(albumID)
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest(for: collection)?.addAssets([asset] as NSArray)
        }
    }

    static func remove(photoID: String, fromAlbum albumID: String) async throws {
        let asset = try findPhoto(photoID)
        let collection = try findAlbum(albumID)
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest(for: collection)?.removeAssets([asset] as NSArray)
        }
    }

    /// Creates an album containing the photo and returns the album's identifier.
    static func createAlbum(titled title: String, photoID: String) async throws -> String {
        let asset = try findPhoto(photoID)
        let created = CreatedAlbum()
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCollectionChangeRequest
                .creationRequestForAssetCollection(withTitle: title)
            request.addAssets([asset] as NSArray)
            created.id = request.placeholderForCreatedAssetCollection.localIdentifier
        }
        return created.id
    }

    /// Carries the new identifier out of the change block, which finishes
    /// before `performChanges` returns.
    private final class CreatedAlbum: @unchecked Sendable {
        var id = ""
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
