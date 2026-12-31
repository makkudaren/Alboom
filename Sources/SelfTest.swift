#if targetEnvironment(simulator)
import CryptoKit
import Photos

/// Sorts real items in the simulator's library, then checks that every
/// original file is still there and byte for byte the same. The build runs
/// this with "--self-test" and fails if it doesn't pass.
@MainActor
enum SelfTest {
    static var isRequested: Bool {
        ProcessInfo.processInfo.arguments.contains("--self-test")
    }

    private struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    static func run(_ model: SorterModel) async {
        Task.detached {
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            print("SELF-TEST FAILED: timed out")
            exit(1)
        }
        do {
            try await steps(model)
            print("SELF-TEST PASSED")
            exit(0)
        } catch {
            print("SELF-TEST FAILED: \(error)")
            exit(1)
        }
    }

    private static func steps(_ model: SorterModel) async throws {
        // Becoming active also triggers a load. Let that finish first.
        try await Task.sleep(nanoseconds: 2_000_000_000)
        await waitUntilIdle(model)
        try check(model.phase == .ready, "the library didn't load")

        let before = try await fingerprints()
        let videos = PhotoStore.videos().count
        print("Library: \(before.count) items, \(videos) videos")

        model.open(model.groups.everything)
        let total = model.queue.count
        try check(total >= 2, "not enough unsorted items to test with")

        // One of each kind, so videos go through the same steps as photos.
        let firstVideo = model.queue.firstIndex { $0.mediaType == .video }
        let firstPhoto = model.queue.firstIndex { $0.mediaType == .image }
        for index in [firstPhoto, firstVideo].compactMap({ $0 }) {
            try await sortAndUndo(model, at: index, total: total)
        }

        if let firstVideo {
            let item = await PhotoStore.playerItem(for: model.queue[firstVideo])
            try check(item != nil, "a video couldn't be opened")
        }

        let after = try await fingerprints()
        try check(after.count == before.count, "the number of items changed")
        try check(after == before, "an original file or its details changed")
        print("All \(after.count) items are unchanged")
    }

    private static func sortAndUndo(_ model: SorterModel, at index: Int, total: Int) async throws {
        model.move(to: index)
        guard let item = model.current else { throw Failure(description: "no current item") }
        let id = item.localIdentifier

        await model.fileIntoAlbum(titled: "Self test")
        try check(model.queue.count == total - 1, "filing didn't take the item out of the batch")
        try check(contents(of: "Self test", in: model) == [id], "the item isn't in the album")
        await model.undo()
        try check(model.current == item, "undo didn't bring the item back")
        try check(contents(of: "Self test", in: model).isEmpty, "undo left the item in the album")

        await model.moveToDeleteAlbum()
        try check(model.deleteCount == 1, "the item isn't in the Delete album")
        await model.putBack(photoIDs: [id])
        try check(model.deleteCount == 0, "putting back left the item in the Delete album")
        try check(model.queue.count == total, "putting back didn't return the item to the batch")

        model.move(to: index)
        let wasFavorite = item.isFavorite
        await model.toggleFavorite()
        try check(model.isFavorite(item) != wasFavorite, "the favorite didn't change")
        await model.undo()
        try check(model.isFavorite(item) == wasFavorite, "undo didn't restore the favorite")
        try check(!model.isShowingError, model.errorMessage)
    }

    private static func contents(of title: String, in model: SorterModel) -> [String] {
        guard let album = model.albums.first(where: { $0.title == title }) else { return [] }
        let items = PhotoStore.items(inAlbum: album.id)
        return (0..<items.count).map { items.object(at: $0).localIdentifier }
    }

    private static func waitUntilIdle(_ model: SorterModel) async {
        for _ in 0..<200 where model.phase != .ready || model.isWorking {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    private static func check(_ condition: Bool, _ message: String) throws {
        if !condition { throw Failure(description: message) }
    }

    // MARK: - Fingerprints

    /// The details and file hashes of every item, by identifier.
    private static func fingerprints() async throws -> [String: [String]] {
        let items = PhotoStore.allItems()
        var result: [String: [String]] = [:]
        for index in 0..<items.count {
            let item = items.object(at: index)
            var parts = [
                "\(item.pixelWidth)x\(item.pixelHeight)",
                "\(item.duration)",
                "\(item.creationDate?.timeIntervalSince1970 ?? 0)",
                "\(item.isFavorite)",
            ]
            for resource in PHAssetResource.assetResources(for: item) {
                let hash = try await sha256(of: resource)
                parts.append("\(resource.type.rawValue) \(resource.originalFilename) \(hash)")
            }
            result[item.localIdentifier] = parts.sorted()
        }
        return result
    }

    private final class Hasher: @unchecked Sendable {
        var sha = SHA256()
    }

    private nonisolated static func sha256(of resource: PHAssetResource) async throws -> String {
        let hasher = Hasher()
        return try await withCheckedThrowingContinuation { continuation in
            PHAssetResourceManager.default().requestData(for: resource, options: nil) { data in
                hasher.sha.update(data: data)
            } completionHandler: { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    let digest = hasher.sha.finalize()
                    continuation.resume(returning: digest.map { String(format: "%02x", $0) }.joined())
                }
            }
        }
    }
}
#endif
