import SwiftUI
import AppKit

struct ScreenAccessStep: View {
    @ObservedObject var setup: SetupSession
    @State private var helpVisible = false
    @State private var restartError = false
    @State private var confirmRestart = false

    static func appProvider(url: URL = Bundle.main.bundleURL) -> NSItemProvider {
        NSItemProvider(object: url as NSURL)
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            Image(systemName: setup.allowed ? "checkmark.circle.fill" : "display")
                .font(.system(size: 42, weight: .medium))
                .foregroundStyle(setup.allowed ? Color.green : .accentColor)
                .accessibilityHidden(true)
            Text(setup.allowed ? "Screen access is on" : "Allow screen access")
                .font(.system(size: 28, weight: .bold)).tracking(-0.8)
                .accessibilityAddTraits(.isHeader).padding(.top, 20)
            Text(setup.allowed ? "You can now take screenshots with Still." :
                    "Turn on Still in System Settings to take screenshots.")
                .font(.system(size: 14)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).padding(.top, 8)
            HStack(spacing: 12) {
                if let mark = StillBrand.mark, !setup.allowed {
                    Image(nsImage: mark).resizable().frame(width: 52, height: 52)
                        .contentShape(Rectangle()).accessibilityLabel("Drag Still into System Settings")
                        .onDrag {
                            setup.rememberAccessStep()
                            return Self.appProvider()
                        }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Screen & System Audio Recording").fontWeight(.semibold)
                    if !setup.allowed {
                        Text("Drag this icon into the list if Still is missing.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 2)
                Label(setup.allowed ? "On" : "Off", systemImage: setup.allowed ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(setup.allowed ? Color.green : .secondary)
            }
            .padding(.horizontal, 18).frame(minHeight: 84)
            .background(.background, in: RoundedRectangle(cornerRadius: 16))
            .padding(.top, 30)
            Group {
                if setup.allowed {
                    Button("Manage in System Settings…", action: setup.services.openPrivacy)
                } else if restartError {
                    Text("Reopen Still from Applications to return here.")
                } else {
                    Button(setup.requested ? "Already turned it on?" : "About screen access") { helpVisible.toggle() }
                        .popover(isPresented: $helpVisible) { help }
                }
            }
            .buttonStyle(.link).padding(.top, 18)
            Spacer()
        }
        .padding(.horizontal, 42).padding(.top, 18)
        .task {
            while !Task.isCancelled {
                setup.refreshAccess()
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
        .alert("Reopen Still?", isPresented: $confirmRestart) {
            Button("Cancel", role: .cancel) {}
            Button("Quit & Reopen") {
                setup.rememberAccessStep()
                do { try Self.reopen() } catch { restartError = true }
            }
        } message: {
            Text("Setup will resume here. Save any edits first. Quitting clears private captures.")
        }
    }

    private var help: some View {
        VStack(alignment: .leading, spacing: 12) {
            if setup.requested {
                Text("Still checks for access automatically. If it still shows Off, quit and reopen Still to return here.")
                Button("Reopen Still…") {
                    helpVisible = false
                    confirmRestart = true
                }
                Divider()
            }
            Text("Still takes screenshots without recording audio. Your screenshots stay on this Mac.")
            Text("If dragging doesn’t work, click + in System Settings and choose Still from Applications.")
                .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true).padding(18).frame(width: 294)
    }

    // Only on explicit request. Wait for the running instance to release its
    // shortcuts before Launch Services starts the same app at the same path.
    private static func reopen() throws {
        let launcher = Process()
        launcher.executableURL = URL(fileURLWithPath: "/bin/sh")
        launcher.arguments = ["-c", """
            attempts=0
            while kill -0 "$1" 2>/dev/null; do
                attempts=$((attempts + 1))
                [ "$attempts" -lt 200 ] || exit 1
                sleep 0.15
            done
            exec /usr/bin/open "$2"
            """, "Still", String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        try launcher.run()
        NSApp.terminate(nil)
    }
}
