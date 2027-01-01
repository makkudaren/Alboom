import Photos
import PhotosUI
import SwiftUI

extension PHAsset {
    var isLivePhoto: Bool { mediaSubtypes.contains(.photoLive) }
}

/// A Live Photo. Holding it plays it with its sound, like in the Photos app.
struct LivePhotoPage: View {
    let asset: PHAsset
    let label: String
    let isActive: Bool
    let fills: Bool
    let isZoomed: Bool
    /// Tells the pager to stay still while the photo is held.
    let onHold: (Bool) -> Void

    @GestureState private var isHeld = false

    var body: some View {
        PhotoView(asset: asset, fills: fills, isZoomed: isZoomed)
            .overlay {
                LivePhotoPlayer(
                    asset: asset, isActive: isActive,
                    isHeld: isHeld && isActive && !isZoomed, fills: fills)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .bottom) {
                Label("Live", systemImage: "livephoto")
                    .mediaBadge()
                    .opacity(isHeld || isZoomed ? 0 : 1)
                    .animation(.easeOut(duration: 0.15), value: isHeld)
            }
            .contentShape(Rectangle())
            // Alongside the pager's own gesture, so swiping works as usual.
            .simultaneousGesture(hold)
            .onChange(of: isHeld) { onHold($0) }
            .onDisappear { onHold(false) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Live Photo \(label)")
            .accessibilityHint("Hold to play it")
    }

    private var hold: some Gesture {
        LongPressGesture(minimumDuration: 0.25)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .updating($isHeld) { value, isHeld, _ in
                if case .second(true, _) = value { isHeld = true }
            }
    }
}

private struct LivePhotoPlayer: UIViewRepresentable {
    let asset: PHAsset
    let isActive: Bool
    let isHeld: Bool
    let fills: Bool

    func makeUIView(context: Context) -> LivePhotoPlayerView {
        LivePhotoPlayerView(asset: asset)
    }

    func updateUIView(_ view: LivePhotoPlayerView, context: Context) {
        view.update(isActive: isActive, isHeld: isHeld, fills: fills)
    }

    static func dismantleUIView(_ view: LivePhotoPlayerView, coordinator: ()) {
        view.update(isActive: false, isHeld: false, fills: false)
    }
}

/// Only visible while playing. The rest of the time the still photo shows.
private final class LivePhotoPlayerView: UIView, PHLivePhotoViewDelegate {
    private let asset: PHAsset
    private let photoView = PHLivePhotoView()
    private var isActive = false
    private var isHeld = false
    private var isPlaying = false
    private var requestID: PHImageRequestID?

    init(asset: PHAsset) {
        self.asset = asset
        super.init(frame: .zero)
        photoView.delegate = self
        photoView.clipsToBounds = true
        photoView.alpha = 0
        photoView.frame = bounds
        photoView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(photoView)
    }

    required init?(coder: NSCoder) {
        fatalError("Only made in code")
    }

    func update(isActive: Bool, isHeld: Bool, fills: Bool) {
        photoView.contentMode = fills ? .scaleAspectFill : .scaleAspectFit
        if isActive != self.isActive {
            self.isActive = isActive
            if isActive { loadSoon() } else { unload() }
        }
        if isHeld != self.isHeld {
            self.isHeld = isHeld
            if isHeld { play() } else { stop() }
        }
    }

    // MARK: - Loading

    /// Gets the movie ready before it's asked for, but not for photos that are
    /// swiped past.
    private func loadSoon() {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            self?.load()
        }
    }

    private func load() {
        guard isActive, requestID == nil, photoView.livePhoto == nil else { return }
        let options = PHLivePhotoRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true
        requestID = PHImageManager.default().requestLivePhoto(
            for: asset,
            targetSize: CGSize(width: 1400, height: 1400),
            contentMode: .aspectFit,
            options: options
        ) { [weak self] livePhoto, _ in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isActive else { return }
                self.requestID = nil
                self.photoView.livePhoto = livePhoto
                if livePhoto != nil && self.isHeld { self.play() }
            }
        }
    }

    private func unload() {
        stop()
        if let requestID { PHImageManager.default().cancelImageRequest(requestID) }
        requestID = nil
        photoView.livePhoto = nil
    }

    // MARK: - Playing

    private func play() {
        // Plays as soon as it's loaded if it's still held by then.
        guard photoView.livePhoto != nil else {
            load()
            return
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Task {
            await Sound.start()
            guard isHeld, photoView.livePhoto != nil else { return }
            isPlaying = true
            photoView.alpha = 1
            photoView.startPlayback(with: .full)
        }
    }

    private func stop() {
        guard isPlaying else { return }
        photoView.stopPlayback()
        finish()
    }

    private func finish() {
        guard isPlaying else { return }
        isPlaying = false
        UIView.animate(withDuration: 0.15) { self.photoView.alpha = 0 }
        Sound.stop()
    }

    func livePhotoView(
        _ livePhotoView: PHLivePhotoView,
        didEndPlaybackWith playbackStyle: PHLivePhotoViewPlaybackStyle
    ) {
        finish()
    }
}
