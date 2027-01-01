import Photos
import SwiftUI

/// The main screen: swipe through the batch, tap an album to file an item.
struct OrganizeView: View {
    private enum Sheet: String, Identifiable {
        case groups, batch, albums, deleteAlbum, info
        var id: String { rawValue }
    }

    /// Picked in a sheet and carried out once the sheet has closed, because
    /// alerts and animations can't show underneath it.
    private enum PendingAction {
        case tap(Album)
        case newAlbum
        case putBack(Set<String>)
    }

    @ObservedObject var model: SorterModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sheet: Sheet?
    @State private var pending: PendingAction?
    @State private var filingID: String?
    /// Where the album it goes to is on screen.
    @State private var filingX: CGFloat?
    @State private var isNamingAlbum = false
    @State private var newAlbumTitle = ""

    var body: some View {
        VStack(spacing: 0) {
            header
            ProgressBar(fraction: model.group.fraction, height: 3)
            infoRow
            if model.group.total > 0 { filmstrip }
            photoArea
                .overlay(alignment: .bottom) {
                    ZStack { notice }
                        .animation(.easeOut(duration: 0.2), value: model.notice)
                }
            albumStrip
        }
        .background(Theme.page.ignoresSafeArea())
        .sheet(item: $sheet, onDismiss: runPendingAction) { sheet in
            sheetContent(sheet)
                .presentationDetents(sheet == .info ? [.medium, .large] : [.large])
                .presentationDragIndicator(.visible)
        }
        .alert("New album", isPresented: $isNamingAlbum) {
            TextField("Album name", text: $newAlbumTitle)
            Button("Cancel", role: .cancel) {}
            Button("Create and add") {
                let title = newAlbumTitle
                fileCurrent { await model.add(toAlbumTitled: title) }
            }
        } message: {
            Text("The current photo or video will be added to it.")
        }
    }

