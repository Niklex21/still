import AppKit

/// Device points have a bottom-left origin. Keep finger distance separate
/// from travel so even adjacent fingers can pan or draw a short arrow.
struct TrackpadPair {
    let center: CGPoint
    let span: CGFloat
    init(_ first: CGPoint, _ second: CGPoint) {
        center = CGPoint(x: (first.x + second.x) / 2, y: (first.y + second.y) / 2)
        span = hypot(second.x - first.x, second.y - first.y)
    }
    init?(event: NSEvent, in view: NSView) {
        let touches = event.touches(matching: .touching, in: view)
        let active = touches.filter { !$0.isResting }
        let pair = Array(active.count == 2 ? active : touches)
        guard pair.count == 2 else { return nil }
        func point(_ touch: NSTouch) -> CGPoint {
            CGPoint(x: touch.normalizedPosition.x * touch.deviceSize.width,
                    y: touch.normalizedPosition.y * touch.deviceSize.height)
        }
        self.init(point(pair[0]), point(pair[1]))
    }
    func travel(from initial: Self) -> CGPoint {
        CGPoint(x: (center.x - initial.center.x) * 3.5, y: (center.y - initial.center.y) * 3.5)
    }
    func magnification(from initial: Self) -> CGFloat {
        let delta = span - initial.span
        // A little finger wobble during a pan shouldn't resize the image.
        let deadZone = max(0.8, initial.span * 0.012)
        guard abs(delta) > deadZone else { return 1 }
        let change = 1.2 * (abs(delta) - deadZone) / max(initial.span, 30)
        return 1 + (delta < 0 ? -change : change)
    }
}

extension NSEvent {
    /// Follow the fingers regardless of the user's Natural Scrolling setting.
    var trackpadMovement: CGPoint {
        let sign: CGFloat = isDirectionInvertedFromDevice ? 1 : -1
        return CGPoint(x: sign * scrollingDeltaX, y: -sign * scrollingDeltaY)
    }
}
