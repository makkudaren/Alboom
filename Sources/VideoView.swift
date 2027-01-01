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

/// Shows a still from the video. Tapping plays and pauses it.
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
        .overlay(alignment: .bottom) { timeLabel.opacity(isZoomed ? 0 : 1) }
        .contentShape(Rectangle())
        // Waits to see if a second tap follows, because that zooms. The pager does that.
        .gesture(TapGesture(count: 2).exclusively(
            before: TapGesture().onEnded { playback.toggle(asset) }))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Video \(label), \(asset.durationText)")
        .accessibilityHint(playback.isPlaying ? "Pauses the video" : "Plays the video")
        .accessibilityAction { playback.toggle(asset) }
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
        } else if !playback.isPlaying && !isZoomed {
            Image(systemName: "play.fill")
                .font(.title2)
                .foregroundColor(.white)
                .frame(width: 64, height: 64)
                .background(Circle().fill(.black.opacity(0.6)))
        }
    }

    private var timeLabel: some View {
        Text(timeText)
            .monospacedDigit()
            .mediaBadge()
    }

    private var timeText: String {
        if playback.failed { return "Couldn't play this video" }
        if playback.player == nil { return asset.durationText }
        return "\(PHAsset.timeText(playback.elapsed)) / \(asset.durationText)"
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
    private var timeObserver: Any?
    /// Goes up on every stop, so a video that loads too late is ignored.
    private var generation = 0

    func toggle(_ asset: PHAsset) {
        if isPlaying {
            pause()
        } else if let player {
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
    }

    func finished(_ notification: Notification) {
        guard let player, let item = notification.object as? AVPlayerItem,
              item === player.currentItem
        else { return }
        isPlaying = false
        elapsed = 0
        player.seek(to: .zero)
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
            forInterval: CMTime(value: 1, timescale: 4), queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                self?.elapsed = time.seconds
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
