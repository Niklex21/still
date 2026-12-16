import AppKit
import SwiftUI
import SnapShelfCore

final class CapturePreferences: ObservableObject {
    private let defaults: UserDefaults
    @Published var shelf: ShelfPreferences {
        didSet {
            save(shelf, key: "shelf.layout.v1")
            if oldValue.corner != shelf.corner { defaults.removeObject(forKey: "shelfOrigin.v2") }
        }
    }
    func resetShelfPosition() {
        defaults.removeObject(forKey: "shelfOrigin.v2")
        AppDelegate.shared?.repositionShelf()
    }
    @Published var controls: HoverControls { didSet { save(controls, key: "hoverControls.v1") } }
    var rectangleRounding: Double {
        get { min(0.5, max(0, defaults.object(forKey: "editor.rounding") as? Double ?? 0.08)) }
        set { defaults.set(min(0.5, max(0, newValue)), forKey: "editor.rounding") }
    }
    @Published var window: WindowAppearance { didSet { save(window, key: "windowAppearance.v1") } }
    @Published var visualSearchEnabled: Bool { didSet { defaults.set(visualSearchEnabled, forKey: "visualSearchEnabled.v1") } }
    @Published var sharingPreset: SharingPreset { didSet { defaults.set(sharingPreset.rawValue, forKey: "sharingPreset.v1") } }
    @Published var retentionDays: Int { didSet { defaults.set(retentionDays, forKey: "retentionDays.v1") } }
    @Published var captureDelay: Int { didSet { defaults.set(captureDelay, forKey: "captureDelay.v1") } }
    var lastRegion: CGRect? {
        get { defaults.data(forKey: "lastRegion.v1").flatMap { try? JSONDecoder().decode(CGRect.self, from: $0) } }
        set { if let newValue { save(newValue, key: "lastRegion.v1") } else { defaults.removeObject(forKey: "lastRegion.v1") } }
    }
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        sharingPreset = defaults.string(forKey: "sharingPreset.v1").flatMap(SharingPreset.init) ?? .chat
        let days = defaults.integer(forKey: "retentionDays.v1"); retentionDays = [7,30,90].contains(days) ? days : 0
        let delay = defaults.integer(forKey: "captureDelay.v1"); captureDelay = [3,5,10].contains(delay) ? delay : 3
        visualSearchEnabled = defaults.object(forKey: "visualSearchEnabled.v1") as? Bool ?? true
        shelf = defaults.data(forKey: "shelf.layout.v1").flatMap { try? JSONDecoder().decode(ShelfPreferences.self, from: $0) } ?? ShelfPreferences()
        controls = defaults.data(forKey: "hoverControls.v1").flatMap { try? JSONDecoder().decode(HoverControls.self, from: $0) } ?? HoverControls()
        window = defaults.data(forKey: "windowAppearance.v1").flatMap { try? JSONDecoder().decode(WindowAppearance.self, from: $0) } ?? WindowAppearance()
    }
    private func save<T: Encodable>(_ value: T, key: String) { if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) } }
    func backgroundImage(for screen: NSScreen?) -> CGImage? {
        let url: URL?
        switch window.background {
        case .wallpaper: url = (screen ?? NSScreen.main).flatMap { NSWorkspace.shared.desktopImageURL(for: $0) }
        case .image: url = window.imagePath.map { URL(fileURLWithPath: $0) }
        default: url = nil
        }
        return url.flatMap { try? Imaging.load($0) }
    }
    func frameWindow(_ image: CGImage, screen: NSScreen?) throws -> CGImage {
        try Imaging.frameWindow(image, background: backgroundImage(for: screen), style: window.background,
                                color: NSColor(hex: window.colorHex).cgColor, padding: window.padding,
                                shadow: window.shadow, dimming: window.dimming, rounding: window.cornerFraction)
    }
    func chooseBackground(root: URL) {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, let source = panel.url else { return }
        do {
            let folder = root.appendingPathComponent("Backgrounds", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let target = folder.appendingPathComponent("window.png")
            try Imaging.png(Imaging.load(source)).write(to: target, options: .atomic)
            window.imagePath = target.path; window.background = .image
        } catch { AppDelegate.shared?.store.error = error.localizedDescription }
    }
}

