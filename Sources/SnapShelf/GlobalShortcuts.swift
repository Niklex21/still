import AppKit
import SwiftUI
import Carbon
import SnapShelfCore

private typealias CaptureShortcut = SnapShelfCore.KeyboardShortcut

final class GlobalShortcutManager: ObservableObject {
    private static let settingsKey = "customShortcuts.v1"
    @Published private(set) var bindings: ShortcutBindings
    @Published private(set) var errors: [ShortcutAction: String] = [:]
    @Published private(set) var recording: ShortcutAction?
    private let defaults: UserDefaults
    private var registered: [ShortcutAction: EventHotKeyRef] = [:]
    private var eventHandler: EventHandlerRef?
    private var registrationAttempted = false
    private var hoveredTargetActive = false
    var onAction: ((ShortcutAction) -> Void)?
    // Read-only. Users release system shortcuts themselves in Keyboard settings.
    var systemShortcuts: () -> [SnapShelfCore.KeyboardShortcut]? = GlobalShortcutManager.readSystemShortcuts
    private static let previousKeys = "still.beforeMacKeys.v1"
    static let macKeys: [(ShortcutAction, SnapShelfCore.KeyboardShortcut)] = [
        (.region, .init(keyCode: UInt32(kVK_ANSI_4), modifiers: UInt32(cmdKey | shiftKey))),
        (.screen, .init(keyCode: UInt32(kVK_ANSI_3), modifiers: UInt32(cmdKey | shiftKey)))
    ]
    static func readSystemShortcuts() -> [SnapShelfCore.KeyboardShortcut]? {
        var result: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&result) == noErr,
              let rows = result?.takeRetainedValue() as? [[String: Any]] else { return nil }
        return rows.compactMap { row in
            guard row["kHISymbolicHotKeyEnabled"] as? Bool == true,
                  let key = row["kHISymbolicHotKeyCode"] as? UInt32,
                  let modifiers = row["kHISymbolicHotKeyModifiers"] as? UInt32 else { return nil }
            return .init(keyCode: key, modifiers: modifiers)
        }
    }
    var usesMacKeys: Bool { Self.macKeys.allSatisfy { bindings[$0.0] == $0.1 } }
    var macShortcutTitle: String {
        usesMacKeys ? "Manage macOS screenshot shortcuts…" : "Use macOS screenshot shortcuts in Still…"
    }
    var canRestorePreviousKeys: Bool { defaults.data(forKey: Self.previousKeys) != nil }
    func retryUnavailable() {
        guard recording == nil, registrationAttempted else { return }
        if eventHandler == nil { start(); return }
        let macBindings = registered.keys.filter { action in
            action == .library || Self.macKeys.contains { bindings[action] == $0.1 }
        }
        if !macBindings.isEmpty, let macOS = systemShortcuts() {
            for action in macBindings {
                guard let key = bindings[action], macOS.contains(key) else { continue }
                if let token = registered.removeValue(forKey: action) { UnregisterEventHotKey(token) }
            }
        }
        registerMissing()
    }

    /// Only the two screen capture keys change. Reserve both before releasing
    /// either previous shortcut so a conflict can never leave a partial switch.
    func switchCaptureKeys(restore: Bool = false) -> String? {
        cancelRecording()
        if registrationAttempted && eventHandler == nil { return "Still couldn’t start shortcuts. Reopen Still and try again." }
        let previous = defaults.data(forKey: Self.previousKeys).flatMap { try? JSONDecoder().decode(ShortcutBindings.self, from: $0) }
        guard !restore || previous != nil else { return "No previous shortcuts to restore." }
        guard let reserved = systemShortcuts() else { return "Couldn’t verify Mac shortcuts. Try again." }
        var proposed = bindings
        let actions = Self.macKeys.map { $0.0 }
        for (action, key) in Self.macKeys { proposed[action] = restore ? previous?[action] : key }
        for action in actions {
            guard let key = proposed[action] else { continue }
            if let issue = key.validationMessage { return issue }
            if let other = proposed.conflict(for: key, excluding: action) { return "Already used for \(other.title)." }
            if reserved.contains(key) { return "macOS is still using \(key.displayName). Turn it off in Keyboard Shortcuts, then try again." }
        }
        var pending: [ShortcutAction: EventHotKeyRef] = [:]
        if eventHandler != nil {
            for action in actions {
                guard let key = proposed[action], bindings[action] != key || registered[action] == nil else { continue }
                guard let token = register(key, for: action) else {
                    pending.values.forEach { UnregisterEventHotKey($0) }
                    return "Another app is using \(key.displayName). Release it there and try again."
                }
                pending[action] = token
            }
        }
        for action in actions {
            if pending[action] != nil || proposed[action] == nil {
                if let old = registered.removeValue(forKey: action) { UnregisterEventHotKey(old) }
                registered[action] = pending[action]
            }
            errors[action] = nil
        }
        if restore { defaults.removeObject(forKey: Self.previousKeys) }
        else if !usesMacKeys { defaults.set(try? JSONEncoder().encode(bindings), forKey: Self.previousKeys) }
        bindings = proposed
        defaults.set(try? JSONEncoder().encode(bindings), forKey: Self.settingsKey)
        return nil
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.settingsKey), var saved = try? JSONDecoder().decode(ShortcutBindings.self, from: data) {
            let previous = saved
            if (saved.version ?? 1) < 4 {
                if (saved.version ?? 1) < 3 {
                    if (saved.version ?? 1) < 2 { saved.addHoverDefaults() }
                    else { saved.addUploadDefault() }
                }
                saved.addDescriptionDefault()
            }
            if (saved.version ?? 1) < 5 { saved.addSharingCopyDefault() }
            if (saved.version ?? 1) < 6 { saved.addTrashDefault() }
            if (saved.version ?? 1) < 7 { saved.pairOptionActions() }
            if (saved.version ?? 1) < 8 { saved.addCollapseDefault() }
            if saved != previous, let migrated = try? JSONEncoder().encode(saved) { defaults.set(migrated, forKey: Self.settingsKey) }
            bindings = saved
        } else { bindings = .defaults(legacyPreset: defaults.string(forKey: "hotkeyPreset") ?? "optionShift") }
    }
    deinit {
        for ref in registered.values { UnregisterEventHotKey(ref) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }
    func start() {
        guard eventHandler == nil else { return }
        registrationAttempted = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == 0x5354494C,
                  let action = ShortcutAction.allCases.first(where: { $0.eventID == id.id }) else { return OSStatus(eventNotHandledErr) }
            let manager = Unmanaged<GlobalShortcutManager>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { [weak manager] in if manager?.recording == nil { manager?.onAction?(action) } }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
        if result != noErr { errors[.region] = "Could not start global shortcuts (\(result))."; return }
        registerMissing()
    }
    private func register(_ shortcut: CaptureShortcut, for action: ShortcutAction) -> EventHotKeyRef? {
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, EventHotKeyID(signature: 0x5354494C, id: action.eventID), GetApplicationEventTarget(), 0, &ref)
        return status == noErr ? ref : nil
    }
    private func registerMissing() {
        guard eventHandler != nil else { return }
        var systemKeys: [CaptureShortcut]?
        for action in ShortcutAction.allCases where registered[action] == nil {
            guard !action.isHoverAction || hoveredTargetActive else { continue }
            guard let shortcut = bindings[action] else { continue }
            if let message = shortcut.validationMessage { errors[action] = message; continue }
            if action == .library || Self.macKeys.contains(where: { $0.1 == shortcut }) {
                if systemKeys == nil { systemKeys = systemShortcuts() }
                if systemKeys?.contains(shortcut) == true || (action != .library && systemKeys == nil) {
                    errors[action] = action == .library ? "This shortcut is in use by macOS. Choose another one." : "Check this key in System Settings → Keyboard → Keyboard Shortcuts → Screenshots."
                    continue
                }
            }
            if let ref = register(shortcut, for: action) { registered[action] = ref; errors[action] = nil }
            else { errors[action] = "Shortcut unavailable. It may be used by macOS or another app." }
        }
    }
    func setHoveredTargetActive(_ active: Bool) {
        guard active != hoveredTargetActive else { return }
        hoveredTargetActive = active
        if active && recording == nil { registerMissing() }
        else if !active {
            for action in ShortcutAction.allCases where action.isHoverAction {
                if let ref = registered.removeValue(forKey: action) { UnregisterEventHotKey(ref) }
            }
        }
    }
    func beginRecording(_ action: ShortcutAction) {
        // Prevent existing capture shortcuts from firing while recording their replacements.
        for ref in registered.values { UnregisterEventHotKey(ref) }
        registered.removeAll()
        recording = action
        errors[action] = nil
    }
    func cancelRecording() {
        recording = nil
        registerMissing()
    }
    @discardableResult func assign(_ shortcut: SnapShelfCore.KeyboardShortcut?, to action: ShortcutAction) -> Bool {
        if let shortcut {
            if let message = shortcut.validationMessage { errors[action] = message; return false }
            if let conflict = bindings.conflict(for: shortcut, excluding: action) { errors[action] = "Already assigned to \(conflict.title)."; return false }
            let reserved = systemShortcuts()
            if reserved == nil && Self.macKeys.contains(where: { $0.1 == shortcut }) {
                errors[action] = "Couldn’t verify Mac shortcuts. Try again."
                return false
            }
            if reserved?.contains(shortcut) == true {
                errors[action] = "In use by macOS. Choose another shortcut or turn it off in Keyboard settings."
                return false
            }
        }
        if let previous = registered.removeValue(forKey: action) { UnregisterEventHotKey(previous) }
        if let shortcut, eventHandler != nil {
            guard let ref = register(shortcut, for: action) else {
                errors[action] = "Shortcut unavailable. Try another key combination."
                if recording == nil { registerMissing() }
                return false
            }
            if action.isHoverAction && !hoveredTargetActive { UnregisterEventHotKey(ref) }
            else { registered[action] = ref }
        }
        bindings[action] = shortcut
        errors[action] = nil
        if let data = try? JSONEncoder().encode(bindings) { defaults.set(data, forKey: Self.settingsKey) }
        recording = nil
        registerMissing()
        return true
    }
    func restoreDefaults() {
        defaults.removeObject(forKey: Self.previousKeys)
        for ref in registered.values { UnregisterEventHotKey(ref) }
        registered.removeAll()
        recording = nil; errors = [:]; bindings = .defaults()
        if let data = try? JSONEncoder().encode(bindings) { defaults.set(data, forKey: Self.settingsKey) }
        registerMissing()
    }
}

