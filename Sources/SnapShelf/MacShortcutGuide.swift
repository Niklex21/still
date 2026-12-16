import SwiftUI
import SnapShelfCore

/// Inspect the system keys without changing a user's Keyboard settings.
struct MacShortcutGuide: View {
    @ObservedObject var manager: GlobalShortcutManager
    @Environment(\.dismiss) private var dismiss
    @State private var reserved: [SnapShelfCore.KeyboardShortcut]?
    @State private var message: String?
    @State private var changed = false

    private var restoring: Bool { manager.usesMacKeys && manager.canRestorePreviousKeys }
    private var ready: Bool {
        guard let reserved else { return false }
        return GlobalShortcutManager.macKeys.allSatisfy { !reserved.contains($0.1) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if changed {
                Label(manager.usesMacKeys ? "Still now uses both shortcuts." : "Previous shortcuts restored.", systemImage: "checkmark.circle.fill")
                    .font(.title2.bold()).foregroundStyle(.green)
                Text(manager.usesMacKeys ? "Press ⇧⌘4 for an area or ⇧⌘3 for the full screen. You can undo this in Settings → Shortcuts." : "To let macOS use these keys again, turn them back on in Keyboard Shortcuts.")
            } else if restoring {
                Text("Switch back to macOS?").font(.title2.bold())
                Text("Restore Still’s previous shortcuts first. Then turn ⇧⌘3 and ⇧⌘4 back on in System Settings → Keyboard → Keyboard Shortcuts → Screenshots.")
            } else {
                Text("Use macOS screenshot shortcuts").font(.title2.bold())
                Text("These keys will capture screenshots in Still.")
                    .foregroundStyle(.secondary)
                VStack(spacing: 12) {
                    ForEach(GlobalShortcutManager.macKeys, id: \.0) { action, key in
                        let free = reserved?.contains(key) == false
                        HStack(spacing: 10) {
                            Text(key.displayName).font(.system(.body, design: .rounded).bold())
                                .frame(width: 58, height: 26).background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
                            Text(action == .region ? "Selected area" : "Entire screen")
                            Spacer()
                            Label(reserved == nil ? "Check failed" : free ? "Available" : "In use by macOS",
                                  systemImage: free ? "checkmark.circle.fill" : "circle.dotted")
                                .foregroundStyle(free ? Color.green : Color.secondary).font(.callout)
                        }
                    }
                }.padding(14).background(.background, in: RoundedRectangle(cornerRadius: 14))
                if !ready {
                    Text("Open **Keyboard Shortcuts → Screenshots**, turn off the shortcuts still in use, then return to Still.")
                }
            }
            if let message { Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            HStack {
                if !changed { Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction) }
                Spacer()
                if (!changed && !restoring && !ready) || (changed && !manager.usesMacKeys) {
                    Button("Open Keyboard Settings…") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
                    }
                }
                if changed { Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
                else if restoring || ready {
                    Button(restoring ? "Restore Previous Keys" : "Switch to Still") {
                        message = manager.switchCaptureKeys(restore: restoring)
                        changed = message == nil
                        reserved = manager.systemShortcuts()
                    }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                } else {
                    Button("Recheck") { reserved = manager.systemShortcuts() }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true).padding(24).frame(width: 470)
        .onAppear { reserved = manager.systemShortcuts() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            reserved = manager.systemShortcuts()
            message = nil
        }
    }
}
