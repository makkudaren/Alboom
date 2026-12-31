import Photos
import SwiftUI

/// A grid of square previews, four across. Takes a lookup instead of an array so
/// a library of any size can be shown without copying it.
struct PhotoGrid: View {
    let count: Int
    let photo: (Int) -> PHAsset
    /// Outlined, and scrolled to when the grid opens.
    var highlighted: Int?
    var selectedIDs: Set<String> = []
    /// Names the albums an item is in, to dim and label it. Nil leaves it as it is.
    var albumNames: (PHAsset) -> String? = { _ in nil }
    var isInDeleteAlbum: (PHAsset) -> Bool = { _ in false }
    let onTap: (Int) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 4)

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView {
                LazyVGrid(columns: columns, spacing: 2) {
                    ForEach(0..<count, id: \.self) { index in
                        cell(at: index)
                    }
                }
            }
            .onAppear {
                if let highlighted { scroller.scrollTo(highlighted, anchor: .center) }
            }
        }
    }

    private func cell(at index: Int) -> some View {
        let asset = photo(index)
        let isSelected = selectedIDs.contains(asset.localIdentifier)
        let names = albumNames(asset)
        return Button {
            onTap(index)
        } label: {
            Thumbnail(asset: asset, showsDuration: names == nil)
                .overlay {
                    if let names {
                        albumMark(names, on: asset)
                    }
                }
                .overlay {
                    if index == highlighted || isSelected {
                        Rectangle().strokeBorder(Theme.accent, lineWidth: 3)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if isSelected {
                        Tick()
                            .padding(8)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label(for: asset, at: index, names: names))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func label(for asset: PHAsset, at index: Int, names: String?) -> String {
        let label = "\(asset.mediaType == .video ? "Video" : "Photo") \(index + 1)"
        guard let names else { return label }
        return "\(label), in \(names)"
    }

    private func albumMark(_ names: String, on asset: PHAsset) -> some View {
        let isDeleted = isInDeleteAlbum(asset)
        return Color.black.opacity(0.6)
            .overlay(alignment: .topTrailing) {
                Tick(
                    systemImage: isDeleted ? "trash.fill" : "checkmark",
                    color: isDeleted ? Theme.danger : Theme.accent)
                    .padding(6)
            }
            .overlay(alignment: .topLeading) {
                if asset.mediaType == .video { DurationLabel(asset: asset) }
            }
            .overlay(alignment: .bottomLeading) {
                Text(names)
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .padding(6)
            }
    }
}

/// Albums as covers with a name and count.
struct AlbumGrid: View {
    let albums: [Album]
    /// Albums to show with a check.
    var checkedIDs: Set<String> = []
    let onTap: (Album) -> Void

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3)

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(albums) { album in
                    Button {
                        onTap(album)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            AlbumCover(album: album, isChecked: checkedIDs.contains(album.id))
                            Text(album.title)
                                .font(.footnote.weight(.medium))
                            Text(album.count.formatted())
                                .font(.caption)
                                .foregroundColor(Theme.secondaryText)
                        }
                        .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("\(album.title), \(album.count) items")
                    .accessibilityValue(checkedIDs.contains(album.id) ? "Contains this item" : "")
                    .accessibilityAction { onTap(album) }
                }
            }
            .padding(16)
        }
    }
}

struct AlbumCover: View {
    let album: Album
    let isChecked: Bool

    var body: some View {
        Thumbnail(asset: album.cover)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay {
                if isChecked {
                    RoundedRectangle(cornerRadius: 8).stroke(Theme.accent, lineWidth: 2)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isChecked { Tick().padding(4) }
            }
    }
}

/// Full-screen browsing. Doesn't change anything.
struct PhotoViewer: View {
    let count: Int
    let photo: (Int) -> PHAsset
    @State var position: Int
    let albumNames: (PHAsset) -> String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(
                title: "\((position + 1).formatted()) / \(count.formatted())",
                subtitle: details,
                onClose: { dismiss() })
            SwipePager<EmptyView>(
                count: count,
                position: position,
                photo: photo,
                onMove: { position = $0 })
                .padding(.vertical, 16)
        }
        .background(Theme.page.ignoresSafeArea())
    }

    private var details: String {
        let current = photo(position)
        let date = current.creationDate?.formatted(date: .long, time: .shortened) ?? "No date"
        guard let names = albumNames(current) else { return date }
        return "\(date) \u{00B7} \(names)"
    }
}

/// A grid that opens the tapped photo full screen.
struct BrowsableGrid: View {
    let photos: PHFetchResult<PHAsset>
    /// Shown with the date when an item is open.
    let albumNames: (PHAsset) -> String?
    @State private var opened: Opened?

    private struct Opened: Identifiable {
        let id: Int
    }

    var body: some View {
        PhotoGrid(count: photos.count, photo: { photos.object(at: $0) }) { index in
            opened = Opened(id: index)
        }
        .fullScreenCover(item: $opened) { opened in
            PhotoViewer(
                count: photos.count,
                photo: { photos.object(at: $0) },
                position: opened.id,
                albumNames: albumNames)
        }
    }
}
