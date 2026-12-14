import AppKit
import Carbon
import ServiceManagement
import SnapShelfCore

enum SetupSelfTest {
    static func run() throws -> Int {
        var checks = 0
        func expect(_ value: @autoclosure () -> Bool, _ name: String) throws {
            guard value() else { throw SelfTest.Failure(description: name) }
            checks += 1; print("PASS \(name)")
        }
        let suite = "Still-Setup-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var granted = false, requests = 0, settings = 0, loginWrites = 0
        var status = SMAppService.Status.notRegistered
        var loginFails = false
        let services = SetupServices(hasAccess: { granted }, requestAccess: { requests += 1; return false },
                                     openPrivacy: { settings += 1 }, loginStatus: { status }, setLogin: { enable in
            loginWrites += 1
            if loginFails { throw CocoaError(.fileWriteNoPermission) }
            status = enable ? .requiresApproval : .notRegistered
        }, openLoginItems: {})
        func launch() -> SetupSession {
            let flow = SetupSession(defaults: defaults, services: services)
            flow.enableLoginIfNeeded()
            if flow.shouldPresent { flow.start() }
            return flow
        }
        var flow = launch()
        try expect(flow.shouldPresent && flow.page == .welcome && flow.autoShelf, "New install welcomes the user with the shelf enabled")
        try expect(requests == 0 && settings == 0, "No screen prompt or settings jump at launch")
        try expect(loginWrites == 1 && flow.loginStatus == .requiresApproval, "Login registration distinguishes pending approval")
        status = .enabled; flow.refresh()
        try expect(flow.loginStatus == .enabled, "Login approval refreshes when Still is active again")
        try expect(SetupSession.firstStep(customize: false, conflicts: true) == .shortcuts &&
                   SetupSession.firstStep(customize: true, conflicts: false) == .shortcuts, "Conflicts or choosing Customize opens the shortcut review")
        flow.go(to: SetupSession.firstStep(customize: false, conflicts: false))
        try expect(flow.page == .access && flow.backPage == .welcome && requests == 0, "Defaults skip configuration without prompting or losing Back")
        flow.go(to: flow.backPage)
        flow.go(to: .shortcuts)
        flow.autoShelf = false
        flow.changeLogin(false)
        flow = launch()
        try expect(flow.page == .shortcuts && !flow.autoShelf && !flow.loginEnabled && loginWrites == 2, "Unfinished setup resumes without undoing a login or shelf opt-out")
        loginFails = true; flow.changeLogin(true)
        try expect(flow.loginError != nil && !flow.loginEnabled && !defaults.bool(forKey: "launchAtLogin"), "Login errors preserve the user's previous choice")
        flow.go(to: .access)
        try expect(requests == 0 && !flow.allowed, "Showing the permission explanation requests nothing")
        flow.askForAccess()
        try expect(flow.requested && !flow.allowed && requests == 1, "Denied permission offers recovery")
        flow = launch()
        try expect(flow.page == .access && flow.backPage == .shortcuts && flow.requested && !flow.allowed, "A permission relaunch resumes the access step")
        flow.askForAccess()
        try expect(requests == 1 && settings == 1, "Retry opens privacy settings and avoids a request loop")
        granted = true; flow.refresh()
        try expect(flow.allowed && !flow.requested, "Grant enables the practice capture")
        flow.askForAccess()
        try expect(requests == 1 && settings == 1, "Granted access never prompts again")
        flow.dismiss(); flow = launch()
        try expect(!flow.shouldPresent, "Completed setup stays closed on relaunch")
        flow.start(); flow.go(to: .shortcuts)
        try expect(!launch().shouldPresent, "Replaying Quick Start from Help does not reset first run")
        granted = false; flow.refresh()
        try expect(!flow.allowed, "Revoked access is reflected when the app becomes active")
        for page in SetupSession.Page.allCases {
            defaults.removePersistentDomain(forName: suite)
            let next = SetupSession(defaults: defaults, services: services)
            next.start(); next.go(to: page); next.dismiss()
            try expect(!SetupSession(defaults: defaults, services: services).shouldPresent, "Skip on \(page) suppresses future automatic presentation")
        }
        let manager = GlobalShortcutManager(defaults: defaults)
        manager.systemShortcuts = { [] }
        let button = ShortcutRecorder.RecorderButton()
        button.manager = manager; button.shortcutAction = .uploadHovered; button.includingOption = true
        func record(_ code: Int, _ flags: NSEvent.ModifierFlags = []) {
            manager.beginRecording(button.shortcutAction)
            let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 1,
                                       windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                                       isARepeat: false, keyCode: UInt16(code))!
            _ = button.receive(key)
        }
        let savedUpload = manager.bindings[.uploadHovered]
        record(kVK_ANSI_K)
        try expect(manager.bindings[.uploadHovered] == .init(keyCode: UInt32(kVK_ANSI_K), modifiers: UInt32(optionKey)),
                   "Typing a single key in the Option editor records Option plus that key")
        record(kVK_ANSI_K, [.option, .command])
        let expected = SnapShelfCore.KeyboardShortcut(keyCode: UInt32(kVK_ANSI_K), modifiers: UInt32(optionKey | cmdKey))
        try expect(GlobalShortcutManager(defaults: defaults).bindings[.uploadHovered] == expected,
                   "Holding additional modifiers persists one Option modifier after relaunch")
        record(kVK_ANSI_C, [.command])
        try expect(manager.recording == .uploadHovered && manager.errors[.uploadHovered] != nil && manager.bindings[.uploadHovered] == expected,
                   "An Option shortcut conflict keeps the original binding and the recorder open")
        record(kVK_Escape)
        try expect(manager.recording == nil && manager.bindings[.uploadHovered] == expected, "Escape cancels the Option recorder without changing the action")
        record(kVK_Delete)
        try expect(manager.bindings[.uploadHovered]?.displayName == "⌥⌫", "Option editor accepts Delete as the second key")
        _ = manager.assign(savedUpload, to: .uploadHovered)
        let original = manager.bindings
        let custom = SnapShelfCore.KeyboardShortcut(keyCode: UInt32(kVK_ANSI_S),modifiers: UInt32(cmdKey | shiftKey))
        try expect(manager.assign(custom, to: .region), "Custom area shortcut can be recorded during setup")
        let before = manager.bindings
        let mac = GlobalShortcutManager.macKeys
        manager.systemShortcuts = { [mac[1].1] }
        try expect(manager.switchCaptureKeys() != nil && manager.bindings == before && !manager.canRestorePreviousKeys, "A single reserved system key leaves both previous shortcuts intact")
        try expect(!manager.assign(mac[1].1, to: .screen) && manager.bindings == before, "The recorder rejects enabled macOS shortcuts")
        manager.systemShortcuts = { nil }
        try expect(manager.switchCaptureKeys() != nil && manager.bindings == before, "Unverifiable Mac keys cannot overwrite current bindings")
        try expect(!manager.assign(mac[0].1, to: .region) && manager.bindings == before, "Manual recording also protects Mac keys when availability is unknown")
        manager.systemShortcuts = { [] }
        try expect(manager.assign(mac[0].1, to: .window) && manager.switchCaptureKeys() != nil && manager.bindings[.region] == custom, "The guided switch respects existing app bindings")
        _ = manager.assign(original[.window], to: .window)
        try expect(manager.switchCaptureKeys() == nil && manager.usesMacKeys && manager.canRestorePreviousKeys, "Guided switch takes both released keys")
        try expect(manager.bindings[.scrolling] == before[.scrolling] && manager.bindings[.window] == before[.window] && manager.bindings[.shelf] == before[.shelf], "Other capture and shelf keys survive the switch")
        let reloaded = GlobalShortcutManager(defaults: defaults)
        reloaded.systemShortcuts = { [] }
        try expect(reloaded.usesMacKeys && reloaded.canRestorePreviousKeys, "Mac shortcut choices persist across restarts")
        _ = reloaded.assign(nil, to: .window)
        try expect(reloaded.switchCaptureKeys(restore: true) == nil && reloaded.bindings[.region] == custom &&
                   reloaded.bindings[.screen] == before[.screen] && reloaded.bindings[.window] == nil, "Undo restores the previous pair without resetting unrelated changes")
        var one = Capture(title: "Older match", width: 2, height: 2)
        one.createdAt = Date().addingTimeInterval(-216000)
        let two = Capture(title: "Newer match", width: 2, height: 2)
        let items = [one, two]
        try expect(LibraryDay.group(items, searching: false).map(\.items) == [[two], [one]], "Library groups by date with newer dates first")
        try expect(LibraryDay.group(items, searching: true).map(\.items) == [items], "Search keeps relevance order across dates")
        return checks
    }
}
