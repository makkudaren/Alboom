import Combine
import Photos
import SwiftUI

/// How a timeline is laid out. The choice is kept on the device.
enum PhotoLayout: String {
    /// Four across, with a title for every day and month.
    case days
    /// Three across without titles, like the grid in Apple's Photos app.
    case grid

    static let storageKey = "photoLayout"

    var columns: Int { self == .days ? 4 : 3 }
}

/// Finds photos in a timeline on screen, for the viewer that opens from it.
final class TimelineGridProxy {
    fileprivate weak var view: TimelineGridView?
    /// What was selected before the drag that is going on.
    var selectionBeforeDrag: PhotoSelection?

    /// Where a photo is in the window.
    @MainActor
    func frame(ofPhoto index: Int) -> CGRect? {
        view?.frame(ofPhoto: index)
    }

    /// Scrolls to a photo if it's out of view, and returns where it is.
    @MainActor
    func reveal(photo index: Int) -> CGRect? {
        view?.reveal(photo: index)
        return view?.frame(ofPhoto: index)
    }
}

/// Dragging across photos to select them. Gets where it started and where the finger is.
enum SelectionDrag {
    case began
    case moved(from: Int, to: Int)
    case ended
}

/// A timeline of photos with a handle at the side for scrolling through time. Uses a
/// collection view, because a SwiftUI grid can't jump to an exact place in a large library.
struct TimelineGrid: UIViewRepresentable {
    let timeline: PhotoTimeline
    let layout: PhotoLayout
    let proxy: TimelineGridProxy
    let mark: (PHAsset) -> PhotoMark
    /// Nil while not selecting.
    let selectedIDs: Set<String>?
    let onTap: (Int) -> Void
    let onDrag: (SelectionDrag) -> Void

    func makeUIView(context: Context) -> TimelineGridView {
        let view = TimelineGridView(frame: .zero)
        proxy.view = view
        return view
    }

    func updateUIView(_ view: TimelineGridView, context: Context) {
        view.onTap = onTap
        view.onDrag = onDrag
        view.mark = mark
        view.selectedIDs = selectedIDs
        view.show(timeline, as: layout)
        view.updateMarks()
    }
}

final class TimelineGridView: UIView {
    var onTap: (Int) -> Void = { _ in }
    var onDrag: (SelectionDrag) -> Void = { _ in }
    var mark: (PHAsset) -> PhotoMark = { _ in .plain }
    var selectedIDs: Set<String>? {
        didSet {
            let isSelecting = selectedIDs != nil
            if selectPan.isEnabled != isSelecting { selectPan.isEnabled = isSelecting }
        }
    }

    private static let spacing: CGFloat = 2
    private static let handleSize = CGSize(width: 44, height: 56)
    private static let photoID = "photo"
    private static let headerID = "header"

    private let layout = UICollectionViewFlowLayout()
    private let collection: UICollectionView
    private let selectPan = UIPanGestureRecognizer()
    /// Where a drag to select started, and the last photo it reached.
    private var dragStart: Int?
    private var dragEnd: Int?
    /// Scrolls while a drag is held near the top or bottom.
    private var autoScroll: CADisplayLink?
    private let handle = UIView()
    private let dateLabel = UILabel()

    /// A day, or the whole timeline when it isn't split into days.
    private struct Section {
        let day: PhotoDay?
        let range: Range<Int>
        let top: CGFloat
        let headerHeight: CGFloat
    }

    private var timeline = PhotoTimeline()
    private var style = PhotoLayout.days
    private var sections: [Section] = []
    /// The width and height of a photo.
    private var side: CGFloat = 0
    /// Where on the handle the finger is, from its middle. Nil when it isn't held.
    private var grip: CGFloat?
    private var hiding: Task<Void, Never>?
    /// Where the grid was when the last new row appeared, to tell fast scrolling.
    private var lastOffset: CGFloat = 0
    private var isPassing = false

    override init(frame: CGRect) {
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: frame)

