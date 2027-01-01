import Photos
import UIKit

/// Shares a photo or video with the share sheet of iOS. That needs a file, so this
/// makes a copy outside the library. The library itself is only read.
enum PhotoShare {
    private static let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("Share", isDirectory: true)

    /// Copies the version that Photos shows, so with any edits, at full quality. A
    /// Live Photo is copied as a still photo. Progress goes from 0 to 1 and is only
    /// reported for something that has to come from iCloud.
    static func copy(
        of asset: PHAsset, onProgress: @escaping (Double) -> Void = { _ in }
    ) async throws -> URL {
        let isVideo = asset.mediaType == .video
        let originalType: PHAssetResourceType = isVideo ? .video : .photo
        let editedType: PHAssetResourceType = isVideo ? .fullSizeVideo : .fullSizePhoto
        let resources = PHAssetResource.assetResources(for: asset)
        let original = resources.first { $0.type == originalType }
        guard let shown = resources.first(where: { $0.type == editedType }) ?? original
        else { throw PhotoStoreError.photoMissing }

        // Earlier copies aren't needed anymore.
        removeCopies()
        let place = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        // An edited version has a name like "FullSizeRender", so use the original's.
        let name = URL(fileURLWithPath: (original ?? shown).originalFilename)
            .deletingPathExtension().lastPathComponent
        let ending = URL(fileURLWithPath: shown.originalFilename).pathExtension
        let file = place.appendingPathComponent(name).appendingPathExtension(ending)

        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        options.progressHandler = { progress in onProgress(progress) }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHAssetResourceManager.default().writeData(
                for: shown, toFile: file, options: options
            ) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
        // The details may have been closed in the meantime.
        try Task.checkCancellation()
        return file
    }

    /// Opens the share sheet over whatever is on screen.
    @MainActor
    static func present(_ file: URL) {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
        guard var top = windows.first(where: { $0.isKeyWindow })?.rootViewController
        else { return }
        while let next = top.presentedViewController { top = next }
        guard !top.isBeingDismissed else { return }

        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        // Saving would only put a duplicate in the library. Both of these also need a
        // permission that the app doesn't ask for.
        sheet.excludedActivityTypes = [.saveToCameraRoll, .assignToContact]
        sheet.completionWithItemsHandler = { activity, _, _, _ in
            // Without an activity it was closed. Otherwise, another app may still be
            // reading the file, so it stays until the next time.
            if activity == nil { removeCopies() }
        }
        top.present(sheet, animated: true)
    }

    /// Only removes the copies made here, in the app's own temporary folder.
    static func removeCopies() {
        try? FileManager.default.removeItem(at: folder)
    }
}
