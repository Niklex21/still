import AppKit
import SwiftUI
import SnapShelfCore

/// The full composited base is immutable. Reopening an edit never silently
/// switches to a new wallpaper. An explicit change uses the current desktop.
struct ShotBackground {
    var style: WindowAppearance
    var photo: CGImage?
    var output: CGImage

    static func composite(_ image: CGImage, style: WindowAppearance, photo: CGImage?, minimumMargin: Int = 48) throws -> CGImage {
        try Imaging.frameWindow(image, background: photo, style: style.background,
                                color: NSColor(hex: style.colorHex).cgColor, padding: style.padding,
                                shadow: style.shadow, dimming: style.dimming, rounding: style.cornerFraction, minimumMargin: minimumMargin)
    }

    static func wallpaper(on screen: NSScreen?) -> CGImage? {
        guard let screen = screen ?? NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        return try? Imaging.load(url)
    }
}

extension AnnotationCanvas {
    func applyBackground(_ style: WindowAppearance?, photo: CGImage? = nil, recordUndo: Bool = true) throws {
        finishInlineEditing(commit: true)
        var next: ShotBackground?
        if var style {
            style.imagePath = nil
            if style.background == .image && photo == nil { throw Imaging.ImageError.invalid }
            let asset = style.background == .wallpaper ? photo ?? ShotBackground.wallpaper(on: window?.screen) :
                        style.background == .image ? photo : nil
            let result = try ShotBackground.composite(state.croppedSource(), style: style, photo: asset)
            next = ShotBackground(style: style, photo: asset, output: result)
        } else if state.background == nil { return }
        if recordUndo { checkpoint() }
        state.background = next
        changed()
        fitImage()
        model.status = next == nil ? "Background removed" : "Background applied to this screenshot"
    }

    func changeCrop(_ crop: CGRect?) {
        guard state.crop != crop else { return }
        var next = state
        next.crop = crop
        do {
            if var frame = state.background {
                if frame.style.background == .wallpaper, frame.photo == nil {
                    frame.photo = ShotBackground.wallpaper(on: window?.screen)
                }
                if frame.style.background == .image, frame.photo == nil {
                    guard let path = defaultFrame.imagePath else { throw Imaging.ImageError.invalid }
                    frame.photo = try Imaging.load(URL(fileURLWithPath: path))
                }
                frame.output = try ShotBackground.composite(next.croppedSource(), style: frame.style, photo: frame.photo)
                next.background = frame
            }
            checkpoint()
            state = next
            changed()
            if state.background != nil { fitImage() }
        } catch { model.status = "Choose a new background before cropping." }
    }
}

struct BackgroundInspector: View {
    let canvas: AnnotationCanvas
    @State private var style: WindowAppearance
    @State private var active: FrameBackground?
    @State private var photo: CGImage?
    @State private var wallpaper: CGImage?
    @State private var error: String?
    @State private var lastChange: Int?
    @State private var pending: DispatchWorkItem?

    init(canvas: AnnotationCanvas) {
        self.canvas = canvas
        let existing = canvas.state.background
        _style = State(initialValue: existing?.style ?? canvas.defaultFrame)
        _active = State(initialValue: existing?.style.background)
        if existing?.style.background == .image { _photo = State(initialValue: existing?.photo) }
        if existing?.style.background == .wallpaper { _wallpaper = State(initialValue: existing?.photo) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Background").font(.headline)
            Grid(horizontalSpacing: 10, verticalSpacing: 12) {
                GridRow {
                    tile(nil, "Original")
                    tile(.wallpaper, "Desktop")
                    tile(.gradient, "Gradient")
                }
                GridRow {
                    tile(.solid, "Color")
                    tile(.image, "Photo…")
                    tile(.transparent, "Clear")
                }
            }
            Divider()
            if active == .solid {
                ColorPicker("Color", selection: Binding(get: { Color(nsColor: NSColor(hex: style.colorHex)) },
                    set: { style.colorHex = NSColor($0).rgbHex; update() }), supportsOpacity: false)
            }
            if active == .wallpaper && wallpaper == nil {
                Text("Wallpaper unavailable. Using a soft gradient.").font(.caption).foregroundStyle(.secondary)
            }
            control("Corners", \.cornerFraction, max: 0.16)
            control("Padding", \.padding, max: 0.2)
            if active == .image || active == .wallpaper {
                control("Dim", \.dimming, max: 0.5)
            }
            Toggle("Shadow", isOn: Binding(get: { active != nil && style.shadow && style.padding != 0 },
                                           set: { style.shadow = $0; apply() }))
                .toggleStyle(.switch).controlSize(.small).disabled(active == nil || style.padding == 0)
            if let error { Text(error).font(.callout).foregroundStyle(.red) }
        }
        .frame(width: 276).padding(16)
        .onAppear {
            if active == .wallpaper && wallpaper == nil { wallpaper = ShotBackground.wallpaper(on: canvas.window?.screen) }
            if active == .image && photo == nil, let path = canvas.defaultFrame.imagePath {
                photo = try? Imaging.load(URL(fileURLWithPath: path))
            }
        }
        .onDisappear { if pending != nil { apply() } }
    }