        layout.minimumLineSpacing = Self.spacing
        layout.minimumInteritemSpacing = Self.spacing
        collection.backgroundColor = .clear
        collection.showsVerticalScrollIndicator = false
        collection.contentInsetAdjustmentBehavior = .never
        collection.dataSource = self
        collection.delegate = self
        collection.register(ThumbnailCell.self, forCellWithReuseIdentifier: Self.photoID)
        collection.register(
            UICollectionViewCell.self,
            forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
            withReuseIdentifier: Self.headerID)
        addSubview(collection)
        addHandle()

        selectPan.addTarget(self, action: #selector(dragSelection))
        selectPan.maximumNumberOfTouches = 1
        selectPan.isEnabled = false
        selectPan.delegate = self
        addGestureRecognizer(selectPan)
        // Scrolling only waits until it's clear that the drag isn't a sideways one.
        collection.panGestureRecognizer.require(toFail: selectPan)
    }

    required init?(coder: NSCoder) {
        fatalError("Only made in code")
    }

    func show(_ timeline: PhotoTimeline, as style: PhotoLayout) {
        let isNewStyle = style != self.style
        guard isNewStyle || timeline.photos !== self.timeline.photos else { return }
        let offset = collection.contentOffset.y
        // Keeps the same photos on screen in the other layout.
        let first = isNewStyle && offset > 0 ? photo(at: offset + side / 2) : nil
        let old = isNewStyle && window != nil ? collection.snapshotView(afterScreenUpdates: false) : nil

        self.timeline = timeline
        self.style = style
        updateSizes()
        collection.reloadData()

        if let first, first < timeline.photos.count {
            collection.layoutIfNeeded()
            collection.contentOffset = CGPoint(x: 0, y: min(top(ofPhoto: first), scrollableHeight))
            isPassing = false
        }
        if let old {
            old.frame = collection.frame
            insertSubview(old, aboveSubview: collection)
            UIView.animate(withDuration: 0.2) {
                old.alpha = 0
            } completion: { _ in
                old.removeFromSuperview()
            }
        }
    }

    /// Previews that come into view later get theirs at that moment.
    func updateMarks() {
        for path in collection.indexPathsForVisibleItems {
            guard let cell = collection.cellForItem(at: path) else { continue }
            updateMark(of: cell, at: path)
        }
    }

    private func updateMark(of cell: UICollectionViewCell, at path: IndexPath) {
        // The grid may still be showing cells of an older, longer list.
        guard sections.indices.contains(path.section),
              path.item < sections[path.section].range.count
        else { return }
        let photo = timeline.photos.object(at: photoIndex(at: path))
        (cell as? ThumbnailCell)?.show(mark(photo))
        (cell as? ThumbnailCell)?.show(
            isSelected: selectedIDs?.contains(photo.localIdentifier) == true)
    }

    fileprivate func frame(ofPhoto index: Int) -> CGRect? {
        guard let path = indexPath(ofPhoto: index),
              let cell = layout.layoutAttributesForItem(at: path)
        else { return nil }
        return collection.convert(cell.frame, to: nil)
    }

    fileprivate func reveal(photo index: Int) {
        guard let path = indexPath(ofPhoto: index),
              let cell = layout.layoutAttributesForItem(at: path),
              !collection.bounds.insetBy(dx: -1, dy: -1).contains(cell.frame)
        else { return }
        collection.scrollToItem(at: path, at: .centeredVertically, animated: false)
        isPassing = false
        collection.layoutIfNeeded()
    }

