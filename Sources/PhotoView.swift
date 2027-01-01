import Photos
import SwiftUI

extension PHAsset {
    /// The largest size with the item's own proportions that fits.
    func fittedSize(in area: CGSize) -> CGSize {
        guard pixelWidth > 0, pixelHeight > 0 else { return area }
        let size = CGSize(width: pixelWidth, height: pixelHeight)
        let scale = min(area.width / size.width, area.height / size.height)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }
}

/// Shows one whole photo, or a still from a video. Starts with a quick preview
/// while the full version loads or downloads from iCloud.
struct PhotoView: View {
    let asset: PHAsset
    /// Crops the photo to fill its space, for cards that are changing shape.
    let fills: Bool
    var isZoomed = false
    @StateObject private var loader = PhotoLoader()
    /// A larger version, only kept while zoomed because it takes a lot of memory.
    @StateObject private var sharpLoader = PhotoLoader()

    var body: some View {
        // Color.clear takes the available space, so the layout stays put
        // whatever shape the photo is.
        Color.clear
            .overlay {
                if let image = sharpLoader.image ?? loader.image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: fills ? .fill : .fit)
                } else if loader.failed {
                    Text("This couldn't be loaded. If it's stored in iCloud, check your connection.")
                        .font(.footnote)
                        .foregroundColor(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                        .padding(16)
                } else {
                    ProgressView()
                }
            }
            .onAppear { loader.load(asset, pixels: 1400, contentMode: .aspectFit) }
            .onChange(of: isZoomed) { zoomed in
                if zoomed {
                    sharpLoader.load(
                        asset, pixels: 4096, contentMode: .aspectFit,
                        deliveryMode: .highQualityFormat)
                } else {
                    sharpLoader.clear()
                }
            }
            .onDisappear {
                loader.clear()
                sharpLoader.clear()
            }
    }
}

/// A square, cropped preview. Fills the width it's given.
struct Thumbnail: View {
    let asset: PHAsset?
    /// Marks videos with their length.
    var showsDuration = false
    @StateObject private var loader = PhotoLoader()

    var body: some View {
        Theme.pressed
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image = loader.image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else if asset == nil {
                    Image(systemName: "photo")
                        .foregroundColor(Theme.secondaryText)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if showsDuration, let asset, asset.mediaType == .video {
                    DurationLabel(asset: asset)
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .preference(key: CornerBrightnessKey.self, value: loader.cornerBrightness)
            .accessibilityHidden(true)
            .onAppear { load() }
            .onChange(of: asset?.localIdentifier) { _ in load() }
            // Large grids would otherwise keep every image they've shown.
            .onDisappear { loader.clear() }
    }

    private func load() {
        if let asset {
            loader.load(asset, pixels: 300, contentMode: .aspectFill, measuresCorner: true)
        } else {
            loader.clear()
        }
    }
}

struct DurationLabel: View {
    let asset: PHAsset

    var body: some View {
        Label(asset.durationText, systemImage: "video.fill")
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .foregroundColor(.white)
            .shadow(color: .black.opacity(0.8), radius: 2)
            .padding(4)
    }
}

@MainActor
final class PhotoLoader: ObservableObject {
    @Published private(set) var image: UIImage?
    @Published private(set) var failed = false
    /// Set together with the image, if it was asked for.
    private(set) var cornerBrightness: CGFloat?
    private var requestID: PHImageRequestID?
    /// Identifies the latest request, so late results of older ones are ignored.
    private var generation = 0

    /// Shows a quick preview first, unless `deliveryMode` says otherwise.
    func load(
        _ asset: PHAsset,
        pixels: CGFloat,
        contentMode: PHImageContentMode,
        deliveryMode: PHImageRequestOptionsDeliveryMode = .opportunistic,
        measuresCorner: Bool = false
    ) {
        clear()
        let generation = self.generation

        let options = PHImageRequestOptions()
        options.deliveryMode = deliveryMode
        options.isNetworkAccessAllowed = true

        requestID = PHImageManager.default().requestImage(
            for: asset,
            targetSize: CGSize(width: pixels, height: pixels),
            contentMode: contentMode,
            options: options
        ) { [weak self] image, info in
            let hasError = info?[PHImageErrorKey] != nil
            // Photos calls this on the main thread for asynchronous requests.
            MainActor.assumeIsolated {
                guard let self, self.generation == generation else { return }
                if let image {
                    self.cornerBrightness = measuresCorner ? image.cornerBrightness : nil
                    self.image = image
                } else if hasError {
                    self.failed = true
                }
            }
        }
    }

    func clear() {
        generation += 1
        if let requestID {
            PHImageManager.default().cancelImageRequest(requestID)
        }
        requestID = nil
        cornerBrightness = nil
        image = nil
        failed = false
    }
}
