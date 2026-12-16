import AppKit
import SwiftUI
import SnapShelfCore

extension Notification.Name {
    static let stillWalkthroughSaved = Notification.Name("Still.WalkthroughSaved")
}

struct LibraryFilterButton: View {
    @ObservedObject var store: CaptureStore
    @State private var visible = false
    @Environment(\.accessibilityReduceTransparency) private var solid
    @AppStorage("still.useGlass") private var useGlass = true
    var body: some View {
        Button { visible.toggle() } label: {
            Label("Filters", systemImage: store.historyFilters.active ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                .foregroundStyle(store.historyFilters.active ? Color.accentColor : .primary)
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 12).frame(height: 30).contentShape(Capsule())
        }
        .buttonStyle(.plain).stillToolSurface(solid: solid || !useGlass)
        .disabled(store.filter == "walkthroughs")
        .popover(isPresented: $visible) { HistoryFilterView(store: store).frame(width: 320).padding(18) }
    }
}

struct LibraryCaptureButton: View {
    // Accent tints can turn gray in an inactive window. Keep the capture label
    // legible even when another app owns the keyboard.
    private let blue = Color(.sRGB, red: 0.015, green: 0.39, blue: 0.87)
    @Environment(\.accessibilityReduceTransparency) private var solid
    @AppStorage("still.useGlass") private var useGlass = true
    var body: some View {
        HStack(spacing: 0) {
            Button { AppDelegate.shared?.capture(.region) } label: {
                Label("Capture Area", systemImage: "viewfinder")
                    .font(.system(size: 14, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 38)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
            Rectangle().fill(.white.opacity(0.4)).frame(width: 1, height: 18)
            Menu {
                ForEach(CaptureMode.allCases, id: \.self) { mode in
                    Button(mode.title) { AppDelegate.shared?.capture(mode) }
                }
                Divider()
                Button("Private Region…") { AppDelegate.shared?.privateRegionAction() }
                Button("Repeat Last Region") { AppDelegate.shared?.repeatRegionAction() }
                Button("Delayed Region…") { AppDelegate.shared?.delayedRegionAction() }
            } label: {
                Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold))
                    .frame(width: 38, height: 38).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .frame(width: 38, height: 38).contentShape(Rectangle()).tint(.white)
            .accessibilityLabel("More capture options").help("More capture options")
        }
        .foregroundStyle(.white)
        .background {
            if #available(macOS 26, *), useGlass && !solid {
                Capsule().fill(blue.opacity(0.8)).glassEffect(.regular.tint(blue), in: .capsule)
            } else { Capsule().fill(blue) }
        }
    }
}

struct LibraryShelfToggle: View {
    @ObservedObject var interaction: ShelfInteraction
    var body: some View {
        Button { AppDelegate.shared?.toggleShelf() } label: {
            Label(interaction.toggleTitle, systemImage: interaction.presented && !interaction.tucked ? "tray.fill" : "tray")
                .frame(minHeight: 30).contentShape(Rectangle())
        }.buttonStyle(.plain).help("Show or hide the shelf without dismissing previews")
    }
}

struct LibrarySelection {
    var ids = Set<UUID>()
    var anchor: UUID?
    mutating func click(_ id: UUID, ordered: [UUID], flags: NSEvent.ModifierFlags) {
        if flags.contains(.shift), let anchor, let a = ordered.firstIndex(of: anchor), let b = ordered.firstIndex(of: id) {
            let range = Set(ordered[min(a,b)...max(a,b)])
            ids = flags.contains(.command) ? ids.union(range) : range
        } else {
            if !ids.insert(id).inserted { ids.remove(id) }
            anchor = ids.isEmpty ? nil : id
        }
    }
    static func boxed(_ rect: CGRect, frames: [UUID: CGRect]) -> Set<UUID> {
        Set(frames.compactMap { rect.intersects($0.value) ? $0.key : nil })
    }
}

struct LibraryCardFrames: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}