    // MARK: - Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        if collection.frame != bounds {
            collection.frame = bounds
            updateSizes()
        }
        placeHandle()
    }

    private func updateSizes() {
        let columns = style.columns
        let gaps = CGFloat(columns - 1) * Self.spacing
        // Whole pixels, so a full row always fits.
        let scale = max(1, traitCollection.displayScale)
        side = max(1, floor((bounds.width - gaps) / CGFloat(columns) * scale) / scale)
        layout.itemSize = CGSize(width: side, height: side)

        var top: CGFloat = 0
        sections = []
        func add(_ day: PhotoDay?, _ range: Range<Int>) {
            let headerHeight = day.map { DayHeader.height(of: $0) } ?? 0
            sections.append(Section(day: day, range: range, top: top, headerHeight: headerHeight))
            let rows = CGFloat((range.count + columns - 1) / columns)
            top += headerHeight + rows * side + (rows - 1) * Self.spacing
        }
        if style == .days {
            for day in timeline.days { add(day, day.range) }
        } else if timeline.photos.count > 0 {
            add(nil, 0..<timeline.photos.count)
        }
    }

    /// The last section that `isBefore` is true for. They're in order, so it's
    /// true for the first ones and false for the rest.
    private func lastSection(where isBefore: (Section) -> Bool) -> Int {
        var low = 0
        var high = sections.count
        while low < high {
            let middle = (low + high) / 2
            if isBefore(sections[middle]) { low = middle + 1 } else { high = middle }
        }
        return max(0, low - 1)
    }

    /// The first photo in the row at a height.
    private func photo(at y: CGFloat) -> Int? {
        guard !sections.isEmpty else { return nil }
        let section = sections[lastSection(where: { $0.top <= y })]
        let row = max(0, Int((y - section.top - section.headerHeight) / (side + Self.spacing)))
        return min(section.range.upperBound - 1, section.range.lowerBound + row * style.columns)
    }

    /// How far down a photo is, including the day's title for its first row.
    private func top(ofPhoto index: Int) -> CGFloat {
        guard !sections.isEmpty else { return 0 }
        let section = sections[lastSection(where: { $0.range.lowerBound <= index })]
        let row = (index - section.range.lowerBound) / style.columns
        if row == 0 { return section.top }
        return section.top + section.headerHeight + CGFloat(row) * (side + Self.spacing)
    }

    private func indexPath(ofPhoto index: Int) -> IndexPath? {
        guard index >= 0, index < timeline.photos.count, !sections.isEmpty else { return nil }
        let section = lastSection(where: { $0.range.lowerBound <= index })
        return IndexPath(item: index - sections[section].range.lowerBound, section: section)
    }

    // MARK: - Selecting

    /// Only a clearly sideways drag selects. A thumb moves in a curve, so a swipe to
    /// scroll often starts a little sideways. Anything in between scrolls.
    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard gesture === selectPan else { return super.gestureRecognizerShouldBegin(gesture) }
        let moved = selectPan.translation(in: self)
        let direction = moved == .zero ? selectPan.velocity(in: self) : moved
        return abs(direction.x) > 2 * abs(direction.y)
    }

    @objc private func dragSelection() {
        switch selectPan.state {
        case .began:
            let point = selectPan.location(in: collection)
            let moved = selectPan.translation(in: collection)
            dragStart = nearestPhoto(to: CGPoint(x: point.x - moved.x, y: point.y - moved.y))
            dragEnd = nil
            onDrag(.began)
            followDrag()
        case .changed:
            followDrag()
        case .ended, .cancelled, .failed:
            stopAutoScroll()
            dragStart = nil
            onDrag(.ended)
        default:
            break
        }
    }

    private func followDrag() {
        guard let dragStart,
              let index = nearestPhoto(to: selectPan.location(in: collection))
        else { return }
        if index != dragEnd {
            dragEnd = index
            onDrag(.moved(from: dragStart, to: index))
        }
        if autoScrollSpeed == 0 {
            stopAutoScroll()
        } else if autoScroll == nil {
            let link = CADisplayLink(target: self, selector: #selector(scrollDuringDrag))
            link.add(to: .main, forMode: .common)
            autoScroll = link
        }
    }

    /// In points per second. Faster closer to the edge.
    private var autoScrollSpeed: CGFloat {
        let edge: CGFloat = 50
        let y = selectPan.location(in: self).y
        if y < edge { return (y - edge) * 12 }
        if y > bounds.height - edge { return (y - bounds.height + edge) * 12 }
        return 0
    }

    @objc private func scrollDuringDrag(_ link: CADisplayLink) {
        let offset = collection.contentOffset.y + autoScrollSpeed * CGFloat(link.duration)
        collection.contentOffset = CGPoint(x: 0, y: min(scrollableHeight, max(0, offset)))
        followDrag()
    }

    private func stopAutoScroll() {
        autoScroll?.invalidate()
        autoScroll = nil
    }

    /// Also works between photos and past the end of a row.
    private func nearestPhoto(to point: CGPoint) -> Int? {
        guard let first = photo(at: point.y) else { return nil }
        let section = sections[lastSection(where: { $0.top <= point.y })]
        let column = min(style.columns - 1, max(0, Int(point.x / (side + Self.spacing))))
        return min(first + column, section.range.upperBound - 1)
    }

    // MARK: - Handle

    private func addHandle() {
        let pill = UIImageView(image: UIImage(
            systemName: "chevron.up.chevron.down",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))
        pill.contentMode = .center
        pill.tintColor = .white
        pill.backgroundColor = UIColor(Theme.pressed)
        pill.layer.cornerRadius = 14
        pill.frame = CGRect(x: 12, y: 6, width: 28, height: 44)
        handle.addSubview(pill)
        handle.bounds = CGRect(origin: .zero, size: Self.handleSize)
        handle.alpha = 0
        addSubview(handle)

        // Starts at once, so the handle can be held still to read the date.
        let press = UILongPressGestureRecognizer(target: self, action: #selector(dragHandle))
        press.minimumPressDuration = 0
        handle.addGestureRecognizer(press)

        dateLabel.font = UIFontMetrics(forTextStyle: .footnote)
            .scaledFont(for: .systemFont(ofSize: 13, weight: .semibold))
        dateLabel.textColor = .white
        dateLabel.textAlignment = .center
        dateLabel.backgroundColor = UIColor(Theme.pressed)
        dateLabel.layer.cornerRadius = 16
        dateLabel.clipsToBounds = true
        dateLabel.isAccessibilityElement = false
        dateLabel.alpha = 0
        addSubview(dateLabel)
    }

    private var scrollableHeight: CGFloat {
        max(0, collection.contentSize.height - collection.bounds.height)
    }

    /// Puts the handle where the grid is scrolled to, with the date at that height.
    private func placeHandle() {
        guard scrollableHeight > 0, !sections.isEmpty else { return }
        let offset = collection.contentOffset.y
        let fraction = min(1, max(0, offset / scrollableHeight))
        handle.center = CGPoint(
            x: bounds.width - Self.handleSize.width / 2,
            y: Self.handleSize.height / 2 + fraction * (bounds.height - Self.handleSize.height))

        // In another order, the date would jump around.
        guard timeline.isByDate else { return }
        dateLabel.text = dateText(at: offset + fraction * bounds.height)
        let width = dateLabel.intrinsicContentSize.width + 24
        let height = max(32, dateLabel.intrinsicContentSize.height + 12)
        dateLabel.frame = CGRect(
            x: handle.frame.minX - width, y: handle.center.y - height / 2,
            width: width, height: height)
    }

    private func dateText(at y: CGFloat) -> String {
        let section = sections[lastSection(where: { $0.top <= y })]
        if let day = section.day { return day.shortTitle }
        let date = photo(at: y).flatMap { timeline.photos.object(at: $0).creationDate }
        return date?.formatted(date: .abbreviated, time: .omitted) ?? "No date"
    }

    private func showHandle() {
        guard scrollableHeight > 0 else { return }
        hiding?.cancel()
        setHandleAlpha(1)
        guard grip == nil else { return }
        hiding = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if !Task.isCancelled { self?.setHandleAlpha(0) }
        }
    }

    private func setHandleAlpha(_ alpha: CGFloat) {
        guard handle.alpha != alpha else { return }
        UIView.animate(withDuration: 0.2, delay: 0, options: .allowUserInteraction) {
            self.handle.alpha = alpha
            self.dateLabel.alpha = self.timeline.isByDate ? alpha : 0
        }
    }

    @objc private func dragHandle(_ gesture: UILongPressGestureRecognizer) {
        let y = gesture.location(in: self).y
        switch gesture.state {
        case .began:
            grip = y - handle.center.y
            // Stops the grid if it was still moving.
            collection.setContentOffset(collection.contentOffset, animated: false)
            showHandle()
        case .changed:
            let track = bounds.height - Self.handleSize.height
            guard let grip, track > 0 else { return }
            let fraction = (y - grip - Self.handleSize.height / 2) / track
            collection.contentOffset = CGPoint(
                x: 0, y: min(1, max(0, fraction)) * scrollableHeight)
        case .ended, .cancelled, .failed:
            grip = nil
            showHandle()
        default:
            break
        }
    }
}

