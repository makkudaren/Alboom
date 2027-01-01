import Photos
import SwiftUI

/// What's picked in a timeline, to change it all at once.
struct PhotoSelection {
    private var byID: [String: PHAsset] = [:]
    /// Kept next to the photos, because the grid asks for them after every change.
    private(set) var ids: Set<String> = []

    var count: Int { byID.count }
    var photos: [PHAsset] { Array(byID.values) }

    func contains(_ photo: PHAsset) -> Bool {
        byID[photo.localIdentifier] != nil
    }

    mutating func set(_ isSelected: Bool, _ photo: PHAsset) {
        let id = photo.localIdentifier
        byID[id] = isSelected ? photo : nil
        if isSelected { ids.insert(id) } else { ids.remove(id) }
    }

    mutating func toggle(_ photo: PHAsset) {
        set(!contains(photo), photo)
    }

    /// For the top of the screen.
    var title: String {
        count == 0 ? "Select items" : "\(count.formatted()) selected"
    }

    static let hint = "Tap items, or drag sideways"
}

/// The menu item that starts selecting.
struct SelectButton: View {
    @Binding var selection: PhotoSelection?
    let isEnabled: Bool

    var body: some View {
        Button {
            selection = PhotoSelection()
        } label: {
            Label("Select", systemImage: "checkmark.circle")
        }
        .disabled(!isEnabled)
    }
}

/// Selects everything that's shown or, once it all is, nothing.
struct SelectAllButton: View {
    /// What the timeline shows. Nil while it's loading.
    let photos: PhotoList?
    @Binding var selection: PhotoSelection?

    private var hasAll: Bool {
        guard let photos, let selection else { return false }
        return photos.count > 0 && selection.count >= photos.count
    }

    var body: some View {
        Button(hasAll ? "Deselect all" : "Select all") {
            var new = PhotoSelection()
            if !hasAll, let photos {
                for index in 0..<photos.count { new.set(true, photos.object(at: index)) }
            }
            selection = new
        }
        .font(.subheadline.weight(.medium))
        .lineLimit(1)
        .frame(minWidth: 44, minHeight: 44)
        .disabled((photos?.count ?? 0) == 0)
    }
}

/// The buttons under a timeline while selecting. Nothing is ever deleted here: Delete
/// moves things to the Delete album.
struct SelectionBar: View {
    @ObservedObject var model: SorterModel
    /// The album that's open. Nil in the Photos tab.
    let album: Album?
    /// Nil while not selecting, and then nothing shows.
    @Binding var selection: PhotoSelection?
    let onNotice: (SorterModel.Notice) -> Void

    @State private var showsAlbums = false
    /// Set when "New album" is picked in the sheet. An alert can't show under it.
    @State private var wantsNewAlbum = false
    @State private var isNamingAlbum = false
    @State private var newAlbumTitle = ""
    /// Set while copies to share are being made.
    @State private var sharing: Task<Void, Never>?
    @State private var sharingCount = 0
    @State private var shareProgress: Double = 0

