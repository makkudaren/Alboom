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

    private enum Step {
        case filed(PHAsset, Album)
        case skipped(PHAsset)
    }

    @Published private(set) var phase: Phase = .loading
    @Published private(set) var queue: [PHAsset] = []
    @Published private(set) var albums: [Album] = []
    @Published private(set) var skippedIDs = Set<String>()
    /// True while the library is being read or changed. Other actions wait.
    @Published private(set) var isWorking = false
    @Published private var history: [Step] = []

    @Published var isShowingError = false
    private(set) var errorMessage = ""

    var current: PHAsset? { queue.first }
    var canUndo: Bool { !history.isEmpty && !isWorking }

    var lastStepText: String? {
        switch history.last {
        case .filed(_, let album): return "Added to \(album.title)"
        case .skipped: return "Skipped"
        case nil: return nil
        }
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
            let snapshot = await PhotoStore.load()
            queue = snapshot.unsorted.filter { !skippedIDs.contains($0.localIdentifier) }
            albums = snapshot.albums
            phase = .ready
        case .limited:
            phase = .noAccess(isLimited: true)
        default:
            phase = .noAccess(isLimited: false)
        }
    }

    // MARK: - Sorting

    func file(into album: Album) async {
        guard let photo = current else { return }
        await perform {
            try await PhotoStore.add(photoID: photo.localIdentifier, toAlbum: album.id)
            self.changeCount(of: album.id, by: 1)
            self.finish(photo, as: .filed(photo, album))
        }
    }

    func fileIntoNewAlbum(titled rawTitle: String) async {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let photo = current else { return }

        if let existing = albums.first(where: {
            $0.title.localizedCaseInsensitiveCompare(title) == .orderedSame
        }) {
            await file(into: existing)
            return
        }

        await perform {
            let id = try await PhotoStore.createAlbum(titled: title, photoID: photo.localIdentifier)
            let album = Album(id: id, title: title, count: 1)
            self.albums.append(album)
            self.albums.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            self.finish(photo, as: .filed(photo, album))
        }
    }

    func skip() {
        guard !isWorking, let photo = current else { return }
        skippedIDs.insert(photo.localIdentifier)
        finish(photo, as: .skipped(photo))
    }

    func undo() async {
        guard let step = history.last else { return }
        switch step {
        case .skipped(let photo):
            guard !isWorking else { return }
            skippedIDs.remove(photo.localIdentifier)
            restore(photo)
        case .filed(let photo, let album):
            await perform {
                try await PhotoStore.remove(photoID: photo.localIdentifier, fromAlbum: album.id)
                self.changeCount(of: album.id, by: -1)
                self.restore(photo)
            }
        }
    }

    func reviewSkipped() async {
        guard !isWorking else { return }
        skippedIDs.removeAll()
        history.removeAll()
        phase = .loading
        await reload()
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

    private func finish(_ photo: PHAsset, as step: Step) {
        queue.removeAll { $0.localIdentifier == photo.localIdentifier }
        history.append(step)
    }

    private func restore(_ photo: PHAsset) {
        history.removeLast()
        queue.removeAll { $0.localIdentifier == photo.localIdentifier }
        queue.insert(photo, at: 0)
    }

    private func changeCount(of albumID: String, by amount: Int) {
        guard let index = albums.firstIndex(where: { $0.id == albumID }) else { return }
        albums[index].count += amount
    }
}
