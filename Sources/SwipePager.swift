import Photos
import SwiftUI

/// How a pager shows its photos.
enum PagerStyle {
    /// A stack of cards in the shape of each photo, with the next one behind.
    case cards
    /// Only the photo, as large as it fits, with the others beside it.
    case slides
}

/// Shows photos one at a time. Swipe left for the next one and right to bring the
/// previous one back. Swiping up and down is optional. Pinch or tap twice to zoom,
/// and then drag to move around in the photo.
struct SwipePager<EndPage: View>: View {
    let count: Int
    let position: Int
    let photo: (Int) -> PHAsset
    var style = PagerStyle.cards
    /// Names the albums a photo is in, for a label on it.
    var albumNames: (PHAsset) -> String? = { _ in nil }
    /// Photos in the Delete album get a thin red line along the top, with a small
    /// trash icon at its left end.
    var isDeleted: (PHAsset) -> Bool = { _ in false }
    /// The photo flying to an album, if any.
    var filingID: String?
    /// How far across the screen that album is. Nil if it isn't on screen.
    var filingX: CGFloat?
    var canChange = true
    /// False when something covers the pager, so videos stop.
    var isActive = true
    let onMove: (Int) -> Void
    /// Returns whether the photo moved. If not, it slides back.
    var onSwipeUp: ((PHAsset) async -> Bool)?
    var onSwipeDown: (() async -> Void)?
    /// Called with the distance while a photo is dragged up or down. Used instead of
    /// `onSwipeUp` and `onSwipeDown` where the whole screen follows the finger.
    var onPull: ((CGSize) -> Void)?
    /// Gets whether the photo was pulled far enough to let go of it. Also called
    /// when it's pinched small.
    var onPullEnd: ((Bool) -> Void)?
    /// Called with whether the photo is zoomed in, when that changes.
    var onZoom: ((Bool) -> Void)?
    /// Called for a single tap. Videos also play or pause then.
    var onTap: (() -> Void)?
    /// True when nothing else is on screen, so zooming works all over it.
    var coversScreen = false
    /// False while something on top of the photo takes the taps.
    var allowsZoom = true
    /// Shown after the last photo. Nil stops at the last photo instead.
    var endPage: (() -> EndPage)?

    private enum Axis { case horizontal, vertical, pull }

    private struct Page: Identifiable {
        let id: String
        let position: Int
        let photo: PHAsset?
    }

    private struct Pinch {
        let id: String
        let start: PhotoZoom
        let anchor: CGPoint
        var scale: CGFloat
        var point: CGPoint
    }

    /// A drag of a zoomed photo.
    private struct Pan {
        let start: CGSize
        /// Where the photo would be if it followed the finger everywhere.
        var offset: CGSize
    }

    /// Where a card is in the stack.
    private struct Placement {
        /// Only for cards. Slides fill the pager.
        var size = CGSize.zero
        var x: CGFloat = 0
        var y: CGFloat = 0
        var scale: CGFloat = 1
        var degrees: Double = 0
        var opacity: Double = 1
        /// How much a card is darkened.
        var shade: Double = 0

        /// Under the top card, and dark so the two aren't mixed up. Grows and lights
        /// up as it takes the top card's place, when progress goes to 1.
        static func behind(_ progress: CGFloat, opacity: Double = 1) -> Placement {
            Placement(
                y: (1 - progress) * 24,
                scale: 0.94 + 0.06 * progress,
                opacity: opacity,
                shade: Double(1 - progress) * 0.65)
        }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var isDragging = false
    @State private var axis: Axis?
    @State private var dragX: CGFloat = 0
    @State private var dragY: CGFloat = 0
    /// The photo that `dragY` applies to.
    @State private var liftedID: String?
    @State private var isLeaving = false
    /// True while a Live Photo is held to play it.
    @State private var isHeld = false
    @State private var zoom = PhotoZoom()
    /// The photo that `zoom` applies to.
    @State private var zoomedID: String?
    @State private var pinch: Pinch?
    @State private var pan: Pan?
    /// Where a drag started that belongs to a pinch, so it doesn't swipe as well.
    @State private var ignoredStart: CGPoint?

    private static var slideDuration: TimeInterval { 0.28 }
    private static var triggerDistance: CGFloat { 120 }
    private static var slideGap: CGFloat { 16 }
    private static var sideMargin: CGFloat { 12 }
    private static var bottomMargin: CGFloat { 16 }

