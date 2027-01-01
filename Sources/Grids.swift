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
    var mark: (PHAsset) -> PhotoMark = { _ in .plain }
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
        let mark = self.mark(asset)
        return Button {
            onTap(index)
        } label: {
            Thumbnail(asset: asset, showsDuration: true)
                .overlayPreferenceValue(CornerBrightnessKey.self) { brightness in
                    MarkOverlay(mark: mark, brightness: brightness)
                }
                .overlay {
                    if index == highlighted || isSelected {
                        Rectangle().strokeBorder(Theme.accent, lineWidth: 1.5)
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
        .accessibilityLabel("\(asset.mediaType == .video ? "Video" : "Photo") \(index + 1)")
        .accessibilityValue(mark.accessibilityText ?? "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct AlbumCover: View {
    let album: Album
    let isChecked: Bool

    var body: some View {
        Thumbnail(asset: album.cover)
            .overlay {
                if album.isDeleteAlbum { MarkOverlay(mark: .deleted) }
            }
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
/// and hide this without the system's animation. Pulling the photo up or down
/// closes it. The buttons at the top make it a favorite and change which albums
/// it's in.
struct PhotoViewer: View {
    private enum Sheet: String, Identifiable {
        case info, albums
        var id: String { rawValue }
    }

    private struct Zoom {
        var scale: CGFloat = 1
        var offset = CGSize.zero
        /// The part of the photo that shows, because grids crop photos to squares.
        var visible: CGSize
        var opacity: Double = 1
    }

    @ObservedObject var model: SorterModel
    let count: Int
    let photo: (Int) -> PHAsset
    @State var position: Int
    /// False for the Delete album, where it's clear that everything is deleted.
    var marksDeleted = true
    /// Where the photo is on screen in the grid. Nil only fades it in.
    var openedFrom: CGRect?
    /// Where a photo goes back to.
    var closesInto: (Int) -> CGRect? = { _ in nil }
    let onClose: () -> Void
    /// Called when Organize opens, to close what else is in front of it.
    var onOrganize: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isOpen = false
    @State private var isClosing = false
    @State private var closingFrame: CGRect?
    @State private var sheet: Sheet?
    @State private var showsAlbums = false
    /// Set when "New album" is picked in the sheet. An alert can't show under it.
    @State private var wantsNewAlbum = false
    /// Set when "Organize from here" is picked in the details.
    @State private var wantsOrganize = false
    @State private var isNamingAlbum = false
    @State private var newAlbumTitle = ""
    @State private var notice: SorterModel.Notice?
    @State private var isZoomed = false
    /// Hides everything but the photo.
    @State private var hidesBars = false
    /// How far the photo is dragged from its place.
    @State private var pull = CGSize.zero

    /// Goes to 1 as the photo is pulled up or down.
    private var pullProgress: CGFloat { min(1, abs(pull.height) / 300) }
    private var barOpacity: Double {
        isOpen && !hidesBars ? Double(1 - min(1, pullProgress * 3)) : 0
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .opacity(barOpacity)
                .allowsHitTesting(!hidesBars)
                // A zoomed photo goes underneath, and a pulled one over it.
                .zIndex(isZoomed ? 2 : 0)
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
            .overlay(alignment: .bottom) { noticeArea }
            .overlay(alignment: .topTrailing) { albumMenu }
            .zIndex(1)
            Filmstrip(
                count: count, position: position, photo: photo,
                mark: model.marker(marksDeleted: marksDeleted)
            ) { position = $0 }
                .padding(.vertical, 10)
                .background(Theme.page.opacity(isZoomed ? 0.8 : 0).ignoresSafeArea())
                .opacity(barOpacity)
                .allowsHitTesting(!hidesBars)
                .zIndex(isZoomed ? 2 : 0)
        }
        .background(
            Theme.page.opacity(isOpen ? Double(1 - 0.8 * pullProgress) : 0).ignoresSafeArea())
        .allowsHitTesting(isOpen)
        .modifier(ClearBackground())
        .accessibilityAction(.escape) {
            if showsAlbums { showAlbums(false) } else { close() }
        }
        .onChange(of: position) { _ in showAlbums(false) }
        .onAppear {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { isOpen = true }
        }
        .sheet(item: $sheet, onDismiss: finishSheet) { sheet in
            sheetContent(sheet)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .alert("New album", isPresented: $isNamingAlbum) {
            TextField("Album name", text: $newAlbumTitle)
            Button("Cancel", role: .cancel) {}
            Button("Create and add") { addToNewAlbum() }
        } message: {
            Text("This photo or video will be added to it.")
        }
    }

    @ViewBuilder
    private func sheetContent(_ sheet: Sheet) -> some View {
        let current = photo(position)
        switch sheet {
        case .info:
            InfoView(
                asset: current,
                albumNames: model.albumNames(of: current),
                canOrganize: !model.isWorking,
                onOrganize: {
                    wantsOrganize = true
                    self.sheet = nil
                },
                onClose: { self.sheet = nil })
        case .albums:
            AlbumPicker(
                albums: model.albums,
                checkedIDs: Set(model.albums(of: current).map(\.id)),
                onMove: { model.setAlbumOrder($0) },
                onPick: { album in
                    self.sheet = nil
                    setMember(!model.isMember(current, of: album), of: album)
                },
                onNew: {
                    wantsNewAlbum = true
                    self.sheet = nil
                },
                onClose: { self.sheet = nil })
        }
    }

    // MARK: - Albums

    private var actions: some View {
        let current = photo(position)
        return PhotoActions(
            albums: model.albums(of: current),
            isFavorite: model.isFavorite(current),
            isDeleted: model.isDeleted(current),
            isEnabled: !model.isWorking,
            onFavorite: {
                showAlbums(false)
                toggleFavorite()
            },
            onInfo: {
                showAlbums(false)
                sheet = .info
            },
            onAlbums: { showAlbums(!showsAlbums) },
            onDelete: {
                showAlbums(false)
                toggleDeleted()
            })
    }

    /// Under the albums button. Tapping next to it closes it.
    private var albumMenu: some View {
        ZStack(alignment: .topTrailing) {
            if showsAlbums {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { showAlbums(false) }
                    .accessibilityHidden(true)
                PhotoAlbumMenu(
                    albums: model.albums(of: photo(position)),
                    isEnabled: !model.isWorking,
                    onRemove: { setMember(false, of: $0) },
                    onAdd: {
                        showAlbums(false)
                        sheet = .albums
                    })
                    .padding(8)
                    .transition(.opacity)
            }
        }
    }

    private func showAlbums(_ shows: Bool) {
        withAnimation(.easeOut(duration: 0.15)) { showsAlbums = shows }
    }

    private var noticeArea: some View {
        ZStack {
            if let notice {
                NoticeView(notice: notice) { self.notice = nil }
            }
        }
        .padding(.horizontal, 16)
        .animation(.easeOut(duration: 0.2), value: notice)
    }

    private func setMember(_ isMember: Bool, of album: Album) {
        let current = photo(position)
        change(saying: isMember ? "Added to \(album.title)" : "Removed from \(album.title)") {
            await model.setMember(isMember, current, of: album)
        }
    }

    private func toggleFavorite() {
        let current = photo(position)
        let isFavorite = model.isFavorite(current)
        change(saying: isFavorite ? "Removed from favorites" : "Added to favorites") {
            await model.setFavorite(!isFavorite, current)
        }
    }

    private func toggleDeleted() {
        let current = photo(position)
        let isDeleted = model.isDeleted(current)
        let title = Album.deleteTitle
        change(saying: isDeleted ? "Taken out of \(title)" : "Moved to \(title)") {
            await model.setDeleted(!isDeleted, current)
        }
    }

    /// Does what was picked in a sheet, now that it's gone.
    private func finishSheet() {
        if wantsOrganize {
            wantsOrganize = false
            organizeFromHere()
        }
        guard wantsNewAlbum else { return }
        wantsNewAlbum = false
        newAlbumTitle = ""
        isNamingAlbum = true
    }

    private func addToNewAlbum() {
        let current = photo(position)
        let title = newAlbumTitle
        change(saying: "Added to \(title)") {
            await model.add(current, toAlbumTitled: title)
        }
    }

    /// Shows what went wrong, if anything did, and otherwise the message.
    private func change(saying message: String, _ change: @escaping () async -> String?) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Task {
            let problem = await change()
            notice = SorterModel.Notice(text: problem ?? message)
        }
    }

    // MARK: - Photo

    private var header: some View {
        ScreenHeader(
            title: photo(position).creationDate?
                .formatted(date: .long, time: .omitted) ?? "No date",
            subtitle: details,
            onBack: close,
            actions: { actions })
    }

    private var pager: some View {
        SwipePager<EmptyView>(
            count: count,
            position: position,
            photo: photo,
            style: .slides,
            isDeleted: { model.isDeleted($0) },
            isActive: isOpen && sheet == nil && !isNamingAlbum,
            onMove: { position = $0 },
            onPull: { distance in
                // Brings its place in the grid into view before the grid shows.
                if pull == .zero { _ = closesInto(position) }
                pull = distance
            },
            onPullEnd: { isFarEnough in
                if isFarEnough {
                    close()
                } else {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { pull = .zero }
                }
            },
            onZoom: { zoomed in
                withAnimation(.easeOut(duration: 0.2)) {
                    isZoomed = zoomed
                    hidesBars = zoomed
                }
            },
            onTap: {
                // Tapping a video plays it instead.
                guard photo(position).mediaType != .video else { return }
                withAnimation(.easeOut(duration: 0.2)) { hidesBars.toggle() }
            },
            coversScreen: hidesBars,
            allowsZoom: !showsAlbums)
    }

    private func currentZoom(in area: CGRect) -> Zoom {
        if isOpen {
            // A zoomed photo also shows where the bars were.
            let visible = CGSize(width: area.width, height: area.height + (isZoomed ? 800 : 0))
            return Zoom(scale: 1 - 0.3 * pullProgress, offset: pull, visible: visible)
        }
        let gridFrame = isClosing ? closingFrame : openedFrom
        guard !reduceMotion, let gridFrame else {
            return Zoom(
                scale: (reduceMotion ? 1 : 0.92) - 0.3 * pullProgress,
                offset: pull,
                visible: area.size,
                opacity: 0)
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
        leave(into: closesInto(position)) {}
    }

    /// Fades away instead of going back to the grid, because Organize opens.
    private func organizeFromHere() {
        let current = photo(position)
        leave(into: nil) {
            onOrganize()
            model.organize(from: current)
        }
    }

    private func leave(into frame: CGRect?, then finish: @escaping () -> Void) {
        guard isOpen else { return }
        showAlbums(false)
        closingFrame = frame
        isClosing = true
        withAnimation(.easeOut(duration: 0.22)) { isOpen = false }
        Task {
            try? await Task.sleep(nanoseconds: 220_000_000)
            onClose()
            finish()
        }
    }

    /// The time and the albums it's in. The cut corner already shows that it's in the
    /// Delete album.
    private var details: String {
        let current = photo(position)
        var parts: [String] = []
        if let date = current.creationDate {
            parts.append(date.formatted(date: .omitted, time: .shortened))
        }
        let names = model.albums(of: current).map(\.title)
        if !names.isEmpty {
            parts.append(names.joined(separator: ", "))
        } else if !model.isDeleted(current) {
            parts.append("Not in an album")
        }
        return parts.joined(separator: " \u{00B7} ")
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

/// A timeline that opens the tapped photo full screen, or selects it while selecting.
struct BrowsableTimeline: View {
    @ObservedObject var model: SorterModel
    let timeline: PhotoTimeline
    /// The album that's shown. Nil in the Photos tab.
    var album: Album?
    /// Nil while not selecting.
    @Binding var selection: PhotoSelection?
    @AppStorage(PhotoLayout.storageKey) private var layout = PhotoLayout.days
    @State private var notice: SorterModel.Notice?
    @State private var opened: Opened?
    @State private var grid = TimelineGridProxy()

    private struct Opened: Identifiable {
        let id: Int
        let frame: CGRect?
        /// Kept while the viewer is open. The grid's own list can get shorter when
        /// something is deleted, and then positions no longer match.
        let photos: PhotoList
    }

    var body: some View {
        VStack(spacing: 0) {
            TimelineGrid(
                timeline: timeline,
                // Days only make sense in order of date.
                layout: timeline.isByDate ? layout : .grid,
                proxy: grid,
                mark: model.marker(marksDeleted: marksDeleted),
                selectedIDs: selection?.ids,
                onTap: tap,
                onDrag: select)
                .overlay(alignment: .bottom) { noticeArea }
            SelectionBar(model: model, album: album, selection: $selection) { notice = $0 }
        }
        .fullScreenCover(item: $opened) { opened in
            PhotoViewer(
                model: model,
                count: opened.photos.count,
                photo: { opened.photos.object(at: $0) },
                position: opened.id,
                marksDeleted: marksDeleted,
                openedFrom: opened.frame,
                closesInto: { reveal($0, of: opened.photos) },
                onClose: { withoutAnimation { self.opened = nil } })
        }
    }

    /// In the Delete album it's clear that everything is deleted.
    private var marksDeleted: Bool { album?.isDeleteAlbum != true }

    private var noticeArea: some View {
        ZStack {
            if let notice {
                NoticeView(notice: notice) { self.notice = nil }
            }
        }
        .padding(.horizontal, 16)
        .animation(.easeOut(duration: 0.2), value: notice)
    }

    private func tap(_ index: Int) {
        guard selection == nil else {
            selection?.toggle(timeline.photos.object(at: index))
            return
        }
        let frame = grid.frame(ofPhoto: index)
        withoutAnimation { opened = Opened(id: index, frame: frame, photos: timeline.photos) }
    }

    /// Selects everything between where the drag started and the finger. If it started on
    /// something selected, it takes those out instead.
    private func select(_ drag: SelectionDrag) {
        switch drag {
        case .began:
            grid.selectionBeforeDrag = selection
        case .moved(let start, let end):
            let photos = timeline.photos
            guard var new = grid.selectionBeforeDrag, max(start, end) < photos.count else { return }
            let isSelecting = !new.contains(photos.object(at: start))
            for index in min(start, end)...max(start, end) {
                new.set(isSelecting, photos.object(at: index))
            }
            selection = new
        case .ended:
            grid.selectionBeforeDrag = nil
        }
    }

    /// Finds an open photo in the grid. Nil if it's no longer there.
    private func reveal(_ position: Int, of photos: PhotoList) -> CGRect? {
        if photos === timeline.photos { return grid.reveal(photo: position) }
        return timeline.photos.index(of: photos.object(at: position))
            .flatMap { grid.reveal(photo: $0) }
    }
}