extension SnapShelfCore.KeyboardShortcut {
    init(event: NSEvent, includingOption: Bool = false) {
        var modifiers: UInt32 = 0
        if event.modifierFlags.contains(.command) { modifiers |= UInt32(cmdKey) }
        if event.modifierFlags.contains(.control) { modifiers |= UInt32(controlKey) }
        if includingOption || event.modifierFlags.contains(.option) { modifiers |= UInt32(optionKey) }
        if event.modifierFlags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        self.init(keyCode: UInt32(event.keyCode), modifiers: modifiers)
    }
    var displayName: String {
        var result = ""
        for (mask, symbol) in [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")] where modifiers & UInt32(mask) != 0 { result += symbol }
        let names: [UInt32: String] = [36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋", 71: "Clear", 76: "⌤", 114: "Help", 115: "↖", 116: "⇞", 117: "⌦", 119: "↘", 121: "⇟", 123: "←", 124: "→", 125: "↓", 126: "↑"]
        if let name = names[keyCode] { return result + name }
        let functionCodes: [UInt32] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]
        if let index = functionCodes.firstIndex(of: keyCode) { return result + "F\(index + 1)" }
        let source = TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue()
        if let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) {
            let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue()
            let layout = UnsafeRawPointer(CFDataGetBytePtr(data)).assumingMemoryBound(to: UCKeyboardLayout.self)
            var deadKeyState: UInt32 = 0, length = 0
            var buffer = [UniChar](repeating: 0, count: 8)
            if UCKeyTranslate(layout, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState, buffer.count, &length, &buffer) == noErr, length > 0 {
                return result + String(utf16CodeUnits: buffer, count: length).uppercased()
            }
        }
        return result + "Key \(keyCode)"
    }
}

