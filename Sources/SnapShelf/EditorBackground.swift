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
                                shadow: style.shadow, dimming: style.dimming, minimumMargin: minimumMargin)
    }

    static func wallpaper(on screen: NSScreen?) -> CGImage? {
        guard let screen = screen ?? NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        return try? Imaging.load(url)
    }
}

extension AnnotationCanvas {
    func applyBackground(_ style: WindowAppearance?, photo: CGImage? = nil) throws {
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
        checkpoint()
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
    @State private var source: CGImage?
    @State private var photo: CGImage?
    @State private var wallpaper: CGImage?
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    init(canvas: AnnotationCanvas) {
        self.canvas = canvas
        let existing = canvas.state.background
        _style = State(initialValue: existing?.style ?? canvas.defaultFrame)
        if existing?.style.background == .image { _photo = State(initialValue: existing?.photo) }
        if existing?.style.background == .wallpaper { _wallpaper = State(initialValue: existing?.photo) }
    }

    private var backdrop: CGImage? {
        switch style.background {
        case .image: return photo
        case .wallpaper: return wallpaper
        default: return nil
        }
    }

    private func refreshPhoto() {
        if style.background == .wallpaper, wallpaper == nil {
            wallpaper = ShotBackground.wallpaper(on: canvas.window?.screen)
        }
        if style.background == .image, photo == nil, let path = canvas.defaultFrame.imagePath {
            photo = try? Imaging.load(URL(fileURLWithPath: path))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Background").font(.headline)
            ZStack {
                RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.05))
                if let source, let preview = try? ShotBackground.composite(source, style: style, photo: backdrop, minimumMargin: previewMargin) {
                    Image(decorative: preview, scale: 2).resizable().scaledToFit()
                }
            }.frame(height: 142).clipShape(RoundedRectangle(cornerRadius: 9))
            Picker("Style", selection: $style.background) {
                ForEach(FrameBackground.allCases) { Text($0.title).tag($0) }
            }
            if style.background == .solid {
                ColorPicker("Color", selection: Binding(get: { Color(nsColor: NSColor(hex: style.colorHex)) },
                                                       set: { style.colorHex = NSColor($0).rgbHex }), supportsOpacity: false)
            }
            if style.background == .image { Button("Choose Image…", action: chooseImage) }
            if style.background == .wallpaper && wallpaper == nil {
                Text("Wallpaper unavailable. Using a soft gradient.").font(.caption).foregroundStyle(.secondary)
            }
            Slider(value: $style.padding, in: 0.03...0.20, step: 0.01) { Text("Padding") }
            if style.background == .image || style.background == .wallpaper {
                Slider(value: $style.dimming, in: 0...0.5) { Text("Dim") }
            }
            Toggle("Shadow", isOn: $style.shadow).toggleStyle(.switch).controlSize(.small)
            if let error { Text(error).font(.callout).foregroundStyle(.red) }
            HStack {
                if canvas.state.background != nil { Button("Remove") { apply(nil) } }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply") { apply(style) }.keyboardShortcut(.defaultAction)
                    .disabled(source == nil || (style.background == .image && photo == nil))
            }
        }
        .frame(width: 268).padding(16)
        .onAppear {
            do { source = try Imaging.thumbnail(canvas.renderContent(), maxPixelSize: 560) }
            catch { self.error = error.localizedDescription }
            refreshPhoto()
        }
        .onChange(of: style.background) { _, _ in error = nil; refreshPhoto() }
    }

    private var previewMargin: Int {
        let rect = canvas.state.sourceRect
        return Int(48 * min(1, 560 / max(1,rect.width,rect.height)))
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { photo = try Imaging.thumbnail(Imaging.load(url), maxPixelSize: 4096); error = nil }
        catch { self.error = "Couldn’t open this image." }
    }

    private func apply(_ appearance: WindowAppearance?) {
        do { try canvas.applyBackground(appearance, photo: backdrop); dismiss() }
        catch { self.error = error.localizedDescription }
    }
}
