import SwiftUI

/// Albums as covers with a name and count. Tap one to pick it, or hold and drag
/// it to change the order. Uses a collection view, because a SwiftUI grid can't
/// rearrange its items by dragging.
struct AlbumGrid: UIViewRepresentable {
    let albums: [Album]
    /// Albums to show with a check.
    var checkedIDs: Set<String> = []
    /// What VoiceOver says about the check.
    var checkedText = "Contains this item"
    let onTap: (Album) -> Void
    /// Gets the albums' identifiers in their new order.
    let onMove: ([String]) -> Void

    func makeUIView(context: Context) -> AlbumGridView {
        AlbumGridView(frame: .zero)
    }

    func updateUIView(_ view: AlbumGridView, context: Context) {
        view.onTap = onTap
        view.onMove = onMove
        view.checkedText = checkedText
        view.show(albums, checkedIDs: checkedIDs)
    }
}

final class AlbumGridView: UIView {
    var onTap: (Album) -> Void = { _ in }
    var onMove: ([String]) -> Void = { _ in }
    var checkedText = ""

    private static let columns: CGFloat = 3
    private static let margin: CGFloat = 16
    private static let gap: CGFloat = 12
    /// How close to the top or bottom a dragged album makes the grid scroll.
    private static let edge: CGFloat = 72
    private static let cellID = "album"

    private let layout = AlbumLayout()
    private let collection: UICollectionView
    private let press = UILongPressGestureRecognizer()

    private var albums: [Album] = []
    private var checkedIDs: Set<String> = []
    /// From the finger to the middle of the dragged album. Nil when none is dragged.
    private var grip: CGPoint?
    private var scrolling: CADisplayLink?

    override init(frame: CGRect) {
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: frame)

        layout.minimumInteritemSpacing = Self.gap
        layout.minimumLineSpacing = 16
        layout.sectionInset = UIEdgeInsets(
            top: Self.margin, left: Self.margin, bottom: Self.margin, right: Self.margin)
        collection.backgroundColor = .clear
        collection.alwaysBounceVertical = true
        collection.contentInsetAdjustmentBehavior = .never
        collection.dataSource = self
        collection.delegate = self
        collection.register(UICollectionViewCell.self, forCellWithReuseIdentifier: Self.cellID)
        addSubview(collection)

        press.minimumPressDuration = 0.3
        press.addTarget(self, action: #selector(pressChanged))
        collection.addGestureRecognizer(press)
    }

    required init?(coder: NSCoder) {
        fatalError("Only made in code")
    }

