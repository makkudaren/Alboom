import Photos
import SwiftUI

/// A grid of square previews, four across, without dates. Takes a lookup instead of an array so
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
                    ForEach(0..<count, id: \.self) { cell(at: $0) }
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
                    .buttonStyle(PressButtonStyle())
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

/// Full-screen browsing, with only the photo and previews of the ones around it.
/// The photo grows out of its place in the grid and shrinks back into it, so show
/// and hide this without the system's animation. Doesn't change anything.
struct PhotoViewer: View {
    private struct Zoom {
        var scale: CGFloat = 1
        var offset = CGSize.zero
        /// The part of the photo that shows, because grids crop photos to squares.
        var visible: CGSize
        var opacity: Double = 1
    }

    let count: Int
    let photo: (Int) -> PHAsset
    @State var position: Int
    let albumNames: (PHAsset) -> String?
    /// Where the photo is on screen in the grid. Nil only fades it in.
    var openedFrom: CGRect?
    /// Where a photo goes back to.
    var closesInto: (Int) -> CGRect? = { _ in nil }
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isOpen = false
    @State private var isClosing = false
    @State private var closingFrame: CGRect?
    @State private var isShowingInfo = false

    var body: some View {
        VStack(spacing: 0) {
            header
                .opacity(isOpen ? 1 : 0)
            GeometryReader { proxy in
                let zoom = currentZoom(in: proxy.frame(in: .global))
                pager
                    .mask {
                        Rectangle().frame(width: zoom.visible.width, height: zoom.visible.height)
                    }
                    .scaleEffect(zoom.scale)
                    .offset(zoom.offset)
                    .opacity(zoom.opacity)
            }
            .zIndex(1)
            Filmstrip(count: count, position: position, photo: photo) { position = $0 }
                .padding(.vertical, 10)
                .opacity(isOpen ? 1 : 0)
        }
        .background(Theme.page.opacity(isOpen ? 1 : 0).ignoresSafeArea())
        .allowsHitTesting(isOpen)
        .modifier(ClearBackground())
        .onAppear {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { isOpen = true }
        }
        .sheet(isPresented: $isShowingInfo) {
            InfoView(
                asset: photo(position),
                albumNames: albumNames(photo(position)),
                onClose: { isShowingInfo = false })
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    private var header: some View {
        ScreenHeader(
            title: "\((position + 1).formatted()) / \(count.formatted())",
            subtitle: details,
            onClose: close,
            actions: {
                Button {
                    isShowingInfo = true
                } label: {
                    Image(systemName: "info.circle")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Show details")
            })
    }

    private var pager: some View {
        SwipePager<EmptyView>(
            count: count,
            position: position,
            photo: photo,
            style: .slides,
            isActive: isOpen && !isShowingInfo,
            onMove: { position = $0 })
    }

    private func currentZoom(in area: CGRect) -> Zoom {
        if isOpen { return Zoom(visible: area.size) }
        let gridFrame = isClosing ? closingFrame : openedFrom
        guard !reduceMotion, let gridFrame else {
            return Zoom(scale: reduceMotion ? 1 : 0.92, visible: area.size, opacity: 0)
        }
        let size = photo(position).fittedSize(in: area.size)
        let side = max(1, min(size.width, size.height))
        return Zoom(
            scale: gridFrame.width / side,
            offset: CGSize(
                width: gridFrame.midX - area.midX, height: gridFrame.midY - area.midY),
            visible: CGSize(width: side, height: side))
    }

    private func close() {
        guard isOpen else { return }
        closingFrame = closesInto(position)
        isClosing = true
        withAnimation(.easeOut(duration: 0.22)) { isOpen = false }
        Task {
            try? await Task.sleep(nanoseconds: 220_000_000)
            onClose()
        }
    }

    private var details: String {
        let current = photo(position)
        let date = current.creationDate?.formatted(date: .long, time: .shortened) ?? "No date"
        guard let names = albumNames(current) else { return date }
        return "\(date) \u{00B7} \(names)"
    }
}

/// Lets the grid show behind the photo while it grows and shrinks. Before iOS
/// 16.4 the background is plain.
private struct ClearBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.4, *) {
            content.presentationBackground(.clear)
        } else {
            content
        }
    }
}

/// A timeline that opens the tapped photo full screen.
struct BrowsableTimeline: View {
    let timeline: PhotoTimeline
    /// Shown with the date when an item is open.
    let albumNames: (PHAsset) -> String?
    @AppStorage(PhotoLayout.storageKey) private var layout = PhotoLayout.days
    @State private var opened: Opened?
    @State private var grid = TimelineGridProxy()

    private struct Opened: Identifiable {
        let id: Int
        let frame: CGRect?
    }

    var body: some View {
        TimelineGrid(timeline: timeline, layout: layout, proxy: grid) { index in
            let frame = grid.frame(ofPhoto: index)
            withoutAnimation { opened = Opened(id: index, frame: frame) }
        }
        .fullScreenCover(item: $opened) { opened in
            PhotoViewer(
                count: timeline.photos.count,
                photo: { timeline.photos.object(at: $0) },
                position: opened.id,
                albumNames: albumNames,
                openedFrom: opened.frame,
                closesInto: { grid.reveal(photo: $0) },
                onClose: { withoutAnimation { self.opened = nil } })
        }
    }
}
