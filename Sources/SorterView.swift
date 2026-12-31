import Photos
import SwiftUI

struct SorterView: View {
    @ObservedObject var model: SorterModel
    @State private var isNamingAlbum = false
    @State private var newAlbumTitle = ""

    var body: some View {
        VStack(spacing: 0) {
            header
            if let photo = model.current {
                sorter(for: photo)
            } else {
                VStack(spacing: 0) { finished }
                    .frame(maxHeight: .infinity)
            }
        }
        .alert("New album", isPresented: $isNamingAlbum) {
            TextField("Album name", text: $newAlbumTitle)
            Button("Cancel", role: .cancel) {}
            Button("Create and add") {
                let title = newAlbumTitle
                Task { await model.fileIntoNewAlbum(titled: title) }
            }
        } message: {
            Text("The current photo will be added to it.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Unsorted photos")
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text(model.queue.count == 1 ? "1 photo left" : "\(model.queue.count) photos left")
                .font(.caption)
                .foregroundColor(Theme.secondaryText)
        }
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .padding(.horizontal, 16)
        .background(Theme.surface.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) { Theme.hairline.frame(height: 1) }
    }

    private func sorter(for photo: PHAsset) -> some View {
        VStack(spacing: 12) {
            VStack(spacing: 8) {
                PhotoView(asset: photo)
                    .id(photo.localIdentifier)
                Text(dateText(for: photo))
                    .font(.caption)
                    .foregroundColor(Theme.secondaryText)
            }
            .padding(12)
            .card()

            stepControls
            albumPicker
        }
        .padding(16)
    }

    private var stepControls: some View {
        HStack(spacing: 8) {
            Button {
                Task { await model.undo() }
            } label: {
                Label("Undo", systemImage: "arrow.uturn.backward")
            }
            .disabled(!model.canUndo)

            Text(model.lastStepText ?? "Pick an album, or skip for now")
                .font(.caption)
                .foregroundColor(Theme.secondaryText)
                .lineLimit(1)
                .frame(maxWidth: .infinity)

            Button("Skip") { model.skip() }
                .disabled(model.isWorking)
        }
        .buttonStyle(SecondaryButtonStyle())
    }

    private var albumPicker: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Add to album")
                    .font(.footnote.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    newAlbumTitle = ""
                    isNamingAlbum = true
                } label: {
                    Label("New album", systemImage: "plus")
                        .font(.footnote.weight(.medium))
                        .frame(minHeight: 44)
                }
                .disabled(model.isWorking)
            }
            .padding(.horizontal, 12)

            Theme.hairline.frame(height: 1)

            if model.albums.isEmpty {
                Text("You have no albums yet. Create one to file this photo.")
                    .font(.footnote)
                    .foregroundColor(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.albums) { album in
                            AlbumRow(album: album) {
                                Task { await model.file(into: album) }
                            }
                        }
                    }
                    .padding(4)
                }
                .disabled(model.isWorking)
            }
        }
        .frame(height: 240)
        .card()
    }

    @ViewBuilder
    private var finished: some View {
        if model.skippedIDs.isEmpty {
            MessageView(
                icon: "checkmark",
                title: "Everything is in an album",
                message: "New photos will show up here until you file them.",
                actionTitle: "Check again"
            ) {
                Task { await model.reload() }
            }
        } else {
            MessageView(
                icon: "tray",
                title: "Only skipped photos are left",
                message: "You skipped \(model.skippedIDs.count) this session. You can go through them now, or next time you open the app.",
                actionTitle: "Review skipped photos"
            ) {
                Task { await model.reviewSkipped() }
            }
        }
        if model.canUndo {
            Button("Undo last step") {
                Task { await model.undo() }
            }
            .buttonStyle(SecondaryButtonStyle())
            .padding(.bottom, 16)
        }
    }

    private func dateText(for photo: PHAsset) -> String {
        photo.creationDate?.formatted(date: .long, time: .shortened) ?? "No date"
    }
}

private struct AlbumRow: View {
    let album: Album
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "folder")
                    .foregroundColor(Theme.secondaryText)
                    .accessibilityHidden(true)
                Text(album.title)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("\(album.count)")
                    .foregroundColor(Theme.secondaryText)
                    .monospacedDigit()
            }
            .font(.footnote)
            .padding(.horizontal, 8)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityLabel("\(album.title), \(album.count) items")
        .accessibilityHint("Adds the current photo to this album")
    }
}
