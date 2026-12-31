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
    @Published private(set) var groups = PhotoGroups()
    @Published private(set) var goal = DailyGoal()
    /// The group being sorted, or nil on the overview.
    @Published private(set) var openGroupID: String?
    /// True while the library is being read or changed. Other actions wait.
    @Published private(set) var isWorking = false
    @Published private var history: [Step] = []

    /// Every unsorted photo as of the last load, newest first.
    private var unsorted: [PHAsset] = []
    /// Photos filed since the last load. Tracked separately so that filing
    /// doesn't have to search a library of tens of thousands of photos.
    private var filedIDs = Set<String>()
    private var skippedIDs = Set<String>()

    @Published var isShowingError = false
    private(set) var errorMessage = ""

    var openGroup: PhotoGroup? { openGroupID.flatMap { groups.group(withID: $0) } }
    var current: PHAsset? { queue.first }
    var canUndo: Bool { !history.isEmpty && !isWorking }

    var lastStepText: String? {
        switch history.last {
        case .filed(_, let album): return "Added to \(album.title)"
        case .skipped: return "Skipped"
        case nil: return nil
        }
    }

    init() {
        #if targetEnvironment(simulator)
        // Lets the build take a screenshot of the sorting screen.
        if ProcessInfo.processInfo.arguments.contains("--open-all") {
            openGroupID = PhotoGroup.everythingID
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
            albums = snapshot.albums
            groups = snapshot.groups
            if openGroup == nil { openGroupID = nil }
            rebuildQueue()
            phase = .ready
        case .limited:
            phase = .noAccess(isLimited: true)
        default:
            phase = .noAccess(isLimited: false)
        }
    }

    // MARK: - Choosing photos

    func open(_ group: PhotoGroup) {
        guard !isWorking else { return }
        openGroupID = group.id
        history.removeAll()
        rebuildQueue()
    }

    func closeGroup() {
        guard !isWorking else { return }
        openGroupID = nil
        history.removeAll()
        queue.removeAll()
    }

    func setDailyGoal(_ target: Int) {
        goal.setTarget(target)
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
                self.filedIDs.remove(photo.localIdentifier)
                self.groups.changeSorted(date: photo.creationDate, by: -1)
                self.goal.change(by: -1)
                self.restore(photo)
            }
        }
    }

    func reviewSkipped() {
        guard !isWorking else { return }
        skippedIDs.removeAll()
        history.removeAll()
        rebuildQueue()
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
        if case .filed = step {
            filedIDs.insert(photo.localIdentifier)
            groups.changeSorted(date: photo.creationDate, by: 1)
            goal.change(by: 1)
        }
        queue.removeFirst()
        history.append(step)
    }

    private func restore(_ photo: PHAsset) {
        history.removeLast()
        queue.insert(photo, at: 0)
    }

    private func rebuildQueue() {
        guard let group = openGroup else {
            queue = []
            return
        }
        queue = unsorted.filter { photo in
            group.contains(photo.creationDate)
                && !filedIDs.contains(photo.localIdentifier)
                && !skippedIDs.contains(photo.localIdentifier)
        }
    }

    private func changeCount(of albumID: String, by amount: Int) {
        guard let index = albums.firstIndex(where: { $0.id == albumID }) else { return }
        albums[index].count += amount
    }
}
