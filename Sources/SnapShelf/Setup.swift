import AppKit
import SwiftUI
import ServiceManagement

/// Isolate system interactions so the whole first run can be exercised with
/// disposable defaults, including denial, relaunch and login approval.
struct SetupServices {
    var hasAccess: () -> Bool
    var requestAccess: () -> Bool
    var openPrivacy: () -> Void
    var loginStatus: () -> SMAppService.Status
    var setLogin: (Bool) throws -> Void
    var openLoginItems: () -> Void

    static var system: Self {
        .init(hasAccess: { CGPreflightScreenCaptureAccess() },
              requestAccess: { CGRequestScreenCaptureAccess() },
              openPrivacy: {
                  NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
              }, loginStatus: { SMAppService.mainApp.status },
              setLogin: { enable in
                  if enable { try SMAppService.mainApp.register() }
                  else { try SMAppService.mainApp.unregister() }
              }, openLoginItems: { SMAppService.openSystemSettingsLoginItems() })
    }
}

final class SetupSession: ObservableObject {
    enum Page: Int, CaseIterable { case welcome, shortcuts, access }
    private let defaults: UserDefaults
    let services: SetupServices
    private static let finishedKey = "didShowGuide.v1"
    private static let pageKey = "still.setup.page"
    @Published private(set) var page: Page = .welcome
    private(set) var customized = false
    static func firstStep(customize: Bool, conflicts: Bool) -> Page {
        customize || conflicts ? .shortcuts : .access
    }
    var backPage: Page { page == .access && customized ? .shortcuts : .welcome }
    @Published private(set) var allowed = false
    @Published private(set) var requested = false
    @Published private(set) var loginStatus: SMAppService.Status = .notRegistered
    @Published private(set) var loginError: String?
    @Published var autoShelf: Bool {
        didSet { defaults.set(autoShelf, forKey: "autoShelf") }
    }
    var shouldPresent: Bool { !defaults.bool(forKey: Self.finishedKey) }
    var loginEnabled: Bool { loginStatus == .enabled || loginStatus == .requiresApproval }

    init(defaults: UserDefaults = .standard, services: SetupServices = .system) {
        self.defaults = defaults
        self.services = services
        autoShelf = defaults.object(forKey: "autoShelf") as? Bool ?? true
        loginStatus = services.loginStatus()
        requested = defaults.bool(forKey: "still.setup.askedForAccess")
    }

    func start() {
        let resume = Page(rawValue: defaults.integer(forKey: Self.pageKey))
        page = shouldPresent ? resume ?? .welcome : .welcome
        customized = page == .shortcuts || (page == .access && defaults.bool(forKey: "still.setup.customized"))
        refresh()
    }
    func go(to next: Page) {
        if next != .access { customized = next == .shortcuts }
        if shouldPresent {
            defaults.set(next.rawValue, forKey: Self.pageKey)
            defaults.set(customized, forKey: "still.setup.customized")
        }
        page = next
        if next == .access { refresh() }
    }
    func dismiss() {
        defaults.set(true, forKey: Self.finishedKey)
        defaults.removeObject(forKey: Self.pageKey)
        defaults.removeObject(forKey: "still.setup.customized")
    }
    func refresh() {
        allowed = services.hasAccess()
        loginStatus = services.loginStatus()
        if allowed { requested = false; defaults.removeObject(forKey: "still.setup.askedForAccess") }
        if loginStatus == .enabled { loginError = nil }
    }
    func askForAccess() {
        refresh()
        guard !allowed else { return }
        if requested { services.openPrivacy(); return }
        requested = true
        defaults.set(true, forKey: "still.setup.askedForAccess")
        allowed = services.requestAccess() || services.hasAccess()
    }
    func enableLoginIfNeeded() {
        guard defaults.object(forKey: "launchAtLogin") as? Bool ?? true,
              services.loginStatus() == .notRegistered else { return }
        changeLogin(true)
    }
    func changeLogin(_ enabled: Bool) {
        loginError = nil
        do {
            try services.setLogin(enabled)
            defaults.set(enabled, forKey: "launchAtLogin")
        } catch { loginError = "Couldn’t update login. Check Login Items in System Settings." }
        loginStatus = services.loginStatus()
    }
}

struct LoginPreference: View {
    @ObservedObject var setup: SetupSession
    var inForm = false
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if inForm {
                Toggle("Launch at login", isOn: Binding(get: { setup.loginEnabled }, set: setup.changeLogin))
            } else {
                HStack {
                    Text("Launch at login")
                    Spacer()
                    Toggle("Launch at login", isOn: Binding(get: { setup.loginEnabled }, set: setup.changeLogin))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
            }
            if let error = setup.loginError {
                Text(error).font(.callout).foregroundStyle(.secondary)
            }
            if setup.loginStatus == .requiresApproval || setup.loginError != nil {
                Button("Review Login Items…", action: setup.services.openLoginItems).buttonStyle(.link)
            }
        }
    }
}

struct MacShortcutGuide: View {
    @ObservedObject var manager: GlobalShortcutManager
    @Environment(\.dismiss) private var dismiss
    @State private var message: String?
    @State private var changed = false
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("Mac screenshot shortcuts", systemImage: "keyboard")
                .font(.title2.weight(.bold)).tracking(-0.4)
            HStack(spacing: 20) {
                Label("Area   ⇧⌘4", systemImage: "viewfinder")
                Label("Screen   ⇧⌘3", systemImage: "rectangle")
            }.font(.system(size: 14, weight: .semibold)).foregroundStyle(.tint)
            if changed {
                Label(manager.usesMacKeys ? "Still now handles both shortcuts." : "Your previous Still shortcuts are back.", systemImage: "checkmark.circle.fill")
                if !manager.usesMacKeys { Text("To use Apple’s shortcuts again, turn them back on in Keyboard Shortcuts.") }
            } else if manager.usesMacKeys && manager.canRestorePreviousKeys {
                Text("Restore your previous area and screen keys in Still. You can then turn Apple’s shortcuts back on in Keyboard Shortcuts.")
            } else {
                Text("1. In Keyboard, open Keyboard Shortcuts → Screenshots.")
                Text("2. Turn off only ⇧⌘4 and ⇧⌘3. Keep ⇧⌘5 for Apple’s screenshot toolbar.")
                Text("3. Come back here and choose Use Both. Your window and scrolling keys stay the same.")
                Text("Still checks for conflicts first. You can undo this in Still → Settings → Shortcuts.").font(.callout).foregroundStyle(.secondary)
            }
            if let message { Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            Button("Open Keyboard Settings…") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
            }.buttonStyle(.link)
            HStack {
                if !changed { Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction) }
                Spacer()
                if changed { Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
                else {
                    let restoring = manager.usesMacKeys && manager.canRestorePreviousKeys
                    Button(restoring ? "Restore Previous Keys" : "Use Both") {
                        message = manager.switchCaptureKeys(restore: restoring)
                        changed = message == nil
                    }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                }
            }
        }.fixedSize(horizontal: false, vertical: true).padding(26).frame(width: 438)
    }
}