extension TimelineGridView: UIGestureRecognizerDelegate {
    /// While the grid is still gliding, the next swipe always scrolls on.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch
    ) -> Bool {
        gestureRecognizer !== selectPan || !collection.isDecelerating
    }
}

extension TimelineGridView: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    func numberOfSections(in collectionView: UICollectionView) -> Int {
        sections.count
    }

    func collectionView(
        _ collectionView: UICollectionView, numberOfItemsInSection section: Int
    ) -> Int {
        sections[section].range.count
    }

    func collectionView(
        _ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath
    ) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: Self.photoID, for: indexPath)
        let index = photoIndex(at: indexPath)
        (cell as? ThumbnailCell)?.show(
            timeline.photos.object(at: index), number: index + 1, waits: isPassing)
        return cell
    }

    func collectionView(
        _ collectionView: UICollectionView,
        viewForSupplementaryElementOfKind kind: String,
        at indexPath: IndexPath
    ) -> UICollectionReusableView {
        let view = collectionView.dequeueReusableSupplementaryView(
            ofKind: kind, withReuseIdentifier: Self.headerID, for: indexPath)
        if let day = sections[indexPath.section].day {
            (view as? UICollectionViewCell)?.contentConfiguration = UIHostingConfiguration {
                DayHeader(day: day)
            }
            .margins(.all, 0)
        }
        return view
    }

    func collectionView(
        _ collectionView: UICollectionView,
        layout collectionViewLayout: UICollectionViewLayout,
        referenceSizeForHeaderInSection section: Int
    ) -> CGSize {
        CGSize(width: bounds.width, height: sections[section].headerHeight)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        onTap(photoIndex(at: indexPath))
    }

    func collectionView(
        _ collectionView: UICollectionView,
        willDisplay cell: UICollectionViewCell,
        forItemAt indexPath: IndexPath
    ) {
        updateMark(of: cell, at: indexPath)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let offset = scrollView.contentOffset.y
        isPassing = abs(offset - lastOffset) > bounds.height
        lastOffset = offset
        placeHandle()
        // The grid also scrolls by itself when its contents change.
        if grip != nil || scrollView.isTracking || scrollView.isDecelerating { showHandle() }
    }

    private func photoIndex(at indexPath: IndexPath) -> Int {
        sections[indexPath.section].range.lowerBound + indexPath.item
    }
}

