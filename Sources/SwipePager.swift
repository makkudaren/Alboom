import Photos
import SwiftUI

/// Shows one photo at a time. Swipe left for the next and right for the
/// previous. Swiping up and down is optional.
struct SwipePager<EndPage: View>: View {
    let count: Int
    let position: Int
    let photo: (Int) -> PHAsset
    /// Names the albums a photo is in, for a label on it.
    var albumNames: (PHAsset) -> String? = { _ in nil }
    /// The photo flying to an album, if any.
    var filingID: String?
    var canChange = true
    /// False when something covers the pager, so videos stop.
    var isActive = true
    let onMove: (Int) -> Void
    /// Returns whether the photo moved. If not, it slides back.
    var onSwipeUp: (() async -> Bool)?
    var onSwipeDown: (() async -> Void)?
    /// Shown after the last photo. Nil stops at the last photo instead.
    var endPage: (() -> EndPage)?

    private enum Axis { case horizontal, vertical }

    private struct Page: Identifiable {
        let id: String
        let position: Int
        let photo: PHAsset?
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var isDragging = false
    @State private var axis: Axis?
    @State private var dragX: CGFloat = 0
    @State private var dragY: CGFloat = 0
    /// The photo that `dragY` applies to.
    @State private var liftedID: String?
    @State private var isLeaving = false

    private static var gap: CGFloat { 16 }
    private static var triggerDistance: CGFloat { 120 }

    private var lastPosition: Int { endPage == nil ? count - 1 : count }

    private var pages: [Page] {
        // The neighbours are kept ready so the next photo is already loaded.
        let first = max(0, position - 1)
        let last = min(lastPosition, position + 1)
        guard first <= last else { return [] }
        return (first...last).map { index in
            guard index < count else { return Page(id: "end", position: index, photo: nil) }
            let asset = photo(index)
            return Page(id: asset.localIdentifier, position: index, photo: asset)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                ForEach(pages) { page in
                    content(of: page)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .scaleEffect(page.id == filingID ? 0.15 : 1, anchor: .bottom)
                        .opacity(page.id == filingID ? 0 : 1)
                        .offset(
                            x: offsetX(of: page, width: proxy.size.width),
                            y: page.id == liftedID ? dragY : 0)
                        .accessibilityHidden(page.position != position)
                }
            }
            .overlay(alignment: .top) { hint }
            .contentShape(Rectangle())
            .gesture(drag(in: proxy.size))
            .onChange(of: isDragging) { dragging in
                // The system can cancel a drag without calling onEnded. Waiting
                // a moment lets onEnded go first when it does run.
                guard !dragging else { return }
                Task {
                    if axis != nil && !isLeaving && !isDragging { settle() }
                }
            }
        }
    }

    @ViewBuilder
    private func content(of page: Page) -> some View {
        if let asset = page.photo {
            let names = albumNames(asset)
            MediaPage(
                asset: asset,
                label: "\(page.position + 1) of \(count)" + (names.map { ", in \($0)" } ?? ""),
                isActive: isActive && page.position == position)
                .overlay(alignment: .topLeading) {
                    if let names { albumLabel(names) }
                }
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: onMove(min(position + 1, lastPosition))
                    case .decrement: onMove(max(position - 1, 0))
                    @unknown default: break
                    }
                }
        } else if let endPage {
            endPage()
        }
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

    private func offsetX(of page: Page, width: CGFloat) -> CGFloat {
        CGFloat(page.position - position) * (width + Self.gap) + dragX
    }

    // MARK: - Dragging

    private func drag(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .updating($isDragging) { _, state, _ in state = true }
            .onChanged { value in
                guard !isLeaving else { return }
                if axis == nil { axis = startingAxis(for: value.translation) }
                if axis == .horizontal {
                    let isPastEdge = (position == 0 && value.translation.width > 0)
                        || (position >= lastPosition && value.translation.width < 0)
                    dragX = value.translation.width * (isPastEdge ? 0.3 : 1)
                } else {
                    dragY = value.translation.height
                }
            }
            .onEnded { value in
                guard !isLeaving else { return }
                if axis == .horizontal {
                    endHorizontal(value.predictedEndTranslation.width, width: size.width)
                } else if axis == .vertical {
                    endVertical(value.predictedEndTranslation.height, height: size.height)
                }
                axis = nil
            }
    }

    private func startingAxis(for translation: CGSize) -> Axis {
        let isVertical = abs(translation.height) > abs(translation.width)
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
        withAnimation(slide) {
            onMove(target)
            dragX = 0
        }
    }

    private func endVertical(_ distance: CGFloat, height: CGFloat) {
        if distance < -Self.triggerDistance, let onSwipeUp {
            isLeaving = true
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            withAnimation(slide) { dragY = -height * 1.2 }
            Task {
                try? await Task.sleep(nanoseconds: 180_000_000)
                if await onSwipeUp() {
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

    private func settle() {
        axis = nil
        withAnimation(slide) {
            dragX = 0
            dragY = 0
        }
    }

    private var slide: Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.2)
    }
}
