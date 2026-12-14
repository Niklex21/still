import AppKit
import SwiftUI
import Carbon
import ServiceManagement
import Sparkle
import QuartzCore
import SnapShelfCore

enum CaptureMode: String, CaseIterable {
    case region, window, screen, scrolling
    var title: String { switch self { case .region: return "Capture Region"; case .window: return "Capture Window"; case .screen: return "Capture Full Screen"; case .scrolling: return "Capture Scrolling Region" } }
}

final class ShelfPanel: NSPanel {
    var onDismiss: (() -> Void)?
    var onScroll: ((NSEvent) -> Bool)?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, onScroll?(event) == true { return }
        super.sendEvent(event)
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { if let onDismiss { onDismiss() } else { orderOut(sender) } }
    override func performClose(_ sender: Any?) { if let onDismiss { onDismiss() } else { orderOut(sender) } }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSToolbarDelegate {
    static var shared: AppDelegate!
    var store: CaptureStore!
    private var pendingOpenURLs: [URL] = []
    var status: NSStatusItem!
    var shelfPanel: NSPanel?
    let shelfInteraction = ShelfInteraction()
    private var shelfSwipe = ShelfSwipe()
    private var folding = false
    private var foldGeneration = 0
    let shelfPositionMemory = ShelfPositionMemory()
    private var shelfResizeGeneration = 0
    private var tuckedOrigin: CGPoint?
    var libraryWindow: NSWindow?
    var settingsWindow: NSWindow?
    var guideWindow: NSWindow?
    lazy var setup = SetupSession()
    private var quitting = false
    private let appWindows = NSHashTable<NSWindow>.weakObjects()
    let usage = UsageStats()
    private var updater: SPUStandardUpdaterController?
    var librarySearchField: NSSearchField?
    var editors: [UUID: EditorController] = [:]
    var descriptionWindows: [UUID: DescriptionController] = [:]
    var pinnedWindows: [UUID: PinnedCaptureController] = [:]
    var hoveredCaptureID: UUID?
    private var hoverSource = ""
    let shortcuts = GlobalShortcutManager()
    private let capturePreparation = DispatchQueue(label: "Still.PrepareCapture", qos: .userInitiated)
    var capturing = false {
        didSet { if oldValue && !capturing { updateMenuAfterOrdering() } }
    }
    var scrollSession: ScrollCapture?
    var selection: RegionSelector?
    var countdown: CaptureCountdown?
    var captureProcess: Process?
    var demo = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.shared = self
        ScreenshotTransferFiles.shared.removeAbandoned()
        demo = ProcessInfo.processInfo.arguments.contains("--demo")
        let launchEvent = NSAppleEventManager.shared().currentAppleEvent
        let loginLaunch = launchEvent?.paramDescriptor(forKeyword: AEKeyword(keyAELaunchedAsLogInItem)) != nil
            || launchEvent?.paramDescriptor(forKeyword: AEKeyword(keyAELaunchedAsServiceItem)) != nil
        let testRoot = ProcessInfo.processInfo.environment["STILL_DATA_DIR"]
        let root = testRoot.map { URL(fileURLWithPath: $0) } ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Still")
        do { store = try CaptureStore(root: root) }
        catch {
            let alert = NSAlert(); alert.messageText = "Still could not open your library"
            alert.informativeText = "Your files have been left untouched.\n\n\(error.localizedDescription)\n\nLibrary: \(root.path)"
            alert.addButton(withTitle: "Show Library Folder"); alert.addButton(withTitle: "Quit")
            if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(root) }
            NSApp.terminate(nil); return
        }
        store.onImport = { [weak self] in
            guard let self else { return }
            if self.setup.autoShelf || self.store.captures.first?.isPrivate == true { self.showShelf(manuallyOpened: false) }
        }
        shelfInteraction.onExpansion = { [weak self] in self?.expandShelf($0) }
        shelfInteraction.onViewed = { [weak self] in self?.store.markReviewed($0) }
        shelfInteraction.onHoverChanged = { [weak self] id in self?.updateHoverTarget(id, source: "shelf") }
        store.onPinsChanged = { [weak self] in self?.syncPinnedWindows() }
        if testRoot == nil && !demo { store.usage = usage }
        if !demo && Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil {
            updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        }
        configureMenu()
        NotificationCenter.default.addObserver(self, selector: #selector(windowClosing(_:)), name: NSWindow.willCloseNotification, object: nil)
        shortcuts.onAction = { [weak self] action in
            guard let self else { return }
            switch action {
            case .repeatRegion: self.capture(.region, repeatLast: true)
            case .delayedRegion: self.capture(.region, delay: self.store.preferences.captureDelay)
            case .privateRegion: self.capture(.region, privateCapture: true)
            case .region: self.capture(.region)
            case .window: self.capture(.window)
            case .screen: self.capture(.screen)
            case .scrolling: if let session = self.scrollSession { session.finish() } else { self.capture(.scrolling) }
            case .shelf: self.toggleShelf()
            case .collapseShelf: self.toggleShelfCollapse()
            case .library: self.searchAction()
            default: self.performHoveredAction(action)
            }
        }
        shortcuts.start()
        syncPinnedWindows()
        if !demo && testRoot == nil { setup.enableLoginIfNeeded() }
        if demo {
            seedDemo()
            showLibrary()
            showShelf(manuallyOpened: false)
        } else if Self.opensWindowAtLaunch(login: loginLaunch, background: CommandLine.arguments.contains("--background"), openingURLs: !pendingOpenURLs.isEmpty) {
            openFromFinder()
            if !store.shelf.isEmpty { showShelf(manuallyOpened: false) }
        }
        if !pendingOpenURLs.isEmpty {
            let urls = pendingOpenURLs
            pendingOpenURLs.removeAll()
            application(NSApp, open: urls)
        }
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        quitting = true
        return .terminateNow
    }
    func applicationWillTerminate(_ notification: Notification) {
        scrollSession?.cancel()
        countdown?.finish(canceled: true)
        if captureProcess?.isRunning == true { captureProcess?.terminate() }
        ScreenshotTransferFiles.shared.cleanOnQuit()
        store?.clearPrivateCaptures()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    static func opensWindowAtLaunch(login: Bool, background: Bool, openingURLs: Bool) -> Bool {
        !login && !background && !openingURLs
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // A pin or the floating shelf also counts as a visible window to AppKit.
        guard store != nil, !capturing, scrollSession == nil else { return false }
        openFromFinder()
        return false
    }
    private func openFromFinder() {
        let visible = NSApp.orderedWindows.first { appWindows.contains($0) && $0.isVisible }
        if let front = visible ?? appWindows.allObjects.first(where: { $0.isMiniaturized }) {
            presentAppWindow(front)
        } else if !showFirstGuideIfNeeded() {
            showLibrary()
        }
    }

    // Only full app windows participate in the Dock and application menu.
    // The nonactivating shelf, pins and capture surfaces never enter this set.
    func presentAppWindow(_ window: NSWindow?) {
        guard let window, !(window is NSPanel) else { return }
        appWindows.add(window)
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc private func windowClosing(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, appWindows.contains(window) else { return }
        if window === guideWindow {
            shortcuts.cancelRecording()
            if !quitting { setup.dismiss() }
            guideWindow = nil
        }
        appWindows.remove(window)
        updateMenuAfterOrdering()
    }
    private func updateMenuAfterOrdering() {
        // Wait for a replacement window, or for a canceled capture to restore its windows.
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.capturing, !NSApp.isHidden, NSApp.activationPolicy() == .regular,
                  !self.appWindows.allObjects.contains(where: { $0.isVisible || $0.isMiniaturized }) else { return }
            NSApp.setActivationPolicy(.accessory)
        }
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        guard store != nil else {
            pendingOpenURLs.append(contentsOf: urls)
            return
        }
        for url in urls {
            guard url.scheme == "still" else { store.importURLs([url]); continue }
            let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let params = Dictionary((parts?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { _, last in last })
            switch url.host {
            case "settings": showSettings()
            case "text": if let id = params["id"].flatMap(UUID.init(uuidString:)), let item = store.captures.first(where: { $0.id == id }) { selectText(item) }
            case "export": if let id = params["id"].flatMap(UUID.init(uuidString:)), let item = store.captures.first(where: { $0.id == id }) { store.export(item) }
            case "capture": capture(CaptureMode(rawValue: params["mode"] ?? "region") ?? .region)
            case "search": store.query = params["q"] ?? ""; store.filter = "all"; store.historyFilters = HistoryFilters(); showLibrary()
            case "edit": if let id = UUID(uuidString: params["id"] ?? ""), let item = store.captures.first(where: { $0.id == id }) { edit(item) }
            case "describe": if let id = UUID(uuidString: params["id"] ?? "") { showDescription(id) }
            case "consume": if let id = UUID(uuidString: params["id"] ?? "") { store.consume(id) }
            case "upload": if let id = UUID(uuidString: params["id"] ?? ""), let item = store.captures.first(where: { $0.id == id }) { store.prepareUpload(item); showShelf() }
            case "review": if let id = UUID(uuidString: params["id"] ?? "") { store.markReviewed(id) }
            case "shelf": if let id = UUID(uuidString: params["id"] ?? "") { store.update(id) { $0.onShelf = true } }; showShelf()
            default: showLibrary()
            }
        }
    }
    func makeMainMenu() -> NSMenu {
        let main = NSMenu(); let appItem = NSMenuItem(); let app = NSMenu(title: "Still")
        appItem.title = "Still"
        app.addItem(withTitle: "About Still", action: #selector(about), keyEquivalent: "")
        addUpdateItem(to: app)
        app.addItem(.separator())
        app.addItem(withTitle: "Settings…", action: #selector(settingsAction), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Still", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h").keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Close Still Windows", action: #selector(closeWindowsAction), keyEquivalent: "q")
        app.addItem(withTitle: "Quit Still", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        appItem.submenu = app; main.addItem(appItem)
        let file = NSMenuItem(); file.title = "File"; let fileMenu = NSMenu(title: "File")
        for (index, mode) in CaptureMode.allCases.enumerated() { let item = NSMenuItem(title: mode.title, action: #selector(captureMenu(_:)), keyEquivalent: ""); item.tag = index; fileMenu.addItem(item) }
        addExtraCaptureItems(to: fileMenu)
        fileMenu.addItem(.separator()); fileMenu.addItem(withTitle: "Import Images…", action: #selector(importAction), keyEquivalent: "o")
        file.submenu = fileMenu; main.addItem(file)
        let edit = NSMenuItem(); edit.title = "Edit"; let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "z"); redo.keyEquivalentModifierMask = [.command, .shift]; editMenu.addItem(redo)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(pasteAction), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.submenu = editMenu; main.addItem(edit)
        let window = NSMenuItem(); window.title = "Window"; let wm = NSMenu(title: "Window")
        wm.addItem(withTitle: "Library", action: #selector(libraryAction), keyEquivalent: "l")
        wm.addItem(withTitle: "Shelf", action: #selector(shelfAction), keyEquivalent: "")
        wm.addItem(withTitle: "Search", action: #selector(searchAction), keyEquivalent: "f")
        wm.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.submenu = wm; main.addItem(window)
        let help = NSMenu(title: "Help")
        help.addItem(withTitle: "Quick Start", action: #selector(showGuide), keyEquivalent: "")
        help.addItem(withTitle: "Report a Bug…", action: #selector(reportBug), keyEquivalent: "")
        let helpItem = NSMenuItem(title: "Help", action: nil, keyEquivalent: "")
        helpItem.submenu = help
        main.addItem(helpItem)
        return main
    }
    func configureMenu() {
        let main = makeMainMenu()
        NSApp.mainMenu = main
        let help = main.item(withTitle: "Help")?.submenu
        NSApp.helpMenu = help
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "Still")
        status.button?.toolTip = "Still"
        let menu = NSMenu()
        for (index, mode) in CaptureMode.allCases.enumerated() { let item = NSMenuItem(title: mode.title, action: #selector(captureMenu(_:)), keyEquivalent: ""); item.tag = index; menu.addItem(item) }
        addExtraCaptureItems(to: menu)
        menu.addItem(.separator()); menu.addItem(withTitle: "Show Shelf", action: #selector(shelfAction), keyEquivalent: "")
        menu.addItem(withTitle: "Search Library…", action: #selector(searchAction), keyEquivalent: "")
        menu.addItem(withTitle: "Paste Image", action: #selector(pasteAction), keyEquivalent: "")
        menu.addItem(.separator())
        let settings = menu.addItem(withTitle: "Settings…", action: #selector(settingsAction), keyEquivalent: ",")
        settings.target = self
        settings.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        addUpdateItem(to: menu)
        let statusHelp = NSMenuItem(title: "Help", action: nil, keyEquivalent: "")
        statusHelp.submenu = help?.copy() as? NSMenu
        menu.addItem(statusHelp)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Still", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        status.menu = menu
    }
    private func addUpdateItem(to menu: NSMenu) {
        guard let updater else { return }
        let item = menu.addItem(withTitle: "Check for Updates…", action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
        item.target = updater
    }

    func addExtraCaptureItems(to menu: NSMenu) {
        menu.addItem(.separator())
        menu.addItem(withTitle: "Repeat Last Region", action: #selector(repeatRegionAction), keyEquivalent: "")
        menu.addItem(withTitle: "Delayed Region…", action: #selector(delayedRegionAction), keyEquivalent: "")
        let privateItem = menu.addItem(withTitle: "Private Region…", action: #selector(privateRegionAction), keyEquivalent: "")
        privateItem.image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)
    }
    @objc func repeatRegionAction() { capture(.region, repeatLast: true) }
    @objc func delayedRegionAction() { capture(.region, delay: store.preferences.captureDelay) }
    @objc func privateRegionAction() { capture(.region, privateCapture: true) }
    @objc func captureMenu(_ sender: NSMenuItem) {
        let mode = CaptureMode.allCases[sender.tag]
        if mode == .scrolling, let session = scrollSession { session.showPreview() }
        else { capture(mode) }
    }
    @objc func importAction() { store.chooseImages() }
    @objc func pasteAction() {
        if let text = NSApp.keyWindow?.firstResponder as? NSTextView { text.paste(nil) } else { store.paste() }
    }
    @objc func closeWindowsAction() {
        dismissShelf()
        libraryWindow?.orderOut(nil); settingsWindow?.orderOut(nil); guideWindow?.close()
        Array(editors.values).forEach { $0.window?.performClose(nil) }
        descriptionWindows.values.forEach { $0.window?.orderOut(nil) }
        Array(ExportController.windows).forEach { $0.window?.performClose(nil) }
        Array(WalkthroughController.windows).forEach { $0.window?.performClose(nil) }
        updateMenuAfterOrdering()
    }
    @objc func shelfAction() { showShelf() }
    @objc func libraryAction() { showLibrary() }
    @objc func searchAction() { showLibrary(); libraryWindow?.makeFirstResponder(librarySearchField); librarySearchField?.selectText(nil) }
    @objc func settingsAction() { showSettings() }
    @objc func about() {
        let alert = NSAlert()
        alert.messageText = "Still \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "for Mac")"
        alert.informativeText = "\(StillBrand.tagline)\n\nA free, open-source screenshot app for Mac. Your library stays on this Mac."
        alert.runModal()
    }
    private var shelfLayout: ShelfPreferences { store.preferences.shelf }
    var compactShelfSize: CGSize {
        let contents = store.compactShelf
        if store.copiedID != nil && store.shelf.isEmpty && store.feedbackImage != nil { return ShelfLayout.minimizedSize(recentCount: 1,hasOlder: false, layout: shelfLayout) }
        return ShelfLayout.minimizedSize(recentCount: contents.recent.count, hasOlder: !contents.older.isEmpty, layout: shelfLayout)
    }
    private func shelfSize(expanded: Bool, on screen: CGRect, current: CGSize? = nil) -> CGSize {
        // History is always a single horizontal strip, even for a tall queue.
        let manual = shelfInteraction.manuallyOpened
        let compact = manual ? ShelfLayout.minimizedSize(recentCount: 1, hasOlder: false) : compactShelfSize
        let size = ShelfLayout.panelSize(expanded: expanded, compact: compact, current: manual ? compact : current ?? compact,
                                         shelfCount: manual ? store.history.count : store.shelf.count,
                                         availableWidth: screen.width - 20, layout: manual ? .init() : shelfLayout)
        return CGSize(width: size.width, height: min(size.height, screen.height))
    }
    func clearHoverTarget() {
        hoveredCaptureID = nil; hoverSource = ""; shortcuts.setHoveredTargetActive(false)
    }
    func updateHoverTarget(_ id: UUID?, source: String) {
        guard id != nil || hoverSource == source else { return }
        hoveredCaptureID = id; hoverSource = id == nil ? "" : source
        shortcuts.setHoveredTargetActive(id != nil)
    }
    func performHoveredAction(_ action: ShortcutAction) {
        guard !capturing, scrollSession == nil, let id = hoveredCaptureID,
              let item = store.captures.first(where: { $0.id == id }) else { return }
        switch action {
        case .copySharingHovered: store.copyForSharing(item)
        case .copyHovered: store.copy(item)
        case .editHovered: edit(item)
        case .pinHovered: store.togglePin(id)
        case .exportHovered: store.export(item)
        case .reviewHovered: store.markReviewed(id)
        case .trashHovered:
            clearHoverTarget()
            performScreenshotAction(.trash, item: item, interaction: nil, pinned: item.isPinned)
        case .removeHovered:
            if hoverSource.hasPrefix("library:") || (hoverSource == "shelf" && shelfInteraction.manuallyOpened) {
                store.delete(item)
            } else {
                store.update(id) { $0.onShelf = false }
                shelfInteraction.pointer(over: id, inside: false)
            }
        case .textHovered: store.copyText(item)
        case .revealHovered: store.showInFinder(item)
        case .uploadHovered: store.prepareUpload(item)
        case .descriptionHovered: showDescription(id)
        default: break
        }
    }
    func performScreenshotAction(_ action: ScreenshotAction, item: Capture, interaction: ShelfInteraction?, pinned: Bool, inHistory: Bool = false) {
        switch action {
        case .none: break
        case .trash:
            if item.isPrivate { store.update(item.id) { $0.onShelf = false; $0.pinnedAt = nil } }
            else { store.delete(item, confirm: false) }
        case .dismiss:
            if inHistory { store.delete(item) }
            else if pinned && item.isPinned { store.togglePin(item.id) } else { store.consume(item.id) }
        case .pin: store.togglePin(item.id)
        case .edit: edit(item)
        case .copySharing: store.copyForSharing(item)
        case .copy: store.copy(item)
        case .save: store.export(item)
        case .upload: store.prepareUpload(item)
        case .copyText: store.copyText(item)
        case .reveal: store.showInFinder(item)
        case .description: showDescription(item.id)
        case .history:
            showShelf(manuallyOpened: true)
        }
    }
    func showDescription(_ id: UUID) {
        clearHoverTarget()
        guard store.captures.contains(where: { $0.id == id }) else { return }
        if descriptionWindows[id] == nil {
            let controller = DescriptionController(id: id, store: store)
            controller.onClose = { [weak self] in self?.descriptionWindows.removeValue(forKey: id) }
            descriptionWindows[id] = controller
        }
        presentAppWindow(descriptionWindows[id]?.window)
    }
    func syncPinnedWindows() {
        let pinned = store.captures.filter(\.isPinned).sorted { ($0.pinnedAt ?? .distantPast) > ($1.pinnedAt ?? .distantPast) }
        let ids = Set(pinned.map(\.id))
        for id in Array(pinnedWindows.keys) where !ids.contains(id) {
            shelfInteraction.pointer(over: id, inside: false)
            pinnedWindows.removeValue(forKey: id)?.close()
        }
        for (depth, item) in pinned.enumerated() where pinnedWindows[item.id] == nil {
            let controller = PinnedCaptureController(item: item, store: store, offset: depth, onHover: { [weak self] id in
                self?.updateHoverTarget(id, source: item.id.uuidString)
            })
            controller.onMove = { [weak self] frame in self?.pinMoved(item.id, frame: frame) }
            pinnedWindows[item.id] = controller
            controller.showWindow(nil)
        }
        let anchor = PanelPlacement.savedPoint("pinAnchor.v2")
        for (depth, item) in pinned.enumerated().reversed() {
            pinnedWindows[item.id]?.place(anchor: anchor, depth: depth)
            pinnedWindows[item.id]?.window?.orderFrontRegardless()
        }
    }
    func pinMoved(_ id: UUID, frame: CGRect) {
        let anchor = CGPoint(x: frame.maxX, y: frame.minY)
        PanelPlacement.save(anchor, key: "pinAnchor.v2")
        let others = store.captures.filter { $0.isPinned && $0.id != id }.sorted { ($0.pinnedAt ?? .distantPast) > ($1.pinnedAt ?? .distantPast) }
        for (depth, item) in others.enumerated() { pinnedWindows[item.id]?.place(anchor: anchor, depth: depth + 1) }
    }
    func showShelf(manuallyOpened: Bool = true) {
        let wasVisible = shelfPanel?.isVisible == true
        if shelfPanel == nil {
            let origin = PanelPlacement.savedPoint("shelfOrigin.v2")
            let screen = PanelPlacement.screen(containing: origin)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            let panel = ShelfPanel(contentRect: PanelPlacement.shelfFrame(size: compactShelfSize, screen: screen, origin: origin, corner: shelfLayout.corner), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.title = "Still Shelf"
            panel.acceptsMouseMovedEvents = true
            panel.onScroll = { [weak self] event in self?.handleShelfScroll(event) ?? false }
            panel.onDismiss = { [weak self] in self?.dismissShelf() }
            panel.level = .floating; panel.isFloatingPanel = true; panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary]; panel.isMovableByWindowBackground = true
            panel.animationBehavior = .none
            panel.backgroundColor = .clear; panel.isOpaque = false; panel.hasShadow = false
            panel.contentView = makeShelfSurface(store: store, interaction: shelfInteraction)
            panel.delegate = shelfPositionMemory
            shelfPanel = panel
        }
        guard let panel = shelfPanel else { return }
        if !wasVisible || manuallyOpened { resetShelfMotion() }
        if !wasVisible {
            // Set the final state, size and backdrop before the first visible
            // frame. Ordering a compact panel front first caused the flash.
            shelfInteraction.present(expanded: manuallyOpened, manuallyOpened: manuallyOpened)
            let origin = PanelPlacement.savedPoint("shelfOrigin.v2")
            let screen = PanelPlacement.screen(containing: origin)?.visibleFrame ?? panel.frame
            let size = shelfSize(expanded: manuallyOpened, on: screen)
            shelfPositionMemory.applyingLayout = true
            panel.hasShadow = manuallyOpened
            panel.setFrame(PanelPlacement.shelfFrame(size: size, screen: screen, origin: origin, corner: shelfLayout.corner), display: false)
            panel.contentView?.layoutSubtreeIfNeeded()
            shelfPositionMemory.applyingLayout = false
        } else if manuallyOpened {
            if shelfInteraction.tucked { applyShelfTucked(false) }
            let wasExpanded = shelfInteraction.expanded
            shelfInteraction.present(expanded: true, manuallyOpened: true)
            if wasExpanded { expandShelf(true) }
        }
        panel.orderFrontRegardless()
    }
    func repositionShelf() {
        guard let panel = shelfPanel, panel.isVisible, let screen = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame else { return }
        resetShelfMotion()
        let size = shelfInteraction.tucked ? ShelfLayout.tuckedSize : shelfSize(expanded: shelfInteraction.expanded, on: screen)
        let target = PanelPlacement.shelfFrame(size: size, screen: screen, origin: nil, corner: shelfLayout.corner)
        shelfResizeGeneration += 1
        shelfPositionMemory.applyingLayout = true
        panel.setFrame(target, display: true)
        shelfPositionMemory.applyingLayout = false
        if shelfInteraction.tucked { tuckedOrigin = target.origin }
        shelfInteraction.finishResize(pointerInside: target.contains(NSEvent.mouseLocation))
    }

    private func resetShelfMotion() {
        foldGeneration += 1
        folding = false
        shelfSwipe = ShelfSwipe()
        shelfInteraction.swipeOffset = 0
        shelfInteraction.fold = 0
    }

    private func handleShelfScroll(_ event: NSEvent) -> Bool {
        guard event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty, !event.phase.isEmpty,
              !shelfInteraction.expanded, !shelfInteraction.tucked, !shelfInteraction.dragging,
              !shelfInteraction.resizing, !folding else { return false }
        if event.phase.contains(.began) { shelfSwipe = ShelfSwipe() }
        shelfSwipe.move(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY, time: event.timestamp)
        let consumed = shelfSwipe.offset != 0 || shelfInteraction.swipeOffset != 0
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            if shelfSwipe.finish(time: event.timestamp, cancelled: event.phase.contains(.cancelled)) {
                setShelfTucked(true)
            } else {
                withAnimation(reduce ? nil : .snappy(duration: 0.22)) { shelfInteraction.swipeOffset = 0 }
            }
        } else if consumed {
            shelfInteraction.scrolled()
            if !reduce { shelfInteraction.swipeOffset = 48 * tanh(shelfSwipe.offset / 64) }
        }
        return consumed
    }

    func setShelfTucked(_ tucked: Bool) {
        guard let panel = shelfPanel, panel.isVisible, !shelfInteraction.dragging else { return }
        if folding && !tucked {
            foldGeneration += 1; folding = false
            withAnimation(.snappy(duration: 0.18)) { shelfInteraction.fold = 0; shelfInteraction.swipeOffset = 0 }
            return
        }
        guard !folding, shelfInteraction.tucked != tucked else { return }
        shelfSwipe = ShelfSwipe()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, panel.alphaValue > 0 else {
            resetShelfMotion(); applyShelfTucked(tucked); return
        }
        let screen = panel.screen?.visibleFrame ?? panel.frame
        shelfInteraction.foldRight = panel.frame.midX > screen.midX
        shelfInteraction.foldTop = panel.frame.midY > screen.midY
        foldGeneration += 1
        let generation = foldGeneration
        if tucked {
            folding = true
            shelfInteraction.scrolled()
            withAnimation(.smooth(duration: 0.19), completionCriteria: .logicallyComplete) {
                shelfInteraction.fold = 1
                shelfInteraction.swipeOffset = 0
            } completion: { [weak self] in
                guard let self, self.foldGeneration == generation else { return }
                self.folding = false
                self.applyShelfTucked(true)
            }
        } else {
            applyShelfTucked(false)
            withAnimation(.snappy(duration: 0.23)) { shelfInteraction.fold = 0 }
        }
    }
    private func applyShelfTucked(_ tucked: Bool) {
        guard let panel = shelfPanel, panel.isVisible else { resetShelfMotion(); return }
        let frame = panel.frame
        let screen = panel.screen?.visibleFrame ?? frame
        let size: CGSize
        if tucked {
            shelfInteraction.tuck()
            size = ShelfLayout.tuckedSize
        } else {
            shelfInteraction.restore()
            size = shelfSize(expanded: shelfInteraction.expanded, on: screen)
        }
        // Keep the closest corner fixed even when the shelf has been moved to another display.
        let origin = CGPoint(x: frame.midX > screen.midX ? frame.maxX - size.width : frame.minX,
                             y: frame.midY > screen.midY ? frame.maxY - size.height : frame.minY)
        shelfResizeGeneration += 1
        shelfPositionMemory.applyingLayout = true
        panel.hasShadow = tucked || shelfInteraction.expanded
        let target = PanelPlacement.shelfFrame(size: size, screen: screen, origin: origin)
        panel.setFrame(target, display: true)
        panel.contentView?.layoutSubtreeIfNeeded()
        shelfPositionMemory.applyingLayout = false
        shelfInteraction.finishResize(pointerInside: target.contains(NSEvent.mouseLocation))
        if tucked {
            tuckedOrigin = target.origin
        } else {
            if let tuckedOrigin, frame.origin != tuckedOrigin {
                PanelPlacement.save(target.origin, key: "shelfOrigin.v2")
            }
            tuckedOrigin = nil
        }
    }
    func dismissShelf() {
        hideShelf()
        store.dismissCurrentPreviews()
    }
    func hideShelf() {
        shelfPanel?.orderOut(nil)
        resetShelfMotion()
        shelfResizeGeneration += 1
        shelfPositionMemory.applyingLayout = false
        shelfInteraction.dismiss()
    }
    func hideShelfIfReviewed(afterAction: Bool = false) {
        guard store.copiedID == nil, shelfInteraction.shouldHide(queueCount: store.shelf.count, pendingCount: store.pendingCount, afterAction: afterAction) else { return }
        hideShelf()
    }
    func expandShelf(_ expanded: Bool) {
        guard let panel = shelfPanel, panel.isVisible, !shelfInteraction.tucked else { return }
        if store.copiedID != nil && store.shelf.isEmpty && !shelfInteraction.manuallyOpened { return }
        if store.copiedID == nil && shelfInteraction.shouldHide(queueCount: store.shelf.count, pendingCount: store.pendingCount) {
            hideShelf()
            return
        }
        panel.hasShadow = expanded
        let old = panel.frame
        let screen = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? old
        let size = shelfSize(expanded: expanded, on: screen, current: old.size)
        let corner = shelfLayout.corner
        let anchor = CGPoint(x: corner.right ? old.maxX - size.width : old.minX,
                             y: corner.top ? old.maxY - size.height : old.minY)
        let target = PanelPlacement.shelfFrame(size: size, screen: screen, origin: anchor, corner: corner)
        guard target != old else { return }
        shelfResizeGeneration += 1
        let generation = shelfResizeGeneration
        shelfInteraction.beginResize()
        shelfPositionMemory.applyingLayout = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(target, display: true)
        } completionHandler: { [weak self, weak panel] in
            guard let self, let panel, panel.isVisible, generation == self.shelfResizeGeneration else { return }
            self.shelfPositionMemory.applyingLayout = false
            self.shelfInteraction.finishResize(pointerInside: panel.frame.contains(NSEvent.mouseLocation))
        }
    }
    func toggleShelfCollapse() {
        if shelfPanel?.isVisible == true {
            setShelfTucked(!folding && !shelfInteraction.tucked)
        } else if !store.shelf.isEmpty {
            showShelf(manuallyOpened: false)
        }
    }
    func toggleShelf() {
        if shelfInteraction.tucked { setShelfTucked(false) }
        else if shelfPanel?.isVisible == true { dismissShelf() }
        else { showShelf() }
    }
    func showLibrary() {
        if libraryWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 680), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            window.title = "Still"; window.titleVisibility = .hidden; window.minSize = NSSize(width: 740, height: 490)
            let toolbar = NSToolbar(identifier: "Still.Library"); toolbar.delegate = self; toolbar.displayMode = .iconOnly
            window.toolbar = toolbar; window.toolbarStyle = .unified
            let host = NSHostingView(rootView: LibraryView(store: store)); host.sizingOptions = []; window.contentView = host; window.center()
            window.isReleasedWhenClosed = false; window.setFrameAutosaveName("Still.library"); libraryWindow = window
        }
        librarySearchField?.stringValue = store.query
        presentAppWindow(libraryWindow)
    }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(toolbar) }
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.init("sidebar"), .flexibleSpace, .init("capture"), .init("import"), .init("settings"), .init("search")] }
    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        if id.rawValue == "search" {
            let item = NSSearchToolbarItem(itemIdentifier: id)
            item.searchField.placeholderString = "Search screenshots"
            item.searchField.target = self; item.searchField.action = #selector(searchChanged(_:))
            item.searchField.sendsSearchStringImmediately = true
            librarySearchField = item.searchField
            return item
        }
        if id.rawValue == "capture" {
            let item = NSMenuToolbarItem(itemIdentifier: id); item.label = "Capture"; item.toolTip = "Capture screenshot"
            item.image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "Capture screenshot")
            let menu = NSMenu()
            for (index, mode) in CaptureMode.allCases.enumerated() { let entry = NSMenuItem(title: mode.title, action: #selector(captureMenu(_:)), keyEquivalent: ""); entry.tag = index; entry.target = self; menu.addItem(entry) }
            item.menu = menu; item.showsIndicator = true; item.isBordered = true
            return item
        }
        let item = NSToolbarItem(itemIdentifier: id); item.target = self; item.isBordered = true
        if id.rawValue == "sidebar" {
            item.label = "Sidebar"; item.toolTip = "Toggle sidebar"; item.image = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: "Toggle sidebar"); item.action = #selector(toggleSidebar)
        } else if id.rawValue == "settings" {
            item.label = "Settings"; item.toolTip = "Settings (⌘,)"
            item.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Settings")
            item.action = #selector(settingsAction)
            item.visibilityPriority = .high
        } else {
            item.label = "Import"; item.toolTip = "Import images"; item.image = NSImage(systemSymbolName: "square.and.arrow.down", accessibilityDescription: "Import images"); item.action = #selector(importAction)
        }
        return item
    }
    @objc func searchChanged(_ sender: NSSearchField) { store.query = sender.stringValue }
    @objc func toggleSidebar() { store.sidebarVisible.toggle() }
    func selectText(_ item: Capture) {
        edit(item)
        editors[item.id]?.model.canvas.choose(.extract)
    }
    func edit(_ item: Capture) {
        clearHoverTarget()
        if let existing = editors[item.id] { store.consume(item.id); presentAppWindow(existing.window); return }
        do { let editor = try EditorController(item: item, store: store); store.consume(item.id); editors[item.id] = editor; presentAppWindow(editor.window) }
        catch { store.error = error.localizedDescription; showLibrary() }
    }
    func rename(_ item: Capture) {
        let alert = NSAlert(); alert.messageText = "Rename screenshot"; alert.addButton(withTitle: "Save"); alert.addButton(withTitle: "Cancel")
        let field = NSTextField(string: item.title); field.frame = NSRect(x: 0, y: 0, width: 340, height: 24); alert.accessoryView = field; alert.window.initialFirstResponder = field
        if alert.runModal() == .alertFirstButtonReturn { let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines); if !value.isEmpty { store.update(item.id) { $0.title = value } } }
    }
    @objc func reportBug() { NSWorkspace.shared.open(StillSupport.bugReport) }

    private func showFirstGuideIfNeeded() -> Bool {
        guard !demo, ProcessInfo.processInfo.environment["STILL_DATA_DIR"] == nil,
              setup.shouldPresent else { return false }
        showGuide()
        return true
    }

    @objc func showGuide() {
        if guideWindow == nil {
            setup.start()
            let view = GettingStarted(shortcuts: shortcuts, usage: usage, setup: setup, done: { [weak self] in
                self?.guideWindow?.close()
                self?.showLibrary()
            }, tryCapture: { [weak self] in
                self?.capture(.region, practice: true)
            })
            let window = QuickStartWindow(setup: view)
            window.center()
            guideWindow = window
        }
        presentAppWindow(guideWindow)
    }

    func showSettings(shortcutsTab: Bool = false, pane: SettingsView.Pane? = nil) {
        setup.refresh()
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 790, height: 566),
                                  styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            window.minSize = CGSize(width: 736, height: 500)
            window.title = "Still Settings"
            window.isReleasedWhenClosed = false
            window.center()
            window.setFrameAutosaveName("Still.Settings")
            settingsWindow = window
        }
        if shortcutsTab || pane != nil || !(settingsWindow?.contentView is NSHostingView<SettingsView>) {
            let view = SettingsView(store: store, shortcuts: shortcuts, preferences: store.preferences, setup: setup,
                                    selection: pane ?? (shortcutsTab ? .shortcuts : .general))
            let host = NSHostingView(rootView: view)
            host.sizingOptions = []
            settingsWindow?.contentView = host
        }
        presentAppWindow(settingsWindow)
    }
    var captureScreens: [CGRect] {
        let mainTop = NSScreen.screens.first?.frame.maxY ?? 0
        return NSScreen.screens.map { CGRect(x: $0.frame.minX,y: mainTop - $0.frame.maxY,width: $0.frame.width,height: $0.frame.height) }
    }
    func capture(_ mode: CaptureMode, repeatLast: Bool = false, delay: Int = 0, privateCapture: Bool = false, practice: Bool = false) {
        // A new capture request replaces an unfinished region selection, including a pending screen freeze.
        selection?.finish(nil)
        guard !capturing, scrollSession == nil else { return }
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            let alert = NSAlert(); alert.messageText = "Allow Still to capture your screen"
            alert.informativeText = "Enable Still in System Settings → Privacy & Security → Screen & System Audio Recording. macOS may ask you to reopen the app afterward."
            alert.addButton(withTitle: "Open System Settings"); alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!) }; return
        }
        let sourceApp = NSWorkspace.shared.frontmostApplication
        let sourceWindows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let sourceTitle = sourceWindows.first { ($0[kCGWindowOwnerPID as String] as? Int32) == sourceApp?.processIdentifier && ($0[kCGWindowLayer as String] as? Int) == 0 }?[kCGWindowName as String] as? String
        var metadata = CaptureMetadata(application: privateCapture ? nil : sourceApp?.localizedName, bundleIdentifier: privateCapture ? nil : sourceApp?.bundleIdentifier, windowTitle: privateCapture ? nil : sourceTitle, kind: privateCapture ? "Private" : mode.rawValue.capitalized)
        metadata.pixelScale = Double(NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1)
        capturing = true; clearHoverTarget()
        // Leave normal windows and their Dock presence alone. Only the
        // floating previews and pins would get in the way of a new capture.
        let visible = CaptureWindows.overlays(in: NSApp.windows)
        visible.forEach { $0.orderOut(nil) }
        func restore() { self.capturing = false; visible.forEach { $0.orderFront(nil) }; sourceApp?.activate(options: []) }
        func run(region: CGRect?) {
            func execute() {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("Still-\(UUID()).png")
                let process = Process(); process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                var arguments = ["-x","-t","png"]
                if let region { arguments.append(CaptureRegion.arguments(region)) }
                else if mode == .screen { arguments.append("-m") }
                else if mode == .window { arguments += ["-i","-w","-o"] }
                arguments.append(url.path); process.arguments = arguments; self.captureProcess = process
                process.terminationHandler = { [weak self] child in DispatchQueue.main.async {
                    guard let self else { try? FileManager.default.removeItem(at: url); return }
                    self.captureProcess = nil; self.capturing = false
                    self.pinnedWindows.values.forEach { $0.window?.orderFrontRegardless() }
                    defer { try? FileManager.default.removeItem(at: url) }
                    guard child.terminationStatus == 0, FileManager.default.fileExists(atPath: url.path) else { restore(); return }
                    do {
                        let image = try Imaging.load(url)
                        // Derive scale from actual output: repeat-region may run while
                        // the pointer is on a different display.
                        if let region { metadata.pixelScale = Double(image.width) / max(1,Double(region.width.rounded())) }
                        else if mode == .screen, let primary = NSScreen.screens.first { metadata.pixelScale = Double(image.width) / max(1,Double(primary.frame.width)) }
                        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
                        let captured = try mode == .window ? self.store.preferences.frameWindow(image, screen: screen) : image
                        let png = try Data(contentsOf: url)
                        self.enqueueCapture(captured, metadata: metadata, privateCapture: privateCapture,
                                            encodedPNG: mode == .window ? nil : png,
                                            originalWindow: mode == .window ? (png, self.store.preferences.window) : nil)
                    } catch { self.store.error = error.localizedDescription; restore(); self.showLibrary() }
                } }
                do { try process.run() } catch { self.captureProcess = nil; self.store.error = error.localizedDescription; restore() }
            }
            if delay > 0 {
                self.countdown = CaptureCountdown(seconds: delay, screen: NSScreen.main) { [weak self] canceled in
                    self?.countdown = nil
                    if canceled { restore() } else { execute() }
                }
                self.countdown?.start()
            } else { execute() }
        }
        if mode == .region || mode == .scrolling {
            if repeatLast, let region = store.preferences.lastRegion, CaptureRegion.valid(region, within: captureScreens) { run(region: region); return }
            selection = RegionSelector(privateCapture: privateCapture, instructions: mode == .scrolling ? "Select scrolling content" : privateCapture ? "Private capture" : "", minimumSize: mode == .scrolling ? 120 : 2) { [weak self] region in
                guard let self else { return }; let frozen = self.selection?.selectedImage, selectedProcess = self.selection?.selectedProcessID, selectedWindow = self.selection?.selectedWindowID; self.selection = nil
                guard let region, CaptureRegion.valid(region, within: self.captureScreens) else { restore(); return }
                let mainTop = NSScreen.screens.first?.frame.maxY ?? 0
                if let display = NSScreen.screens.first(where: { CGRect(x: $0.frame.minX,y: mainTop-$0.frame.maxY,width: $0.frame.width,height: $0.frame.height).contains(CGPoint(x: region.midX,y: region.midY)) }) { metadata.pixelScale = Double(display.backingScaleFactor) }
                if mode == .scrolling {
                    // Restore the app actually under the selected region rather
                    // than the app that happened to own the capture menu.
                    if let selectedProcess, let app = NSRunningApplication(processIdentifier: selectedProcess) {
                        app.activate(options: [])
                        metadata.application = app.localizedName; metadata.bundleIdentifier = app.bundleIdentifier
                        if selectedProcess != sourceApp?.processIdentifier { metadata.windowTitle = nil }
                    }
                    self.capturing = false
                    self.scrollSession = ScrollCapture(rect: region, store: self.store, metadata: metadata, sourceWindowID: selectedWindow) {
                        self.scrollSession = nil; self.pinnedWindows.values.forEach { $0.window?.orderFrontRegardless() }
                    }
                    self.scrollSession?.start()
                } else {
                    sourceApp?.activate(options: [])
                    if !privateCapture { self.store.preferences.lastRegion = region }
                    if delay == 0 {
                        guard let frozen else { self.store.error = "The screen could not be frozen. Try capturing the area again."; restore(); return }
                        metadata.pixelScale = Double(frozen.width) / max(1,Double(region.width))
                        self.capturing = false; self.pinnedWindows.values.forEach { $0.window?.orderFrontRegardless() }
                        self.enqueueCapture(frozen, metadata: metadata, privateCapture: privateCapture, practice: practice)
                    } else { run(region: region) }
                }
            }
            selection?.start()
        } else { run(region: nil) }
    }
    private func enqueueCapture(_ image: CGImage, metadata: CaptureMetadata, privateCapture: Bool, encodedPNG: Data? = nil, originalWindow: (Data, WindowAppearance)? = nil, practice: Bool = false) {
        // A canceled selection, failed save or unrelated file import must never
        // complete onboarding. Wait for the real capture to reach the store.
        let practiceGuide = practice && !privateCapture && setup.page == .access ? guideWindow : nil
        capturePreparation.async { [weak self] in
            let prepared = Result { (try encodedPNG ?? Imaging.png(image), try Imaging.thumbnail(image)) }
            DispatchQueue.main.async {
                guard let self else { return }
                do {
                    let (png,thumbnail) = try prepared.get()
                    try self.store.add(image,metadata: metadata,privateCapture: privateCapture,encodedPNG: png, thumbnail: thumbnail, originalWindow: originalWindow)
                    if let practiceGuide, self.guideWindow === practiceGuide { self.finishPracticeCapture() }
                } catch { self.store.error = error.localizedDescription; self.showLibrary() }
            }
        }
    }
    func finishPracticeCapture() {
        guard let guideWindow, setup.page == .access else { return }
        guideWindow.close()
        if !setup.autoShelf {
            store.query = ""
            store.filter = "all"
            store.historyFilters = HistoryFilters()
            showLibrary()
        }
    }
    func seedDemo() {
        guard store.captures.isEmpty else { return }
        for (title, text, color) in [("Project notes", "LAUNCH CHECKLIST\nCapture the little things.\nMake room for your next idea.", NSColor.systemMint), ("Design exploration", "LESS FRICTION.\nMORE FLOW.\nA workspace for everything you see.", NSColor.systemIndigo), ("A useful detail", "Your screenshots, together.\nDrag. Annotate. Find again.", NSColor.systemOrange)] {
            let image = NSImage(size: NSSize(width: 1000, height: 640)); image.lockFocus()
            NSColor(calibratedWhite: 0.12, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 1000, height: 640).fill()
            color.withAlphaComponent(0.25).setFill(); NSBezierPath(roundedRect: NSRect(x: 60, y: 60, width: 880, height: 520), xRadius: 30, yRadius: 30).fill()
            (text as NSString).draw(in: NSRect(x: 110, y: 150, width: 790, height: 300), withAttributes: [.font: NSFont.systemFont(ofSize: 45, weight: .semibold), .foregroundColor: NSColor.white])
            image.unlockFocus(); if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) { _ = try? store.add(cg, title: title) }
        }
    }
}

if let index = CommandLine.arguments.firstIndex(of: "--search-json"), CommandLine.arguments.indices.contains(index + 1) {
    do {
        let root = ProcessInfo.processInfo.environment["STILL_DATA_DIR"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Still")
        let items = try LibraryDisk(root: root).load()
        let results = SemanticSearch().rank(items, query: CommandLine.arguments[index + 1])
        let data = try JSONEncoder().encode(results.map { $0.id.uuidString })
        FileHandle.standardOutput.write(data); exit(0)
    } catch { FileHandle.standardError.write(Data(error.localizedDescription.utf8)); exit(1) }
}
let application = NSApplication.shared
if CommandLine.arguments.contains("--self-capture-test") {
    // Explicitly opt-in only. The standard suite never uses Screen Recording.
    Task { @MainActor in
        do { try await CaptureFixture.run(); print("SELF-CAPTURE TEST PASSED"); exit(0) }
        catch { print("SELF-CAPTURE TEST FAILED: \(error)"); exit(1) }
    }
    application.setActivationPolicy(.accessory)
    application.run()
    exit(0)
}
if ProcessInfo.processInfo.arguments.contains("--visual-search-self-test") || ProcessInfo.processInfo.arguments.contains("--visual-model-test") {
    Task { @MainActor in
        do {
            if ProcessInfo.processInfo.arguments.contains("--visual-model-test") { try await VisualSearchSelfTest.runModel() }
            else { try await VisualSearchSelfTest.run() }
            exit(0)
        } catch { print("VISUAL SELF-TEST FAILED: \(error)"); exit(1) }
    }
    application.run()
    exit(0)
}
if ProcessInfo.processInfo.arguments.contains("--self-test") {
    do { try SelfTest.run(); exit(0) } catch { print("SELF-TEST FAILED: \(error)"); exit(1) }
}
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
