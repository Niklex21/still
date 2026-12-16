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
    static let width: CGFloat = 530
    static let height: CGFloat = 580

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch setup.page {
                case .welcome: welcome
                case .shortcuts: shortcutsPage
                case .access: ScreenAccessStep(setup: setup)
                case .tour: SetupTour(shortcuts: shortcuts, usage: usage, setup: setup)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .transition(.opacity)
            Divider()
            HStack(spacing: 12) {
                if setup.page == .welcome {
                    Button("Skip setup", action: done).buttonStyle(.plain).foregroundStyle(.secondary)
                } else {
                    Button { advance(setup.backPage) } label: {
                        Label("Back", systemImage: "chevron.left")
                    }.buttonStyle(.plain).padding(.vertical, 8)
                }
                Spacer()
                if setup.page == .access && !setup.allowed {
                    Button("Later") { advance(.tour) }.buttonStyle(.plain)
                }
                if setup.page == .tour && setup.allowed {
                    Button("Open Library", action: done).buttonStyle(.plain)
                }
                Button(primaryLabel, action: primary)
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .disabled(shortcuts.recording != nil)
            }
            .overlay {
                if setup.page != .tour && (setup.page != .access || setup.allowed) {
                    HStack(spacing: 6) {
                        ForEach(SetupSession.Page.allCases, id: \.rawValue) { step in
                            Circle().fill(step == setup.page ? Color.accentColor : .secondary.opacity(0.25))
                                .frame(width: 6, height: 6)
                        }
                    }.accessibilityElement().accessibilityLabel("Step \(setup.page.rawValue + 1) of 4")
                }
            }
            .padding(.horizontal, 26).frame(height: 68)
        }
        .frame(width: Self.width, height: Self.height)
        .background(StillWorkspaceBackground())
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
        case .welcome: return "Get Started"
        case .shortcuts:
            if hasConflicts { return "Continue Anyway" }
            return shortcuts.bindings == .defaults() ? "Use Defaults" : "Continue"
        case .access: return setup.allowed ? "Continue" : "Open System Settings…"
        case .tour: return setup.allowed ? "Take a Screenshot" : "Open Library"
        }
    }
    private func primary() {
        switch setup.page {
        case .welcome: advance(.shortcuts)
        case .shortcuts: advance(.access)
        case .access:
            if setup.allowed { advance(.tour) }
            else { setup.openAccessSettings() }
        case .tour: if setup.allowed { tryCapture() } else { done() }
        }
    }
    private func advance(_ page: SetupSession.Page) {
        if shortcuts.recording != nil { shortcuts.cancelRecording() }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { setup.go(to: page) }
    }
    private func title(_ text: String) -> some View {
        Text(text).font(.system(size: 28, weight: .bold)).tracking(-0.95)
            .accessibilityAddTraits(.isHeader)
    }
    private var welcome: some View {
        VStack(spacing: 0) {
            SetupHero()
            title(StillBrand.tagline).padding(.top, 20)
            VStack(alignment: .leading, spacing: 16) {
                benefit("rectangle.stack", "Keep a few within reach", "Shots wait on a floating shelf until you use them.")
                benefit("pencil.tip", "Mark up and share", "Point something out, then drag it straight into a chat.")
                benefit("magnifyingglass", "Find it again", "Search your Library by text or what’s in the picture.")
            }.padding(.horizontal, 36).padding(.top, 21)
        }
    }
    private func benefit(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 19, weight: .medium)).foregroundStyle(.tint)
                .frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 15, weight: .semibold))
                Text(detail).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
    private var shortcutsPage: some View {
        VStack(alignment: .leading, spacing: 10) {
            title("Choose shortcuts")
            Text(hasConflicts ? "Some keys are in use. Change them now or later in Settings." :
                    shortcuts.recording != nil ? "Press your keys. Escape cancels and Delete clears." :
                    "Click any shortcut to change it.")
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(spacing: 0) {
                        shortcut(.region, "Capture an area", "viewfinder")
                        shortcut(.window, "Capture a window", "macwindow")
                        shortcut(.screen, "Capture the screen", "rectangle")
                        shortcut(.scrolling, "Scrolling capture", "arrow.up.and.down")
                        shortcut(.privateRegion, "Private area", "lock.fill")
                            .help("Private captures skip your Library and disappear after use or when you quit.")
                        shortcut(.shelf, "Show or hide the shelf", "rectangle.stack")
                        shortcut(.library, "Search screenshots", "magnifyingglass")
                    }.padding(.horizontal, 14).padding(.vertical, 3)
                        .background(.background, in: RoundedRectangle(cornerRadius: 14))
                    HStack {
                        Button(shortcuts.macShortcutTitle) {
                            shortcuts.cancelRecording(); macGuide = true
                        }.buttonStyle(.link)
                        Spacer()
                        if hasConflicts { Button("Check again", action: shortcuts.retryUnavailable).buttonStyle(.link) }
                    }
                    LoginPreference(setup: setup)
                }.padding(.horizontal, 2).padding(.vertical, 4)
            }
        }.padding(.horizontal, 32).padding(.top, 38).padding(.bottom, 10)
    }
    private func shortcut(_ action: ShortcutAction, _ name: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if action != .region { Divider() }
            HStack {
                Image(systemName: icon).foregroundStyle(action == .privateRegion ? Color.purple : .accentColor)
                    .frame(width: 24)
                Text(name).fontWeight(.medium)
                Spacer()
                if action == .library, shortcuts.bindings[action] == nil, let key = ShortcutBindings.defaults()[action] {
                    Button("Use \(key.displayName)") { shortcuts.assign(key, to: action) }.buttonStyle(.link)
                }
                ShortcutRecorder(manager: shortcuts, action: action).frame(width: 134, height: 28)
            }.frame(height: 39)
            if let error = shortcuts.errors[action] {
                Label(error, systemImage: "exclamationmark.triangle").font(.callout)
                    .fixedSize(horizontal: false, vertical: true).padding(.bottom, 8)
            }
        }
    }
}
