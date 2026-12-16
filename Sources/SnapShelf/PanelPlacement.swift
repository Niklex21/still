import AppKit
import SnapShelfCore

/// Stores an edge anchor, independent of screenshot size and screen resolution.
enum PanelPlacement {
    static func shelfFrame(size: CGSize, screen: CGRect, origin: CGPoint?, corner: ActionCorner = .bottomLeft) -> CGRect {
        let start = CGPoint(x: corner.right ? screen.maxX - size.width - 20 : screen.minX + 20,
                            y: corner.top ? screen.maxY - size.height - 20 : screen.minY + 20)
        return clamped(CGRect(origin: origin ?? start, size: size), to: screen)
    }
    static func pinFrame(size: CGSize, screen: CGRect, anchor: CGPoint?, depth: Int, occupied: [CGRect] = []) -> CGRect {
        let anchor = anchor ?? CGPoint(x: screen.maxX - 24, y: screen.minY + 24)
        let base = clamped(CGRect(x: anchor.x - size.width, y: anchor.y, width: size.width, height: size.height), to: screen)
        // New references cascade into free space. Never move existing
        // references just because another one was added or dragged.
        let dx: CGFloat = base.minX - screen.minX < 128 && base.midX < screen.midX ? 16 : -16
        let dy: CGFloat = screen.maxY - base.maxY < 128 && base.midY > screen.midY ? -16 : 16
        var candidate = base
        for step in min(max(0, depth), 8)...8 {
            candidate = clamped(base.offsetBy(dx: CGFloat(step) * dx, dy: CGFloat(step) * dy), to: screen)
            if !occupied.contains(where: { abs($0.maxX - candidate.maxX) < 8 && abs($0.minY - candidate.minY) < 8 }) { break }
        }
        return candidate
    }
    static func clamped(_ frame: CGRect, to screen: CGRect) -> CGRect {
        let size = CGSize(width: min(frame.width, screen.width), height: min(frame.height, screen.height))
        return CGRect(x: max(screen.minX, min(frame.minX, screen.maxX - size.width)), y: max(screen.minY, min(frame.minY, screen.maxY - size.height)), width: size.width, height: size.height)
    }
    static func savedPoint(_ key: String, defaults: UserDefaults = .standard) -> CGPoint? {
        guard let values = defaults.array(forKey: key) as? [Double], values.count == 2, values.allSatisfy(\.isFinite) else { return nil }
        return CGPoint(x: values[0], y: values[1])
    }
    static func save(_ point: CGPoint, key: String, defaults: UserDefaults = .standard) { defaults.set([point.x, point.y], forKey: key) }
    static func screen(containing point: CGPoint?) -> NSScreen? {
        point.flatMap { point in NSScreen.screens.first { $0.visibleFrame.insetBy(dx: -1, dy: -1).contains(point) } } ?? NSScreen.main
    }
}

final class ShelfPositionMemory: NSObject, NSWindowDelegate {
    var applyingLayout = false
    func windowDidMove(_ notification: Notification) {
        guard !applyingLayout, let window = notification.object as? NSWindow, window.isVisible else { return }
        PanelPlacement.save(window.frame.origin, key: "shelfOrigin.v2")
    }
}
