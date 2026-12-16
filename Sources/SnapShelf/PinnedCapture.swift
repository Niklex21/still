import AppKit
import SwiftUI
import SnapShelfCore

final class PinnedCaptureController: NSWindowController, NSWindowDelegate {
    private let interaction = ShelfInteraction()
    private var placing = true
    private var gesture: (pair: TrackpadPair, frame: CGRect, anchor: CGPoint)?
    private var lastTouchEnd: TimeInterval = -.infinity
    private var pendingFrame: CGRect?
    private var preciseFrame: CGRect?
    private var displayLink: CADisplayLink?
    private var commitMove: DispatchWorkItem?
    private var reportedFrame: CGRect?
    var onMove: ((CGRect) -> Void)?
    init(item: Capture, store: CaptureStore, offset: Int, onHover: @escaping (UUID?) -> Void) {
        interaction.onHoverChanged = onHover
        let anchor = PanelPlacement.savedPoint("pinAnchor.v2")
        let screen = PanelPlacement.screen(containing: anchor)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let scale = min(1, 500 / CGFloat(max(1, item.width)), 360 / CGFloat(max(1, item.height)))
        let size = NSSize(width: max(180, CGFloat(item.width) * scale), height: max(120, CGFloat(item.height) * scale))
        let frame = PanelPlacement.pinFrame(size: size, screen: screen, anchor: anchor, depth: offset)
        let panel = ShelfPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        panel.title = "Pinned · \(item.title)"
        panel.level = .floating; panel.isFloatingPanel = true; panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.onDismiss = { [weak store] in if store?.captures.first(where: { $0.id == item.id })?.isPinned == true { store?.togglePin(item.id) } }
        let host = PinHostingView(rootView: PinnedCaptureView(store: store, id: item.id, interaction: interaction))
        host.sizingOptions = []; host.allowedTouchTypes = [.indirect]
        panel.contentView = host
        panel.contentAspectRatio = size
        panel.minSize = NSSize(width: 180, height: 120)
        super.init(window: panel)
        panel.delegate = self; placing = false
        host.onPair = { [weak self] pair, point, time in self?.updatePair(pair, anchor: point, time: time) }
        panel.onMagnify = { [weak self] event in
            self?.adjust(scale: max(0.01, 1 + event.magnification * 1.2), movement: .zero,
                         anchor: event.locationInWindow, time: event.timestamp)
            if !event.phase.isDisjoint(with: [.ended, .cancelled]) { self?.finishAdjustment() }
        }
        panel.onScroll = { [weak self] event in
            guard event.hasPreciseScrollingDeltas else { return false }
            if event.momentumPhase.isEmpty {
                self?.adjust(scale: 1, movement: event.trackpadMovement, anchor: event.locationInWindow, time: event.timestamp)
            }
            if !event.phase.isDisjoint(with: [.ended, .cancelled]) { self?.finishAdjustment() }
            return true
        }
    }
    // Scale around the point under the pointer, allowing simultaneous
    // two-finger translation without letting the image drift offscreen.
    static func transformed(_ frame: CGRect, anchor: CGPoint, scale: CGFloat, movement: CGPoint,
                            screen: CGRect, minimum: CGSize) -> CGRect {
        let lower = max(max(180, minimum.width) / frame.width, max(120, minimum.height) / frame.height)
        let upper = min(screen.width / frame.width, screen.height / frame.height)
        let factor = min(upper, max(lower, scale))
        let target = CGRect(x: frame.minX + anchor.x * (1 - factor) + movement.x,
                            y: frame.minY + anchor.y * (1 - factor) + movement.y,
                            width: frame.width * factor, height: frame.height * factor)
        return PanelPlacement.clamped(target, to: screen)
    }
    func updatePair(_ pair: TrackpadPair?, anchor: CGPoint, time: TimeInterval) {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        guard let pair else {
            guard gesture != nil else { return }
            gesture = nil
            lastTouchEnd = time
            finishAdjustment()
            return
        }
        guard let initial = gesture else {
            finishAdjustment()
            gesture = (pair, window.frame, anchor)
            return
        }
        let translation = pair.travel(from: initial.pair)
        let scale = pair.magnification(from: initial.pair)
        guard scale != 1 || hypot(translation.x, translation.y) >= 1.5 || preciseFrame != nil else { return }
        let frame = Self.transformed(initial.frame, anchor: initial.anchor, scale: scale, movement: translation,
                                     screen: screen.visibleFrame, minimum: window.minSize)
        queue(frame)
    }
    // Some devices only send named gestures. Ignore duplicate events from
    // AppKit during a raw pair and the inertial tail after the fingers lift.
    func adjust(scale: CGFloat, movement: CGPoint, anchor: CGPoint, time: TimeInterval) {
        guard gesture == nil, time - lastTouchEnd > 0.05,
              let window, let screen = window.screen ?? NSScreen.main else { return }
        let base = preciseFrame ?? window.frame
        let focus = CGPoint(x: window.frame.minX + anchor.x - base.minX, y: window.frame.minY + anchor.y - base.minY)
        let next = Self.transformed(base, anchor: focus, scale: scale, movement: movement,
                                    screen: screen.visibleFrame, minimum: window.minSize)
        guard next != base else { return }
        queue(next)
        // Some trackpads omit the end phase. Persist the final position once.
        commitMove?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.finishAdjustment() }
        commitMove = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    // Keep subpixel changes even when AppKit rounds a window frame. Apply
    // only the latest sample on each refresh, without forcing a redraw.
    private func queue(_ frame: CGRect) {
        guard let window else { return }
        preciseFrame = frame
        pendingFrame = frame
        if displayLink == nil {
            let link = window.displayLink(target: self, selector: #selector(displayTick(_:)))
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
        displayLink?.isPaused = false
    }
    @objc private func displayTick(_ link: CADisplayLink) {
        if pendingFrame == nil { link.isPaused = true; return }
        flushFrame()
    }
    func flushFrame() {
        guard let window, let next = pendingFrame else { return }
        pendingFrame = nil
        if next == window.frame { return }
        placing = true
        window.setFrame(next, display: false, animate: false)
        placing = false
    }
    func finishAdjustment() {
        guard gesture == nil else { return }
        commitMove?.cancel(); commitMove = nil
        displayLink?.invalidate(); displayLink = nil
        guard preciseFrame != nil else { return }
        flushFrame()
        preciseFrame = nil
        reportPosition()
    }
    private func reportPosition() {
        guard let window, window.isVisible, reportedFrame != window.frame else { return }
        reportedFrame = window.frame
        onMove?(window.frame)
    }
    func place(anchor: CGPoint?, depth: Int) {
        guard let window else { return }
        guard gesture == nil, preciseFrame == nil else { return }
        let screen = PanelPlacement.screen(containing: anchor)?.visibleFrame ?? window.frame
        placing = true
        window.setFrame(PanelPlacement.pinFrame(size: window.frame.size, screen: screen, anchor: anchor, depth: depth), display: false)
        reportedFrame = window.frame
        placing = false
    }
    func windowDidMove(_ notification: Notification) {
        if !placing, gesture == nil, preciseFrame == nil { reportPosition() }
    }
    override func close() {
        commitMove?.cancel()
        displayLink?.invalidate(); displayLink = nil
        interaction.dismiss()
        super.close()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

private final class PinHostingView: NSHostingView<PinnedCaptureView> {
    var onPair: ((TrackpadPair?, CGPoint, TimeInterval) -> Void)?
    private func track(_ event: NSEvent) {
        onPair?(TrackpadPair(event: event, in: self), event.locationInWindow, event.timestamp)
    }
    override func touchesBegan(with event: NSEvent) { track(event) }
    override func touchesMoved(with event: NSEvent) { track(event) }
    override func touchesEnded(with event: NSEvent) { track(event) }
    override func touchesCancelled(with event: NSEvent) { onPair?(nil, event.locationInWindow, event.timestamp) }
}

private struct PinnedCaptureView: View {
    @ObservedObject var store: CaptureStore
    let id: UUID
    @ObservedObject var interaction: ShelfInteraction
    var body: some View {
        if let item = store.captures.first(where: { $0.id == id }) {
            ShelfThumbnail(store: store, item: item, expanded: true, interaction: interaction, pinned: true)
                .help("Pinch to resize · Slide two fingers to move · Option-drag to copy")
        }
    }
}
