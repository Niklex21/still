import SwiftUI

struct SettingsView: View {
    enum Pane: String, CaseIterable {
        case general = "General", shortcuts = "Shortcuts", shelf = "Shelf", controls = "Controls"
        case background = "Background", search = "Search", privacy = "Privacy"
        var symbol: String {
            switch self {
            case .general: return "gearshape"
            case .shortcuts: return "keyboard"
            case .shelf: return "rectangle.stack"
            case .controls: return "cursorarrow.click"
            case .background: return "photo"
            case .search: return "magnifyingglass"
            case .privacy: return "hand.raised"
            }
        }
    }
    @ObservedObject var store: CaptureStore
    @ObservedObject var shortcuts: GlobalShortcutManager
    @ObservedObject var preferences: CapturePreferences
    @ObservedObject var setup: SetupSession
    @State var selection: Pane = .general
    @AppStorage("still.useGlass") private var useGlass = true

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                StillWordmark().padding(.leading, 6).padding(.bottom, 16)
                ForEach(Pane.allCases, id: \.self) { pane in
                    NavigationRow(title: pane.rawValue, symbol: pane.symbol, selected: selection == pane) {
                        shortcuts.cancelRecording()
                        selection = pane
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 20)
            .frame(width: 182).background(StillWorkspaceBackground())
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Text(selection.rawValue).font(.system(size: 24, weight: .bold)).tracking(-0.7)
                    .padding(.horizontal, 22).padding(.top, 18).accessibilityAddTraits(.isHeader)
                Group {
                    switch selection {
                    case .general: general
                    case .shortcuts: ShortcutSettingsView(manager: shortcuts)
                    case .shelf: ShelfSettings(preferences: preferences)
                    case .controls: HoverControlsSettings(preferences: preferences, shortcuts: shortcuts)
                    case .background: WindowAppearanceSettings(preferences: preferences, root: store.disk.root)
                    case .search: VisualSearchSettings(store: store, preferences: preferences)
                    case .privacy: PrivacySettings(store: store, preferences: preferences)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }.background(StillWorkspaceBackground())
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            setup.refresh()
            shortcuts.retryUnavailable()
        }
    }

    private var general: some View {
        Form {
            Section {
                LoginPreference(setup: setup, inForm: true)
                if #available(macOS 26, *) { Toggle("Liquid Glass in the Library", isOn: $useGlass) }
                Toggle("Show the floating shelf after capture", isOn: $setup.autoShelf)
                Picker("Delayed Region timer", selection: $preferences.captureDelay) {
                    Text("3 seconds").tag(3); Text("5 seconds").tag(5); Text("10 seconds").tag(10)
                }
            } footer: {
                Text("Still stays in the menu bar when you close its windows.").frame(maxWidth: .infinity, alignment: .leading)
            }
            Section("Screen access") {
                HStack {
                    Image(systemName: setup.allowed ? "checkmark.circle.fill" : "lock")
                        .foregroundStyle(setup.allowed ? Color.green : Color.secondary)
                    Text(setup.allowed ? "Screen recording allowed" : "Required to take screenshots")
                    Spacer()
                    if setup.allowed {
                        Button("Manage…", action: setup.services.openPrivacy)
                    } else {
                        Button(setup.requested ? "Open System Settings…" : "Allow Access…", action: setup.askForAccess)
                    }
                }
            }
            Section("Library") {
                LabeledContent("Setup and tips") { Button("Replay Quick Start…") { AppDelegate.shared?.showGuide() } }
                LabeledContent("Stored on this Mac") {
                    Button("Show in Finder") { NSWorkspace.shared.open(store.disk.root) }
                }
                LabeledContent("Raycast extension") {
                    Button("Open Raycast Extension Folder") {
                        if let url = Bundle.main.resourceURL?.appendingPathComponent("Raycast") { NSWorkspace.shared.open(url) }
                    }
                }
            }
        }.formStyle(.grouped)
    }
}

/// Shared by the Library and Settings sidebars.
struct NavigationRow: View {
    let title: String
    let symbol: String
    var count: Int? = nil
    var selected = false
    var appID: String? = nil
    let action: () -> Void
    @State private var hover = false
    @State private var icon: NSImage?
    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                if let icon {
                    Image(nsImage: icon).resizable().frame(width: 19, height: 19).accessibilityHidden(true)
                } else {
                    Image(systemName: symbol).font(.system(size: 14, weight: .medium))
                        .foregroundStyle(selected ? accent : Color.secondary).frame(width: 19)
                }
                Text(title).fontWeight(selected ? .semibold : .regular).lineLimit(1)
                Spacer(minLength: 1)
                if let count, count > 0 {
                    Text("\(count)").font(.system(size: 11, weight: .medium)).monospacedDigit()
                        .foregroundStyle(.secondary).fixedSize()
                }
            }.padding(.horizontal, 10).frame(height: 34)
                .background(selected ? accent.opacity(0.14) : Color.primary.opacity(hover ? 0.065 : 0),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }
            .task(id: appID) {
                guard let appID, !appID.isEmpty,
                      let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: appID) else {
                    icon = nil
                    return
                }
                icon = NSWorkspace.shared.icon(forFile: url.path)
            }
            .accessibilityLabel(title).accessibilityValue(count.map { String($0) } ?? "")
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
