import Photos
import SwiftUI

/// The main screen: swipe through the batch, tap an album to file an item.
struct OrganizeView: View {
    private enum Sheet: String, Identifiable {
        case groups, batch, albums, deleteAlbum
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
    @State private var isNamingAlbum = false
    @State private var newAlbumTitle = ""

    var body: some View {
        VStack(spacing: 0) {
            header
            ProgressBar(fraction: model.group.fraction, height: 3)
            infoRow
            photoArea
                .padding(.bottom, 12)
                .overlay(alignment: .bottom) { notice }
            albumStrip
        }
        .background(Theme.page.ignoresSafeArea())
        .sheet(item: $sheet, onDismiss: runPendingAction) { sheet in
            sheetContent(sheet)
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
        HStack(spacing: 6) {
            if let photo = model.current {
                Button {
                    Task { await model.toggleFavorite() }
                } label: {
                    Image(systemName: model.isFavorite(photo) ? "star.fill" : "star")
                        .foregroundColor(model.isFavorite(photo) ? .yellow : Theme.secondaryText)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(model.isFavorite(photo) ? "Remove from favorites" : "Add to favorites")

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
                .padding(.trailing, 10)

                Button {
                    sheet = .batch
                } label: {
                    Label("Grid", systemImage: "square.grid.3x3")
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Show this batch as a grid")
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
                canChange: !model.isWorking && filingID == nil,
                isActive: sheet == nil && model.tab == .organize,
                onMove: { model.move(to: $0) },
                onSwipeUp: { await model.moveToDeleteAlbum() },
                onSwipeDown: { await model.toggleFavorite() },
                endPage: { endPage })
                .clipped()
        }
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
                    Label("Grid", systemImage: "square.grid.2x2")
                        .font(.caption)
                        .foregroundColor(Theme.secondaryText)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Show albums as a grid")
            }
            .padding(.horizontal, 16)

            HStack(spacing: 0) {
                // Stays in place while the albums scroll.
                stripButton("Delete", hint: "Moves this to the Delete album") {
                    stripIcon("trash", color: Theme.danger)
                        .overlay(alignment: .bottomTrailing) {
                            if isInDeleteAlbum { Tick(color: Theme.danger).padding(4) }
                        }
                } action: {
                    if isInDeleteAlbum, let album = model.deleteAlbum {
                        tap(album)
                    } else {
                        fileCurrent { await model.moveToDeleteAlbum() }
                    }
                }
                .accessibilityValue(isInDeleteAlbum ? "Contains this item" : "")
                .padding(.leading, 8)

                Theme.hairline.frame(width: 1, height: 56)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 0) {
                        ForEach(model.albums) { album in
                            let isChecked = model.current.map { model.isMember($0, of: album) } ?? false
                            stripButton(
                                album.title,
                                hint: isChecked ? "Takes this out of the album" : "Adds this to the album"
                            ) {
                                AlbumCover(album: album, isChecked: isChecked)
                                    .frame(width: 48, height: 48)
                            } action: {
                                tap(album)
                            }
                            .accessibilityValue(isChecked ? "Contains this item" : "")
                        }
                        stripButton("New album", hint: "Creates an album for this") {
                            stripIcon("plus", color: Theme.accent)
                        } action: {
                            nameNewAlbum()
                        }
                    }
                    .padding(.trailing, 8)
                }
            }
            .frame(height: 84)
            .disabled(model.current == nil)
            .opacity(model.current == nil ? 0.4 : 1)
            .padding(.bottom, 8)
        }
        .background(Theme.surface)
    }

    private func stripButton<Icon: View>(
        _ title: String,
        hint: String,
        @ViewBuilder icon: () -> Icon,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                icon()
                Text(title)
                    .font(.caption2)
                    .lineLimit(1)
            }
            .frame(width: 72, height: 80)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityLabel(title)
        .accessibilityHint(hint)
    }

    private func stripIcon(_ name: String, color: Color) -> some View {
        Image(systemName: name)
            .foregroundColor(color)
            .frame(width: 48, height: 48)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.pressed))
    }

    private var isInDeleteAlbum: Bool {
        model.current.map { model.isMember($0, of: model.deleteAlbum) } ?? false
    }

    /// The albums the current item is in.
    private var checkedIDs: Set<String> {
        guard let photo = model.current else { return [] }
        return Set(model.albums.filter { model.isMember(photo, of: $0) }.map(\.id))
    }

    /// Adds the current item to an album, or takes it out if it's already there.
    private func tap(_ album: Album) {
        guard let photo = model.current else { return }
        if model.isMember(photo, of: album) {
            Task { await model.remove(from: album) }
        } else {
            fileCurrent { await model.add(to: album) }
        }
    }

    /// Shrinks the photo towards the albums, then files it.
    private func fileCurrent(_ change: @escaping () async -> Void) {
        guard filingID == nil, !model.isWorking, let photo = model.current else { return }
        withAnimation(reduceMotion ? nil : .easeIn(duration: 0.18)) {
            filingID = photo.localIdentifier
        }
        Task {
            try? await Task.sleep(nanoseconds: 180_000_000)
            await change()
            filingID = nil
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
    let onPick: (Album) -> Void
    let onNew: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(
                title: "Sort to album",
                subtitle: checkedIDs.isEmpty
                    ? "Tap an album to add the current item"
                    : "Tap to add. Tap a checked album to take it out.",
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
                AlbumGrid(albums: albums, checkedIDs: checkedIDs, onTap: onPick)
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
