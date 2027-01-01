import Photos
import SwiftUI

/// Small previews of the items around the current one, to spot duplicates and
/// see what's next. All but the current one are faded. Tapping one goes to it.
struct Filmstrip: View {
    let count: Int
    let position: Int
    let photo: (Int) -> PHAsset
    var mark: (PHAsset) -> PhotoMark = { _ in .plain }
    let onTap: (Int) -> Void

    private struct Frame: Identifiable {
        let id: String
        let index: Int
        let photo: PHAsset
    }

    /// At least this many items are shown on each side. The range moves on by this
    /// many at a time, so most swipes only slide the row along.
    private static let reach = 30

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var frames: [Frame] {
        let block = position / Self.reach * Self.reach
        let first = max(0, block - Self.reach)
        let end = min(count, block + Self.reach * 2)
        guard first < end else { return [] }
        return (first..<end).map { index in
            let item = photo(index)
            return Frame(id: item.localIdentifier, index: index, photo: item)
        }
    }

    /// The current item, or the last one once the user is past the end.
    private var centeredID: String? {
        count > 0 ? photo(min(position, count - 1)).localIdentifier : nil
    }

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 3) {
                    ForEach(frames) { button(for: $0) }
                }
                .padding(.horizontal, 24)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: centeredID)
            }
            .mask { edgeFade }
            .onAppear {
                if let centeredID { scroller.scrollTo(centeredID, anchor: .center) }
            }
            .onChange(of: centeredID) { id in
                guard let id else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                    scroller.scrollTo(id, anchor: .center)
                }
            }
        }
        .frame(height: 50)
    }

    private var edgeFade: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: 24)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: 24)
        }
    }

    private func button(for frame: Frame) -> some View {
        let isCurrent = frame.index == position
        let size: CGFloat = isCurrent ? 46 : 36
        let mark = self.mark(frame.photo)
        return Button {
            onTap(frame.index)
        } label: {
            Thumbnail(asset: frame.photo)
                // Already dark enough when it's deleted.
                .opacity(isCurrent || mark == .deleted ? 1 : 0.4)
                .overlayPreferenceValue(CornerBrightnessKey.self) { brightness in
                    MarkOverlay(
                        mark: mark,
                        brightness: brightness.map { $0 * (isCurrent ? 1 : 0.4) },
                        isSmall: true)
                }
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay {
                    if isCurrent {
                        RoundedRectangle(cornerRadius: 4).stroke(Theme.accent, lineWidth: 2)
                    }
                }
                .padding(.horizontal, isCurrent ? 4 : 0)
                .frame(height: 50)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            "\(frame.photo.mediaType == .video ? "Video" : "Photo") \(frame.index + 1)")
        .accessibilityValue(mark.accessibilityText ?? "")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}