    var body: some View {
        VStack(spacing: 0) {
            if let selection {
                if sharing == nil { buttons(for: selection) } else { preparing }
            }
        }
        .onChange(of: selection == nil) { hasStopped in
            if hasStopped { cancelSharing() }
        }
        .onDisappear { cancelSharing() }
        .sheet(isPresented: $showsAlbums, onDismiss: nameNewAlbum) {
            AlbumPicker(
                albums: model.albums,
                checkedIDs: [],
                onMove: { model.setAlbumOrder($0) },
                onPick: { album in
                    showsAlbums = false
                    change("added to \(album.title)") {
                        await model.setMembers(true, $0, of: album)
                    }
                },
                onNew: {
                    wantsNewAlbum = true
                    showsAlbums = false
                },
                onClose: { showsAlbums = false })
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .alert("New album", isPresented: $isNamingAlbum) {
            TextField("Album name", text: $newAlbumTitle)
            Button("Cancel", role: .cancel) {}
            Button("Create and add") {
                let title = newAlbumTitle
                change("added to \(title)") { await model.add($0, toAlbumTitled: title) }
            }
        } message: {
            Text("The selected items will be added to it.")
        }
    }

    private func buttons(for selection: PhotoSelection) -> some View {
        HStack(spacing: 0) {
            button("Add to album", icon: "folder.badge.plus") { showsAlbums = true }
            if let album, !album.isDeleteAlbum {
                button("Take out", icon: "folder.badge.minus") {
                    change("removed from \(album.title)") {
                        await model.setMembers(false, $0, of: album)
                    }
                }
                .accessibilityLabel("Take out of this album")
            }
            button("Share", icon: "square.and.arrow.up") { share() }
            if putsBack(selection) {
                button("Put back", icon: "arrow.uturn.backward") {
                    change("taken out of \(Album.deleteTitle)") {
                        await model.setDeleted(false, $0)
                    }
                }
            } else {
                button("Delete", icon: "trash", color: Theme.danger) {
                    change("moved to \(Album.deleteTitle)") {
                        await model.setDeleted(true, $0)
                    }
                }
                .accessibilityHint("Moves them to the \(Album.deleteTitle) album")
            }
        }
        .buttonStyle(.plain)
        .disabled(selection.count == 0 || model.isWorking)
        .opacity(selection.count == 0 ? 0.4 : 1)
        .padding(.horizontal, 8)
        .background(Theme.surface)
        .overlay(alignment: .top) { Theme.hairline.frame(height: 1) }
    }

    /// In place of the buttons, because videos or items in iCloud can take a while.
    private var preparing: some View {
        HStack(spacing: 12) {
            ProgressView()
            Text("Getting \(items(sharingCount)) ready, \(Int(shareProgress * 100))%")
                .monospacedDigit()
            Spacer(minLength: 0)
            Button {
                cancelSharing()
            } label: {
                Text("Cancel")
                    .fontWeight(.medium)
                    .foregroundColor(Theme.accent)
                    .frame(minHeight: 56)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .font(.footnote)
        .padding(.horizontal, 16)
        .background(Theme.surface)
        .overlay(alignment: .top) { Theme.hairline.frame(height: 1) }
    }

    private func items(_ count: Int) -> String {
        count == 1 ? "1 item" : "\(count.formatted()) items"
    }

    /// Stops selecting once they're shared. If the share sheet is closed without
    /// sharing, they stay selected.
    @MainActor
    private func share() {
        guard let selected = selection, selected.count > 0 else { return }
        let photos = selected.photos.sorted {
            ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast)
        }
        sharingCount = photos.count
        shareProgress = 0
        sharing = Task { @MainActor in
            do {
                let files = try await PhotoShare.copies(of: photos) { progress in
                    Task { @MainActor in shareProgress = progress }
                }
                PhotoShare.present(files) { selection = nil }
            } catch {
                if !Task.isCancelled {
                    onNotice(SorterModel.Notice(text: PhotoShare.problem))
                }
            }
            // After cancelling, another one may be going on already.
            if !Task.isCancelled { sharing = nil }
        }
    }

    private func cancelSharing() {
        sharing?.cancel()
        sharing = nil
    }

    /// Whether everything selected is already in the Delete album.
    private func putsBack(_ selection: PhotoSelection) -> Bool {
        if album?.isDeleteAlbum == true { return true }
        return selection.count > 0 && selection.photos.allSatisfy { model.isDeleted($0) }
    }

    private func button(
        _ title: String, icon: String, color: Color = Theme.accent, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .frame(height: 22)
                Text(title)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundColor(color)
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Rectangle())
        }
    }

    private func nameNewAlbum() {
        guard wantsNewAlbum else { return }
        wantsNewAlbum = false
        newAlbumTitle = ""
        isNamingAlbum = true
    }

    /// Stops selecting at once. If it didn't work, the selection comes back to try again.
    private func change(_ result: String, _ change: @escaping ([PHAsset]) async -> String?) {
        guard let selected = selection, selected.count > 0 else { return }
        let photos = selected.photos
        selection = nil
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Task {
            let problem = await change(photos)
            if problem != nil && selection == nil { selection = selected }
            onNotice(SorterModel.Notice(text: problem ?? "\(items(photos.count)) \(result)"))
        }
    }
}