struct ShortcutRecorder: NSViewRepresentable {
    @ObservedObject var manager: GlobalShortcutManager
    let action: ShortcutAction
    var includingOption = false
    var onAssign: (() -> Void)?
    func makeNSView(context: Context) -> RecorderButton {
        let button = RecorderButton()
        button.manager = manager; button.shortcutAction = action
        button.bezelStyle = .rounded
        button.target = button; button.action = #selector(RecorderButton.record)
        button.setAccessibilityLabel("Shortcut for \(action.title)")
        return button
    }
    func updateNSView(_ button: RecorderButton, context: Context) {
        button.shortcutAction = action
        button.includingOption = includingOption
        button.onAssign = onAssign
        button.setAccessibilityLabel("Shortcut for \(action.title)")
        let prompt = includingOption ? "⌥ + Press a key…" : "Press shortcut…"
        button.title = manager.recording == action ? prompt : (manager.bindings[action]?.displayName ?? "Record Shortcut")
        button.toolTip = includingOption ? "Option is included. Press another key, or Escape to cancel." :
            manager.recording == action ? "Escape to cancel · Delete to clear" : "Click to record a shortcut"
        if manager.recording != action { button.removeMonitor() }
    }
    static func dismantleNSView(_ button: RecorderButton, coordinator: ()) { button.cancel() }

