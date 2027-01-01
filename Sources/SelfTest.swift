#if targetEnvironment(simulator)
import CryptoKit
import Photos
import UIKit

/// Sorts real items in the simulator's library, then checks that every
/// original file is still there and byte for byte the same. The safety check
/// workflow runs this with "--self-test" and fails if it doesn't pass.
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
            try? await Task.sleep(nanoseconds: 150_000_000_000)
            print("SELF-TEST FAILED: timed out")
            exit(1)
        }
        do {
            try await steps(model)
            print("SELF-TEST PASSED")
            exit(0)
        } catch {
            // Everything on one line, because the workflow shows only that line.
            let detail = model.errorMessage.isEmpty ? "" : " App error: \(model.errorMessage)"
            print("SELF-TEST FAILED: \(error).\(detail)")
            exit(1)
        }
    }

    private static func steps(_ model: SorterModel) async throws {
        // Becoming active also triggers a load. Let that finish first.
        try await Task.sleep(nanoseconds: 2_000_000_000)
        await waitUntilIdle(model)
        let access = PHPhotoLibrary.authorizationStatus(for: .readWrite).rawValue
        try check(
            model.phase == .ready,
            "the library didn't load, phase \(model.phase), photo access \(access)")

        let before = try await fingerprints()
        try check(!before.isEmpty, "the simulator's library is empty")
        let videos = PhotoStore.videos().count
        print("Library: \(before.count) items, \(videos) videos")

        model.open(model.groups.everything)
        let total = model.queue.count
        try check(total >= 2, "not enough unsorted items to test with")

        try await replaceOldDeleteAlbums(model, total: total)
        try checkHiding()
        try await shareCopies()
        try checkAlbumIcon()
        try await changeOpenPhoto(model, total: total)
        try await organizeFromPhoto(model, total: total)
        try await changeManyPhotos(model, total: total)
        try await combineAlbums(model, total: total)

        // One of each kind, so videos go through the same steps as photos.
        let firstVideo = model.queue.firstIndex { $0.mediaType == .video }
        let firstPhoto = model.queue.firstIndex { $0.mediaType == .image }
        for index in [firstPhoto, firstVideo].compactMap({ $0 }) {
            try await sortAndUndo(model, at: index, total: total)
        }

        try await sortAgain(model, total: total)
        try await reorderAlbums(model)

        if let firstVideo {
            let item = await PhotoStore.playerItem(for: model.queue[firstVideo])
            try check(item != nil, "a video couldn't be opened")
        }

        let after = try await fingerprints()
        try check(after.count == before.count, "the number of items changed")
        for (id, details) in before where after[id] != details {
            let changes = Set(details).symmetricDifference(after[id] ?? ["missing"]).sorted()
            throw Failure(description: "an item changed: \(changes.joined(separator: "; "))")
        }
        print("All \(after.count) items are unchanged")
    }

    /// Leaving out an item shifts the ones after it.
    private static func checkHiding() throws {
        let index = PhotoIndex(PhotoStore.allItems())
        let everything = index.timeline()
        let all = everything.photos
        let hidden = all.object(at: 0)
        let rest = index.timeline(hiding: [hidden.localIdentifier])
        let list = rest.photos
        try check(list.count == all.count - 1, "hiding an item left out the wrong number")
        try check(list.index(of: hidden) == nil, "a hidden item is still listed")
        try check(
            list.object(at: 0) == all.object(at: 1) && list.index(of: all.object(at: 1)) == 0,
            "hiding an item mixed up the others")
        // Every item has to be under its own day, and in one day only.
        for timeline in [everything, rest] {
            var next = 0
            for day in timeline.days {
                try check(day.range.lowerBound == next, "the days leave a gap")
                for position in day.range {
                    let date = timeline.photos.object(at: position).creationDate
                    try check(
                        day.id == date.map { Calendar.current.startOfDay(for: $0) } ?? .distantPast,
                        "an item is under the wrong day")
                }
                next = day.range.upperBound
            }
            try check(next == timeline.photos.count, "the days don't have every item")
        }
    }

    /// The icon's color depends on the corner it's in, and on nothing else.
    private static func checkAlbumIcon() throws {
        for (corner, rest) in [(UIColor.white, UIColor.black), (.black, .white)] {
            let size = CGSize(width: 300, height: 200)
            let picture = UIGraphicsImageRenderer(size: size).image { context in
                rest.setFill()
                context.fill(CGRect(origin: .zero, size: size))
                corner.setFill()
                context.fill(CGRect(x: 210, y: 0, width: 40, height: 40))
            }
            try check(
                PhotoMark.hasBlackIcon(on: picture.cornerBrightness) == (corner == .white),
                "the album icon has the wrong color")
        }
    }

    /// The first old album gets the new name. What's in the second one moves to it.
    private static func replaceOldDeleteAlbums(_ model: SorterModel, total: Int) async throws {
        let ids = model.queue.prefix(2).map(\.localIdentifier)
        for (index, (id, title)) in zip(ids, Album.oldDeleteTitles).enumerated() {
            _ = try await PhotoStore.createAlbum(titled: title, photoID: id)
            UserDefaults.standard.set(false, forKey: SorterModel.replacedDeleteAlbumsKey)
            await model.reload()
            guard let album = model.deleteAlbum else {
                throw Failure(description: "the old Delete album wasn't replaced")
            }
            let contents = PhotoStore.items(inAlbum: album.id)
            let found = Set((0..<contents.count).map { contents.object(at: $0).localIdentifier })
            try check(found == Set(ids.prefix(index + 1)), "the Delete album has the wrong items")
            try check(
                self.contents(of: title, in: model).isEmpty,
                "items stayed in the old Delete album")
        }
        await model.putBack(photoIDs: Set(ids))
        try check(model.deleteCount == 0, "the Delete album isn't empty")
        if let album = model.deleteAlbum {
            try check(
                PhotoStore.items(inAlbum: album.id).count == 0,
                "putting back wasn't saved")
        }
        try check(model.queue.count == total, "putting back didn't return both items")
    }

    /// The buttons on an open photo, which doesn't have to be the current one.
    private static func changeOpenPhoto(_ model: SorterModel, total: Int) async throws {
        model.move(to: 0)
        let item = model.queue[1]
        var problem = await model.setDeleted(true, item)
        try check(problem == nil && model.isDeleted(item), "deleting failed: \(problem ?? "")")
        try check(model.queue.count == total - 1, "a deleted item stayed in the batch")
        let wasFavorite = model.isFavorite(item)
        for isFavorite in [!wasFavorite, wasFavorite] {
            problem = await model.setFavorite(isFavorite, item)
            try check(
                problem == nil && model.isFavorite(item) == isFavorite,
                "the open item's favorite didn't change: \(problem ?? "")")
        }
        problem = await model.add(item, toAlbumTitled: "Self test open")
        try check(problem == nil, "adding an open item failed: \(problem ?? "")")
        try check(
            contents(of: "Self test open", in: model) == [item.localIdentifier],
            "the open item isn't in the album")
        problem = await model.setDeleted(false, item)
        try check(problem == nil && !model.isDeleted(item), "putting back failed: \(problem ?? "")")
        for album in model.albums(of: item) {
            problem = await model.setMember(false, item, of: album)
            try check(problem == nil, "removing an open item failed: \(problem ?? "")")
        }
        try check(model.albums(of: item).isEmpty, "the open item is still in an album")
        try check(model.queue.count == total, "the open item didn't return to the batch")
    }

    /// Starts at the photo itself, or at the next unsorted one if it's sorted.
    private static func organizeFromPhoto(_ model: SorterModel, total: Int) async throws {
        let (first, second) = (model.queue[0], model.queue[1])
        model.organize(from: second)
        try check(
            model.current == second && model.tab == .organize && model.queue.count == total,
            "organizing didn't start at the chosen item")
        var problem = await model.setDeleted(true, first)
        try check(problem == nil, "deleting the first item failed: \(problem ?? "")")
        model.organize(from: first)
        try check(model.current == second, "organizing didn't start at the next unsorted item")
        problem = await model.setDeleted(false, first)
        try check(
            problem == nil && model.queue.count == total && model.current == second,
            "putting the first item back changed the place: \(problem ?? "")")
    }

    /// Selecting in a timeline.
    private static func changeManyPhotos(_ model: SorterModel, total: Int) async throws {
        let items = Array(model.queue.prefix(4))
        let ids = Set(items.map(\.localIdentifier))
        var problem = await model.setDeleted(true, Array(items.dropFirst()))
        try check(problem == nil, "deleting several items failed: \(problem ?? "")")
        problem = await model.setDeleted(true, items)
        try check(
            problem == nil && model.deleteCount == items.count,
            "deleting all items failed: \(problem ?? "")")
        try check(model.queue.count == total - items.count, "deleted items stayed in the batch")
        guard let deleteAlbum = model.deleteAlbum else {
            throw Failure(description: "the Delete album is missing")
        }
        let deleted = PhotoStore.newestAdded(inAlbum: deleteAlbum.id)
        try check(
            deleted.count == items.count && deleted.object(at: 0) == items[0]
                && deleted.index(of: items[0]) == 0,
            "the last deleted item isn't the first one")

        let title = "Self test many"
        problem = await model.add(items, toAlbumTitled: title)
        try check(
            problem == nil && Set(contents(of: title, in: model)) == ids,
            "adding several items failed: \(problem ?? "")")
        if let album = model.albums.first(where: { $0.title == title }) {
            problem = await model.setMembers(false, items, of: album)
        }
        try check(
            problem == nil && contents(of: title, in: model).isEmpty,
            "removing several items failed: \(problem ?? "")")
        problem = await model.setDeleted(false, items)
        try check(
            problem == nil && model.deleteCount == 0 && model.queue.count == total,
            "putting several items back failed: \(problem ?? "")")
    }

    /// Combines two albums that share an item, into one of them and into a new one, and
    /// undoes it each time.
    private static func combineAlbums(_ model: SorterModel, total: Int) async throws {
        let items = Array(model.queue.prefix(3))
        let ids = Set(items.map(\.localIdentifier))
        let titles = ["Self test one", "Self test two"]
        var problem = await model.add(Array(items.prefix(2)), toAlbumTitled: titles[0])
        try check(problem == nil, "filling the first album failed: \(problem ?? "")")
        problem = await model.add(Array(items.suffix(2)), toAlbumTitled: titles[1])
        try check(problem == nil, "filling the second album failed: \(problem ?? "")")
        let original = titles.map { contents(of: $0, in: model) }
        let albums = model.albums.filter { titles.contains($0.title) }
        guard albums.count == 2, let first = albums.first(where: { $0.title == titles[0] }) else {
            throw Failure(description: "the albums to combine are missing")
        }
        try check(model.overlap(of: albums).total == ids.count, "the summary has the wrong count")
        problem = await model.combine(albums, into: nil, newTitle: titles[0])
        try check(problem != nil, "a new album could get the name of another one")

        for target in [first, nil] {
            let title = target?.title ?? "Self test combined"
            problem = await model.combine(albums, into: target, newTitle: title)
            let combined = contents(of: title, in: model)
            try check(
                problem == nil && Set(combined) == ids && combined.count == ids.count,
                "combining failed: \(problem ?? "")")
            for album in albums where album.id != target?.id {
                try check(contents(of: album.title, in: model).isEmpty, "a combined album isn't empty")
            }
            let count = model.albums.first { $0.title == title }?.count
            try check(count == ids.count, "the combined album shows the wrong count")
            try check(model.queue.count == total - ids.count, "combining changed the batch")

            await model.undoCombination()
            try check(model.combination == nil && !model.isShowingError, "undoing didn't work")
            // The album that was combined into keeps its items where they are.
            for (album, before) in zip(titles, original) {
                try check(contents(of: album, in: model) == before, "undoing didn't restore an album")
            }
        }
        try check(contents(of: "Self test combined", in: model).isEmpty, "undoing left items behind")

        for album in model.albums where titles.contains(album.title) {
            problem = await model.setMembers(false, items, of: album)
            try check(problem == nil, "emptying an album failed: \(problem ?? "")")
        }
        try check(model.queue.count == total, "the combined items didn't return to the batch")
    }

    private static func sortAndUndo(_ model: SorterModel, at index: Int, total: Int) async throws {
        model.move(to: index)
        guard let item = model.current else { throw Failure(description: "no current item") }
        let id = item.localIdentifier

        await model.add(toAlbumTitled: "Self test")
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

    /// Adds, removes and undoes with items that are already in an album.
    private static func sortAgain(_ model: SorterModel, total: Int) async throws {
        model.move(to: 0)
        guard let item = model.current else { throw Failure(description: "no current item") }
        let id = item.localIdentifier
        let title = "Self test"
        await model.add(toAlbumTitled: title)
        await model.add(toAlbumTitled: title)
        let original = contents(of: title, in: model)
        try check(original.count == 2 && original.contains(id), "two items weren't added")

        try await rename(title, in: model, contents: original)

        model.setIncludeSorted(true)
        try check(model.queue.count == model.group.total, "sorted items aren't in the batch")
        model.jump(to: item)
        try check(model.current == item, "couldn't go to a sorted item")

        await model.add(toAlbumTitled: "Self test 2")
        try check(contents(of: "Self test 2", in: model) == [id], "the second album is wrong")
        try check(contents(of: title, in: model) == original, "adding changed the first album")
        await model.undo()

        guard let album = model.albums.first(where: { $0.title == title }) else {
            throw Failure(description: "the album is missing")
        }
        await model.remove(from: album)
        try check(
            contents(of: title, in: model) == original.filter { $0 != id },
            "removing took out the wrong item")
        await model.undo()
        try check(contents(of: title, in: model) == original, "undo changed the album's order")

        // Swiping up on something deleted takes it out again, and it stays in the batch.
        await model.moveToDeleteAlbum()
        model.jump(to: item)
        try check(model.isDeleted(item), "a sorted item couldn't be deleted")
        guard let deleteAlbum = model.deleteAlbum else {
            throw Failure(description: "the Delete album is missing")
        }
        await model.remove(from: deleteAlbum)
        try check(
            !model.isDeleted(item) && model.current == item && model.deleteCount == 0,
            "the item wasn't taken out of the Delete album")
        try check(
            PhotoStore.items(inAlbum: deleteAlbum.id).count == 0,
            "taking it out of the Delete album wasn't saved")
        await model.undo()
        try check(model.isDeleted(item), "undo didn't delete the item again")
        await model.undo()
        try check(!model.isDeleted(item), "undo didn't put the item back")

        model.setIncludeSorted(false)
        try check(model.queue.count == total - 2, "sorted items stayed in the batch")
        await model.undo()
        await model.undo()
        try check(model.queue.count == total, "undo didn't bring both items back")
        try check(contents(of: title, in: model).isEmpty, "undo left items in the album")
    }

    private static func reorderAlbums(_ model: SorterModel) async throws {
        let byName = model.albums.map(\.id)
        try check(byName.count >= 2, "not enough albums to reorder")
        let reversed = Array(byName.reversed())
        model.setAlbumOrder(reversed)
        try check(model.albums.map(\.id) == reversed, "the albums didn't change places")
        await model.reload()
        try check(model.albums.map(\.id) == reversed, "the album order was lost after loading")
        model.setAlbumOrder([])
        try check(model.albums.map(\.id) == byName, "the albums didn't go back to name order")
    }

    /// Renames an album and changes the name back.
    private static func rename(
        _ title: String, in model: SorterModel, contents original: [String]
    ) async throws {
        guard let album = model.albums.first(where: { $0.title == title }) else {
            throw Failure(description: "the album to rename is missing")
        }
        let reserved = await model.rename(album, to: " [ delete ] ")
        try check(reserved != nil, "an album could get the name of the Delete album")
        let problem = await model.rename(album, to: "Self test renamed")
        try check(problem == nil, "renaming failed: \(problem ?? "")")
        try check(
            contents(of: "Self test renamed", in: model) == original,
            "renaming changed what's in the album")
        let problemBack = await model.rename(album, to: title)
        try check(problemBack == nil, "renaming back failed: \(problemBack ?? "")")
        try check(contents(of: title, in: model) == original, "the album's old name didn't come back")
    }

    private static func contents(of title: String, in model: SorterModel) -> [String] {
        guard let album = model.albums.first(where: { $0.title == title }) else { return [] }
        let items = PhotoStore.items(inAlbum: album.id)
        return (0..<items.count).map { items.object(at: $0).localIdentifier }
    }

    private static func waitUntilIdle(_ model: SorterModel) async {
        for _ in 0..<600 where model.phase != .ready || model.isWorking {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    private static func check(_ condition: Bool, _ message: String) throws {
        if !condition { throw Failure(description: message) }
    }

    /// What's shared has to be the same as the file in the library.
    private static func shareCopies() async throws {
        let items = PhotoStore.allItems()
        var shared: [PHAsset] = []
        for type in [PHAssetMediaType.image, PHAssetMediaType.video] {
            guard let index = (0..<items.count).first(where: { items.object(at: $0).mediaType == type })
            else { continue }
            shared.append(items.object(at: index))
        }
        let files = try await PhotoShare.copies(of: shared)
        try check(files.count == shared.count, "not everything was copied to share")
        for (item, file) in zip(shared, files) {
            let copy = SHA256.hash(data: try Data(contentsOf: file))
                .map { String(format: "%02x", $0) }.joined()
            var originals: [String] = []
            for resource in PHAssetResource.assetResources(for: item) {
                originals.append(try await sha256(of: resource))
            }
            try check(originals.contains(copy), "the copy to share is different")
        }
        PhotoShare.removeCopies()
        for file in files {
            try check(
                !FileManager.default.fileExists(atPath: file.path), "the shared copy is still there")
        }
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
