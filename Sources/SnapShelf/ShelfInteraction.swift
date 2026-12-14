import Foundation
import Combine
import SnapShelfCore

enum ShelfLayout {
    static let compactCardTop: CGFloat = 44
    static let tuckedSize = CGSize(width: 66, height: 32)
    // Invisible clearance for the card shadows, not a visible panel backdrop.
    static func minimizedSize(recentCount: Int, hasOlder: Bool, layout: ShelfPreferences = .init()) -> CGSize {
        let card = layout.size.card
        let count = CGFloat(max(recentCount, hasOlder ? 0 : 1))
        let gaps = max(0, count + (hasOlder ? 1 : 0) - 1) * 12
        let stack = hasOlder ? (124 * card.height / 108).rounded() : 0
        if layout.vertical {
            return CGSize(width: max(174, card.width + 40),
                          height: compactCardTop + 12 + (count + (hasOlder ? 1 : 0)) * card.height + gaps)
        }
        return CGSize(width: max(174, 40 + count * card.width + gaps + stack), height: compactCardTop + card.height + 12)
    }
    static func panelSize(expanded: Bool, compact: CGSize, current: CGSize, shelfCount: Int,
                          availableWidth: CGFloat, layout: ShelfPreferences = .init()) -> CGSize {
        guard expanded else { return CGSize(width: min(compact.width, availableWidth), height: compact.height) }
        // Keep the pointer inside while an older stack opens under it.
        let card = layout.size.card
        let row = min(560, 16 + CGFloat(shelfCount) * (card.width + 8))
        let width = min(availableWidth, max(compact.width, current.width, 240, layout.vertical ? 0 : row))
        return CGSize(width: width, height: max(card.height + 54, compact.height, current.height))
    }
}

/// Ignore predominantly vertical movement for the entire gesture. Inertial
/// wheel events never start another swipe after the fingers lift.
struct ShelfSwipe {
    private var horizontal: Bool?
    private var x: CGFloat = 0
    private var y: CGFloat = 0
    private var began: TimeInterval?
    private(set) var offset: CGFloat = 0
    mutating func move(dx: CGFloat, dy: CGFloat, time: TimeInterval) {
        if began == nil { began = time }
        x += dx; y += dy
        if horizontal == nil, max(abs(x),abs(y)) >= 6 { horizontal = abs(x) > abs(y) * 1.4 }
        if horizontal == true { offset = x }
    }
    mutating func finish(time: TimeInterval, cancelled: Bool) -> Bool {
        defer { self = ShelfSwipe() }
        guard let began, !cancelled, horizontal == true else { return false }
        return abs(offset) >= 58 || (abs(offset) >= 30 && time - began <= 0.18)
    }
}

/// Keeps pointer, scrolling, and review timing independent of thumbnail layout.
final class ShelfInteraction: ObservableObject {
    @Published private(set) var tucked = false
    @Published var swipeOffset: CGFloat = 0
    @Published var fold: CGFloat = 0
    var foldRight = false
    var foldTop = false
    @Published private(set) var expanded = false
    @Published private(set) var scrolling = false
    @Published private(set) var hoveredID: UUID?
    @Published private(set) var pointerIsInside = false
    @Published private(set) var manuallyOpened = false
    @Published private(set) var dragging = false
    var onHoverChanged: (UUID?) -> Void = { _ in }
    var onExpansion: (Bool) -> Void = { _ in }
    var onViewed: (Set<UUID>) -> Void = { _ in }
    private var inside = false
    private(set) var resizing = false
    private var candidate: UUID?
    private var visible: Set<UUID> = []
    private var reviewed: Set<UUID> = []
    private var expansionTask: DispatchWorkItem?
    private var settlingTask: DispatchWorkItem?
    private var reviewTask: DispatchWorkItem?
    private let reviewDelay: TimeInterval
    private let settlingDelay: TimeInterval
    private let expansionDelay: TimeInterval
    private let collapseDelay: TimeInterval