extension NSColor {
    convenience init(hex: String) {
        let value = UInt64(hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted), radix: 16) ?? 0x9BAED1
        self.init(srgbRed: CGFloat((value >> 16) & 255) / 255, green: CGFloat((value >> 8) & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
    }
    var rgbHex: String {
        let color = usingColorSpace(.sRGB) ?? .white
        return String(format: "%02X%02X%02X", Int(color.redComponent * 255), Int(color.greenComponent * 255), Int(color.blueComponent * 255))
    }
}

struct ShelfSettings: View {
    @ObservedObject var preferences: CapturePreferences
    var body: some View {
        let layout = preferences.shelf
        Form {
            Section {
                ShelfPlacementPreview(layout: layout)
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                Picker("Preview size", selection: $preferences.shelf.size) {
                    ForEach(ShelfPreferences.Size.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }.pickerStyle(.segmented)
                Picker("Starting corner", selection: $preferences.shelf.corner) {
                    ForEach(ActionCorner.allCases) { corner in
                        Text(corner.title).tag(corner)
                    }
                }
                Picker("Grow", selection: $preferences.shelf.vertical) {
                    Text(layout.corner.right ? "← Left" : "Right →").tag(false)
                    Text(layout.corner.top ? "↓ Down" : "↑ Up").tag(true)
                }.pickerStyle(.segmented)
            } footer: {
                Text("Swipe left or right over a preview to minimize the shelf. Drag the handle to move it.")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button("Return to Starting Corner") { preferences.resetShelfPosition() }
        }.formStyle(.grouped)
    }
}

struct ShelfPlacementPreview: View {
    let layout: ShelfPreferences
    var body: some View {
        let size = layout.size.card
        let row = layout.vertical ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        let alignment: Alignment = layout.corner.top ? (layout.corner.right ? .topTrailing : .topLeading)
                                                     : (layout.corner.right ? .bottomTrailing : .bottomLeading)
        ZStack(alignment: alignment) {
            if let sky = StillBrand.sky { Image(nsImage: sky).resizable().scaledToFill().frame(width: 310, height: 162) }
            row {
                ForEach(0..<3, id: \.self) { index in
                    let i = layout.reversed ? 2 - index : index
                    if StillBrand.samples.indices.contains(i) {
                        Image(nsImage: StillBrand.samples[i]).resizable().scaledToFill()
                            .frame(width: size.width * 0.30, height: size.height * 0.30)
                            .clipShape(RoundedRectangle(cornerRadius: 4)).shadow(radius: 3, y: 2)
                    }
                }
            }.padding(10)
        }.frame(width: 310, height: 162).clipShape(RoundedRectangle(cornerRadius: 10))
            .accessibilityElement(children: .ignore).accessibilityLabel("Shelf grows \(layout.direction.lowercased()) from \(layout.corner.title.lowercased())")
    }
}

struct HoverControlsSettings: View {
    @ObservedObject var preferences: CapturePreferences
    @ObservedObject var shortcuts: GlobalShortcutManager
    @State var option = false
    @State private var selected: ActionCorner = .topLeft
    @State private var hovered: ActionCorner?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func action(at corner: ActionCorner) -> ScreenshotAction {
        preferences.controls.action(at: corner, holdingOption: option, bindings: shortcuts.bindings)
    }

    private func setAction(_ value: ScreenshotAction?) {
        shortcuts.cancelRecording()
        if option { preferences.controls.setAlternate(value, at: selected) }
        else if let value { preferences.controls[selected] = value }
    }

    private func cornerButton(_ corner: ActionCorner) -> some View {
        let item = action(at: corner)
        let isSelected = selected == corner
        let size = CGFloat(preferences.controls.buttonSize + 10)
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return Button {
            shortcuts.cancelRecording()
            selected = corner
        } label: {
            VStack(spacing: 2) {
                Image(systemName: item == .none ? "plus" : item.symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(item == .trash ? Color.red : Color.primary)
                if preferences.controls.hideShortcuts != true, let key = item.shortcutAction.flatMap({ shortcuts.bindings[$0] }) {
                    Text(key.displayName).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.65)
                }
            }
            .frame(width: size, height: size)
            .background(.regularMaterial, in: shape)
            .overlay { shape.strokeBorder(.white.opacity(isSelected ? 1 : 0.35), lineWidth: isSelected ? 2 : 0.5) }
            .overlay { if isSelected { shape.inset(by: -2).strokeBorder(Color.accentColor, lineWidth: 3) } }
            .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
            .scaleEffect(!reduceMotion && hovered == corner ? 1.06 : 1)
        }
        .buttonStyle(.plain)
        .onHover { over in if over { hovered = corner } else if hovered == corner { hovered = nil } }
        .help(item == .none ? "Add an action" : item.title)
        .accessibilityLabel("\(corner.title), \(item.title)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    var preview: some View {
        ZStack {
            if let image = StillBrand.samples.first {
                Image(nsImage: image).resizable().scaledToFill().frame(width: 354, height: 182).clipped().accessibilityHidden(true)
            }
            Color.black.opacity(preferences.controls.dimming)
            VStack {
                HStack { cornerButton(.topLeft); Spacer(); cornerButton(.topRight) }
                Spacer()
                HStack(alignment: .bottom) {
                    cornerButton(.bottomLeft)
                    Spacer()
                    if !preferences.controls.hideDate {
                        ShelfTimestamp(date: Calendar.current.date(bySettingHour: 9, minute: 41, second: 0, of: .now) ?? .now)
                            .transition(.opacity)
                    }
                    Spacer()
                    cornerButton(.bottomRight)
                }
            }.padding(12)
        }
        .frame(width: 354, height: 182)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: selected)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: preferences.controls.hideDate)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var actionEditor: some View {
        let action = action(at: selected)
        let chosen = option ? preferences.controls.optionActions?[selected.rawValue] : Optional(preferences.controls[selected])
        Picker("Action", selection: Binding(get: { chosen }, set: setAction)) {
            if option {
                let automatic = preferences.controls[selected].displayed(holdingOption: true, bindings: shortcuts.bindings)
                Text("Automatic · \(automatic.title)").tag(nil as ScreenshotAction?)
                Divider()
            }
            ForEach(ScreenshotAction.allCases) { value in Label(value.title, systemImage: value.symbol).tag(Optional(value)) }
        }
        if let key = action.shortcutAction {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Shortcut")
                    Spacer()
                    ShortcutRecorder(manager: shortcuts, action: key, includingOption: option) {
                        // Changing an automatic key must not change the button being edited.
                        if option { preferences.controls.setAlternate(action, at: selected) }
                    }.frame(width: 150, height: 28).id(key)
                    Button {
                        shortcuts.cancelRecording()
                        if shortcuts.assign(nil, to: key), option { preferences.controls.setAlternate(action, at: selected) }
                    } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain).disabled(shortcuts.bindings[key] == nil).help("Clear shortcut").accessibilityLabel("Clear shortcut")
                }
                if let error = shortcuts.errors[key] { Text(error).font(.caption).foregroundStyle(.orange) }
                else if option {
                    Text("⌥ is added when you record. The shortcut follows this action everywhere.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 12) {
                    Picker("Quick actions", selection: $option) {
                        Text("Standard").tag(false)
                        Text("Holding ⌥ Option").tag(true)
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 280)
                    preview
                }.padding(.vertical, 6)
                actionEditor
            } header: { Text("Select a corner to customize it") }
            Section("On hover") {
                Toggle("Show keyboard shortcuts", isOn: Binding(get: { preferences.controls.hideShortcuts != true },
                                                               set: { preferences.controls.hideShortcuts = !$0 }))
                Toggle("Hide date", isOn: $preferences.controls.hideDate)
                Slider(value: $preferences.controls.buttonSize, in: 28...40, step: 2) { Text("Button size") }
                Slider(value: $preferences.controls.dimming, in: 0.1...0.6) { Text("Dim screenshot") }
            }
            Section("Quick sharing") {
                Picker("Copy for Sharing", selection: $preferences.sharingPreset) { ForEach(SharingPreset.allCases) { Text($0.title).tag($0) } }
                Text(preferences.sharingPreset.explanation).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Restore Controls") { shortcuts.cancelRecording(); preferences.controls = HoverControls() }
        }.formStyle(.grouped)
        .onChange(of: option) { _, _ in shortcuts.cancelRecording() }
        .onDisappear { shortcuts.cancelRecording() }
    }
}

/// Show the effect of the controls immediately, without taking a screenshot.
/// Use a sample desktop to avoid reading a personal wallpaper during setup.
private struct WindowPreview: View {
    let style: WindowAppearance
    @State private var custom: CGImage?
    @ViewBuilder private var backdrop: some View {
        switch style.background {
        case .wallpaper:
            if let sky = StillBrand.sky { Image(nsImage: sky).resizable().scaledToFill() }
        case .solid:
            Color(nsColor: NSColor(hex: style.colorHex))
        case .image where custom != nil:
            if let custom { Image(decorative: custom, scale: 2).resizable().scaledToFill() }
        case .image, .gradient:
            LinearGradient(colors: [Color(red: 0.72, green: 0.76, blue: 0.88), Color(red: 0.4, green: 0.49, blue: 0.65)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        case .transparent: Color.clear
        }
    }
    var body: some View {
        let width = 268.0
        let margin = width * style.padding / (1 + style.padding * 2)
        if let sample = StillBrand.samples.dropFirst().first {
            VStack(spacing: 5) {
                Image(nsImage: sample).resizable().scaledToFit().frame(width: width - margin * 2)
                    .clipShape(RoundedRectangle(cornerRadius: (width - margin * 2) * 0.625 * style.cornerFraction))
                    .shadow(color: .black.opacity(style.shadow ? 0.35 : 0), radius: margin * 0.35, y: margin * 0.14)
                    .padding(margin)
                    .background {
                        GeometryReader { size in
                            backdrop.frame(width: size.size.width, height: size.size.height)
                                .overlay(.black.opacity(style.background == .transparent ? 0 : style.dimming))
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.secondary.opacity(0.21)))
                if style.background == .wallpaper { Text("Sample wallpaper").font(.caption).foregroundStyle(.secondary) }
            }.frame(maxWidth: .infinity).frame(height: 218)
                .accessibilityElement(children: .ignore).accessibilityLabel("Window capture preview")
                .task(id: style.background == .image ? style.imagePath : nil) { loadImage() }
        }
    }

    // Bound the decode cost, even for a full-size desktop image.
    private func loadImage() {
        custom = nil
        guard style.background == .image, let path = style.imagePath,
              let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return }
        custom = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 600
        ] as CFDictionary)
    }
}

struct WindowAppearanceSettings: View {
    @ObservedObject var preferences: CapturePreferences
    let root: URL
    @State private var imageRevision = 0
    var body: some View {
        Form {
            WindowPreview(style: preferences.window).id(imageRevision)
                .listRowBackground(Color.clear)
            Section("Window captures") {
                Picker("Background", selection: $preferences.window.background) {
                    ForEach(FrameBackground.allCases) { style in Text(style.title).tag(style) }
                }
                if preferences.window.background == .solid {
                    ColorPicker("Color", selection: Binding(get: { Color(nsColor: NSColor(hex: preferences.window.colorHex)) }, set: { preferences.window.colorHex = NSColor($0).rgbHex }), supportsOpacity: false)
                }
                if preferences.window.background == .image {
                    Button("Choose Image…") { preferences.chooseBackground(root: root); imageRevision += 1 }
                    if preferences.window.imagePath != nil { Label("Custom image saved", systemImage: "checkmark.circle").foregroundStyle(.secondary) }
                }
                Slider(value: $preferences.window.padding, in: 0.03...0.20) { Text("Padding") }
                Slider(value: $preferences.window.cornerFraction, in: 0...0.16, step: 0.005) { Text("Corners") }
                Slider(value: $preferences.window.dimming, in: 0...0.5) { Text("Dim background") }
                    .disabled(preferences.window.background == .transparent)
                Toggle("Window shadow", isOn: $preferences.window.shadow)
            }
            Button("Restore Background") { preferences.window = WindowAppearance() }
        }.formStyle(.grouped)
    }
}
