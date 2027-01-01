import SwiftUI

/// Albums that were combined into one, with what's needed to undo it. Photos only move
/// between albums, so they are never changed or deleted.
struct AlbumCombination: Codable, Equatable {
    struct Source: Codable, Equatable {
        let id: String
        let title: String
        /// In the album's own order.
        let photoIDs: [String]
    }

    let targetID: String
    let targetTitle: String
    let sources: [Source]
    /// What wasn't in the combined album before.
    let addedIDs: [String]
    /// False if it stopped halfway.
    var isFinished = false
}

/// Asks which album to keep, and says what will happen first.
struct CombineView: View {
    private enum Target: Equatable {
        case album(String)
        case new
    }

    @ObservedObject var model: SorterModel
    /// Kept as they were when this opened.
    @State var albums: [Album]
    /// Gets whether the albums were combined.
    let onClose: (Bool) -> Void

    @State private var target: Target?
    @State private var newTitle = ""
    @State private var overlap = (total: 0, shared: 0)
    @State private var isCombining = false
    @State private var problem: String?
    @FocusState private var isNaming: Bool

    /// Nil for a new album.
    private var targetAlbum: Album? {
        albums.first { target == Target.album($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "Combine albums", subtitle: "Choose where everything goes", actions: {
                Button("Cancel") { onClose(false) }
                    .font(.subheadline.weight(.medium))
                    .frame(minWidth: 44, minHeight: 44)
                    .disabled(isCombining)
            })
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    choices
                    summary
                }
                .padding(16)
            }
            .disabled(isCombining)
            VStack(spacing: 12) {
                if let problem {
                    Text(problem)
                        .font(.footnote)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Theme.danger.opacity(0.25))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                Button(action: combine) {
                    ZStack {
                        Text("Combine").opacity(isCombining ? 0 : 1)
                        if isCombining { ProgressView().tint(.white) }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(isCombining)
            }
            .padding(16)
        }
        .background(Theme.page.ignoresSafeArea())
        .interactiveDismissDisabled(isCombining)
        .onAppear {
            guard target == nil else { return }
            // Moves as little as possible.
            if let largest = albums.max(by: { $0.count < $1.count }) {
                target = Target.album(largest.id)
            }
            overlap = model.overlap(of: albums)
        }
    }

    private var choices: some View {
        VStack(spacing: 0) {
            ForEach(albums) { album in
                row(
                    title: album.title,
                    detail: album.count == 1 ? "1 item" : "\(album.count.formatted()) items",
                    target: .album(album.id)
                ) {
                    Thumbnail(asset: album.cover)
                }
                Theme.hairline.frame(height: 1)
            }
            row(title: "New album", detail: "Keeps none of these names", target: .new) {
                Image(systemName: "plus")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.pressed)
            }
            if target == .new {
                TextField("Album name", text: $newTitle)
                    .font(.subheadline)
                    .focused($isNaming)
                    .submitLabel(.done)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(Theme.pressed)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .padding([.horizontal, .bottom], 12)
            }
        }
        .card()
    }

    private func row<Icon: View>(
        title: String, detail: String, target: Target, @ViewBuilder icon: () -> Icon
    ) -> some View {
        let isChosen = self.target == target
        return Button {
            problem = nil
            withAnimation(.easeOut(duration: 0.15)) { self.target = target }
            isNaming = target == .new
        } label: {
            HStack(spacing: 12) {
                icon()
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.footnote.weight(.medium))
                    Text(detail)
                        .font(.caption)
                        .foregroundColor(Theme.secondaryText)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                if isChosen {
                    Tick()
                } else {
                    Circle()
                        .strokeBorder(Theme.border, lineWidth: 1)
                        .frame(width: 20, height: 20)
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(detail)")
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
    }

    private var summary: some View {
        let typed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = targetAlbum?.title ?? typed
        let others = albums.filter { $0.id != targetAlbum?.id }.map(\.title)
        let items = overlap.total == 1 ? "1 item" : "\(overlap.total.formatted()) items"
        return VStack(alignment: .leading, spacing: 12) {
            fact(
                "photo.on.rectangle",
                name.isEmpty
                    ? "The new album will have \(items)."
                    : "\u{201C}\(name)\u{201D} will have \(items).")
            if overlap.shared > 0 {
                fact(
                    "square.on.square",
                    overlap.shared == 1
                        ? "1 of them is in more than one of these albums. It shows up once."
                        : "\(overlap.shared.formatted()) of them are in more than one of these albums. They show up once.")
            }
            fact(
                "folder",
                "\(others.formatted(.list(type: .and))) will be empty. To remove an empty album, delete it in the Photos app.")
            fact("checkmark.shield", "Your photos and videos aren't changed or deleted. You can undo this.")
        }
    }

    private func fact(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon)
                .frame(width: 20)
                .accessibilityHidden(true)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote)
        .foregroundColor(Theme.secondaryText)
    }

    private func combine() {
        isNaming = false
        problem = nil
        isCombining = true
        Task {
            problem = await model.combine(albums, into: targetAlbum, newTitle: newTitle)
            isCombining = false
            if let problem {
                UIAccessibility.post(notification: .announcement, argument: problem)
            } else {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                onClose(true)
            }
        }
    }
}

/// Says which albums were combined, and undoes it.
struct CombinedCard: View {
    @ObservedObject var model: SorterModel
    let combination: AlbumCombination
    @State private var isUndoing = false

    /// The album can have another name by now.
    private var targetTitle: String {
        model.albums.first { $0.id == combination.targetID }?.title ?? combination.targetTitle
    }

    private var title: String {
        guard combination.isFinished else {
            return "Combining into \u{201C}\(targetTitle)\u{201D} stopped halfway"
        }
        let names = combination.sources.map(\.title).formatted(.list(type: .and))
        return "\(names) combined into \u{201C}\(targetTitle)\u{201D}"
    }

    var body: some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.footnote.weight(.medium))
                    .lineLimit(2)
                Text(combination.isFinished
                    ? "You can delete the empty albums in Photos."
                    : "Nothing was lost. Undo it, or combine them again.")
                    .font(.caption)
                    .foregroundColor(Theme.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            if isUndoing {
                ProgressView().frame(width: 88, height: 44)
            } else {
                Button("Undo") {
                    isUndoing = true
                    Task {
                        await model.undoCombination()
                        isUndoing = false
                    }
                }
                .font(.footnote.weight(.medium))
                .frame(minWidth: 44, minHeight: 44)
                Button {
                    model.forgetCombination()
                } label: {
                    Image(systemName: "xmark")
                        .font(.footnote)
                        .foregroundColor(Theme.secondaryText)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Close")
            }
        }
        .disabled(model.isWorking)
        .padding(.leading, 12)
        .padding(.vertical, 8)
        .card()
    }
}