    init(reviewDelay: TimeInterval = 0.8, settlingDelay: TimeInterval = 0.25, expansionDelay: TimeInterval = 0.06, collapseDelay: TimeInterval = 0.26) {
        self.reviewDelay = reviewDelay; self.settlingDelay = settlingDelay
        self.expansionDelay = expansionDelay; self.collapseDelay = collapseDelay
    }
    static func visibleItems(frames: [UUID: CGRect], size: CGSize) -> Set<UUID> {
        let bounds = CGRect(origin: .zero, size: size)
        return Set(frames.compactMap { id, frame -> UUID? in
            let intersection = frame.intersection(bounds)
            guard frame.width > 0, frame.height > 0, !intersection.isNull,
                  intersection.width * intersection.height >= frame.width * frame.height * 0.65 else { return nil }
            return id
        })
    }
    deinit { expansionTask?.cancel(); settlingTask?.cancel(); reviewTask?.cancel() }
    func shouldHide(queueCount: Int, pendingCount: Int, afterAction: Bool = false) -> Bool {
        !manuallyOpened && !dragging && (queueCount == 0 || (!tucked && pendingCount == 0 && (!expanded || afterAction)))
    }
    func shouldHideWhenEmpty(queueCount: Int) -> Bool { !manuallyOpened && !dragging && queueCount == 0 }
    func shouldHideWhenMinimized(pendingCount: Int) -> Bool { !manuallyOpened && !expanded && !dragging && pendingCount == 0 }
    func present(expanded: Bool, manuallyOpened: Bool = false) {
        expansionTask?.cancel(); settlingTask?.cancel(); reviewTask?.cancel()
        tucked = false
        fold = 0; swipeOffset = 0
        self.manuallyOpened = manuallyOpened
        inside = false; pointerIsInside = false; candidate = nil; visible = []; setHovered(nil); scrolling = false; dragging = false; resizing = false
        setExpanded(expanded)
    }
    func tuck() {
        expansionTask?.cancel()
        settlingTask?.cancel()
        reviewTask?.cancel()
        tucked = true
        candidate = nil
        visible = []
        scrolling = false
        setHovered(nil)
    }
    func restore() {
        tucked = false
    }
    func dismiss() { present(expanded: false, manuallyOpened: false) }
    func pointerInside(_ inside: Bool) {
        self.inside = inside
        if pointerIsInside != inside { pointerIsInside = inside }
        guard !tucked, !resizing else { return }
        guard !inside else { return }
        expansionTask?.cancel()
        guard !manuallyOpened, !dragging else { return }
        let task = DispatchWorkItem { [weak self] in
            guard let self, !self.inside, !self.scrolling, !self.dragging else { return }
            self.setExpanded(false)
        }
        expansionTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + collapseDelay, execute: task)
    }
    func stackHovered(_ inside: Bool, delay: TimeInterval? = nil) {
        expansionTask?.cancel()
        guard !tucked, inside, !scrolling, !dragging, !resizing else { return }
        let task = DispatchWorkItem { [weak self] in
            guard let self, self.inside, !self.scrolling, !self.dragging else { return }
            self.setExpanded(true)
        }
        expansionTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + (delay ?? expansionDelay), execute: task)
    }
    func beginResize() {
        resizing = true
        expansionTask?.cancel()
    }
    func finishResize(pointerInside: Bool) {
        resizing = false
        self.pointerInside(pointerInside)
    }
    func beginDragging() {
        dragging = true; expansionTask?.cancel(); reviewTask?.cancel(); settlingTask?.cancel()
        candidate = nil; setHovered(nil)
    }
    func endDragging() {
        dragging = false
        if !inside { pointerInside(false) }
        scheduleReview()
        // Also reconciles the hidden state after the final successful drop.
        onExpansion(expanded)
    }
    private func setHovered(_ id: UUID?) {
        guard hoveredID != id else { return }
        hoveredID = id; onHoverChanged(id)
    }
    func setExpanded(_ value: Bool) {
        guard !tucked, expanded != value else { return }
        expanded = value
        if !value { setHovered(nil); visible = []; reviewTask?.cancel() }
        else { scheduleReview() }
        onExpansion(value)
    }
    func pointer(over id: UUID, inside: Bool) {
        guard !tucked else { return }
        if inside { candidate = id }
        else if candidate == id { candidate = nil }
        if !scrolling && !dragging { setHovered(candidate) }
    }
    func visibleItems(_ ids: Set<UUID>) {
        guard !tucked, visible != ids else { return }
        visible = ids
        scheduleReview()
    }
    func scrolled() {
        guard !tucked else { return }
        expansionTask?.cancel()
        settlingTask?.cancel()
        reviewTask?.cancel()
        scrolling = true
        setHovered(nil)
        let task = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.scrolling = false
            self.setHovered(self.candidate.flatMap { !self.expanded || self.visible.contains($0) ? $0 : nil })
            self.scheduleReview()
            if !self.inside { self.pointerInside(false) }
        }
        settlingTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + settlingDelay, execute: task)
    }
    private func scheduleReview() {
        reviewTask?.cancel()
        guard !tucked, expanded, !scrolling, !dragging else { return }
        let pending = visible.subtracting(reviewed)
        guard !pending.isEmpty else { return }
        let task = DispatchWorkItem { [weak self] in
            guard let self, !self.tucked, self.expanded, !self.scrolling, !self.dragging else { return }
            let seen = pending.intersection(self.visible)
            self.reviewed.formUnion(seen)
            if !seen.isEmpty { self.onViewed(seen) }
        }
        reviewTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + reviewDelay, execute: task)
    }
}
