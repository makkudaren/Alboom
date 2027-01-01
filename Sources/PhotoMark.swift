import SwiftUI

/// What a small preview shows about its photo or video.
enum PhotoMark {
    case plain
    /// A tiny icon in the top right corner, black on a light picture and white on a
    /// dark one.
    case inAlbum
    /// Almost black with a faded trash icon, so it isn't mistaken for a dark photo.
    case deleted

    /// How dark a preview gets when its item is in the Delete album.
    static let shade = 0.9
    /// How white the trash icon on it is. Faded, so it doesn't look like a button.
    static let trashOpacity = 0.55

    /// Whether the album icon is black instead of white, like the home bar of an
    /// iPhone. Gets how light the picture is behind it, from 0 to 1.
    static func hasBlackIcon(on brightness: CGFloat?) -> Bool {
        (brightness ?? 0) > 0.55
    }

    var accessibilityText: String? {
        switch self {
        case .plain: return nil
        case .inAlbum: return "In an album"
        case .deleted: return "In the \(Album.deleteTitle) album"
        }
    }
}

/// Goes on top of a preview. `ThumbnailCell` draws the same with UIKit.
struct MarkOverlay: View {
    let mark: PhotoMark
    /// How light the picture is in the corner with the icon. Nil if there's none.
    var brightness: CGFloat?
    /// For the row of small previews.
    var isSmall = false

    var body: some View {
        switch mark {
        case .plain:
            EmptyView()
        case .inAlbum:
            let isBlack = PhotoMark.hasBlackIcon(on: brightness)
            Image(systemName: "folder.fill")
                .font(.system(size: isSmall ? 6 : 8))
                .foregroundColor(isBlack ? .black : .white)
                // For a corner that is partly light and partly dark.
                .shadow(color: (isBlack ? Color.white : .black).opacity(0.5), radius: 1)
                .padding(isSmall ? 3 : 5)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .allowsHitTesting(false)
        case .deleted:
            Color.black.opacity(PhotoMark.shade)
                .overlay {
                    Image(systemName: "trash")
                        .font(.system(size: isSmall ? 13 : 22))
                        .foregroundColor(.white.opacity(PhotoMark.trashOpacity))
                }
                .allowsHitTesting(false)
        }
    }
}

/// For the top right corner of an open photo in the Delete album. Dark with a
/// trash icon like its preview, but only in the corner, so the photo stays visible.
struct DeletedCorner: View {
    private static let size: CGFloat = 56

    var body: some View {
        ZStack {
            Path { path in
                path.move(to: .zero)
                path.addLine(to: CGPoint(x: Self.size, y: 0))
                path.addLine(to: CGPoint(x: Self.size, y: Self.size))
                path.closeSubpath()
            }
            .fill(.black.opacity(0.85))
            Image(systemName: "trash")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.white)
                .position(x: Self.size * 0.67, y: Self.size * 0.33)
        }
        .frame(width: Self.size, height: Self.size)
    }
}

/// Passes `cornerBrightness` from a `Thumbnail` to the mark on top of it.
struct CornerBrightnessKey: PreferenceKey {
    static let defaultValue: CGFloat? = nil

    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        value = value ?? nextValue()
    }
}

extension UIImage {
    /// How light the picture is behind the album icon, from 0 to 1. That's the top
    /// right corner of the square that previews crop it to.
    var cornerBrightness: CGFloat? {
        let side = min(size.width, size.height)
        guard side > 0 else { return nil }
        let spot = side * 0.16
        let corner = CGPoint(
            x: (size.width + side) / 2 - spot, y: (size.height - side) / 2)

        // Draws only that corner, in grey and very small, and takes the average.
        let count = 4
        var pixels = [UInt8](repeating: 0, count: count * count)
        let isDrawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: count, height: count,
                bitsPerComponent: 8, bytesPerRow: count,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            // UIKit draws from the top down.
            context.translateBy(x: 0, y: CGFloat(count))
            context.scaleBy(x: CGFloat(count) / spot, y: -CGFloat(count) / spot)
            context.translateBy(x: -corner.x, y: -corner.y)
            UIGraphicsPushContext(context)
            draw(at: .zero)
            UIGraphicsPopContext()
            return true
        }
        guard isDrawn else { return nil }
        let total = pixels.reduce(0) { $0 + Int($1) }
        return CGFloat(total) / CGFloat(pixels.count * 255)
    }
}