    @ViewBuilder
    private var notice: some View {
        if let notice = model.notice {
            Text(notice.text)
                .font(.footnote.weight(.medium))
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .frame(height: 40)
                .background(RoundedRectangle(cornerRadius: 8).fill(.black))
                .padding(.bottom, 12)
                .allowsHitTesting(false)
                .task(id: notice.id) {
                    UIAccessibility.post(notification: .announcement, argument: notice.text)
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    // A newer notice cancels this task and gets its own time.
                    if !Task.isCancelled { model.notice = nil }
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
    }

    // MARK: - Header

    private var header: some View {
        // Layered, so the pill stays centred whatever is beside it.
        ZStack {
            Button {
                sheet = .groups
            } label: {
                HStack(spacing: 6) {
                    Text(model.batchTitle)
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                }
                .padding(.horizontal, 16)
                .frame(height: 36)
                .background(Capsule().fill(Theme.pressed))
                .frame(minHeight: 44)
            }
            .accessibilityHint("Choose what to sort")
            .padding(.horizontal, 76)

            HStack {
                Button {
                    model.tab = .home
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.footnote.weight(.semibold))
                        Text("Home")
                            .font(.footnote.weight(.medium))
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Back to home")

                Spacer()

                Button {
                    sheet = .deleteAlbum
                } label: {
                    Image(systemName: "trash")
                        .frame(width: 44, height: 44)
                        .overlay(alignment: .topTrailing) { deleteBadge }
                        .bumps(when: model.deleteCount)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Delete album, \(model.deleteCount) items")
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .frame(height: 56)
    }

    @ViewBuilder
    private var deleteBadge: some View {
        if model.deleteCount > 0 {
            Text(model.deleteCount > 999 ? "999+" : "\(model.deleteCount)")
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(.white)
                .padding(.horizontal, 5)
                .frame(minWidth: 18, minHeight: 18)
                .background(Capsule().fill(Theme.danger))
                .fixedSize()
                .offset(x: 2, y: 2)
        }
    }

    private var infoRow: some View {
        HStack(spacing: 2) {
            if let photo = model.current {
                Button {
                    Task { await model.toggleFavorite() }
                } label: {
                    Image(systemName: model.isFavorite(photo) ? "star.fill" : "star")
                        .foregroundColor(model.isFavorite(photo) ? .yellow : Theme.secondaryText)
                        .bumps(when: model.isFavorite(photo))
                        // Going to another photo isn't a change to this one.
                        .id(photo.localIdentifier)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(model.isFavorite(photo) ? "Remove from favorites" : "Add to favorites")

                Button {
                    sheet = .info
                } label: {
                    Image(systemName: "info.circle")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Show details")

                VStack(alignment: .leading, spacing: 1) {
                    Text("\((model.position + 1).formatted()) / \(model.queue.count.formatted())")
                        .font(.caption.weight(.medium))
                        .foregroundColor(.primary)
                    if let date = photo.creationDate {
                        Text(date.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption2)
                    }
                }
                .monospacedDigit()
                .lineLimit(1)
            }
            Spacer(minLength: 4)
            if model.group.total > 0 {
                CompactSwitch(title: "Include sorted", isOn: model.includeSorted) {
                    model.setIncludeSorted($0)
                }
                .fixedSize()
            }
        }
        .font(.caption)
        .foregroundColor(Theme.secondaryText)
        .padding(.leading, 12)
        .padding(.trailing, 16)
        .frame(height: 44)
    }

    // MARK: - Photo

    @ViewBuilder
    private var photoArea: some View {
        if model.queue.isEmpty {
            VStack(spacing: 0) {
                MessageView(
                    icon: "checkmark",
                    title: "Nothing left to sort here",
                    message: "Everything in this batch is in an album.",
                    actionTitle: "Choose something else"
                ) {
                    sheet = .groups
                }
                if model.group.total > 0 {
                    Button("Show sorted ones") { model.setIncludeSorted(true) }
                        .font(.footnote.weight(.medium))
                        .frame(minHeight: 44)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            SwipePager(
                count: model.queue.count,
                position: model.position,
                photo: { [queue = model.queue] in queue[$0] },
                albumNames: { model.albumNames(of: $0) },
                filingID: filingID,
                filingX: filingX,
                canChange: !model.isWorking && filingID == nil,
                isActive: sheet == nil && model.tab == .organize,
                onMove: move,
                onSwipeUp: { photo in
                    // Undo or the filmstrip may have changed the current item
                    // while this one was sliding away.
                    guard model.current == photo else { return false }
                    return await model.moveToDeleteAlbum()
                },
                onSwipeDown: { await model.toggleFavorite() },
                endPage: { endPage })
                .clipped()
        }
    }

    /// Ignored while an item is flying to an album, so the right one is filed.
    private func move(to position: Int) {
        if filingID == nil { model.move(to: position) }
    }

    private var filmstrip: some View {
        HStack(spacing: 0) {
            Filmstrip(
                count: model.queue.count,
                position: model.position,
                photo: { [queue = model.queue] in queue[$0] },
                isSorted: { model.isSorted($0) },
                onTap: move)
            Theme.hairline.frame(width: 1, height: 36)
            Button {
                sheet = .batch
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: "square.grid.3x3")
                    Text("See all").font(.caption2.weight(.medium))
                }
                .foregroundColor(Theme.accent)
                .frame(width: 56, height: 50)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("See all in this batch")
        }
        .padding(.bottom, 10)
    }

    private var endPage: some View {
        MessageView(
            icon: "tray",
            title: "You've reached the end",
            message: (model.includeSorted
                ? "You've gone through all \(model.queue.count.formatted())."
                : "\(model.queue.count.formatted()) skipped in this batch.")
                + " Swipe right to go back, or start again from the first one.",
            actionTitle: "Start again"
        ) {
            model.move(to: 0)
        }
    }

    // MARK: - Albums

    private var albumStrip: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Sort to album")
                    .font(.footnote.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    Task { await model.undo() }
                } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                        .font(.caption)
                        .foregroundColor(.primary)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .disabled(!model.canUndo)
                .opacity(model.canUndo ? 1 : 0.4)
                .padding(.trailing, 16)

                Button {
                    sheet = .albums
                } label: {
                    Label("Reorder", systemImage: "arrow.up.arrow.down")
                        .font(.caption)
                        .foregroundColor(Theme.secondaryText)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Reorder albums")
                .accessibilityHint("Shows all albums. You can also add to one there")
            }
            .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(model.albums) { album in
                        let isChecked = model.current.map { model.isMember($0, of: album) } ?? false
                        stripButton(
                            album.title,
                            count: album.count,
                            value: isChecked ? "Contains this item" : "",
                            hint: isChecked ? "Takes this out of the album" : "Adds this to the album"
                        ) {
                            AlbumCover(album: album, isChecked: isChecked)
                                .frame(width: 48, height: 48)
                                .bumps(when: album.count)
                        } action: { x in
                            tap(album, at: x)
                        }
                    }
                    stripButton("New album", hint: "Creates an album for this") {
                        stripIcon("plus", color: Theme.accent)
                    } action: { _ in
                        nameNewAlbum()
                    }
                }
                .padding(.horizontal, 8)
            }
            .frame(height: 92)
            .disabled(model.current == nil)
            .opacity(model.current == nil ? 0.4 : 1)
            .padding(.bottom, 8)
        }
        .background(Theme.surface)
    }

    /// The action gets how far across the screen the button is.
    private func stripButton<Icon: View>(
        _ title: String,
        count: Int? = nil,
        value: String = "",
        hint: String,
        @ViewBuilder icon: () -> Icon,
        action: @escaping (CGFloat) -> Void
    ) -> some View {
        let iconView = icon()
        return GeometryReader { proxy in
            Button {
                action(proxy.frame(in: .global).midX)
            } label: {
                VStack(spacing: 0) {
                    iconView
                        .padding(.bottom, 4)
                    Text(title)
                        .font(.caption2)
                    if let count {
                        Text(count.formatted())
                            .font(.system(size: 10))
                            .monospacedDigit()
                            .foregroundColor(Theme.secondaryText)
                            .contentTransition(.numericText())
                            .animation(.easeOut(duration: 0.2), value: count)
                    }
                }
                .lineLimit(1)
                .padding(.top, 4)
                .frame(width: 72, height: 88, alignment: .top)
                .contentShape(Rectangle())
            }
            .buttonStyle(RowButtonStyle())
            .accessibilityLabel(count.map { "\(title), \($0) items" } ?? title)
            .accessibilityValue(value)
            .accessibilityHint(hint)
        }
        .frame(width: 72, height: 88)
    }

    private func stripIcon(_ name: String, color: Color) -> some View {
        Image(systemName: name)
            .foregroundColor(color)
            .frame(width: 48, height: 48)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.pressed))
    }

    /// The albums the current item is in.
    private var checkedIDs: Set<String> {
        guard let photo = model.current else { return [] }
        return Set(model.albums.filter { model.isMember(photo, of: $0) }.map(\.id))
    }

    /// Adds the current item to an album, or takes it out if it's already there.
    private func tap(_ album: Album, at x: CGFloat? = nil) {
        guard let photo = model.current else { return }
        if model.isMember(photo, of: album) {
            Task { await model.remove(from: album) }
        } else {
            fileCurrent(towards: x) { await model.add(to: album) }
        }
    }

    /// Shrinks the photo into its album, then files it.
    private func fileCurrent(
        towards x: CGFloat? = nil, _ change: @escaping () async -> Void
    ) {
        guard filingID == nil, !model.isWorking, let photo = model.current else { return }
        filingX = x
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(reduceMotion ? nil : .easeIn(duration: 0.2)) {
            filingID = photo.localIdentifier
        }
        Task {
            try? await Task.sleep(nanoseconds: 200_000_000)
            // Undo may have changed the current item in the meantime.
            if model.current == photo { await change() }
            // Brings the photo back if it couldn't be filed.
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { filingID = nil }
        }
    }

    private func nameNewAlbum() {
        newAlbumTitle = ""
        isNamingAlbum = true
    }

    // MARK: - Sheets

    @ViewBuilder
    private func sheetContent(_ sheet: Sheet) -> some View {
        switch sheet {
        case .groups:
            OverviewView(model: model, onClose: { self.sheet = nil })
        case .batch:
            BatchView(model: model, onClose: { self.sheet = nil })
        case .albums:
            AlbumPicker(
                albums: model.albums,
                checkedIDs: checkedIDs,
                onMove: { model.setAlbumOrder($0) },
                onPick: { album in
                    pending = .tap(album)
                    self.sheet = nil
                },
                onNew: {
                    pending = .newAlbum
                    self.sheet = nil
                },
                onClose: { self.sheet = nil })
        case .deleteAlbum:
            DeleteAlbumView(
                albumID: model.deleteAlbum?.id,
                onPutBack: { ids in
                    pending = .putBack(ids)
                    self.sheet = nil
                },
                onClose: { self.sheet = nil })
        case .info:
            if let photo = model.current {
                InfoView(
                    asset: photo,
                    albumNames: model.albumNames(of: photo),
                    onClose: { self.sheet = nil })
            }
        }
    }

    private func runPendingAction() {
        let action = pending
        pending = nil
        switch action {
        case .tap(let album):
            tap(album)
        case .newAlbum:
            nameNewAlbum()
        case .putBack(let ids):
            Task { await model.putBack(photoIDs: ids) }
        case nil:
            break
        }
    }
}

private struct AlbumPicker: View {
    let albums: [Album]
    let checkedIDs: Set<String>
    let onMove: ([String]) -> Void
    let onPick: (Album) -> Void
    let onNew: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(
                title: "Albums",
                subtitle: checkedIDs.isEmpty
                    ? "Tap to add. Hold and drag to reorder."
                    : "Tap to add or take out. Hold and drag to reorder.",
                onClose: onClose)
            if albums.isEmpty {
                MessageView(
                    icon: "folder",
                    title: "No albums yet",
                    message: "Create one to file the current item.",
                    actionTitle: "New album",
                    action: onNew)
                    .frame(maxHeight: .infinity)
            } else {
                AlbumGrid(albums: albums, checkedIDs: checkedIDs, onTap: onPick, onMove: onMove)
                Button(action: onNew) {
                    Label("New album", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())
                .padding(16)
            }
        }
        .background(Theme.page.ignoresSafeArea())
    }
}