    private func control(_ name: String, _ key: WritableKeyPath<WindowAppearance, Double>, max: Double) -> some View {
        let value = Binding<Double>(get: { active == nil ? 0 : style[keyPath: key] }, set: { newValue in
            // Adjusting corners alone needs no extra border or background.
            if active == nil {
                active = .transparent; style.background = .transparent
                style.padding = 0; style.shadow = false
            }
            style[keyPath: key] = newValue
            update()
        })
        return HStack(spacing: 9) {
            Text(name).frame(width: 60, alignment: .leading)
            Slider(value: value, in: 0...max, step: 0.01, onEditingChanged: { if !$0 && pending != nil { apply() } })
                .accessibilityLabel(name)
            Text(value.wrappedValue, format: .percent.precision(.fractionLength(0)))
                .font(.callout).foregroundStyle(.secondary).monospacedDigit().frame(width: 34, alignment: .trailing)
        }
    }

    private func tile(_ kind: FrameBackground?, _ title: String) -> some View {
        let selected = kind == active
        return Button {
            if kind == .image {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.image]
                guard panel.runModal() == .OK, let url = panel.url else { return }
                do { photo = try Imaging.thumbnail(Imaging.load(url), maxPixelSize: 4096) }
                catch { self.error = "Couldn’t open this image."; return }
            }
            if kind == .wallpaper && wallpaper == nil { wallpaper = ShotBackground.wallpaper(on: canvas.window?.screen) }
            if let kind {
                if (active == .transparent || active == nil) && kind != .transparent && style.padding == 0 {
                    style.padding = canvas.defaultFrame.padding; style.shadow = canvas.defaultFrame.shadow
                }
                style.background = kind
            }
            active = kind
            apply()
        } label: {
            VStack(spacing: 5) {
                ZStack {
                    switch kind {
                    case .none:
                        Color.primary.opacity(0.05)
                        Image(systemName: "nosign").foregroundStyle(.secondary)
                    case .wallpaper:
                        if let wallpaper { Image(decorative: wallpaper, scale: 2).resizable().scaledToFill() }
                        else if let sky = StillBrand.sky { Image(nsImage: sky).resizable().scaledToFill() }
                        else { Image(systemName: "desktopcomputer") }
                    case .gradient:
                        LinearGradient(colors: [Color(red: 0.72, green: 0.76, blue: 0.88), Color(red: 0.40, green: 0.49, blue: 0.65)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    case .solid: Color(nsColor: NSColor(hex: style.colorHex))
                    case .image:
                        if let photo { Image(decorative: photo, scale: 2).resizable().scaledToFill() }
                        else { Color.primary.opacity(0.05); Image(systemName: "photo.badge.plus").foregroundStyle(.secondary) }
                    case .transparent:
                        // A static path avoids Canvas's Metal pipeline on Macs
                        // without a graphics device, including virtualized Intel.
                        Path { path in
                            for y in 0...5 {
                                for x in 0...10 where (x + y).isMultiple(of: 2) {
                                    path.addRect(CGRect(x: x * 8, y: y * 8, width: 8, height: 8))
                                }
                            }
                        }.fill(Color.primary.opacity(0.10))
                    }
                }.frame(width: 84, height: 47)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.09)))
                    .overlay(RoundedRectangle(cornerRadius: 11).inset(by: -2).stroke(selected ? Color.accentColor : .clear, lineWidth: 2))
                Text(title).font(.callout).foregroundStyle(selected ? Color.accentColor : .primary)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }

    // Coalesce drag samples. Closing the inspector flushes the final value.
    private func update() {
        guard pending == nil else { return }
        let work = DispatchWorkItem { apply() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.045, execute: work)
    }
    private func apply() {
        pending?.cancel(); pending = nil
        let backdrop = active == .image ? photo : active == .wallpaper ? wallpaper : nil
        do {
            try canvas.applyBackground(active == nil ? nil : style, photo: backdrop,
                                       recordUndo: lastChange != canvas.contentGeneration)
            lastChange = canvas.contentGeneration; error = nil
        } catch {
            active = canvas.state.background?.style.background
            style = canvas.state.background?.style ?? canvas.defaultFrame
            self.error = error.localizedDescription
        }
    }
}
