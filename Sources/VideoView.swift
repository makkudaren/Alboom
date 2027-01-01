import AVFoundation
import Photos
import SwiftUI

/// One photo or video in the pager.
struct MediaPage: View {
    let asset: PHAsset
    let label: String
    /// Whether this page is the one on screen. Videos stop when it isn't.
    let isActive: Bool
    let fills: Bool
    /// Hides labels, which would be enlarged too, and loads a sharper picture.
    let isZoomed: Bool
    /// Gets whether a Live Photo is being held.
    let onHold: (Bool) -> Void

    var body: some View {
        if asset.mediaType == .video {
            VideoPage(
                asset: asset, label: label, isActive: isActive, fills: fills,
                isZoomed: isZoomed)
        } else if asset.isLivePhoto {
            LivePhotoPage(
                asset: asset, label: label, isActive: isActive, fills: fills,
                isZoomed: isZoomed, onHold: onHold)
        } else {
            PhotoView(asset: asset, fills: fills, isZoomed: isZoomed)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Photo \(label)")
        }
    }
}

/// Shows a still from the video. Tapping plays and pauses it. After that, a bar at the
/// bottom goes forward and back.
private struct VideoPage: View {
    let asset: PHAsset
    let label: String
    let isActive: Bool
    let fills: Bool
    let isZoomed: Bool

    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var playback = VideoPlayback()

    var body: some View {
        ZStack {
            PhotoView(asset: asset, fills: fills, isZoomed: isZoomed)
            if let player = playback.player {
                PlayerLayerView(player: player)
                    .allowsHitTesting(false)
            }
            control
        }
        .overlay(alignment: .bottom) {
            bottomBar
                .opacity(isZoomed ? 0 : 1)
                .allowsHitTesting(!isZoomed)
        }
        .contentShape(Rectangle())
        // Waits to see if a second tap follows, because that zooms. The pager does that.
        .gesture(TapGesture(count: 2).exclusively(
            before: TapGesture().onEnded { playback.toggle(asset) }))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Video \(label), \(asset.durationText)")
        .accessibilityHint(playback.isPlaying ? "Pauses the video" : "Plays the video")
        .accessibilityAction { playback.toggle(asset) }
        .accessibilityAction(named: "Forward 10 seconds") { playback.skip(by: 10) }
        .accessibilityAction(named: "Back 10 seconds") { playback.skip(by: -10) }
        .onChange(of: isActive) { active in
            if !active { playback.stop() }
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active { playback.pause() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) {
            playback.finished($0)
        }
        .onDisappear { playback.stop() }
    }

    @ViewBuilder
    private var control: some View {
        if playback.isLoading {
            ProgressView()
                .padding(16)
                .background(Circle().fill(.black.opacity(0.6)))
        } else if !playback.isPlaying && !playback.isScrubbing && !isZoomed {
            Image(systemName: "play.fill")
                .font(.title2)
                .foregroundColor(.white)
                .frame(width: 64, height: 64)
                .background(Circle().fill(.black.opacity(0.6)))
        }
    }

    @ViewBuilder
    private var bottomBar: some View {
        if playback.player != nil {
            VideoTimeline(
                elapsed: playback.elapsed,
                length: playback.length ?? asset.duration,
                onScrub: { playback.scrub(to: $0) },
                onEnd: { playback.endScrubbing() })
                .background { if !isZoomed { ZoomShield() } }
        } else {
            Text(playback.failed ? "Couldn't play this video" : asset.durationText)
                .monospacedDigit()
                .mediaBadge()
        }
    }
}

/// How far a video is. Drag along it, or tap a place, to go there.
private struct VideoTimeline: View {
    let elapsed: TimeInterval
    let length: TimeInterval
    let onScrub: (TimeInterval) -> Void
    let onEnd: () -> Void

    @GestureState private var isDragging = false

    private var fraction: CGFloat {
        length > 0 ? CGFloat(min(1, max(0, elapsed / length))) : 0
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(PHAsset.timeText(elapsed))
            bar
            Text(PHAsset.timeText(length))
        }
        .font(.caption.weight(.medium))
        .monospacedDigit()
        .foregroundColor(.white)
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(Capsule().fill(.black.opacity(0.6)).padding(.vertical, 4))
        .contentShape(Rectangle())
        // Missing the bar by a little shouldn't pause the video.
        .onTapGesture {}
        .frame(maxWidth: 480)
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
        .onChange(of: isDragging) { dragging in
            // Also when the system cancels the drag.
            if !dragging { onEnd() }
        }
    }

    private var bar: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let knob: CGFloat = isDragging ? 18 : 12
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.35))
                    .frame(height: 4)
                Capsule()
                    .fill(.white)
                    .frame(width: width * fraction, height: 4)
                Circle()
                    .fill(.white)
                    .frame(width: knob, height: knob)
                    .offset(x: width * fraction - knob / 2)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            // Goes before the pager's own drag, so this doesn't swipe.
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isDragging) { _, state, _ in state = true }
                    .onChanged { value in
                        onScrub(length * Double(min(1, max(0, value.location.x / width))))
                    }
                    .onEnded { _ in onEnd() })
        }
    }
}

