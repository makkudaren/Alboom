import Photos
import SwiftUI

/// What's picked in a timeline, to change it all at once.
struct PhotoSelection {
    private var byID: [String: PHAsset] = [:]

    var count: Int { byID.count }
    var ids: Set<String> { Set(byID.keys) }
    var photos: [PHAsset] { Array(byID.values) }

    func contains(_ photo: PHAsset) -> Bool {
        byID[photo.localIdentifier] != nil
    }

    mutating func set(_ isSelected: Bool, _ photo: PHAsset) {
        byID[photo.localIdentifier] = isSelected ? photo : nil
    }

    mutating func toggle(_ photo: PHAsset) {
        set(!contains(photo), photo)
    }

    /// For the top of the screen.
    var title: String {
        count == 0 ? "Select items" : "\(count.formatted()) selected"
    }

    static let hint = "Tap items, or drag across them"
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

    var body: some View {
        VStack(spacing: 0) {
            if let selection { buttons(for: selection) }
        }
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
                button("Remove from album", icon: "folder.badge.minus") {
                    change("removed from \(album.title)") {
                        await model.setMembers(false, $0, of: album)
                    }
                }
            }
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
            let count = photos.count == 1 ? "1 item" : "\(photos.count.formatted()) items"
            onNotice(SorterModel.Notice(text: problem ?? "\(count) \(result)"))
        }
    }
}
