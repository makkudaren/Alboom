import SwiftUI

/// How far the open photo is zoomed in, and where it's moved to.
struct PhotoZoom: Equatable {
    var scale: CGFloat = 1
    /// How far the photo's middle is moved.
    var offset = CGSize.zero

    var isZoomed: Bool { scale > 1.01 }

    /// Changes the scale so that what was at `anchor` ends up at `point`. Both are
    /// measured from the middle.
    func scaled(to newScale: CGFloat, from anchor: CGPoint, to point: CGPoint) -> PhotoZoom {
        let ratio = newScale / max(0.01, scale)
        return PhotoZoom(
            scale: newScale,
            offset: CGSize(
                width: point.x - (anchor.x - offset.width) * ratio,
                height: point.y - (anchor.y - offset.height) * ratio))
    }
}

/// How far one photo can be zoomed and moved.
struct ZoomLimits {
    let area: CGSize
    /// The photo's size when it isn't zoomed.
    let photo: CGSize
    /// How far the photo's middle is below the middle of the area.
    var middle: CGFloat = 0

    /// The scale at which the photo covers the whole area.
    private var fillScale: CGFloat {
        max(area.width / max(1, photo.width), area.height / max(1, photo.height))
    }
    private var largestScale: CGFloat { max(5, fillScale * 2) }
    var doubleTapScale: CGFloat { max(2.5, fillScale) }

    /// How far the photo can be moved each way before its edge comes into view.
    func reach(at scale: CGFloat) -> CGSize {
        CGSize(
            width: max(0, (photo.width * scale - area.width) / 2),
            height: max(0, (photo.height * scale - area.height) / 2))
    }

    func clamped(_ scale: CGFloat) -> CGFloat {
        min(largestScale, scale)
    }

    /// Follows the fingers less once the photo is smaller or larger than allowed.
    func stretched(_ scale: CGFloat) -> CGFloat {
        if scale < 1 { return 1 - (1 - scale) * 0.6 }
        return clamped(scale) + max(0, scale - largestScale) * 0.2
    }

    /// Follows the finger less once an edge of the photo is in view.
    func stretched(_ offset: CGSize, at scale: CGFloat) -> CGSize {
        let inside = clamped(offset, at: scale)
        return CGSize(
            width: inside.width + (offset.width - inside.width) * 0.4,
            height: inside.height + (offset.height - inside.height) * 0.4)
    }

    /// Where the photo comes to rest.
    func settled(_ zoom: PhotoZoom) -> PhotoZoom {
        guard zoom.scale > 1.05 else { return PhotoZoom() }
        return PhotoZoom(scale: zoom.scale, offset: clamped(zoom.offset, at: zoom.scale))
    }

    private func clamped(_ offset: CGSize, at scale: CGFloat) -> CGSize {
        let reach = reach(at: scale)
        let center = middle * scale
        return CGSize(
            width: min(reach.width, max(-reach.width, offset.width)),
            height: min(reach.height, max(-reach.height, offset.height + center)) - center)
    }
}

/// Tells a pager about pinches, taps, and drags of a zoomed photo. Uses UIKit,
/// because in SwiftUI a pinch doesn't say where the fingers are before iOS 17.
///
/// Put it behind the photo. The gestures are added to the screen around it, so the
/// pager's own swipes, buttons and Live Photos keep working.
struct ZoomGestures: UIViewRepresentable {
    enum Event {
        /// Points are measured from the middle of the view.
        case pinchBegan(CGPoint)
        case pinchChanged(scale: CGFloat, CGPoint)
        case pinchEnded
        /// Gets the distance since the last time.
        case dragged(CGPoint)
        case dragEnded(velocity: CGPoint)
        case tapped
        case doubleTapped(CGPoint)
    }

    let isEnabled: Bool
    /// Dragging only counts for a zoomed photo.
    let isZoomed: Bool
    /// Whether gestures that start outside of the view count too.
    let coversScreen: Bool
    let onEvent: (Event) -> Void

    func makeUIView(context: Context) -> ZoomGestureView {
        ZoomGestureView(frame: .zero)
    }

    func updateUIView(_ view: ZoomGestureView, context: Context) {
        view.isOn = isEnabled
        view.isZoomed = isZoomed
        view.coversScreen = coversScreen
        view.onEvent = onEvent
    }
}

