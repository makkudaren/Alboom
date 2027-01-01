import Photos
import SwiftUI

/// Everything in the open group as a grid, with the items that are already in an
/// album dimmed and labelled.
struct BatchView: View {
    private enum Filter {
        case all, unfiled, filed
    }

    private struct Opened: Identifiable {
        let id: Int
    }

    @ObservedObject var model: SorterModel
    let onClose: () -> Void
    @State private var filter = Filter.all
    @State private var items: [PHAsset] = []
    /// The filter that `items` was made with.
    @State private var shownFilter = Filter.all
    @State private var opened: Opened?

    var body: some View {
        let group = model.group
        VStack(spacing: 0) {
            ScreenHeader(
                title: group.id == PhotoGroup.everythingID ? "All photos and videos" : group.title,
                subtitle: "\(group.sorted.formatted()) of \(group.total.formatted()) in an album",
                onClose: onClose)
            Picker("Show", selection: $filter) {
                Text("All \(group.total.formatted())").tag(Filter.all)
                Text("Not in album \(group.unsorted.formatted())").tag(Filter.unfiled)
                Text("In album \(group.sorted.formatted())").tag(Filter.filed)
            }
            .pickerStyle(.segmented)
            .padding(12)

            if items.isEmpty {
                Text(filter == .filed
                    ? "Nothing here is in an album yet."
                    : "Everything here is in an album.")
                    .font(.footnote)
                    .foregroundColor(Theme.secondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                PhotoGrid(
                    count: items.count,
                    photo: { [items] in items[$0] },
                    highlighted: model.current.flatMap { items.firstIndex(of: $0) },
                    albumNames: { model.albumNames(of: $0) },
                    isInDeleteAlbum: { model.isMember($0, of: model.deleteAlbum) },
                    onTap: open)
                    // A new grid per filter, so it scrolls to the current item again.
                    .id(shownFilter)
            }
        }
        .background(Theme.page.ignoresSafeArea())
        .onAppear { updateItems() }
        .onChange(of: filter) { _ in updateItems() }
        .onChange(of: model.loadCount) { _ in updateItems() }
        .fullScreenCover(item: $opened) { opened in
            PhotoViewer(
                count: items.count,
                photo: { [items] in items[$0] },
                position: opened.id,
                albumNames: { model.albumNames(of: $0) },
                onClose: { withoutAnimation { self.opened = nil } })
        }
    }

    /// Goes to the item in Organize, or shows it full screen if it's already
    /// sorted and so isn't part of the batch.
    private func open(_ index: Int) {
        let photo = items[index]
        if model.includeSorted || !model.isSorted(photo) {
            model.jump(to: photo)
            onClose()
        } else {
            withoutAnimation { opened = Opened(id: index) }
        }
    }

    private func updateItems() {
        let all = model.itemsInGroup()
        switch filter {
        case .all: items = all
        case .unfiled: items = all.filter { !model.isSorted($0) }
        case .filed: items = all.filter { model.isSorted($0) }
        }
        shownFilter = filter
    }
}
