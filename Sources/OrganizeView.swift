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
        case file(Album)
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
                fileCurrent { await model.fileIntoAlbum(titled: title) }
            }
        } message: {
            Text("The current photo or video will be added to it.")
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
                    Text(model.group.title)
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

                Text(infoText(for: photo))
                    .monospacedDigit()
                    .lineLimit(1)
            }
            Spacer()
            if !model.queue.isEmpty {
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

    private func infoText(for photo: PHAsset) -> String {
        let place = "\((model.position + 1).formatted()) / \(model.queue.count.formatted())"
        guard let date = photo.creationDate else { return place }
        return "\(place) \u{00B7} \(date.formatted(date: .abbreviated, time: .omitted))"
    }

    // MARK: - Photo

    @ViewBuilder
    private var photoArea: some View {
        if model.queue.isEmpty {
            MessageView(
                icon: "checkmark",
                title: "Nothing left to sort here",
                message: "Everything in this batch is in an album.",
                actionTitle: "Choose something else"
            ) {
                sheet = .groups
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            SwipePager(
                count: model.queue.count,
                position: model.position,
                photo: { [queue = model.queue] in queue[$0] },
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
            message: "\(model.queue.count.formatted()) skipped in this batch. Swipe right to go back, or start again from the first one.",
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
                } action: {
                    fileCurrent { await model.moveToDeleteAlbum() }
                }
                .padding(.leading, 8)

                Theme.hairline.frame(width: 1, height: 56)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 0) {
                        ForEach(model.albums) { album in
                            stripButton(album.title, hint: "Adds this to the album") {
                                Thumbnail(asset: album.cover)
                                    .frame(width: 48, height: 48)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            } action: {
                                fileCurrent { await model.file(into: album) }
                            }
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
            VStack(spacing: 0) {
                ScreenHeader(
                    title: model.group.title,
                    subtitle: "\(model.queue.count.formatted()) left in this batch. Tap one to jump to it.",
                    onClose: { self.sheet = nil })
                PhotoGrid(
                    count: model.queue.count,
                    photo: { [queue = model.queue] in queue[$0] },
                    highlighted: model.position
                ) { index in
                    model.move(to: index)
                    self.sheet = nil
                }
            }
            .background(Theme.page.ignoresSafeArea())
        case .albums:
            AlbumPicker(
                albums: model.albums,
                onPick: { album in
                    pending = .file(album)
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
        case .file(let album):
            fileCurrent { await model.file(into: album) }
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
    let onPick: (Album) -> Void
    let onNew: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(
                title: "Sort to album",
                subtitle: "Tap an album to add the current item",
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
                AlbumGrid(albums: albums, onTap: onPick)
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