extension View {
    /// A small label at the bottom of a photo or video.
    func mediaBadge() -> some View {
        font(.caption.weight(.medium))
            .foregroundColor(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(.black.opacity(0.6)))
            .padding(.bottom, 8)
    }
}

/// Lets videos and Live Photos be heard when the iPhone is set to silent, like in
/// the Photos app. Music from another app pauses, and can go on afterwards.
enum Sound {
    /// Changing this can take a moment, so it's kept off the main thread.
    private static let queue = DispatchQueue(label: "sound")

    static func start() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async {
                let session = AVAudioSession.sharedInstance()
                try? session.setCategory(.playback, mode: .moviePlayback)
                try? session.setActive(true)
                continuation.resume()
            }
        }
    }

    static func stop() {
        queue.async {
            try? AVAudioSession.sharedInstance()
                .setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}

extension PHAsset {
    var durationText: String { Self.timeText(duration) }

    static func timeText(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds.rounded()).formatted(.time(pattern: .minuteSecond))
    }
}

@MainActor
private final class VideoPlayback: ObservableObject {
    @Published private(set) var player: AVPlayer?
    @Published private(set) var isPlaying = false
    @Published private(set) var isLoading = false
    @Published private(set) var failed = false
    @Published private(set) var elapsed: TimeInterval = 0
    /// Nil until the player knows. Slow motion takes longer than the recording did.
    @Published private(set) var length: TimeInterval?
    @Published private(set) var isScrubbing = false
    /// Only one jump at a time, so the picture keeps up with the finger.
    private var isSeeking = false
    private var needsSeek = false
    private var timeObserver: Any?
    /// Goes up on every stop, so a video that loads too late is ignored.
    private var generation = 0

    func toggle(_ asset: PHAsset) {
        if isPlaying {
            pause()
        } else if let player {
            if let length, elapsed >= length - 0.1 { jump(to: 0) }
            player.play()
            isPlaying = true
        } else if !isLoading {
            Task { await load(asset) }
        }
    }

    func pause() {
        player?.pause()
        isPlaying = false
    }

    func stop() {
        generation += 1
        pause()
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        timeObserver = nil
        if player != nil { Sound.stop() }
        player = nil
        isLoading = false
        failed = false
        elapsed = 0
        length = nil
        isScrubbing = false
        isSeeking = false
        needsSeek = false
    }

    /// Holds the video still while the finger moves. `endScrubbing` lets it go on.
    func scrub(to time: TimeInterval) {
        guard let player else { return }
        if !isScrubbing {
            isScrubbing = true
            player.pause()
        }
        jump(to: time)
    }

    func endScrubbing() {
        guard isScrubbing else { return }
        isScrubbing = false
        // Now to the exact place.
        jump(to: elapsed)
        if isPlaying { player?.play() }
    }

    func skip(by seconds: TimeInterval) {
        guard let length else { return }
        jump(to: min(length, max(0, elapsed + seconds)))
        if isPlaying { player?.play() }
    }

    private func jump(to time: TimeInterval) {
        elapsed = time
        seek()
    }

    private func seek() {
        guard let player else { return }
        guard !isSeeking else {
            needsSeek = true
            return
        }
        isSeeking = true
        needsSeek = false
        let generation = self.generation
        // Close is good enough while dragging, and much faster.
        let tolerance = CMTime(seconds: isScrubbing ? 0.1 : 0, preferredTimescale: 600)
        player.seek(
            to: CMTime(seconds: elapsed, preferredTimescale: 600),
            toleranceBefore: tolerance, toleranceAfter: tolerance
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.generation == generation else { return }
                self.isSeeking = false
                if self.needsSeek { self.seek() }
            }
        }
    }

    private func show(_ time: TimeInterval) {
        if let duration = player?.currentItem?.duration, duration.isNumeric,
           length != duration.seconds {
            length = duration.seconds
        }
        // The player is still on its way to where the finger is.
        if !isScrubbing && !isSeeking { elapsed = time }
    }

    func finished(_ notification: Notification) {
        guard let item = notification.object as? AVPlayerItem,
              item === player?.currentItem
        else { return }
        // It ended just before it went back to an earlier place.
        let isGoingBack = isSeeking && elapsed < (length ?? 0) - 0.2
        guard !isScrubbing, !isGoingBack else { return }
        isPlaying = false
        jump(to: 0)
        Sound.stop()
    }

    private func load(_ asset: PHAsset) async {
        isLoading = true
        failed = false
        let generation = self.generation
        let item = await PhotoStore.playerItem(for: asset)
        guard generation == self.generation else { return }

        isLoading = false
        guard let item else {
            failed = true
            return
        }
        await Sound.start()
        guard generation == self.generation else { return }
        let player = AVPlayer(playerItem: item)
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 10), queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                self?.show(time.seconds)
            }
        }
        self.player = player
        player.play()
        isPlaying = true
    }
}

/// Draws the video without controls, so swipes still reach the pager.
private struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer? { layer as? AVPlayerLayer }
    }

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.playerLayer?.videoGravity = .resizeAspect
        view.playerLayer?.player = player
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {
        view.playerLayer?.player = player
    }
}