    private var currentID: String? {
        position < count ? photo(position).localIdentifier : nil
    }

    private var lastPosition: Int { endPage == nil ? count - 1 : count }

    private var pages: [Page] {
        // The neighbours are kept ready so the next photo is already loaded. The
        // one after that fades in under it while swiping.
        let first = max(0, position - 1)
        let last = min(lastPosition, position + 2)
        guard first <= last else { return [] }
        return (first...last).map { index in
            guard index < count else { return Page(id: "end", position: index, photo: nil) }
            let asset = photo(index)
            return Page(id: asset.localIdentifier, position: index, photo: asset)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            stack(in: proxy)
                .overlay(alignment: .top) { hint }
                .contentShape(Rectangle())
                .background { zoomGestures(in: proxy.size) }
                .gesture(drag(in: proxy.size))
                .onChange(of: isDragging) { dragging in
                    // The system can cancel a drag without calling onEnded. Waiting
                    // a moment lets onEnded go first when it does run.
                    guard !dragging else { return }
                    Task {
                        guard !isDragging else { return }
                        ignoredStart = nil
                        if axis != nil && !isLeaving { settle() }
                    }
                }
                .onChange(of: zoom.isZoomed) { onZoom?($0) }
                .onChange(of: currentID) { _ in zoom = PhotoZoom() }
                .onChange(of: isActive) { active in
                    if !active { withAnimation(snapBack) { zoom = PhotoZoom() } }
                }
                .onDisappear {
                    zoom = PhotoZoom()
                    pinch = nil
                    pan = nil
                }
        }
    }

    private func stack(in proxy: GeometryProxy) -> some View {
        ZStack {
            ForEach(pages) { page in
                let spot = placement(of: page, in: proxy.size)
                let pageZoom = page.id == zoomedID ? zoom : PhotoZoom()
                pageView(page, at: spot)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .scaleEffect(pageZoom.scale)
                    .offset(pageZoom.offset)
                    .scaleEffect(
                        page.id == filingID ? 0.12 : 1,
                        anchor: filingAnchor(in: proxy.frame(in: .global)))
                    .opacity(page.id == filingID ? 0 : 1)
                    .scaleEffect(spot.scale)
                    .rotationEffect(.degrees(reduceMotion ? 0 : spot.degrees))
                    .offset(x: spot.x, y: spot.y)
                    .opacity(spot.opacity)
                    // Earlier photos lie on top of later ones.
                    .zIndex(-Double(page.position))
                    .allowsHitTesting(page.position == position)
                    .accessibilityHidden(page.position != position)
            }
        }
    }

    @ViewBuilder
    private func pageView(_ page: Page, at spot: Placement) -> some View {
        switch style {
        case .cards: card(page, at: spot)
        case .slides: content(of: page)
        }
    }

    /// The point a filed photo shrinks into: below the pager, where its album is.
    private func filingAnchor(in frame: CGRect) -> UnitPoint {
        guard let filingX, frame.width > 0 else { return .bottom }
        return UnitPoint(x: min(1, max(0, (filingX - frame.minX) / frame.width)), y: 1)
    }

    private func card(_ page: Page, at spot: Placement) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        return content(of: page)
            .frame(width: spot.size.width, height: spot.size.height)
            .overlay(Color.black.opacity(spot.shade).allowsHitTesting(false))
            .clipShape(shape)
            .background(shape.fill(Theme.surface).shadow(color: .black.opacity(0.4), radius: 6, y: 3))
            .overlay(shape.strokeBorder(Theme.hairline, lineWidth: 1).allowsHitTesting(false))
            .padding(.bottom, Self.bottomMargin)
    }

