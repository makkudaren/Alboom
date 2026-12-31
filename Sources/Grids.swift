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
        return Button {
            onTap(index)
        } label: {
            Thumbnail(asset: asset, showsDuration: true)
                .overlay {
                    if index == highlighted || isSelected {
                        Rectangle().strokeBorder(Theme.accent, lineWidth: 3)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.white, Theme.accent)
                            .padding(8)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(asset.mediaType == .video ? "Video" : "Photo") \(index + 1)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Albums as covers with a name and count.
struct AlbumGrid: View {
    let albums: [Album]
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
                            Thumbnail(asset: album.cover)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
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
                    .accessibilityAction { onTap(album) }
                }
            }
            .padding(16)
        }
    }
}

/// Full-screen browsing for the Photos and Albums tabs. Doesn't change photos.
struct PhotoViewer: View {
    let photos: PHFetchResult<PHAsset>
    @State var position: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(
                title: "\((position + 1).formatted()) / \(photos.count.formatted())",
                subtitle: dateText,
                onClose: { dismiss() })
            SwipePager<EmptyView>(
                count: photos.count,
                position: position,
                photo: { photos.object(at: $0) },
                onMove: { position = $0 })
                .padding(.vertical, 16)
        }
        .background(Theme.page.ignoresSafeArea())
    }

    private var dateText: String {
        photos.object(at: position).creationDate?
            .formatted(date: .long, time: .shortened) ?? "No date"
    }
}

/// A grid that opens the tapped photo full screen.
struct BrowsableGrid: View {
    let photos: PHFetchResult<PHAsset>
    @State private var opened: Opened?

    private struct Opened: Identifiable {
        let id: Int
    }

    var body: some View {
        PhotoGrid(count: photos.count, photo: { photos.object(at: $0) }) { index in
            opened = Opened(id: index)
        }
        .fullScreenCover(item: $opened) { opened in
            PhotoViewer(photos: photos, position: opened.id)
        }
    }
}
