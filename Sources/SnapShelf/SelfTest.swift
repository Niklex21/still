import AppKit
import SnapShelfCore
import Carbon

enum SelfTest {
    struct Failure: Error, CustomStringConvertible { let description: String }
    static func run() throws {
        // A named pasteboard never replaces the user's clipboard during QA.
        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        var checks = 0
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
            guard condition() else { throw Failure(description: message) }; checks += 1; print("PASS \(message)")
        }
        if CommandLine.arguments.contains("--editor-only") {
            let count = try ReleaseReadinessSelfTest.run()
            print("EDITOR TEST PASSED: \(count) checks")
            return
        }
        var selectionCallbacks = 0
        let cancelled = RegionSelector { _ in selectionCallbacks += 1 }
        cancelled.finish(nil)
        cancelled.present(screens: NSScreen.screens, backgrounds: [:])
        cancelled.finish(nil)
        try expect(cancelled.panels.isEmpty && selectionCallbacks == 1, "An obsolete screen freeze cannot reopen a canceled selector or complete twice")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Still-SelfTest-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try CaptureStore(root: root, pasteboard: clipboard)
        let width = 600, height = 400
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(NSColor.white.cgColor); context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(NSColor.red.cgColor); context.fill(CGRect(x: 0, y: 300, width: width, height: 100))
        context.setFillColor(NSColor.blue.cgColor); context.fill(CGRect(x: 0, y: 0, width: width, height: 80))
        let source = context.makeImage()!
        let item = try store.add(source, title: "Test original")
        try expect(store.shelf.count == 1, "Imported image enters shelf")
        try expect(store.pendingCount == 1, "New capture awaits attention")
        try expect(FileManager.default.fileExists(atPath: store.disk.url(item, original: true).path), "Original is stored separately")
        let model = EditorModel(), canvas = AnnotationCanvas(image: source, model: model); model.canvas = canvas
        let pencil = EditorModel(), sketch = AnnotationCanvas(image: source, model: pencil)
        pencil.canvas = sketch
        sketch.setFrameSize(CGSize(width: 640, height: 440))
        sketch.choose(.pen)
        let center = CGPoint(x: sketch.imageRect.midX, y: sketch.imageRect.midY)
        sketch.trackpadArrow(phase: .began, origin: center, delta: .zero)
        sketch.trackpadArrow(phase: .changed, origin: center, delta: .init(x: 70, y: -35))
        try expect(sketch.pending?.tool == .arrow && sketch.state.marks.isEmpty && pencil.tool == .pen,
                   "Two fingers preview an arrow without switching away from pencil")
        sketch.trackpadArrow(phase: .ended, origin: center, delta: .zero)
        try expect(sketch.state.marks.count == 1 && sketch.state.marks[0].points.count == 2 && sketch.pending == nil,
                   "Two fingers commit a single editable arrow")
        sketch.undo(nil)
        try expect(sketch.state.marks.isEmpty, "One undo removes the gesture arrow")
        for phase in [NSEvent.Phase.ended, .cancelled] {
            sketch.trackpadArrow(phase: .began, origin: center, delta: .zero)
            sketch.trackpadArrow(phase: phase, origin: center, delta: .init(x: 1, y: 1))
        }
        try expect(sketch.pending == nil && sketch.state.marks.isEmpty, "Canceled and tiny two-finger movements leave no marks")
        let origin = CGPoint(x: 18, y: 25), tip = CGPoint(x: 47, y: 36)
        sketch.pending = Mark(tool: .pen, points: [origin, origin], color: .red, width: 3)
        sketch.extendStroke(from: origin, to: center, twoFingers: false)
        try expect(sketch.pending?.tool == .pen && sketch.pending?.points.last == center, "A regular pencil drag stays freehand")
        sketch.extendStroke(from: origin, to: center, twoFingers: true)
        sketch.extendStroke(from: origin, to: tip, twoFingers: false)
        try expect(sketch.pending?.tool == .arrow && sketch.pending?.points == [origin, tip] && pencil.tool == .pen,
                   "Adding and lifting a second finger replaces the stroke with one straight arrow")
        sketch.pending = nil
        let gestureWindow = MarkupWindow(contentRect: sketch.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
        gestureWindow.isReleasedWhenClosed = false
        gestureWindow.contentView = sketch; gestureWindow.canvas = sketch
        sketch.choose(.arrow)
        // Send real scroll NSEvents directly through an offscreen window.
        // They are never posted to the user's session.
        func scroll(_ phase: CGScrollPhase, dx: Int32 = 0, momentum: Bool = false) {
            let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: dx, wheel3: 0)!
            // A physical modifier held during QA must not turn this synthetic
            // scroll into Command-zoom.
            event.flags = []
            event.location = CGPoint(x: center.x, y: (NSScreen.screens.first?.frame.height ?? 0) - center.y)
            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
            if momentum { event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 1) }
            gestureWindow.sendEvent(NSEvent(cgEvent: event)!)
        }
        scroll(.began); scroll(.changed, dx: 60); scroll(.ended); scroll(.changed, dx: 30, momentum: true)
        try expect(sketch.state.marks.count == 1 && sketch.state.marks.first?.tool == .arrow && !sketch.hasGestureArrow,
                   "Markup accepts trackpad events with the initial tool and ignores momentum")
        sketch.undo(nil); sketch.choose(.pen)
        scroll(.changed, dx: 45); scroll(.ended)
        try expect(sketch.state.marks.count == 1 && pencil.tool == .pen, "A delayed first phase still draws one arrow in Pencil")
        sketch.undo(nil)
        let adjacent = TrackpadPair(.init(x: 10, y: 12), .init(x: 12, y: 12))
        let parallel = TrackpadPair(.init(x: 38, y: 20), .init(x: 36, y: 20))
        sketch.updateTouches(adjacent, origin: center)
        sketch.updateTouches(parallel, origin: center)
        sketch.updateTouches(nil, origin: center)
        try expect(sketch.state.marks.count == 1 && sketch.state.marks.first?.tool == .arrow,
                   "Two adjacent touch contacts can draw without a click or scroll phase")
        sketch.undo(nil)
        sketch.updateTouches(adjacent, origin: center)
        sketch.updateTouches(parallel, origin: center)
        scroll(.began); scroll(.changed, dx: 30); scroll(.ended)
        sketch.updateTouches(nil, origin: center)
        try expect(sketch.state.marks.count == 1, "Overlapping touch and scroll streams never commit twice")
        sketch.undo(nil)
        sketch.updateTouches(adjacent, origin: center)
        sketch.updateTouches(TrackpadPair(.init(x: 0, y: 12), .init(x: 32, y: 12)), origin: center)
        sketch.updateTouches(nil, origin: center)
        try expect(sketch.state.marks.isEmpty, "Pinching to zoom does not create an arrow")
        let rendered = try canvas.render()
        func color(_ image: CGImage, _ x: Int, _ y: Int) -> NSColor { NSBitmapImageRep(cgImage: image).colorAt(x: x, y: y)!.usingColorSpace(.sRGB)! }
        let top = color(rendered, 20, 20), bottom = color(rendered, 20, 380)
        try expect(top.redComponent > 0.9 && top.blueComponent < 0.1, "Rendering preserves top orientation")
        try expect(bottom.blueComponent > 0.9 && bottom.redComponent < 0.1, "Rendering preserves bottom orientation")
        let keys = MarkTool.allCases.map(\.key)
        try expect(Set(keys).count == keys.count && keys.allSatisfy { $0.count == 1 }, "Every editor tool has a distinct single-key shortcut")
        if let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                     windowNumber: 0, context: nil, characters: "n", charactersIgnoringModifiers: "n",
                                     isARepeat: false, keyCode: UInt16(kVK_ANSI_N)) {
            canvas.keyDown(with: key)
        }
        try expect(model.tool == .pin && model.status == MarkTool.pin.hint, "N switches to numbered pins and updates the drawing hint")
        canvas.choose(.arrow)
        canvas.state.marks = [Mark(tool: .arrow, points: [CGPoint(x: 100, y: 200), CGPoint(x: 340, y: 200)], color: .red, width: 16)]
        let arrow = NSBitmapImageRep(cgImage: try canvas.render())
        func isInk(_ x: Int) -> Bool {
            guard let sample = arrow.colorAt(x: x, y: 200) else { return false }
            return sample.redComponent > 0.9 && sample.greenComponent < 0.1 && sample.blueComponent < 0.1
        }
        try expect((96...337).allSatisfy(isInk), "An arrow is continuous from the round tail through the head")
        try expect(!isInk(342) && !isInk(90), "An arrow stops at its tip without a protruding cap")
        canvas.state.marks = []
        canvas.checkpoint()
        canvas.state.marks.append(Mark(tool: .redact, points: [CGPoint(x: 100, y: 120), CGPoint(x: 250, y: 220)], color: .red, width: 5))
        canvas.changed()
        let edited = try canvas.render(), redacted = color(edited, 150, 150)
        try expect(redacted.redComponent < 0.01 && redacted.greenComponent < 0.01 && redacted.blueComponent < 0.01, "Redaction writes opaque black pixels")
        try expect(color(edited, 300, 150).redComponent > 0.95, "Redaction leaves surrounding image intact")
        canvas.undo(nil)
        try expect(canvas.state.marks.isEmpty && model.canRedo, "Undo removes annotation and enables redo")
        canvas.redo(nil)
        try expect(canvas.state.marks.count == 1, "Redo restores annotation")
        try store.saveEdit(item.id, image: edited)
        let reloaded = try CaptureStore(root: root, pasteboard: clipboard)
        try expect(reloaded.captures.count == 1 && reloaded.captures[0].revision == 1, "Edits survive library reload")
        let original = try Imaging.load(store.disk.url(item, original: true))
        try expect(color(original, 150, 150).redComponent > 0.95, "Saved edit preserves original for revert")
        store.copy(store.captures[0])
        try expect(NSImage(pasteboard: clipboard) != nil, "Copy places an actual image on clipboard")
        try expect(store.copiedID == item.id, "Successful copy publishes visible confirmation")
        try expect(store.pendingCount == 0 && store.shelf.isEmpty && store.captures.count == 1, "Copy consumes the queue entry while preserving history")
        let afterCopy = try CaptureStore(root: root, pasteboard: clipboard)
        try expect(afterCopy.pendingCount == 0, "Handled state survives app restart")
        let viewed = try store.add(source, title: "Viewed screenshot")
        store.markReviewed(viewed.id)
        try expect(store.pendingCount == 0, "Viewing clears attention")
        let dismissed = try store.add(source, title: "Dismissed screenshot")
        store.update(dismissed.id) { $0.onShelf = false }
        try expect(store.pendingCount == 0 && store.captures.first(where: { $0.id == dismissed.id })?.reviewedAt != nil, "Dismissing records an action")
        let missing = try store.add(source, title: "Missing file")
        try FileManager.default.removeItem(at: store.disk.url(missing))
        try expect(!store.copy(missing), "Missing image cannot report a successful copy")
        try expect(store.pendingCount == 1 && store.copiedID != missing.id, "Failed copy keeps screenshot awaiting attention")
        let cropped = edited.cropping(to: CGRect(x: 50, y: 50, width: 200, height: 180))!
        canvas.replace(cropped)
        try expect(canvas.state.image.width == 200 && canvas.state.image.height == 180, "Crop uses source pixel dimensions")
        canvas.undo(nil)
        try expect(canvas.state.image.width == 600, "Undo restores full image after crop")
        let suite = "Still-Shortcut-Test-\(UUID())"
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite) }
        preferences.set("off", forKey: "hotkeyPreset")
        let shortcuts = GlobalShortcutManager(defaults: preferences)
        shortcuts.start()
        let modifiers = UInt32(cmdKey | controlKey | optionKey | shiftKey)
        var occupied: EventHotKeyRef?
        var candidate: SnapShelfCore.KeyboardShortcut?
        for key in [UInt32(79), 80, 90, 113] {
            var ref: EventHotKeyRef?
            if RegisterEventHotKey(key, modifiers, EventHotKeyID(signature: 0x54455354, id: 99), GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                occupied = ref; candidate = SnapShelfCore.KeyboardShortcut(keyCode: key, modifiers: modifiers); break
            }
        }
        guard let candidate, let occupied else { throw Failure(description: "Could not reserve an isolated test shortcut") }
        try expect(!shortcuts.assign(candidate, to: .region), "An occupied system hotkey is rejected")
        try expect(shortcuts.bindings[.region] == nil, "Failed hotkey registration preserves previous assignment")
        UnregisterEventHotKey(occupied)
        shortcuts.beginRecording(.region)
        try expect(shortcuts.assign(candidate, to: .region), "A custom shortcut registers after its conflict is released")
        try expect(GlobalShortcutManager(defaults: preferences).bindings[.region] == candidate, "Custom shortcut survives manager reload")
        shortcuts.beginRecording(.window)
        try expect(!shortcuts.assign(candidate, to: .window), "Duplicate app shortcuts are rejected")
        shortcuts.cancelRecording()
        try expect(shortcuts.recording == nil && shortcuts.bindings[.region] == candidate, "Cancelling recording restores existing shortcuts")
        try expect(shortcuts.assign(nil, to: .region), "A single shortcut can be disabled")
        try expect(GlobalShortcutManager(defaults: preferences).bindings[.region] == nil, "Disabled shortcut survives manager reload")
        let waitingBefore = store.pendingCount
        let first = try store.add(source, title: "Scroll past this screenshot")
        let second = try store.add(source, title: "Stop on this screenshot")
        let interaction = ShelfInteraction(reviewDelay: 0.04, settlingDelay: 0.03, expansionDelay: 0.01, collapseDelay: 0.04)
        var seen: Set<UUID> = []
        interaction.onViewed = { ids in seen.formUnion(ids); store.markReviewed(ids) }
        func advance(_ seconds: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
        func eventually(_ message: String, _ condition: () -> Bool) throws {
            let deadline = Date().addingTimeInterval(3)
            while !condition() && Date() < deadline { advance(0.01) }
            try expect(condition(), message)
        }
        interaction.pointerInside(true)
        interaction.pointer(over: first.id, inside: true)
        advance(0.02)
        try expect(!interaction.expanded && interaction.hoveredID == first.id, "Recent preview hover enables actions without expanding the shelf")
        interaction.stackHovered(true)
        advance(0.02)
        try eventually("Hovering the older stack expands the shelf") { interaction.expanded }
        interaction.visibleItems([first.id])
        interaction.pointer(over: first.id, inside: true)
        interaction.scrolled()
        try expect(interaction.scrolling && interaction.hoveredID == nil, "Scrolling suppresses thumbnail hover actions")
        interaction.visibleItems([second.id])
        advance(0.015)
        try expect(seen.isEmpty, "Passing thumbnails are not marked viewed during scrolling")
        advance(0.1)
        try eventually("Only the screenshot left visible after scrolling is marked viewed") { seen == [second.id] }
        try expect(store.pendingCount == waitingBefore + 1, "Stable thumbnail viewing decreases the unread counter")
        interaction.pointerInside(false)
        advance(0.06)
        try eventually("Leaving the shelf collapses it after the grace period") { !interaction.expanded }
        interaction.visibleItems([first.id])
        advance(0.06)
        try expect(!seen.contains(first.id), "A minimized stack does not mark waiting screenshots as viewed")
        interaction.pointerInside(true)
        interaction.scrolled()
        advance(0.015)
        try expect(!interaction.expanded, "Scrolling over a minimized stack does not trigger expansion")
        interaction.pointerInside(false)
        let thirdID = UUID()
        let frames = [first.id: CGRect(x: 8, y: 8, width: 150, height: 108), second.id: CGRect(x: 166, y: 8, width: 150, height: 108), thirdID: CGRect(x: 324, y: 8, width: 150, height: 108)]
        try expect(ShelfInteraction.visibleItems(frames: frames, size: CGSize(width: 200, height: 124)) == [first.id], "Partially hidden thumbnails remain unread")
        try expect(ShelfInteraction.visibleItems(frames: frames, size: CGSize(width: 560, height: 124)) == [first.id, second.id, thirdID], "Expanded viewport includes newly revealed thumbnails")
        interaction.present(expanded: false)
        try expect(interaction.shouldHideWhenEmpty(queueCount: 0), "An empty capture queue hides")
        try expect(!interaction.shouldHideWhenEmpty(queueCount: 4), "A reviewed queue stays available")
        interaction.present(expanded: true)
        interaction.setExpanded(false)
        try expect(!interaction.shouldHideWhenEmpty(queueCount: 4), "Leaving the expanded fourth preview preserves the compact queue")
        interaction.present(expanded: true, manuallyOpened: true)
        interaction.pointerInside(true)
        interaction.pointerInside(false)
        advance(0.06)
        try expect(interaction.expanded && interaction.manuallyOpened, "A shortcut-opened shelf remains expanded after the pointer leaves")
        try expect(!interaction.shouldHideWhenEmpty(queueCount: 0), "Viewing every screenshot does not dismiss a manually opened shelf")
        interaction.scrolled()
        advance(0.1)
        try expect(interaction.expanded, "Scrolling outside a manually opened shelf does not collapse it")
        interaction.pointer(over: first.id, inside: true)
        interaction.visibleItems([first.id])
        interaction.tuck()
        interaction.pointerInside(true)
        interaction.pointer(over: second.id, inside: true)
        interaction.visibleItems([second.id])
        interaction.stackHovered(true)
        interaction.scrolled()
        advance(0.1)
        try expect(interaction.tucked && interaction.hoveredID == nil && !interaction.scrolling,
                   "A minimized handle cannot target a hidden capture or respond to scrolling")
        try expect(interaction.manuallyOpened && interaction.expanded,
                   "Minimizing preserves the previous History view")
        interaction.restore()
        try expect(!interaction.tucked && interaction.manuallyOpened, "Restoring returns to History")
        interaction.dismiss()
        try expect(!interaction.expanded && !interaction.manuallyOpened, "Explicit dismissal clears the manual-open state")
        interaction.present(expanded: false)
        interaction.pointerInside(true)
        advance(0.02)
        interaction.pointerInside(false)
        advance(0.06)
        try expect(!interaction.expanded, "A subsequent automatic capture preview still collapses normally")
        var hoverEvents: [UUID?] = []
        interaction.onHoverChanged = { hoverEvents.append($0) }
        interaction.pointer(over: first.id, inside: true)
        try expect(hoverEvents.last! == first.id, "Hover target is available for screenshot shortcuts")
        interaction.beginDragging()
        try expect(interaction.dragging && interaction.hoveredID == nil, "Dragging suspends hover shortcuts and review timers")
        interaction.stackHovered(true)
        advance(0.02)
        try expect(!interaction.expanded, "Dragging a recent preview cannot expand the older stack")
        try expect(!interaction.shouldHideWhenEmpty(queueCount: 0), "The last screenshot stays on screen during an active drag")
        let dragged = try store.add(source, title: "Drag this directly")
        let dragView = ScreenshotDragView.ImageDragView()
        let originalURL = store.disk.url(dragged)
        let transfers = ScreenshotTransferFiles(root: root.appendingPathComponent("DragTest"), lease: 0.03)
        let dragURL = try transfers.prepare(originalURL)
        let originalBytes = try Data(contentsOf: originalURL)
        let droppedBytes = try Data(contentsOf: dragURL)
        try expect(droppedBytes == originalBytes && dragURL.deletingLastPathComponent() != originalURL.deletingLastPathComponent(),
                   "Browser drags hand off an independent PNG outside the library")
        let canceledFile = try transfers.prepare(originalURL)
        transfers.finish(canceledFile, succeeded: false)
        try expect(!FileManager.default.fileExists(atPath: canceledFile.path) && FileManager.default.fileExists(atPath: dragURL.path),
                   "Cancel removes only that drag’s temporary file")
        let fileItem = ScreenshotDragView.ImageDragView.fileDragItem(for: dragURL)
        let dragBoard = NSPasteboard.withUniqueName()
        defer { dragBoard.releaseGlobally() }
        guard let writer = fileItem.item as? NSURL else { throw Failure(description: "Drag item has no file URL") }
        try expect(dragBoard.writeObjects([writer]), "Drag publishes a native file URL")
        let droppedFiles = dragBoard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        try expect(droppedFiles == [dragURL] && dragBoard.availableType(from: [.png, .tiff]) == nil,
                   "File upload targets receive a single PNG file without a second inline image representation")
        transfers.finish(dragURL, succeeded: true)
        try expect(FileManager.default.fileExists(atPath: dragURL.path), "Successful drop retains its PNG for asynchronous upload")
        try eventually("Completed drop expires without deleting the screenshot in History") {
            !FileManager.default.fileExists(atPath: dragURL.path) && FileManager.default.fileExists(atPath: originalURL.path)
        }
        dragView.onEnd = { success in
            store.finishShelfDrag(dragged.id, succeeded: success)
            interaction.endDragging()
        }
        dragView.completeDrag(success: false)
        try expect(store.captures.first(where: { $0.id == dragged.id })!.needsAttention, "Cancelled drag leaves screenshot unread")
        interaction.beginDragging()
        dragView.completeDrag(success: true)
        try expect(!store.captures.first(where: { $0.id == dragged.id })!.onShelf && !interaction.dragging, "Successful drop removes screenshot from previews and shelf after drag completion")
        var pinChanges = 0
        store.onPinsChanged = { pinChanges += 1 }
        let pin = try store.add(source, title: "Pinned test image")
        store.togglePin(pin.id)
        let pinned = store.captures.first(where: { $0.id == pin.id })!
        try expect(pinned.isPinned && !pinned.needsAttention, "Pinning marks viewed and preserves an independent floating image")
        let pinReload = try CaptureStore(root: root, pasteboard: clipboard)
        try expect(pinReload.captures.first(where: { $0.id == pin.id })!.isPinned, "Pin survives a library reload")
        let pinWindow = PinnedCaptureController(item: pinned, store: store, onHover: { _ in })
        try expect(pinWindow.window?.level == .floating && (pinWindow.window?.frame.maxX ?? 0) <= (NSScreen.main?.visibleFrame.maxX ?? 0), "Pinned window floats within its display")
        try expect(pinWindow.window?.styleMask.contains(.resizable) == true, "Pinned window can be resized")
        if let win = pinWindow.window, let screen = NSScreen.main?.visibleFrame {
            win.setFrame(CGRect(x: screen.midX - 150, y: screen.midY - 100, width: 300, height: 200), display: false)
            let focus = CGPoint(x: 150, y: 100)
            let pinBefore = win.frame
            pinWindow.updatePair(TrackpadPair(.init(x: 60, y: 70), .init(x: 140, y: 70)), anchor: focus, time: 1)
            pinWindow.updatePair(TrackpadPair(.init(x: 50, y: 80), .init(x: 170, y: 80)), anchor: focus, time: 1.1)
            try expect(win.frame == pinBefore, "Raw touch samples wait for the next display refresh")
            pinWindow.flushFrame()
            let moved = win.frame
            try expect(moved.width > pinBefore.width && moved.midX > pinBefore.midX && moved.midY > pinBefore.midY &&
                        abs(moved.width / moved.height - 1.5) < 0.02, "A single pinch moves and scales the pin without stretching it")
            pinWindow.adjust(scale: 2, movement: .zero, anchor: focus, time: 1.12)
            try expect(win.frame == moved, "A duplicate AppKit pinch cannot double the movement")
            pinWindow.updatePair(nil, anchor: focus, time: 1.2)
            pinWindow.adjust(scale: 0.01, movement: .zero, anchor: focus, time: 1.5)
            pinWindow.flushFrame()
            try expect(win.frame.width >= 180 && win.frame.height >= 120 && win.frame.width < moved.width,
                       "Pinching inward respects minimum size")
            pinWindow.adjust(scale: 20, movement: CGPoint(x: 9999,y: -9999), anchor: focus, time: 2)
            pinWindow.finishAdjustment()
            try expect(screen.insetBy(dx: -1, dy: -1).contains(win.frame) && abs(win.frame.width / win.frame.height - 1.5) < 0.02,
                       "Pins fit the usable display even at an extreme scale and translation")
        }
        if let win = pinWindow.window, let screen = NSScreen.main?.visibleFrame {
            let center = CGPoint(x: 150, y: 100)
            win.setFrame(CGRect(x: screen.midX - 150, y: screen.midY - 100, width: 300, height: 200), display: false)
            for i in 0..<30 {
                pinWindow.adjust(scale: 1.0005, movement: .zero, anchor: center, time: 3 + Double(i) / 240)
            }
            pinWindow.finishAdjustment()
            try expect(abs(win.frame.width - 304.53) < 1, "Tiny pinch deltas accumulate between display frames")
            let fingers = TrackpadPair(.init(x: 60, y: 70), .init(x: 140, y: 70))
            let slight = TrackpadPair(.init(x: 59, y: 70), .init(x: 141, y: 70))
            try expect(slight.magnification(from: fingers) > 1, "A small pinch exceeds the pan jitter threshold")
            func sample(_ x: CGFloat, _ y: CGFloat, _ span: CGFloat = 80) {
                let pair = TrackpadPair(CGPoint(x: x - span/2, y: y), CGPoint(x: x + span/2, y: y))
                pinWindow.updatePair(pair, anchor: center, time: 4)
                pinWindow.flushFrame()
            }
            let start = CGRect(x: (screen.midX - 150).rounded(), y: (screen.midY - 100).rounded(), width: 300, height: 200)
            for x: CGFloat in [-1, 1] {
                for y: CGFloat in [-1, 1] {
                    win.setFrame(CGRect(x: x > 0 ? screen.maxX - 300 : screen.minX,
                                        y: y > 0 ? screen.maxY - 200 : screen.minY, width: 300, height: 200), display: false)
                    let corner = win.frame
                    sample(100, 100)
                    sample(100 + 20*x, 100 + 20*y)
                    try expect(win.frame == corner, "The pin cannot be pushed past a display corner")
                    sample(100 + 18*x, 100 + 18*y)
                    try expect((corner.midX - win.frame.midX)*x >= 6 && (corner.midY - win.frame.midY)*y >= 6,
                               "Reversing a pan immediately leaves the screen edge")
                    pinWindow.updatePair(nil, anchor: center, time: 4.1)
                }
            }
            win.setFrame(start, display: false)
            sample(100, 100); sample(100, 100, 15)
            let minWidth = win.frame.width
            sample(100, 100, 19)
            try expect(win.frame.width > minWidth + 5, "Reversing a pinch at minimum size immediately zooms in")
            pinWindow.updatePair(nil, anchor: center, time: 5)
            win.setFrame(start, display: false)
            for i in 0...60 {
                let offset = 12 * sin(CGFloat(i) * .pi / 30)
                sample(90 + offset, 100 + offset/2, 80 + offset/2)
            }
            pinWindow.updatePair(nil, anchor: center, time: 6)
            try expect(win.frame == start, "A combined pinch and pan can return precisely to its original frame")
            pinWindow.adjust(scale: 1.2, movement: CGPoint(x: 10, y: 10), anchor: center, time: 7)
            pinWindow.beginDirectInteraction(time: 7.01)
            let direct = win.frame.offsetBy(dx: 20, dy: 10)
            win.setFrame(direct, display: false)
            pinWindow.flushFrame(); pinWindow.finishAdjustment()
            try expect(win.frame == direct, "A queued pinch cannot override a new direct drag")
        }
        pinWindow.window?.performClose(nil)
        try expect(store.captures.first(where: { $0.id == pin.id })?.isPinned == false && pinChanges == 2, "Closing a pin unpins it without deleting the screenshot")
        let pinDelegate = AppDelegate()
        pinDelegate.store = store
        store.togglePin(pin.id)
        pinDelegate.updateHoverTarget(pin.id, source: pin.id.uuidString)
        pinDelegate.performHoveredAction(.removeHovered)
        try expect(pinDelegate.hoveredCaptureID == nil && store.history.first(where: { $0.id == pin.id })?.isPinned == false &&
                   FileManager.default.fileExists(atPath: store.disk.url(pin).path),
                   "The dismiss shortcut over a pin unpins it, clears the target and keeps its file and history")
        try expect(actionLabel(.dismiss, item: pinned, pinned: true, hints: false) == "Unpin from Screen",
                   "The pin's dismiss hint identifies the action")
        store.togglePin(missing.id)
        try expect(store.captures.first(where: { $0.id == missing.id })?.isPinned == false, "Missing image cannot create an empty pin")
        try expect(shortcuts.assign(candidate, to: .copyHovered), "Hover shortcut can be customized independently")
        var otherRef: EventHotKeyRef?
        func reserveCandidate() -> OSStatus {
            RegisterEventHotKey(candidate.keyCode, candidate.modifiers, EventHotKeyID(signature: 0x54455354, id: 98), GetApplicationEventTarget(), 0, &otherRef)
        }
        try expect(reserveCandidate() == noErr, "Hover shortcuts do not capture keys when there is no hovered screenshot")
        if let otherRef { UnregisterEventHotKey(otherRef) }; otherRef = nil
        shortcuts.setHoveredTargetActive(true)
        try expect(reserveCandidate() != noErr, "Hover shortcut is registered while a screenshot is targeted")
        shortcuts.setHoveredTargetActive(false)
        try expect(reserveCandidate() == noErr, "Leaving the screenshot releases its keyboard shortcuts")
        if let otherRef { UnregisterEventHotKey(otherRef) }
        try expect(shortcuts.assign(nil, to: .copyHovered) && GlobalShortcutManager(defaults: preferences).bindings[.copyHovered] == nil, "Disabled hover shortcut stays disabled after reload")
        let edgeInteraction = ShelfInteraction(expansionDelay: 0.01, collapseDelay: 0.02)
        var expansions = 0
        edgeInteraction.onExpansion = { _ in expansions += 1 }
        edgeInteraction.pointerInside(true)
        edgeInteraction.stackHovered(true)
        let expansionDeadline = Date().addingTimeInterval(1)
        while !edgeInteraction.expanded && Date() < expansionDeadline { advance(0.01) }
        edgeInteraction.beginResize()
        // Native tracking areas send these when their layout changes, even if
        // the physical pointer is still in the panel's resulting frame.
        edgeInteraction.pointerInside(false)
        edgeInteraction.stackHovered(true)
        advance(0.04)
        try expect(edgeInteraction.expanded && expansions == 1, "Layout-generated exits cannot collapse an expanding shelf")
        edgeInteraction.finishResize(pointerInside: true)
        advance(0.05)
        try expect(edgeInteraction.expanded && expansions == 1, "A stationary pointer at the stack edge causes no resize loop")
        edgeInteraction.pointerInside(false)
        advance(0.04)
        try eventually("Physically leaving the settled panel collapses exactly once") { !edgeInteraction.expanded && expansions == 2 }
        for count in 1...20 {
            let compact = ShelfLayout.minimizedSize(recentCount: min(3, count), hasOlder: count > 3)
            let expandedSize = ShelfLayout.panelSize(expanded: true, compact: compact, current: compact, shelfCount: count, availableWidth: 1000)
            try expect(expandedSize.width >= compact.width && expandedSize.height >= compact.height, "Expansion contains all compact preview edges for \(count) screenshots")
        }
        let queueRoot = root.appendingPathComponent("Queue")
        let queue = try CaptureStore(root: queueRoot, pasteboard: clipboard)
        var queueItems: [Capture] = []
        for index in 0..<6 { queueItems.append(try queue.add(source, title: "Queue \(index)")) }
        let currentIDs = Array(queueItems.suffix(3).reversed().map(\.id))
        let olderIDs = Array(queueItems.prefix(3).reversed().map(\.id))
        try expect(queue.compactShelf.recent.map(\.id) == currentIDs && queue.compactShelf.older.map(\.id) == olderIDs, "Current batch has three previews with earlier captures in the older stack")
        let internalDrag = NSItemProvider()
        queue.beginShelfDrag(currentIDs[0])
        try expect(!importDrop([internalDrag], store: queue), "Dropping back into Still is rejected without consuming a preview")
        queue.finishShelfDrag(currentIDs[0], succeeded: false)
        try expect(queue.compactShelf.recent.map(\.id) == currentIDs && queue.activeDragID == nil, "Cancelling a drop preserves the current preview list and releases drag state")
        queue.finishShelfDrag(currentIDs[0], succeeded: true)
        try expect(queue.compactShelf.recent.map(\.id) == Array(currentIDs.dropFirst()), "Dragging out a current preview never promotes an older image")
        try expect(queue.compactShelf.older.map(\.id) == olderIDs && queue.captures.count == 6, "Dragging preserves older stack and complete local history")
        let queueReload = try CaptureStore(root: queueRoot, pasteboard: clipboard)
        try expect(queueReload.compactShelf.recent.map(\.id) == Array(currentIDs.dropFirst()) && queueReload.compactShelf.older.map(\.id) == olderIDs, "Current and older membership survive restart without refilling slots")
        queue.togglePin(currentIDs[1])
        queue.dismissCurrentPreviews()
        try expect(queue.compactShelf.recent.isEmpty && queue.compactShelf.older.isEmpty, "Closing dismisses the entire queue, including older stacked previews")
        try expect(queue.captures.count == 6 && queue.captures.first(where: { $0.id == currentIDs[1] })!.isPinned, "Closing previews preserves image history and independent pins")
        let afterClose = try CaptureStore(root: queueRoot, pasteboard: clipboard)
        try expect(afterClose.compactShelf.recent.isEmpty && afterClose.compactShelf.older.isEmpty, "A closed batch stays cleared after app restart")
        let fresh = try queue.add(source, title: "New batch")
        try expect(queue.compactShelf.recent.map(\.id) == [fresh.id] && queue.compactShelf.older.isEmpty, "A new screenshot cannot resurrect dismissed screenshots from History")
        let noSlots = ShelfLayout.minimizedSize(recentCount: 0, hasOlder: true)
        try expect(noSlots.width < ShelfLayout.minimizedSize(recentCount: 1, hasOlder: true).width, "An older-only stack reserves no empty preview slots")
        var legacy = queue.captures
        for i in legacy.indices { legacy[i].inPreview = nil; legacy[i].reviewedAt = i < 2 ? nil : Date() }
        try queue.disk.save(legacy)
        let migratedQueue = try CaptureStore(root: queueRoot, pasteboard: clipboard)
        try expect(migratedQueue.compactShelf.recent.map(\.id) == legacy.filter(\.needsAttention).prefix(3).map(\.id), "Old libraries migrate only unread captures into current previews")
        let display = CGRect(x: 100, y: 50, width: 1200, height: 800)
        let size = CGSize(width: 400, height: 260)
        let shelfDriver = AppDelegate()
        shelfDriver.store = store
        let testPanel = ShelfPanel(contentRect: CGRect(x: 40, y: 40, width: 220, height: 156),
                                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        testPanel.contentView = makeShelfSurface(store: store, interaction: shelfDriver.shelfInteraction)
        testPanel.alphaValue = 0
        testPanel.orderBack(nil)
        shelfDriver.shelfPanel = testPanel
        let queuedBefore = store.shelf.map(\.id)
        shelfDriver.setShelfTucked(true)
        try expect(testPanel.frame.size == ShelfLayout.tuckedSize && store.shelf.map(\.id) == queuedBefore,
                   "Minimizing shrinks the panel without consuming any previews")
        let newCapture = try store.add(source, title: "Taken while minimized")
        shelfDriver.showShelf(manuallyOpened: false)
        try expect(testPanel.frame.size == ShelfLayout.tuckedSize && store.pendingCount > 0,
                   "An incoming capture leaves the minimized panel in place")
        shelfDriver.toggleShelf()
        try expect(!shelfDriver.shelfInteraction.tucked && testPanel.frame.width > ShelfLayout.tuckedSize.width &&
                   Set(store.shelf.map(\.id)) == Set(queuedBefore + [newCapture.id]),
                   "The shelf shortcut restores all queued captures including the newest")
        let existingQueue = store.shelf.map(\.id)
        shelfDriver.shelfAction()
        try expect(!testPanel.isVisible && shelfDriver.shelfInteraction.toggleTitle == "Show Shelf" &&
                   existingQueue == store.shelf.map(\.id), "Hide Shelf preserves the queue")
        shelfDriver.shelfAction()
        try expect(testPanel.isVisible && shelfDriver.shelfInteraction.toggleTitle == "Hide Shelf" &&
                   existingQueue == store.shelf.map(\.id), "Show Shelf restores the panel and updates the toggle")
        testPanel.orderOut(nil)
        var swipe = ShelfSwipe()
        swipe.move(dx: 25, dy: 2, time: 10)
        try expect(!swipe.finish(time: 10.4, cancelled: false) && swipe.offset == 0, "A short swipe springs back to the intact queue")
        swipe.move(dx: 2, dy: 30, time: 1); swipe.move(dx: 160, dy: 0, time: 1.1)
        try expect(!swipe.finish(time: 1.2, cancelled: false), "A vertical scroll stays locked out of minimize")
        swipe.move(dx: 94, dy: 0, time: 10)
        try expect(!swipe.finish(time: 10.2, cancelled: true), "Cancellation always restores the shelf")
        swipe.move(dx: 80, dy: 0, time: 12); swipe.move(dx: -64, dy: 0, time: 12.2)
        try expect(!swipe.finish(time: 12.4, cancelled: false), "Reversing a swipe restores the shelf")
        swipe.move(dx: -36, dy: 2, time: 4)
        try expect(swipe.finish(time: 4.12, cancelled: false), "A deliberate left flick minimizes")
        swipe.move(dx: 86, dy: 7, time: 5)
        try expect(swipe.finish(time: 5.8, cancelled: false), "A deliberate right swipe minimizes")
        let contentWindow = NSWindow(contentRect: CGRect(origin: .zero,size: size), styleMask: [.titled], backing: .buffered, defer: false)
        contentWindow.alphaValue = 0; contentWindow.isReleasedWhenClosed = false
        contentWindow.orderBack(nil); testPanel.orderBack(nil)
        try expect(CaptureWindows.contentIDs(in: [testPanel, contentWindow]) == [CGWindowID(contentWindow.windowNumber)],
                   "Still keeps ordinary content windows in captures and excludes pins and floating overlays")
        CaptureWindows.overlays(in: [testPanel,contentWindow]).forEach { $0.orderOut(nil) }
        try expect(contentWindow.isVisible && !testPanel.isVisible, "Only temporary controls disappear while taking a screenshot of Still")
        contentWindow.close(); testPanel.orderOut(nil)
        var layout = ShelfPreferences()
        for corner in ActionCorner.allCases {
            layout.corner = corner
            for vertical in [true,false] {
                layout.vertical = vertical
                for card in ShelfPreferences.Size.allCases {
                    layout.size = card
                    let tiny = ShelfLayout.minimizedSize(recentCount: 1, hasOlder: false, layout: layout)
                    let full = ShelfLayout.minimizedSize(recentCount: 3, hasOlder: true, layout: layout)
                    let start = PanelPlacement.shelfFrame(size: tiny, screen: display, origin: nil, corner: corner)
                    let end = PanelPlacement.shelfFrame(size: full, screen: display, origin: nil, corner: corner)
                    try expect(display.contains(end) && end.contains(start) && (vertical ? tiny.width == full.width : tiny.height == full.height)
                              && (corner.right ? start.maxX == end.maxX : start.minX == end.minX)
                              && (corner.top ? start.maxY == end.maxY : start.minY == end.minY),
                               "Shelf stays anchored at \(corner.title) growing \(layout.direction) · \(card.rawValue)")
                }
            }
        }
        let defaultShelf = PanelPlacement.shelfFrame(size: size, screen: display, origin: nil)
        let defaultPin = PanelPlacement.pinFrame(size: size, screen: display, anchor: nil, depth: 0)
        let stackedPin = PanelPlacement.pinFrame(size: size, screen: display, anchor: nil, depth: 1)
        try expect(defaultShelf.minX == display.minX + 20 && defaultShelf.minY == display.minY + 20, "Shelf starts at the bottom left")
        try expect(defaultPin.maxX == display.maxX - 24 && defaultPin.minY == display.minY + 24, "Pins start at the bottom right")
        try expect(stackedPin.minX == defaultPin.minX - 16 && stackedPin.minY == defaultPin.minY + 16, "Additional pins overlap with a diagonal offset")
        let nextPin = PanelPlacement.pinFrame(size: size, screen: display, anchor: nil, depth: 0, occupied: [defaultPin])
        try expect(nextPin == stackedPin, "An occupied pin stays in place and the new pin takes the next slot")
        PanelPlacement.save(CGPoint(x: 850, y: 180), key: "testAnchor", defaults: preferences)
        let anchor = PanelPlacement.savedPoint("testAnchor", defaults: preferences)
        try expect(anchor == CGPoint(x: 850, y: 180), "Latest floating position survives preference reload")
        let positionedPin = PanelPlacement.pinFrame(size: size, screen: display, anchor: anchor, depth: 0)
        try expect(positionedPin.maxX == 850 && positionedPin.minY == 180, "New pins use the latest shared position")
        let recovered = PanelPlacement.shelfFrame(size: size, screen: display, origin: CGPoint(x: -9000, y: 9000))
        try expect(display.contains(recovered), "Disconnected displays cannot strand a floating panel off screen")
        let capturePreferences = CapturePreferences(defaults: preferences)
        capturePreferences.controls.topLeft = .upload
        capturePreferences.controls.bottomRight = .save
        capturePreferences.controls.buttonSize = 38
        capturePreferences.window.background = .solid
        capturePreferences.window.colorHex = "123456"
        let loadedPreferences = CapturePreferences(defaults: preferences)
        try expect(loadedPreferences.controls.topLeft == .upload && loadedPreferences.controls.bottomRight == .save && loadedPreferences.controls.buttonSize == 38, "Custom corner actions and button size survive restart")
        try expect(loadedPreferences.window.background == .solid && loadedPreferences.window.colorHex == "123456", "Window background customization survives restart")
        let upload = try queue.add(source, title: "File chooser helper")
        try expect(queue.prepareUpload(upload), "Upload helper accepts an existing screenshot")
        try expect(clipboard.string(forType: .string) == queue.disk.url(upload).path && clipboard.string(forType: .fileURL) == queue.disk.url(upload).absoluteString, "Upload helper copies a chooser-ready path and file URL")
        try expect(queue.captures.first(where: { $0.id == upload.id })!.onShelf, "Preparing an upload keeps it queued until the user chooses the file")
        try expect(!queue.prepareUpload(missing), "Upload helper refuses a missing file")
        let exported = queueRoot.appendingPathComponent("exported.png")
        try queue.savePNG(upload, to: exported)
        try expect(FileManager.default.fileExists(atPath: exported.path) && !queue.captures.first(where: { $0.id == upload.id })!.onShelf, "Saving a PNG consumes the queue entry after writing its image")
        let failedExport = try queue.add(source, title: "Failed save")
        do { try queue.savePNG(failedExport, to: queueRoot.appendingPathComponent("missing/fail.png")); throw Failure(description: "Missing directory unexpectedly accepted a save") }
        catch is Failure { throw Failure(description: "Failed-save test did not fail") } catch {}
        try expect(queue.captures.first(where: { $0.id == failedExport.id })!.onShelf, "A failed save cannot consume a waiting screenshot")
        checks += try WorkflowSelfTest.run()
        checks += try SetupSelfTest.run()
        checks += try ReleaseReadinessSelfTest.run()
        checks += try ScrollingSelfTest.run()
        print("SELF-TEST PASSED: \(checks) checks")
    }
}