    func show(_ albums: [Album], checkedIDs: Set<String>) {
        // Nothing may move underneath an album that is being dragged.
        guard grip == nil, albums != self.albums || checkedIDs != self.checkedIDs else { return }
        let hasSameAlbums = albums == self.albums
        self.albums = albums
        self.checkedIDs = checkedIDs
        if hasSameAlbums {
            // Keeps the covers, so they don't flash when one is checked.
            collection.reconfigureItems(
                at: albums.indices.map { IndexPath(item: $0, section: 0) })
        } else {
            collection.reloadData()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard collection.frame != bounds else { return }
        collection.frame = bounds
        let gaps = 2 * Self.margin + (Self.columns - 1) * Self.gap
        let width = max(1, floor((bounds.width - gaps) / Self.columns))
        layout.itemSize = CGSize(width: width, height: width + AlbumTile.textHeight)
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil { stopScrolling() }
    }

    // MARK: - Dragging

    @objc private func pressChanged() {
        switch press.state {
        case .began:
            begin(at: press.location(in: collection))
        case .changed:
            followFinger()
        case .ended:
            guard grip != nil else { return }
            stopScrolling()
            collection.endInteractiveMovement()
            grip = nil
        default:
            guard grip != nil else { return }
            stopScrolling()
            collection.cancelInteractiveMovement()
            grip = nil
        }
    }

    private func begin(at point: CGPoint) {
        guard let path = collection.indexPathForItem(at: point),
              let center = layout.layoutAttributesForItem(at: path)?.center,
              collection.beginInteractiveMovementForItem(at: path)
        else { return }
        grip = CGPoint(x: center.x - point.x, y: center.y - point.y)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        followFinger()

        let link = CADisplayLink(target: self, selector: #selector(scrollAtEdge))
        link.add(to: .main, forMode: .common)
        scrolling = link
    }

    private func followFinger() {
        guard let grip else { return }
        let point = press.location(in: collection)
        collection.updateInteractiveMovementTargetPosition(
            CGPoint(x: point.x + grip.x, y: point.y + grip.y))
    }

    /// Scrolls while an album is held near the top or bottom, faster near the edge.
    @objc private func scrollAtEdge() {
        guard grip != nil else { return }
        let y = press.location(in: self).y
        var speed: CGFloat = 0
        if y < Self.edge { speed = y / Self.edge - 1 }
        if y > bounds.height - Self.edge { speed = 1 - (bounds.height - y) / Self.edge }
        let lowest = max(0, collection.contentSize.height - collection.bounds.height)
        let offset = collection.contentOffset.y
        let target = min(lowest, max(0, offset + min(1, max(-1, speed)) * 10))
        guard target != offset else { return }
        collection.contentOffset = CGPoint(x: 0, y: target)
        followFinger()
    }

    private func stopScrolling() {
        scrolling?.invalidate()
        scrolling = nil
    }

    private func move(from index: Int, to target: Int) {
        guard albums.indices.contains(index), albums.indices.contains(target), index != target
        else { return }
        albums.insert(albums.remove(at: index), at: target)
        onMove(albums.map(\.id))
    }

    /// For VoiceOver, which can't drag.
    private func move(_ album: Album, by distance: Int) {
        guard let index = albums.firstIndex(where: { $0.id == album.id }) else { return }
        move(from: index, to: index + distance)
        collection.reloadData()
    }
}

extension AlbumGridView: UICollectionViewDataSource, UICollectionViewDelegate {
    func collectionView(
        _ collectionView: UICollectionView, numberOfItemsInSection section: Int
    ) -> Int {
        albums.count
    }

    func collectionView(
        _ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath
    ) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: Self.cellID, for: indexPath)
        let album = albums[indexPath.item]
        let checkedText = checkedIDs.contains(album.id) ? self.checkedText : nil
        // Runs again when the cell is pressed or let go.
        cell.configurationUpdateHandler = { [weak self] cell, state in
            cell.contentConfiguration = UIHostingConfiguration {
                AlbumTile(album: album, checkedText: checkedText, isPressed: state.isHighlighted)
                    .accessibilityAction { self?.onTap(album) }
                    .accessibilityAction(named: "Move earlier") { self?.move(album, by: -1) }
                    .accessibilityAction(named: "Move later") { self?.move(album, by: 1) }
            }
            .margins(.all, 0)
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        onTap(albums[indexPath.item])
    }

    func collectionView(
        _ collectionView: UICollectionView, canMoveItemAt indexPath: IndexPath
    ) -> Bool {
        true
    }

    func collectionView(
        _ collectionView: UICollectionView,
        moveItemAt sourceIndexPath: IndexPath,
        to destinationIndexPath: IndexPath
    ) {
        move(from: sourceIndexPath.item, to: destinationIndexPath.item)
    }
}

/// Lifts the album that is being dragged above the others.
private final class AlbumLayout: UICollectionViewFlowLayout {
    override func layoutAttributesForInteractivelyMovingItem(
        at indexPath: IndexPath, withTargetPosition position: CGPoint
    ) -> UICollectionViewLayoutAttributes {
        let attributes = super.layoutAttributesForInteractivelyMovingItem(
            at: indexPath, withTargetPosition: position)
        attributes.transform = CGAffineTransform(scaleX: 1.08, y: 1.08)
        attributes.alpha = 0.9
        return attributes
    }
}

private struct AlbumTile: View {
    private static let spacing: CGFloat = 4

    /// The room needed under the cover.
    static var textHeight: CGFloat {
        ceil(UIFont.preferredFont(forTextStyle: .footnote).lineHeight)
            + ceil(UIFont.preferredFont(forTextStyle: .caption1).lineHeight)
            + 2 * spacing
    }

    let album: Album
    /// Nil if the album isn't checked.
    let checkedText: String?
    let isPressed: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            AlbumCover(album: album, isChecked: checkedText != nil)
            Text(album.title)
                .font(.footnote.weight(.medium))
                .foregroundColor(.primary)
            Text(album.count.formatted())
                .font(.caption)
                .foregroundColor(Theme.secondaryText)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .scaleEffect(isPressed ? 0.96 : 1)
        .animation(.easeOut(duration: 0.12), value: isPressed)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(album.title), \(album.count) items")
        .accessibilityValue(checkedText ?? "")
    }
}
