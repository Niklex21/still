import AppKit
import ScreenCaptureKit
import SnapShelfCore

/// Live smoke test for a build with existing screen permission. Read only a
/// small patch inside an opaque synthetic Still window and never write pixels.
enum CaptureFixture {
    @MainActor static func run() async throws {
        guard CGPreflightScreenCaptureAccess() else { throw SelfTest.Failure(description: "No existing screen permission") }
        guard let screen = NSScreen.screens.first else { throw SelfTest.Failure(description: "No display") }
        let size = CGSize(width: 242, height: 100)
        let rect = CGRect(x: screen.visibleFrame.minX + 60, y: screen.visibleFrame.minY + 60,
                          width: size.width, height: size.height).integral
        let window = NSWindow(contentRect: rect, styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "Still · Capture check"
        window.backgroundColor = NSColor(srgbRed: 0.12, green: 0.57, blue: 0.93, alpha: 1)
        window.isOpaque = true; window.animationBehavior = .none
        window.isReleasedWhenClosed = false; window.level = .floating
        window.orderFrontRegardless(); window.displayIfNeeded()
        // Cover the sample with a real shelf panel in a different color.
        // The screen must show the panel while the capture sees the window.
        let overlay = ShelfPanel(contentRect: rect.insetBy(dx: 52, dy: 15), styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        overlay.backgroundColor = NSColor(srgbRed: 0.96, green: 0.16, blue: 0.1, alpha: 1)
        overlay.isReleasedWhenClosed = false; overlay.isOpaque = true
        overlay.animationBehavior = .none; overlay.level = .statusBar; overlay.hidesOnDeactivate = false
        overlay.orderFrontRegardless(); overlay.displayIfNeeded()
        defer { overlay.close(); window.close() }
        try await Task.sleep(for: .milliseconds(180))
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }),
              let target = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }),
              let cover = content.windows.first(where: { $0.windowID == CGWindowID(overlay.windowNumber) }),
              window.isOnActiveSpace, target.isOnScreen, cover.isOnScreen,
              CaptureWindows.overlays(in: [window, overlay]) == [overlay] else {
            throw SelfTest.Failure(description: "The fixture was not on screen")
        }
        let sample = CGRect(x: target.frame.midX - 12, y: target.frame.midY - 12, width: 24, height: 24)
        guard display.frame.contains(sample), target.frame.contains(sample), cover.frame.contains(sample) else {
            throw SelfTest.Failure(description: "Out-of-bounds test area")
        }
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        let covering = windows.compactMap { item -> CGWindowID? in
            guard let bounds = item[kCGWindowBounds as String] as? NSDictionary,
                  CGRect(dictionaryRepresentation: bounds)?.intersects(sample) == true else { return nil }
            return item[kCGWindowNumber as String] as? CGWindowID
        }
        guard covering.prefix(2).elementsEqual([cover.windowID, target.windowID]) else {
            throw SelfTest.Failure(description: "The test area is obstructed")
        }
        let configuration = SCStreamConfiguration()
        configuration.colorSpaceName = CGColorSpace.sRGB
        configuration.sourceRect = ScrollCaptureLayout.sourceRect(region: sample, display: display.frame)
        configuration.width = 48; configuration.height = 48; configuration.showsCursor = false
        func color(_ filter: SCContentFilter) async throws -> NSColor {
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
            let rep = NSBitmapImageRep(cgImage: image)
            guard window.isVisible, overlay.isVisible, let pixel = rep.colorAt(x: 24, y: 24)?.usingColorSpace(.sRGB) else {
                throw SelfTest.Failure(description: "The test area was unavailable")
            }
            return pixel
        }
        let control = try await color(SCContentFilter(display: display, excludingWindows: []))
        guard control.redComponent > 0.7, control.blueComponent < 0.4 else {
            throw SelfTest.Failure(description: "The test shelf was not visible")
        }
        let pixel = try await color(CaptureWindows.filter(display: display, content: content))
        guard pixel.redComponent < 0.42, pixel.greenComponent > 0.38, pixel.greenComponent < 0.78,
              pixel.blueComponent > 0.78 else {
            throw SelfTest.Failure(description: "The self-capture filter did not return the synthetic blue panel")
        }
    }
}
