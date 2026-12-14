import AppKit
import SwiftUI
import ImageIO
import SnapShelfCore

enum ReleaseReadinessSelfTest {
    static func run() throws -> Int {
        var checks = 0
        func expect(_ value: @autoclosure () throws -> Bool, _ message: String) throws {
            guard try value() else { throw SelfTest.Failure(description: message) }; checks += 1; print("PASS \(message)")
        }
        func settle(_ seconds: Double = 0.05) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Still-Readiness-\(UUID())")
        let suite = "Still.Readiness.\(UUID())", defaults = UserDefaults(suiteName: suite)!
        let clipboard = NSPasteboard.withUniqueName()
        defer { try? FileManager.default.removeItem(at: root); defaults.removePersistentDomain(forName: suite); clipboard.releaseGlobally() }
        let preferences = CapturePreferences(defaults: defaults); preferences.visualSearchEnabled = false
        let store = try CaptureStore(root: root, preferences: preferences, startVisualIndexing: false, pasteboard: clipboard)
        let delegate = AppDelegate()
        if Bundle.main.bundleURL.pathExtension == "app" {
            let bundle = Bundle.main
            try expect(bundle.object(forInfoDictionaryKey: "CFBundleIconName") as? String == "AppIcon" &&
                       bundle.url(forResource: "Assets", withExtension: "car") != nil,
                       "The packaged app registers its layered Dock icon")
            let fallback = bundle.url(forResource: "AppIcon", withExtension: "icns")
            try expect(bundle.object(forInfoDictionaryKey: "CFBundleIconFile") as? String == "AppIcon" &&
                       fallback.flatMap { NSImage(contentsOf: $0) }?.isValid == true,
                       "The packaged app also has a decodable icon for earlier macOS releases")
        }
        try expect(AppDelegate.opensWindowAtLaunch(login: false, background: false, openingURLs: false),
                   "Opening Still normally presents a window even when the queue is empty")
        try expect(!AppDelegate.opensWindowAtLaunch(login: true, background: false, openingURLs: false) &&
                   !AppDelegate.opensWindowAtLaunch(login: false, background: true, openingURLs: false) &&
                   !AppDelegate.opensWindowAtLaunch(login: false, background: false, openingURLs: true),
                   "Login, background and Raycast launches do not present an unrelated Library window")
        try expect(!delegate.applicationShouldTerminateAfterLastWindowClosed(NSApp),
                   "Closing the last window leaves capture shortcuts running")
        let menu = delegate.makeMainMenu()
        let settings = menu.items.first?.submenu?.item(withTitle: "Settings…")
        try expect(settings?.target === delegate && settings?.action == #selector(AppDelegate.settingsAction) &&
                   settings?.keyEquivalent == "," && settings?.keyEquivalentModifierMask == .command,
                   "The Still application menu routes Command-comma to Settings")
        let toolbar = NSToolbar(identifier: "Still.Test.Library")
        let gearID = NSToolbarItem.Identifier("settings")
        let gear = delegate.toolbar(toolbar, itemForItemIdentifier: gearID, willBeInsertedIntoToolbar: true)
        try expect(delegate.toolbarDefaultItemIdentifiers(toolbar).contains(gearID) && gear?.image != nil &&
                   gear?.target === delegate && gear?.action == settings?.action && gear?.label == "Settings",
                   "Library toolbar includes a visible Settings gear wired to the same action")
        let context = CGContext(data: nil,width: 800,height: 500,bitsPerComponent: 8,bytesPerRow: 0,space: CGColorSpace(name: CGColorSpace.sRGB)!,bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(NSColor.systemIndigo.cgColor); context.fill(CGRect(x: 0,y: 0,width: 800,height: 500))
        context.setFillColor(NSColor.white.cgColor); context.fill(CGRect(x: 60,y: 70,width: 680,height: 360))
        let image = context.makeImage()!
        let a = try store.add(image,title: "One"), b = try store.add(image,title: "Two"), c = try store.add(image,title: "Three"), d = try store.add(image,title: "Four")
        try expect(store.compactShelf.recent.map(\.id) == [d.id,c.id,b.id] && store.compactShelf.older.map(\.id) == [a.id], "Queue keeps three current captures and a genuinely pending older stack")
        store.finishShelfDrag(d.id,succeeded: true); store.consume(c.id); store.consume(b.id); store.consume(a.id)
        let interaction = ShelfInteraction()
        try expect(interaction.shouldHideWhenEmpty(queueCount: store.pendingCount), "Automatic shelf hides after the final successful action")
        interaction.present(expanded: true)
        try expect(!interaction.shouldHide(queueCount: 1,pendingCount: 0), "Hover review leaves an expanded queue available for its action buttons")
        try expect(interaction.shouldHide(queueCount: 1,pendingCount: 0,afterAction: true), "A completed action hides an automatic panel when no screenshots need attention")
        interaction.present(expanded: true,manuallyOpened: true)
        try expect(!interaction.shouldHideWhenEmpty(queueCount: store.pendingCount), "Explicit History stays open with an empty queue")
        let fresh = try store.add(image,title: "Fresh")
        try expect(store.compactShelf.recent.map(\.id) == [fresh.id] && store.compactShelf.older.isEmpty, "A fresh capture never resurrects handled history")
        store.markReviewed(fresh.id)
        let newer = try store.add(image,title: "After viewing")
        try expect(store.compactShelf.recent.map(\.id) == [newer.id], "A previously viewed preview stays in History when a new capture arrives")
        store.consume(newer.id)
        store.dismissCurrentPreviews()
        try expect(store.shelf.isEmpty && store.history.count == 6, "Closing the preview dismisses the whole queue and preserves History")
        let sharing = try store.add(image,title: "Retina",metadata: { var m = CaptureMetadata(kind: "Region"); m.pixelScale = 2; return m }())
        try expect(store.copyForSharing(sharing,preset: .screenSize), "Sharing starts a background export")
        let deadline = Date().addingTimeInterval(15)
        while store.copiedID != sharing.id && Date() < deadline { settle() }
        let shared = clipboard.data(forType: .png).flatMap { CGImageSourceCreateWithData($0 as CFData,nil) }.flatMap { CGImageSourceCreateImageAtIndex($0,0,nil) }
        try expect(shared?.width == 400 && shared?.height == 250, "Copy for Sharing places a real 1× image on an isolated clipboard")
        try expect(store.captures.first { $0.id == sharing.id }?.onShelf == false && (try Imaging.load(store.disk.url(sharing))).width == 800, "Sharing consumes only its queue entry and preserves original resolution")
        let secret = try store.add(image,title: "Secret",privateCapture: true)
        try expect(!store.history.contains { $0.id == secret.id } && !store.indexing.contains(secret.id), "Private captures stay outside History and background OCR")
        try expect(!(try String(contentsOf: store.disk.indexURL)).contains(secret.id.uuidString), "Private metadata is absent from the persisted index")
        let privateProject = WalkthroughModel(items: [secret],store: store)
        try expect(!privateProject.saveProject(), "A private capture cannot be persisted through a walkthrough")
        try expect(store.disk.url(secret).deletingLastPathComponent() == store.disk.privateImages, "Private image files are isolated from the searchable Images folder")
        store.retainPrivate(secret.id); store.consume(secret.id)
        try expect(store.captures.contains { $0.id == secret.id }, "An open private editor or export retains its source")
        store.releasePrivate(secret.id)
        try expect(!store.captures.contains { $0.id == secret.id }, "Handled private captures leave memory after their final user closes")
        store.clearPrivateCaptures()
        try expect(!FileManager.default.fileExists(atPath: store.disk.privateImages.path), "Quitting clears leased private files as well as private memory")
        let oldDate = Date().addingTimeInterval(-50*86400)
        store.consume(newer.id)
        for i in store.captures.indices { store.captures[i].createdAt = oldDate; store.captures[i].onShelf = false }
        store.update(a.id) { $0.favorite = true }; store.update(b.id) { $0.pinnedAt = Date() }; store.update(c.id) { $0.onShelf = true }
        let project = Walkthrough(steps: [WalkthroughStep(id: d.id,title: "Protected source")])
        let projects = root.appendingPathComponent("Walkthroughs"); try FileManager.default.createDirectory(at: projects,withIntermediateDirectories: true)
        try JSONEncoder().encode(project).write(to: projects.appendingPathComponent("\(project.id).json"))
        // Set defaults without publishing an asynchronous cleanup while testing the transaction.
        defaults.set(30,forKey: "retentionDays.v1")
        preferences.retentionDays = 30
        let retainedStore = store
        let brokenProject = projects.appendingPathComponent("broken.json")
        try Data("invalid project".utf8).write(to: brokenProject)
        let beforeCleanup = store.captures
        retainedStore.cleanupExpiredCaptures()
        try expect(store.captures == beforeCleanup && store.cleanupStatus.hasPrefix("Cleanup paused"), "Unreadable walkthrough metadata pauses retention without deleting images")
        try FileManager.default.removeItem(at: brokenProject)
        let candidates = try retainedStore.retentionCandidates()
        try expect(Set(candidates.map(\.id)) == [fresh.id,sharing.id,newer.id], "Retention protects favorites, pins, queued captures, and walkthrough sources")
        let trash = root.appendingPathComponent("TestTrash"); try FileManager.default.createDirectory(at: trash,withIntermediateDirectories: true)
        var moves = 0, failed = false
        do { try retainedStore.trashCaptures([fresh.id],trash: { url in
            moves += 1; if moves == 2 { throw CocoaError(.fileWriteNoPermission) }
            let destination = trash.appendingPathComponent(url.lastPathComponent); try FileManager.default.moveItem(at: url,to: destination); return destination
        }) } catch { failed = true }
        try expect(failed && retainedStore.captures.contains { $0.id == fresh.id } && FileManager.default.fileExists(atPath: retainedStore.disk.url(fresh).path), "A partial Trash failure restores files and library membership")
        try retainedStore.trashCaptures([fresh.id],trash: { url in let target = trash.appendingPathComponent(url.lastPathComponent); try FileManager.default.moveItem(at: url,to: target); return target })
        try expect(!retainedStore.captures.contains { $0.id == fresh.id } && !(try retainedStore.disk.load()).contains { $0.id == fresh.id }, "Successful deletion persists and cannot return on restart")
        // Disable real cleanup before running the main loop again.
        retainedStore.preferences.retentionDays = 0
        let editor = try EditorController(item: a,store: store), canvas = editor.model.canvas!
        canvas.frame = CGRect(x: 0,y: 0,width: 700,height: 440)
        let revision = store.captures.first { $0.id == a.id }!.revision; editor.save()
        try expect(store.captures.first { $0.id == a.id }!.revision == revision, "Saving an unchanged editor does not rewrite pixels or re-index")
        let mark = Mark(tool: .text,points: [CGPoint(x: 100,y: 100)],color: .red,width: 4,text: "First")
        canvas.beginInlineEditing(mark); canvas.inlineField?.stringValue = "Inline feedback"; canvas.finishInlineEditing(commit: true)
        try expect(canvas.state.marks.first?.text == "Inline feedback" && editor.model.dirty, "Inline text commits as an editable annotation")
        canvas.beginInlineEditing(canvas.state.marks[0]); canvas.inlineField?.stringValue = "Canceled"; canvas.finishInlineEditing(commit: false)
        try expect(canvas.state.marks.first?.text == "Inline feedback", "Escape cancels inline changes without overwriting text")
        canvas.undo(nil); try expect(canvas.state.marks.isEmpty, "Inline text creation supports undo")
        func centerIsWhite(_ image: CGImage) -> Bool {
            guard let color = NSBitmapImageRep(cgImage: image).colorAt(x: image.width / 2, y: image.height / 2)?.usingColorSpace(.sRGB) else { return false }
            return color.redComponent > 0.95 && color.greenComponent > 0.95 && color.blueComponent > 0.95 && color.alphaComponent > 0.99
        }
        canvas.redo(nil)
        try expect(centerIsWhite(canvas.render()), "The editor decodes the synthetic white center")
        editor.save()
        try expect(centerIsWhite(canvas.render()), "Saving cannot evict the source pixels from the open editor")
        try expect(store.captures.first { $0.id == a.id }?.editDocument?.annotations.first?.text == "Inline feedback", "Inline annotations remain editable after saving")
        var callbacks: [Bool] = []
        let countdown = CaptureCountdown(seconds: 3,screen: nil) { callbacks.append($0) }
        countdown.finish(canceled: true); countdown.finish(canceled: false)
        try expect(callbacks == [true], "Canceling a delayed capture completes exactly once")
        // Native views render into bitmap caches without appearing on the desktop.
        let output = ProcessInfo.processInfo.environment["STILL_QA_OUTPUT"].map { URL(fileURLWithPath: $0) } ?? root.appendingPathComponent("Snapshots")
        try FileManager.default.createDirectory(at: output,withIntermediateDirectories: true)
        func snapshot<V: View>(_ name: String,_ view: V,_ size: CGSize) throws {
            let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor))); host.sizingOptions = []; host.frame = CGRect(origin: .zero,size: size)
            let window = NSWindow(contentRect: CGRect(origin: .zero,size: size),styleMask: [.borderless],backing: .buffered,defer: false)
            window.isReleasedWhenClosed = false; window.contentView = host
            host.layoutSubtreeIfNeeded(); settle(0.08); host.layoutSubtreeIfNeeded()
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw SelfTest.Failure(description: "Could not allocate \(name) snapshot") }
            host.cacheDisplay(in: host.bounds,to: bitmap)
            guard let png = bitmap.representation(using: .png,properties: [:]) else { throw SelfTest.Failure(description: "Could not encode \(name) snapshot") }
            try png.write(to: output.appendingPathComponent("\(name).png")); window.contentView = nil; window.close()
            try expect(bitmap.pixelsWide > 100 && !png.isEmpty,"Offscreen \(name) renders without opening a window")
        }
        let testStats = UsageStats(defaults: defaults, info: ["StillUsageToken": "phc_fixture", "StillUsageRegion": "EU"])
        try expect(testStats.request(for: .imageCopied) == nil, "Fresh installs do not send stats before consent")
        testStats.setEnabled(true)
        let payload = try JSONSerialization.jsonObject(with: testStats.request(for: .imageCopied)!.httpBody!) as! [String: Any]
        let properties = payload["properties"] as! [String: Any]
        try expect(Set(payload.keys) == ["event", "api_key", "properties"] && Set(properties.keys) == ["distinct_id", "$geoip_disable", "$process_person_profile"], "Usage events allow only the public token, action, and privacy controls")
        let nextPayload = try JSONSerialization.jsonObject(with: testStats.request(for: .imageCopied)!.httpBody!) as! [String: Any]
        let nextProperties = nextPayload["properties"] as! [String: Any]
        try expect(properties["distinct_id"] as? String != nextProperties["distinct_id"] as? String, "Usage events cannot be linked by a persistent installation ID")
        testStats.setEnabled(false)
        try expect(testStats.request(for: .imageAdded) == nil, "Withdrawing consent stops new requests")
        let report = URLComponents(url: StillSupport.bugReport, resolvingAgainstBaseURL: false)!
        try expect(report.host == "github.com" && report.path == "/Niklex21/still/issues/new" && Set(report.queryItems!.map(\.name)) == ["template", "version"], "Bug reporting opens an editable version-only form")
        let setup = SetupSession(defaults: defaults, services: .init(hasAccess: { false }, requestAccess: { false },
            openPrivacy: {}, loginStatus: { .enabled }, setLogin: { _ in }, openLoginItems: {}))
        let quickKeys = GlobalShortcutManager(defaults: defaults)
        let quickStart = GettingStarted(shortcuts: quickKeys, usage: testStats, setup: setup, done: {}, tryCapture: {})
        let guideSize = NSHostingView(rootView: quickStart).fittingSize
        try expect(guideSize.width == GettingStarted.width && guideSize.height < 700, "Quick Start and consent fit a small Mac display")
        try snapshot("quick-start", quickStart, guideSize)
        setup.go(to: .shortcuts)
        try snapshot("quick-keys", quickStart, guideSize)
        setup.go(to: .access)
        try snapshot("quick-access", quickStart, guideSize)
        setup.askForAccess()
        try snapshot("quick-retry", quickStart, guideSize)
        try snapshot("background", WindowAppearanceSettings(preferences: preferences, root: store.disk.root), CGSize(width: 585, height: 510))
        try snapshot("settings", SettingsView(store: store, shortcuts: quickKeys, preferences: preferences, setup: setup), CGSize(width: 790, height: 566))
        let guidePage = MacShortcutGuide(manager: quickKeys)
        let keyboardSize = NSHostingView(rootView: guidePage).fittingSize
        try expect(keyboardSize.width <= GettingStarted.width && keyboardSize.height < GettingStarted.height, "Mac shortcut guide fits inside the setup window")
        try snapshot("mac-key-guide", guidePage, keyboardSize)
        let guide = QuickStartWindow(setup: quickStart)
        guide.contentView?.layoutSubtreeIfNeeded()
        try expect(guide.contentView?.bounds.size == guideSize, "The welcome art fills the title bar without adding a second top inset")
        var closed = false
        let observer = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: guide,
                                                               queue: nil) { _ in closed = true }
        defer { NotificationCenter.default.removeObserver(observer) }
        let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                      windowNumber: guide.windowNumber, context: nil, characters: "\u{1b}",
                                      charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
        guide.sendEvent(escape)
        try expect(closed, "Escape closes Quick Start regardless of which control has focus")
        let hoverOverlay = ScreenshotActionOverlay(store: store, item: a, hover: true, interaction: nil, pinned: false)
        for held in [false, true] {
            let name = held ? "hover-option" : "hover-normal"
            try snapshot(name, hoverOverlay.presentation(optionHeld: held), CGSize(width: 152, height: 108))
        }
        try expect(Data(contentsOf: output.appendingPathComponent("hover-normal.png")) != Data(contentsOf: output.appendingPathComponent("hover-option.png")), "Holding Option changes the rendered hover controls")
        store.filter = "edited"
        try expect(store.filtered.contains { $0.id == a.id } && store.filtered.allSatisfy { $0.editDocument != nil && !$0.isPrivate },
                   "Edited shows only saved markup and never private screenshots")
        store.filter = "pinned"
        try expect(store.filtered.contains { $0.id == b.id } && store.filtered.allSatisfy { $0.isPinned && !$0.isPrivate },
                   "Pinned shows only floating references from history")
        store.filter = "all"
        try snapshot("library",LibraryView(store: store),CGSize(width: 1080,height: 720))
        try snapshot("editor",EditorView(model: editor.model, item: a, store: store, controller: editor),CGSize(width: 1000,height: 700))
        try snapshot("export",ExportView(item: a,store: store),CGSize(width: 470,height: 510))
        try snapshot("privacy",PrivacySettings(store: store, preferences: preferences),CGSize(width: 580,height: 570))
        try snapshot("controls",HoverControlsSettings(preferences: preferences, shortcuts: quickKeys),CGSize(width: 580,height: 570))
        try snapshot("controls-option", HoverControlsSettings(preferences: preferences, shortcuts: quickKeys, option: true), CGSize(width: 580, height: 572))
        let sampleSize = CGSize(width: 354, height: 182)
        let sampleControls = preferences.controls
        for option in [false, true] {
            let name = option ? "option" : "standard"
            let controls = HoverControlsSettings(preferences: preferences, shortcuts: quickKeys, option: option)
            preferences.controls.hideDate = true
            try snapshot("date-hidden-\(name)", controls.preview, sampleSize)
            preferences.controls.hideDate = false
            try snapshot("date-visible-\(name)", controls.preview, sampleSize)
            try expect(Data(contentsOf: output.appendingPathComponent("date-hidden-\(name).png")) !=
                       Data(contentsOf: output.appendingPathComponent("date-visible-\(name).png")),
                       "Hide date changes the sample image itself in \(name) mode")
        }
        try expect(!CapturePreferences(defaults: defaults).controls.hideDate, "Hover date preference persists")
        try snapshot("controls-time", HoverControlsSettings(preferences: preferences, shortcuts: quickKeys, option: true),
                     CGSize(width: 580, height: 770))
        preferences.controls.buttonSize = 40
        let tiny = ShelfInteraction()
        tiny.pointer(over: a.id, inside: true)
        try snapshot("hover-date-small", ShelfThumbnail(store: store, item: a, expanded: false, interaction: tiny),
                     ShelfPreferences.Size.small.card)
        preferences.controls = sampleControls
        try snapshot("shelf-settings", ShelfSettings(preferences: preferences), CGSize(width: 580,height: 500))
        interaction.present(expanded: true,manuallyOpened: true)
        try snapshot("history-shelf",ShelfView(store: store,interaction: interaction),CGSize(width: 760,height: 210))
        let batch = WalkthroughModel(items: [b,c],store: store); batch.mode = "compare"
        batch.refreshDifference(); batch.tolerance = 48; batch.refreshDifference(); batch.tolerance = 0; batch.refreshDifference(); let compareDeadline = Date().addingTimeInterval(20)
        while batch.comparing && Date() < compareDeadline { settle() }
        try expect(batch.difference?.changedPixels == 0,"Compare computes identical captures without false differences")
        // Capture the comparison layout independently of whether there are changes.
        try snapshot("compare",ComparisonView(model: batch),CGSize(width: 700,height: 600))
        // Exercise the same inspector, canvas and file lease paths used in real saves.
        var frame = WindowAppearance(); frame.background = .solid; frame.colorHex = "FF0000"; frame.padding = 0.1; frame.shadow = false
        let before = preferences.window
        try canvas.applyBackground(frame)
        try expect(canvas.render().width == 960 && canvas.render().height == 660 && canvas.state.contentOrigin == CGPoint(x: 80, y: 80),
                   "Adding a frame keeps the native pixel dimensions inside equal padding")
        try expect(canvas.state.marks.first?.points.first == CGPoint(x: 100,y: 100) && preferences.window == before,
                   "Changing one screenshot leaves its annotations and global preferences intact")
        canvas.undo(nil)
        try expect(canvas.render().width == 800 && canvas.state.background == nil, "Undo removes only the new frame")
        canvas.redo(nil)
        canvas.changeCrop(CGRect(x: 50,y: 60,width: 600,height: 320))
        try expect(canvas.render().width == 720 && canvas.render().height == 440 && canvas.renderContent().width == 600 &&
                   canvas.state.contentOrigin == CGPoint(x: 10,y: 0), "Frames surround cropped pixels while OCR sees only the content")
        try expect(centerIsWhite(canvas.render()) && centerIsWhite(canvas.renderContent()), "The cropped screenshot remains opaque and intact on a colored background")
        try snapshot("frame-inspector", BackgroundInspector(canvas: canvas), CGSize(width: 300,height: 405))
        try snapshot("editor-framed", EditorView(model: editor.model, item: a, store: store, controller: editor), CGSize(width: 950,height: 640))
        editor.save()
        let savedFrame = try store.disk.load().first { $0.id == a.id }!
        let reopen = try EditorController(item: savedFrame, store: store)
        let reopened = reopen.model.canvas!
        try expect(reopened.state.background?.style == frame && reopened.state.marks.first?.text == "Inline feedback" &&
                   reopened.render().width == 720 && reopened.state.image.width == 800, "Reopening a framed edit restores unflattened source, crop and annotations")
        frame.background = .image; frame.imagePath = "/fixture-do-not-persist"
        try reopened.applyBackground(frame, photo: image); reopen.save()
        try expect(centerIsWhite(reopened.render()) && centerIsWhite(Imaging.load(store.disk.url(a))),
                   "Replacing an open edit twice preserves the image in the editor and exported PNG")
        let photoItem = try store.disk.load().first { $0.id == a.id }!
        let photoEditor = try EditorController(item: photoItem, store: store)
        try expect(photoEditor.model.canvas.state.background?.photo?.width == 800 && photoItem.editDocument?.background?.imagePath == nil &&
                   !String(contentsOf: store.disk.indexURL).contains("fixture-do-not-persist"), "A custom picture is scoped to the edit without indexing the source path")
        let photoFile = store.disk.baseURL(photoItem, filename: photoItem.editDocument!.photoFilename)
        try photoEditor.model.canvas.applyBackground(nil); photoEditor.save()
        try expect(!FileManager.default.fileExists(atPath: photoFile.path) && photoEditor.model.canvas.render().width == 600,
                   "Removing the frame keeps the crop and removes its old photo file")
        photoEditor.window?.close(); reopen.window?.close()
        frame.background = .gradient; frame.imagePath = nil
        let initial = try ShotBackground.composite(image, style: frame, photo: nil)
        let windowItem = try store.add(initial, title: "Window", originalWindow: (Imaging.png(image),frame))
        let windowEditor = try EditorController(item: windowItem, store: store)
        frame.background = .transparent
        try windowEditor.model.canvas.applyBackground(frame)
        try expect(windowEditor.model.canvas.render().width == initial.width && windowEditor.model.canvas.state.image.width == 800,
                   "Replacing a new window background never stacks another frame on top")
        windowEditor.save()
        let openedWindow = try EditorController(item: store.disk.load().first { $0.id == windowItem.id }!, store: store)
        try openedWindow.model.canvas.applyBackground(nil)
        try expect(openedWindow.model.canvas.render().width == 800 && openedWindow.model.canvas.render().height == 500,
                   "After save and reopen the raw window pixels are recoverable")
        openedWindow.model.dirty = false; openedWindow.window?.close(); windowEditor.window?.close()
        store.dismissCurrentPreviews()
        let privateShot = try store.add(image, title: "Private fixture", privateCapture: true)
        _ = try store.add(image); _ = try store.add(image, privateCapture: true); _ = try store.add(image)
        try expect(store.compactShelf.older.first?.id == privateShot.id && !store.history.contains(where: \.isPrivate),
                   "A private shot can sit in the overflow stack without entering history")
        interaction.present(expanded: false)
        try snapshot("private-stack", ShelfView(store: store, interaction: interaction), CGSize(width: 656, height: 164))
        preferences.shelf.corner = .topRight; preferences.shelf.vertical = true; preferences.shelf.size = .small
        preferences.controls.hideShortcuts = true
        preferences.controls.setAlternate(.save, at: .topRight)
        let loaded = CapturePreferences(defaults: defaults)
        try expect(loaded.shelf == preferences.shelf && loaded.controls == preferences.controls, "Shelf layout, hidden hints and Option overrides survive a preference reload")
        try snapshot("vertical-stack", ShelfView(store: store, interaction: interaction), CGSize(width: 174, height: 468))
        try snapshot("no-hints", hoverOverlay.presentation(optionHeld: false), CGSize(width: 152, height: 108))
        try expect(Data(contentsOf: output.appendingPathComponent("no-hints.png")) != Data(contentsOf: output.appendingPathComponent("hover-normal.png")),
                   "Switching off keyboard hints changes the actual overlay")
        store.clearPrivateCaptures()
        editor.model.dirty = false; editor.window?.close()
        return checks
    }
}
