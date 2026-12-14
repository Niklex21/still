import AppKit
import SwiftUI
import SnapShelfCore

enum StillSupport {
    static var bugReport: URL {
        var url = URLComponents(string: "https://github.com/Niklex21/still/issues/new")!
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "source"
        let build = info["CFBundleVersion"] as? String ?? "development"
        let os = ProcessInfo.processInfo.operatingSystemVersion
        url.queryItems = [
            URLQueryItem(name: "template", value: "bug_report.yml"),
            URLQueryItem(name: "version", value: "Still \(version) (\(build)), macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)")
        ]
        return url.url!
    }
}

final class QuickStartWindow: NSWindow {
    convenience init(setup: GettingStarted) {
        let hosting = NSHostingController(rootView: setup)
        // Let the landscape reach the top of the window under the traffic lights.
        hosting.safeAreaRegions = []
        self.init(contentViewController: hosting)
        title = "Quick Start"
        styleMask = [.titled, .closable, .fullSizeContentView]
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        setContentSize(NSSize(width: GettingStarted.width, height: GettingStarted.height))
        isReleasedWhenClosed = false
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53,
           event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
            performClose(nil)
            return
        }
        super.sendEvent(event)
    }
}

struct GettingStarted: View {
    @ObservedObject var shortcuts: GlobalShortcutManager
    @ObservedObject var usage: UsageStats
    @ObservedObject var setup: SetupSession
    let done: () -> Void
    let tryCapture: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var macGuide = false
    static let width: CGFloat = 512
    static let height: CGFloat = 546

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch setup.page {
                case .welcome: welcome
                case .shortcuts: shortcutsPage
                case .access: accessPage
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .transition(.opacity)
            Divider()
            HStack(spacing: 12) {
                if setup.page != .welcome {
                    Button { advance(setup.backPage) } label: {
                        Image(systemName: "chevron.left").frame(width: 24, height: 24)
                    }.buttonStyle(.plain).help("Back").accessibilityLabel("Back")
                }
                if setup.page != .welcome { Spacer() }
                Button(action: done) {
                    Text(setup.page == .access && setup.allowed ? "Open Library" : "Skip setup")
                        .padding(.horizontal, 4).frame(minHeight: 28).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(.secondary)
                if setup.page == .welcome {
                    Spacer()
                    if !hasConflicts {
                        Button("Customize…") { advance(.shortcuts) }.controlSize(.large)
                    }
                }
                Button(primaryLabel, action: primary)
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .disabled(shortcuts.recording != nil)
            }.padding(.horizontal, 24).frame(height: 70)
        }
        .frame(width: Self.width, height: Self.height)
        .background(Color(nsColor: .windowBackgroundColor))
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            setup.refresh()
            shortcuts.retryUnavailable()
        }
        .onDisappear { shortcuts.cancelRecording() }
        .sheet(isPresented: $macGuide) { MacShortcutGuide(manager: shortcuts) }
    }

    private var hasConflicts: Bool { shortcuts.errors.keys.contains { !$0.isHoverAction } }
    private var primaryLabel: String {
        switch setup.page {
        case .welcome:
            if hasConflicts { return "Review Shortcuts" }
            return setup.shouldPresent && shortcuts.bindings == .defaults() ? "Use Defaults" : "Continue"
        case .shortcuts: return "Continue"
        case .access: return setup.allowed ? "Take a Screenshot" : setup.requested ? "Open System Settings…" : "Allow Screen Access…"
        }
    }
    private func primary() {
        switch setup.page {
        case .welcome: advance(SetupSession.firstStep(customize: false, conflicts: hasConflicts))
        case .shortcuts: advance(.access)
        case .access: if setup.allowed { tryCapture() } else { setup.askForAccess() }
        }
    }
    private func advance(_ page: SetupSession.Page) {
        shortcuts.cancelRecording()
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { setup.go(to: page) }
    }
    private func title(_ text: String) -> some View {
        Text(text).font(.system(size: 28, weight: .bold)).tracking(-0.95)
            .accessibilityAddTraits(.isHeader)
    }
    private var welcome: some View {
        VStack(spacing: 0) {
            SetupHero()
            title(StillBrand.tagline).padding(.top, 18)
            VStack(alignment: .leading, spacing: 10) {
                tip("rectangle.stack", "Keep several shots on the floating shelf.", action: .shelf)
                tip("pencil.tip", "Double-click a shot to mark it up.", action: .editHovered)
                tip("square.on.square", "Drag to share, or hover and copy.", action: .copySharingHovered)
            }.padding(.horizontal, 40).padding(.top, 13)
            Text("Change shortcuts, the shelf and quick actions anytime in **Settings**.")
                .font(.callout).foregroundStyle(.secondary).padding(.top, 18)
        }
    }
    private func tip(_ icon: String, _ text: String, action: ShortcutAction) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 17, weight: .medium)).foregroundStyle(.tint).frame(width: 22)
            Text(text).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let key = shortcuts.bindings[action], shortcuts.errors[action] == nil {
                Text(key.displayName).font(.system(size: 13, weight: .semibold, design: .rounded)).tracking(0.6).lineLimit(1)
                    .padding(.horizontal, 8).frame(height: 25)
                    .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
            }
        }.accessibilityElement(children: .combine)
    }
    private var shortcutsPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Make Still yours.")
            Text(hasConflicts ? "Some shortcuts are taken. Click one to record your own." : "Click any shortcut and press the keys you’d like to use.")
                .font(.body).foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(spacing: 0) {
                        shortcut(.region, "Area", "viewfinder")
                        shortcut(.window, "Window", "macwindow")
                        shortcut(.screen, "Full screen", "rectangle")
                        shortcut(.scrolling, "Scrolling capture", "arrow.up.and.down")
                        shortcut(.shelf, "Show or hide the shelf", "rectangle.stack")
                    }.padding(.horizontal, 14).background(.background, in: RoundedRectangle(cornerRadius: 14))
                    if shortcuts.recording != nil {
                        Text("Press Esc to cancel or Delete to clear.").font(.callout).foregroundStyle(.secondary)
                    }
                    Button {
                        shortcuts.cancelRecording(); macGuide = true
                    } label: {
                        Label(shortcuts.usesMacKeys ? "Manage Mac screenshot shortcuts…" : "Use Mac screenshot shortcuts…", systemImage: "keyboard")
                    }.buttonStyle(.link)
                    if !shortcuts.errors.isEmpty {
                        Button("Check shortcuts again", action: shortcuts.retryUnavailable).buttonStyle(.link)
                    }
                    Divider()
                    HStack {
                        Text("Show the floating shelf after capture")
                        Spacer()
                        Toggle("Show the floating shelf after capture", isOn: $setup.autoShelf)
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                    LoginPreference(setup: setup)
                    Button {
                        shortcuts.cancelRecording()
                        AppDelegate.shared?.showSettings(pane: .controls)
                    } label: { Label("Customize the shelf and quick actions…", systemImage: "slider.horizontal.3") }
                        .buttonStyle(.link)
                }.padding(.horizontal, 2).padding(.vertical, 4)
            }
        }.padding(.horizontal, 32).padding(.top, 38).padding(.bottom, 10)
    }
    private func shortcut(_ action: ShortcutAction, _ name: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if action != .region { Divider() }
            HStack {
                Image(systemName: icon).foregroundStyle(.tint).frame(width: 24)
                Text(name).fontWeight(.medium)
                Spacer()
                ShortcutRecorder(manager: shortcuts, action: action).frame(width: 134, height: 28)
            }.frame(height: 37)
            if let error = shortcuts.errors[action] {
                Label(error, systemImage: "exclamationmark.triangle").font(.callout)
                    .fixedSize(horizontal: false, vertical: true).padding(.bottom, 8)
            }
        }
    }
    private var accessPage: some View {
        VStack(spacing: 14) {
            Spacer()
            ZStack(alignment: .bottomTrailing) {
                if let mark = StillBrand.mark {
                    Image(nsImage: mark).resizable().frame(width: 90,height: 90).accessibilityHidden(true)
                }
                Image(systemName: setup.allowed ? "checkmark.circle.fill" : "lock.circle.fill")
                    .font(.system(size: 32)).symbolRenderingMode(.palette)
                    .foregroundStyle(.white, setup.allowed ? .green : accent)
                    .background(.white, in: Circle()).accessibilityHidden(true)
            }
            title(setup.allowed ? "Ready to capture." : "Allow screen access.")
            Group {
                if setup.allowed {
                    if let key = shortcuts.bindings[.region], shortcuts.errors[.region] == nil {
                        Text("Press **\(key.displayName)** from any app, then drag to select an area. Still stays in your menu bar when you close it.")
                    } else { Text("Click Take a Screenshot and drag to select an area. You can set an area shortcut in Settings.") }
                } else if setup.requested {
                    Text("In Privacy & Security → Screen & System Audio Recording, turn on Still. Reopen Still if macOS asks.")
                } else {
                    Text("macOS calls this Screen Recording. Still needs it to capture your screen. Screenshots stay on your Mac.")
                }
            }.font(.system(size: 15)).multilineTextAlignment(.center).lineSpacing(3)
                .foregroundStyle(.secondary).frame(maxWidth: 372).fixedSize(horizontal: false, vertical: true)
            if !setup.allowed && setup.requested { Button("Check Again", action: setup.refresh).buttonStyle(.link) }
            Spacer()
            if usage.available {
                UsageConsent(usage: usage).padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background, in: RoundedRectangle(cornerRadius: 14))
            }
        }.padding(30)
    }
}
