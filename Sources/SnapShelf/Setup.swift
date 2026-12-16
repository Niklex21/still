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

    var hasRaycast: () -> Bool = { false }

    static var system: Self {
        .init(hasAccess: { CGPreflightScreenCaptureAccess() },
              requestAccess: { CGRequestScreenCaptureAccess() },
              openPrivacy: {
                  NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
              }, loginStatus: { SMAppService.mainApp.status },
              setLogin: { enable in
                  if enable { try SMAppService.mainApp.register() }
                  else { try SMAppService.mainApp.unregister() }
              }, openLoginItems: { SMAppService.openSystemSettingsLoginItems() },
              hasRaycast: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.raycast.macos") != nil })
    }
}

final class SetupSession: ObservableObject {
    enum Page: Int, CaseIterable { case welcome, shortcuts, access, tour }
    private let defaults: UserDefaults
    let services: SetupServices
    private static let finishedKey = "didShowGuide.v1"
    private static let pageKey = "still.setup.page"
    @Published private(set) var page: Page = .welcome
    private static let resumeKey = "still.setup.accessReturnUntil"
    var backPage: Page { Page(rawValue: page.rawValue - 1) ?? .welcome }
    // A manual replay from Help can also be interrupted by Quit & Reopen.
    var returningFromPrivacy: Bool { defaults.double(forKey: Self.resumeKey) > Date().timeIntervalSince1970 }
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
        page = returningFromPrivacy ? .access : (shouldPresent ? resume ?? .welcome : .welcome)
        defaults.removeObject(forKey: Self.resumeKey)
        refresh()
    }
    func go(to next: Page) {
        if shouldPresent { defaults.set(next.rawValue, forKey: Self.pageKey) }
        if next != .access { defaults.removeObject(forKey: Self.resumeKey) }
        page = next
        if next == .access { refresh() }
    }
    func dismiss() {
        defaults.set(true, forKey: Self.finishedKey)
        defaults.removeObject(forKey: Self.pageKey)
        defaults.removeObject(forKey: Self.resumeKey)
    }
    func refreshAccess() {
        let access = services.hasAccess()
        if allowed != access { allowed = access }
        if access && requested {
            requested = false
            defaults.removeObject(forKey: "still.setup.askedForAccess")
        }
    }
    func refresh() {
        refreshAccess()
        loginStatus = services.loginStatus()
        if loginStatus == .enabled { loginError = nil }
    }
    func rememberAccessStep() {
        guard page == .access else { return }
        defaults.set(Date().timeIntervalSince1970 + 600, forKey: Self.resumeKey)
        if shouldPresent { defaults.set(Page.access.rawValue, forKey: Self.pageKey) }
    }
    func openAccessSettings() {
        rememberAccessStep()
        requested = true
        defaults.set(true, forKey: "still.setup.askedForAccess")
        services.openPrivacy()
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