    @ViewBuilder
    private func content(of page: Page) -> some View {
        if let asset = page.photo {
            let names = albumNames(asset)
            let isZoomed = page.id == zoomedID && zoom.isZoomed
            let isDeleted = self.isDeleted(asset)
            MediaPage(
                asset: asset,
                label: accessibilityText(at: page.position, names: names, isDeleted: isDeleted),
                isActive: isActive && page.position == position,
                fills: style == .cards,
                isZoomed: isZoomed,
                onHold: { isHeld = $0 })
                .overlay(alignment: .topLeading) {
                    if let names, !isDeleted { albumLabel(names).opacity(isZoomed ? 0 : 1) }
                }
                .overlay {
                    if isDeleted && !isZoomed { deletedMark(on: asset) }
                }
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: onMove(min(position + 1, lastPosition))
                    case .decrement: onMove(max(position - 1, 0))
                    @unknown default: break
                    }
                }
                .accessibilityActions {
                    if let onSwipeUp, canChange {
                        Button("Move to Delete") {
                            Task { _ = await onSwipeUp(asset) }
                        }
                    }
                }
        } else if let endPage {
            endPage()
        }
    }

    private func accessibilityText(at index: Int, names: String?, isDeleted: Bool) -> String {
        let text = "\(index + 1) of \(count)"
        if let names { return "\(text), in \(names)" }
        return isDeleted ? "\(text), in \(Album.deleteTitle)" : text
    }

    /// Along the photo's own top edge. Slides are larger than their photo.
    private func deletedMark(on asset: PHAsset) -> some View {
        GeometryReader { proxy in
            let size = style == .cards ? proxy.size : asset.fittedSize(in: proxy.size)
            ZStack(alignment: .topLeading) {
                Theme.danger.frame(height: 3)
                Image(systemName: "trash.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 28, height: 22)
                    // Only the corner away from the edges is round.
                    .background {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Theme.danger)
                            .padding([.top, .leading], -6)
                    }
            }
                .frame(width: size.width, height: 22, alignment: .topLeading)
                .clipped()
                .offset(
                    x: (proxy.size.width - size.width) / 2,
                    y: (proxy.size.height - size.height) / 2)
        }
        .allowsHitTesting(false)
    }

    private func albumLabel(_ names: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark")
                .font(.caption2.weight(.bold))
                .foregroundColor(Theme.accent)
            Text("In \(names)")
                .font(.caption.weight(.medium))
                .foregroundColor(.white)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(Capsule().fill(.black.opacity(0.7)))
        .padding(8)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var hint: some View {
        if liftedID != nil && abs(dragY) > 24 {
            Label(
                dragY < 0 ? "Delete" : "Favorite",
                systemImage: dragY < 0 ? "trash" : "star")
                .font(.footnote.weight(.semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(Capsule().fill(dragY < 0 ? Theme.danger : Theme.accent))
                .opacity(Double(min(1, abs(dragY) / Self.triggerDistance)))
                .padding(.top, 8)
                .accessibilityHidden(true)
        }
    }

    private func placement(of page: Page, in size: CGSize) -> Placement {
        let width = max(1, size.width)
        if style == .slides {
            return Placement(x: CGFloat(page.position - position) * (width + Self.slideGap) + dragX)
        }
        var placement = cardPlacement(of: page, in: size)
        let back = position > 0 ? min(1, max(0, dragX) / width) : 0
        if page.position < position {
            placement.size = cardSize(at: page.position, uncovered: 1, in: size)
        } else if page.position == position {
            placement.size = cardSize(at: position, uncovered: 1 - back, in: size)
        } else {
            // The third card stays hidden behind the second, so it takes its shape.
            placement.size = cardSize(
                at: position + 1,
                uncovered: back > 0 ? 0 : leavingProgress(in: size),
                in: size)
        }
        return placement
    }

    /// A card has the shape of its photo. While it's under another card it has that
    /// card's shape, and it changes to its own as the top one moves away.
    private func cardSize(at index: Int, uncovered: CGFloat, in size: CGSize) -> CGSize {
        let area = CGSize(
            width: max(1, size.width - 2 * Self.sideMargin),
            height: max(1, size.height - Self.bottomMargin))
        let own = photoSize(at: index, in: area)
        guard uncovered < 1 else { return own }
        let top = photoSize(at: index - 1, in: area)
        return CGSize(
            width: top.width + (own.width - top.width) * uncovered,
            height: top.height + (own.height - top.height) * uncovered)
    }

    private func photoSize(at index: Int, in area: CGSize) -> CGSize {
        // The end page fills the space.
        guard index >= 0, index < count else { return area }
        return photo(index).fittedSize(in: area)
    }

    private func cardPlacement(of page: Page, in size: CGSize) -> Placement {
        let width = max(1, size.width)
        // How far the previous card has been pulled back on top.
        let back = position > 0 ? min(1, max(0, dragX) / width) : 0

        if page.position < position {
            // Waits off to the left, where it was swiped to.
            return Placement(x: (back - 1) * width * 1.25, degrees: Double(back - 1) * 10)
        }
        if page.position == position {
            if back > 0 { return .behind(1 - back) }
            return Placement(
                x: dragX,
                y: page.id == liftedID ? dragY : 0,
                degrees: Double(dragX / width) * 8)
        }
        // How far the current card is out of the way.
        let forward = leavingProgress(in: size)
        if page.position == position + 1 {
            return .behind(back > 0 ? 0 : forward, opacity: Double(1 - back))
        }
        return .behind(0, opacity: Double(forward))
    }

    /// Only counts the card that is current now. Once the next one has taken its
    /// place, the cards below are at rest again.
    private func leavingProgress(in size: CGSize) -> CGFloat {
        if let filingID, filingID == currentID { return 1 }
        let lift = liftedID != nil && liftedID == currentID ? abs(dragY) / max(1, size.height) : 0
        return min(1, max(0, -dragX / max(1, size.width), lift))
    }

    // MARK: - Dragging

    private func drag(in size: CGSize) -> some Gesture {
        // Global, because the pager itself moves while a photo is pulled.
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .updating($isDragging) { _, state, _ in state = true }
            .onChanged { value in
                if pinch != nil || zoom.isZoomed { ignoredStart = value.startLocation }
                guard value.startLocation != ignoredStart else { return }
                guard !isLeaving, axis != nil || !isHeld else { return }
                if axis == nil { axis = startingAxis(for: value.translation) }
                switch axis {
                case .horizontal:
                    let isPastEdge = (position == 0 && value.translation.width > 0)
                        || (position >= lastPosition && value.translation.width < 0)
                    dragX = value.translation.width * (isPastEdge ? 0.3 : 1)
                case .vertical:
                    dragY = value.translation.height
                case .pull:
                    onPull?(value.translation)
                case nil:
                    break
                }
            }
            .onEnded { value in
                guard !isLeaving, value.startLocation != ignoredStart else { return }
                switch axis {
                case .horizontal:
                    endHorizontal(value.predictedEndTranslation.width, width: size.width)
                case .vertical:
                    endVertical(value.predictedEndTranslation.height, height: size.height)
                case .pull:
                    // Flicking the photo back to its place doesn't count.
                    let distance = value.predictedEndTranslation.height
                    let isSameWay = (distance > 0) == (value.translation.height > 0)
                    onPullEnd?(isSameWay && abs(distance) > Self.triggerDistance)
                case nil:
                    break
                }
                axis = nil
            }
    }

    private func startingAxis(for translation: CGSize) -> Axis {
        let isVertical = abs(translation.height) > abs(translation.width)
        if isVertical, onPull != nil { return .pull }
        guard isVertical, canChange, position < count,
              onSwipeUp != nil || onSwipeDown != nil
        else { return .horizontal }
        liftedID = photo(position).localIdentifier
        return .vertical
    }

    private func endHorizontal(_ distance: CGFloat, width: CGFloat) {
        var target = position
        if distance < -width * 0.4 { target += 1 }
        if distance > width * 0.4 { target -= 1 }
        target = min(max(0, target), max(0, lastPosition))
        withAnimation(target == position ? snapBack : slide) {
            onMove(target)
            dragX = 0
        }
    }

    private func endVertical(_ distance: CGFloat, height: CGFloat) {
        if distance < -Self.triggerDistance, let onSwipeUp {
            let asset = photo(position)
            isLeaving = true
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            withAnimation(slide) { dragY = -height * 1.2 }
            Task {
                try? await Task.sleep(nanoseconds: UInt64(Self.slideDuration * 1_000_000_000))
                if await onSwipeUp(asset) {
                    liftedID = nil
                    dragY = 0
                } else {
                    withAnimation(slide) { dragY = 0 }
                }
                isLeaving = false
            }
        } else {
            if distance > Self.triggerDistance, let onSwipeDown {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                Task { await onSwipeDown() }
            }
            settle()
        }
    }

    // MARK: - Zooming

    private func zoomGestures(in size: CGSize) -> some View {
        ZoomGestures(
            isEnabled: isActive && allowsZoom && !isLeaving && filingID == nil && position < count,
            isZoomed: zoom.isZoomed,
            coversScreen: coversScreen,
            onEvent: { handle($0, in: size) })
            .accessibilityHidden(true)
    }

    private func zoomLimits(in size: CGSize) -> ZoomLimits {
        guard style == .cards else {
            return ZoomLimits(area: size, photo: photoSize(at: position, in: size))
        }
        // Cards are a little above the middle, because of the margin under them.
        return ZoomLimits(
            area: size,
            photo: cardSize(at: position, uncovered: 1, in: size),
            middle: -Self.bottomMargin / 2)
    }

    private func handle(_ event: ZoomGestures.Event, in size: CGSize) {
        // Also ends a pinch or drag that was still going when the photo changed.
        guard let currentID else {
            pinch = nil
            pan = nil
            return
        }
        let limits = zoomLimits(in: size)
        switch event {
        case .pinchBegan(let point):
            guard !isLeaving else { return }
            if axis != nil { settle() }
            pan = nil
            zoomedID = currentID
            pinch = Pinch(
                id: currentID, start: zoom, anchor: point, scale: zoom.scale, point: point)

        case .pinchChanged(let scale, let point):
            guard var pinch, pinch.id == currentID else { return }
            pinch.scale = pinch.start.scale * scale
            pinch.point = point
            self.pinch = pinch
            zoom = pinch.start.scaled(
                to: limits.stretched(pinch.scale), from: pinch.anchor, to: point)

        case .pinchEnded:
            guard let pinch else { return }
            self.pinch = nil
            guard pinch.id == currentID else { return }
            let end = pinch.start.scaled(
                to: limits.clamped(pinch.scale), from: pinch.anchor, to: pinch.point)
            withAnimation(snapBack) { zoom = limits.settled(end) }
            if !pinch.start.isZoomed && pinch.scale < 0.7 { onPullEnd?(true) }

        case .dragged(let distance):
            guard pinch == nil, zoom.isZoomed else { return }
            var pan = self.pan ?? Pan(start: zoom.offset, offset: zoom.offset)
            pan.offset.width += distance.x
            pan.offset.height += distance.y
            self.pan = pan
            zoom.offset = limits.stretched(pan.offset, at: zoom.scale)

        case .dragEnded(let velocity):
            guard let pan else { return }
            self.pan = nil
            guard pinch == nil, zoom.isZoomed else { return }
            endPan(pan, velocity: velocity, limits: limits)

        case .tapped:
            onTap?()

        case .doubleTapped(let point):
            guard pinch == nil, axis == nil, !isLeaving else { return }
            zoomedID = currentID
            let target = zoom.isZoomed
                ? PhotoZoom()
                : limits.settled(PhotoZoom().scaled(
                    to: limits.doubleTapScale, from: point, to: point))
            withAnimation(snapBack) { zoom = target }
        }
    }

    /// Lets a zoomed photo glide on. Dragging on from its side goes to the next or
    /// previous one.
    private func endPan(_ pan: Pan, velocity: CGPoint, limits: ZoomLimits) {
        let reach = limits.reach(at: zoom.scale).width
        let moved = CGSize(
            width: pan.offset.width - pan.start.width,
            height: pan.offset.height - pan.start.height)
        if abs(moved.width) > abs(moved.height) {
            var target = position
            if pan.start.width <= 1 - reach && pan.offset.width < -reach - 80 { target += 1 }
            if pan.start.width >= reach - 1 && pan.offset.width > reach + 80 { target -= 1 }
            if target != position && (0...lastPosition).contains(target) {
                withAnimation(slide) {
                    zoom = PhotoZoom()
                    onMove(target)
                }
                return
            }
        }
        var end = zoom
        end.offset.width += velocity.x * 0.2
        end.offset.height += velocity.y * 0.2
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.35)) {
            zoom = limits.settled(end)
        }
    }

    private func settle() {
        if axis == .pull { onPullEnd?(false) }
        axis = nil
        withAnimation(snapBack) {
            dragX = 0
            dragY = 0
        }
    }

    private var slide: Animation? {
        reduceMotion ? nil : .timingCurve(0.2, 0.6, 0.3, 1, duration: Self.slideDuration)
    }

    /// For a card that is let go before it has moved far enough.
    private var snapBack: Animation? {
        reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.78)
    }
}