    final class RecorderButton: NSButton {
        weak var manager: GlobalShortcutManager?
        var shortcutAction: ShortcutAction = .region
        var includingOption = false
        var onAssign: (() -> Void)?
        var monitor: Any?
        var windowObserver: NSObjectProtocol?
        override var acceptsFirstResponder: Bool { true }
        @objc func record() {
            guard let manager else { return }
            manager.beginRecording(shortcutAction)
            window?.makeFirstResponder(self)
            removeMonitor()
            windowObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in self?.cancel() }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let manager = self.manager, manager.recording == self.shortcutAction else { return event }
                return self.receive(event)
            }
        }
        func receive(_ event: NSEvent) -> NSEvent? {
            guard let manager, manager.recording == shortcutAction else { return event }
            guard !event.isARepeat else { return nil }
            let bare = CaptureShortcut(event: event).modifiers == 0
            if bare && event.keyCode == 53 { cancel(); return nil }
            if bare && event.keyCode == 48 { cancel(); return event }
            let clear = !includingOption && bare && (event.keyCode == 51 || event.keyCode == 117)
            let shortcut = clear ? nil : CaptureShortcut(event: event, includingOption: includingOption)
            if manager.assign(shortcut, to: shortcutAction) {
                removeMonitor()
                onAssign?()
            }
            return nil
        }
        func removeMonitor() {
            if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil
            if let windowObserver { NotificationCenter.default.removeObserver(windowObserver) }; windowObserver = nil
        }
        func cancel() {
            removeMonitor()
            if manager?.recording == shortcutAction { manager?.cancelRecording() }
        }
        override func resignFirstResponder() -> Bool { cancel(); return super.resignFirstResponder() }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { cancel() } }
        deinit { removeMonitor() }
    }
}

struct ShortcutSettingsView: View {
    @ObservedObject var manager: GlobalShortcutManager
    @State private var showGuide = false
    var body: some View {
        Form {
            Section {
                Button(manager.macShortcutTitle) { manager.cancelRecording(); showGuide = true }
                    .sheet(isPresented: $showGuide) { MacShortcutGuide(manager: manager) }
            }
            ForEach([false, true], id: \.self) { hoverActions in
                Section {
                ForEach(ShortcutAction.allCases.filter { $0.isHoverAction == hoverActions }) { action in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(action.title)
                            Spacer()
                            ShortcutRecorder(manager: manager, action: action).frame(width: 150, height: 28)
                            Button { manager.cancelRecording(); _ = manager.assign(nil, to: action) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                                .buttonStyle(.plain).disabled(manager.bindings[action] == nil)
                                .help("Clear shortcut").accessibilityLabel("Clear shortcut for \(action.title)")
                        }
                        if let error = manager.errors[action] { Text(error).font(.caption).foregroundStyle(.orange) }
                    }
                }
                } header: { Text(hoverActions ? "While hovering a screenshot" : "Global shortcuts") }
                footer: { Text(hoverActions ? "Active only while the pointer is over a screenshot or pinned image." : "Click a shortcut and press your keys. Escape cancels. Delete clears.") }
            }
            Button("Restore Defaults") { manager.restoreDefaults() }
        }.formStyle(.grouped).onDisappear { manager.cancelRecording() }
    }
}