/// The title above a day's photos, with the month above it when that changes.
private struct DayHeader: View {
    let day: PhotoDay

    /// Fixed, so the grid knows how far down every day is.
    static func height(of day: PhotoDay) -> CGFloat {
        let height: CGFloat = day.monthTitle == nil ? 48 : day.range.lowerBound == 0 ? 72 : 92
        return UIFontMetrics.default.scaledValue(for: height).rounded()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let monthTitle = day.monthTitle {
                Text(monthTitle)
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
            } else {
                Theme.hairline.frame(height: 1)
            }
            Text(day.title)
                .font(.footnote.weight(.medium))
                .foregroundColor(Theme.secondaryText)
                .accessibilityAddTraits(.isHeader)
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}

private final class ThumbnailCell: UICollectionViewCell {
    private let imageView = UIImageView()
    private let lengthLabel = UILabel()
    private let shade = UIView()
    private let trash = UIImageView(image: UIImage(
        systemName: "trash",
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 22)))
    private let albumIcon = UIImageView(image: UIImage(
        systemName: "folder.fill",
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 8)))
    private let tick = UIImageView(image: UIImage(
        systemName: "checkmark.circle.fill",
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 20)
            .applying(UIImage.SymbolConfiguration(
                paletteColors: [.white, UIColor(Theme.accent)]))))
    private var mark = PhotoMark.plain
    private let loader = PhotoLoader()
    private var imageUpdates: AnyCancellable?
    private var waiting: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = UIColor(Theme.pressed)
        contentView.clipsToBounds = true

        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.frame = contentView.bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(imageView)

        shade.backgroundColor = .black.withAlphaComponent(PhotoMark.shade)
        shade.frame = contentView.bounds
        shade.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(shade)
        // Shows and goes away together with the shade.
        trash.tintColor = .white.withAlphaComponent(PhotoMark.trashOpacity)
        trash.contentMode = .center
        trash.frame = shade.bounds
        trash.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        shade.addSubview(trash)
        albumIcon.layer.shadowOpacity = 0.5
        albumIcon.layer.shadowRadius = 1
        albumIcon.layer.shadowOffset = .zero
        albumIcon.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(albumIcon)
        NSLayoutConstraint.activate([
            albumIcon.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -5),
            albumIcon.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 5),
        ])
        show(.plain)

        lengthLabel.font = UIFontMetrics(forTextStyle: .caption2)
            .scaledFont(for: .monospacedDigitSystemFont(ofSize: 11, weight: .semibold))
        lengthLabel.textColor = .white
        lengthLabel.layer.shadowOpacity = 0.8
        lengthLabel.layer.shadowRadius = 2
        lengthLabel.layer.shadowOffset = .zero
        lengthLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(lengthLabel)
        NSLayoutConstraint.activate([
            lengthLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 4),
            lengthLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4),
        ])

        contentView.layer.borderColor = UIColor(Theme.accent).cgColor
        tick.alpha = 0
        tick.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(tick)
        NSLayoutConstraint.activate([
            tick.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -7),
            tick.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -7),
        ])

        isAccessibilityElement = true
        accessibilityTraits = .button
        imageUpdates = loader.$image.sink { [weak self] image in
            self?.show(image)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("Only made in code")
    }

    /// Looks the same as `MarkOverlay`.
    func show(_ mark: PhotoMark) {
        let hasChanged = mark != self.mark
        self.mark = mark
        shade.alpha = mark == .deleted ? 1 : 0
        albumIcon.alpha = mark == .inAlbum ? 1 : 0
        accessibilityValue = mark.accessibilityText
        if hasChanged { colorAlbumIcon() }
    }

    func show(isSelected: Bool) {
        tick.alpha = isSelected ? 1 : 0
        contentView.layer.borderWidth = isSelected ? 1.5 : 0
        accessibilityTraits = isSelected ? [.button, .selected] : .button
    }

    private func colorAlbumIcon() {
        // Measuring the picture takes a moment, so only where it's needed.
        guard mark == .inAlbum else { return }
        let isBlack = PhotoMark.hasBlackIcon(on: imageView.image?.cornerBrightness)
        albumIcon.tintColor = isBlack ? .black : .white
        albumIcon.layer.shadowColor = (isBlack ? UIColor.white : .black).cgColor
    }

    /// Fades a picture in if the cell was empty.
    private func show(_ image: UIImage?) {
        let wasEmpty = imageView.image == nil
        imageView.image = image
        colorAlbumIcon()
        guard wasEmpty, image != nil else { return }
        imageView.alpha = 0
        UIView.animate(withDuration: 0.15, delay: 0, options: .allowUserInteraction) {
            self.imageView.alpha = 1
        }
    }

    /// `waits` holds the picture back for a moment, so that fast scrolling doesn't
    /// load everything it passes.
    func show(_ asset: PHAsset, number: Int, waits: Bool) {
        let isVideo = asset.mediaType == .video
        lengthLabel.text = isVideo ? asset.durationText : nil
        accessibilityLabel = "\(isVideo ? "Video" : "Photo") \(number)"
        guard waits else {
            loader.load(asset, pixels: 300, contentMode: .aspectFill)
            return
        }
        waiting = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 100_000_000)
            if !Task.isCancelled {
                self?.loader.load(asset, pixels: 300, contentMode: .aspectFill)
            }
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        waiting?.cancel()
        loader.clear()
    }
}