/// Goes behind a control on top of a photo, so that touches on it don't zoom the photo
/// or count as a tap on it.
struct ZoomShield: UIViewRepresentable {
    final class ShieldView: UIView {
        private static let all = NSHashTable<ShieldView>.weakObjects()

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            Self.all.add(self)
        }

        required init?(coder: NSCoder) {
            fatalError("Only made in code")
        }

        static func covers(_ touch: UITouch) -> Bool {
            all.allObjects.contains {
                $0.window != nil && $0.window === touch.window
                    && $0.bounds.contains(touch.location(in: $0))
            }
        }
    }

    func makeUIView(context: Context) -> ShieldView { ShieldView(frame: .zero) }

    func updateUIView(_ view: ShieldView, context: Context) {}
}

final class ZoomGestureView: UIView, UIGestureRecognizerDelegate {
    var isOn = false
    var isZoomed = false
    var coversScreen = false
    var onEvent: (ZoomGestures.Event) -> Void = { _ in }

    private let pinch = UIPinchGestureRecognizer()
    private let pan = UIPanGestureRecognizer()
    private let tap = UITapGestureRecognizer()
    private let doubleTap = UITapGestureRecognizer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        pinch.addTarget(self, action: #selector(pinched))
        pan.addTarget(self, action: #selector(panned))
        pan.maximumNumberOfTouches = 1
        tap.addTarget(self, action: #selector(tapped))
        doubleTap.addTarget(self, action: #selector(doubleTapped))
        doubleTap.numberOfTapsRequired = 2
        tap.require(toFail: doubleTap)
        for gesture in gestures {
            gesture.delegate = self
            gesture.cancelsTouchesInView = false
            gesture.delaysTouchesEnded = false
        }
    }

    required init?(coder: NSCoder) {
        fatalError("Only made in code")
    }

    private var gestures: [UIGestureRecognizer] { [pinch, pan, tap, doubleTap] }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        for gesture in gestures { gesture.view?.removeGestureRecognizer(gesture) }
        guard window != nil else { return }
        // The view of this screen only, so sheets on top of it don't count.
        var responder = next
        while let current = responder, !(current is UIViewController) { responder = current.next }
        guard let screen = (responder as? UIViewController)?.view else { return }
        for gesture in gestures { screen.addGestureRecognizer(gesture) }
    }

    private func point(of gesture: UIGestureRecognizer) -> CGPoint {
        let location = gesture.location(in: self)
        return CGPoint(x: location.x - bounds.midX, y: location.y - bounds.midY)
    }

    @objc private func pinched() {
        switch pinch.state {
        case .began:
            onEvent(.pinchBegan(point(of: pinch)))
        case .changed:
            if pinch.numberOfTouches < 2 {
                // One finger was lifted. Ends the pinch, because the photo would
                // jump to the other one.
                onEvent(.pinchEnded)
                pinch.isEnabled = false
                pinch.isEnabled = true
            } else {
                onEvent(.pinchChanged(scale: pinch.scale, point(of: pinch)))
            }
        case .ended, .cancelled, .failed:
            onEvent(.pinchEnded)
        default:
            break
        }
    }

    @objc private func panned() {
        switch pan.state {
        case .changed:
            onEvent(.dragged(pan.translation(in: self)))
            pan.setTranslation(.zero, in: self)
        case .ended:
            onEvent(.dragEnded(velocity: pan.velocity(in: self)))
        case .cancelled, .failed:
            onEvent(.dragEnded(velocity: .zero))
        default:
            break
        }
    }

    @objc private func tapped() {
        onEvent(.tapped)
    }

    @objc private func doubleTapped() {
        onEvent(.doubleTapped(point(of: doubleTap)))
    }

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        gesture !== pan || isZoomed
    }

    func gestureRecognizer(
        _ gesture: UIGestureRecognizer, shouldReceive touch: UITouch
    ) -> Bool {
        isOn && !ZoomShield.ShieldView.covers(touch)
            && (coversScreen || bounds.contains(touch.location(in: self)))
    }

    func gestureRecognizer(
        _ gesture: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        true
    }
}
