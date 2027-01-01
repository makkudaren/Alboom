import SwiftUI

/// The buttons at the top of an open photo: favorite, details, albums and delete.
struct PhotoActions: View {
    /// The albums the photo is in, without the Delete album.
    let albums: [Album]
    let isFavorite: Bool
    let isDeleted: Bool
    let isEnabled: Bool
    let onFavorite: () -> Void
    let onInfo: () -> Void
    /// Shows or hides the `PhotoAlbumMenu`.
    let onAlbums: () -> Void
    /// Moves it to the Delete album, or takes it out again.
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onFavorite) {
                icon(isFavorite ? "star.fill" : "star")
                    .foregroundColor(isFavorite ? .yellow : .primary)
            }
            .disabled(!isEnabled)
            .accessibilityLabel(isFavorite ? "Remove from favorites" : "Add to favorites")
            Button(action: onInfo) { icon("info.circle") }
                .accessibilityLabel("Show details")
            Button(action: onAlbums) { icon(albums.isEmpty ? "folder" : "folder.fill") }
                .accessibilityLabel("Albums")
                .accessibilityValue(albums.isEmpty
                    ? "Not in an album" : albums.map(\.title).joined(separator: ", "))
            Button(action: onDelete) {
                icon(isDeleted ? "trash.fill" : "trash")
                    .foregroundColor(isDeleted ? Theme.danger : .primary)
            }
            .disabled(!isEnabled)
            .accessibilityLabel(isDeleted
                ? "Take out of \(Album.deleteTitle)" : "Move to \(Album.deleteTitle)")
        }
        .buttonStyle(.plain)
        .foregroundColor(.primary)
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            // A little narrower than usual, to leave room for the date.
            .frame(width: 40, height: 44)
            .contentShape(Rectangle())
    }
}

/// Lists the albums an open photo is in, each with a button to take it out. Not a
/// system menu, because those can't have a second button in a row. Stays open after
/// taking it out of an album.
struct PhotoAlbumMenu: View {
    let albums: [Album]
    let isEnabled: Bool
    let onRemove: (Album) -> Void
    let onAdd: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Scrolls only if there are too many albums for the screen.
            ViewThatFits(in: .vertical) {
                rows
                ScrollView { rows }
            }
            Theme.border.frame(height: 1)
            Button(action: onAdd) {
                HStack(spacing: 12) {
                    Image(systemName: "plus")
                        .font(.body.weight(.medium))
                        .frame(width: 24)
                    Text("Add to album")
                    Spacer(minLength: 0)
                }
                .foregroundColor(Theme.accent)
                .padding(.horizontal, 12)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .disabled(!isEnabled)
        }
        .font(.subheadline)
        .buttonStyle(.plain)
        .frame(width: 260)
        .background(Theme.pressed)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Theme.border, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
    }

    private var rows: some View {
        VStack(spacing: 0) {
            if albums.isEmpty {
                Text("Not in an album")
                    .foregroundColor(Theme.secondaryText)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            }
            ForEach(albums) { album in
                if album.id != albums.first?.id {
                    Theme.border.opacity(0.5).frame(height: 1)
                }
                row(for: album)
            }
        }
    }

    private func row(for album: Album) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "folder.fill")
                .foregroundColor(Theme.secondaryText)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(album.title)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            // Albums synced from a computer can't be changed.
            if album.isEditable {
                Button {
                    onRemove(album)
                } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(Theme.secondaryText)
                        .frame(width: 44, height: 48)
                        .contentShape(Rectangle())
                }
                .disabled(!isEnabled)
                .accessibilityLabel("Remove from \(album.title)")
            }
        }
        .padding(.leading, 12)
        .frame(minHeight: 48)
    }
}
