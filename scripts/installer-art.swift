// Finder supplies the two draggable icons, labels and window controls.
// Draw only the background, at both standard and Retina resolutions.
import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let sky = NSImage(contentsOfFile: "docs/assets/sky.webp")!
let size = NSSize(width: 660, height: 450)
for scale in [1, 2] {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 660 * scale, pixelsHigh: 450 * scale,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    // Finder reserves a varying amount of the window for its title and tab bars.
    // Keep the ridge in view, with enough landscape below it for either layout.
    NSGraphicsContext.current?.imageInterpolation = .high
    let landscape = NSRect(x: 0, y: 66, width: size.width, height: size.height - 66)
    sky.draw(in: landscape, from: .zero, operation: .copy, fraction: 1)
    // Fade into the nearest ridge color below the usual content area.
    let haze = NSColor(srgbRed: 0.22, green: 0.53, blue: 0.81, alpha: 1)
    NSGradient(starting: NSColor(srgbRed: 0.14, green: 0.38, blue: 0.65, alpha: 1), ending: haze)?
        .draw(in: NSRect(x: 0, y: 0, width: size.width, height: 66), angle: 90)
    NSGradient(starting: haze, ending: haze.withAlphaComponent(0))?
        .draw(in: NSRect(x: 0, y: 66, width: size.width, height: 16), angle: 90)
    let title = "Drag Still to Applications" as NSString
    let font = NSFont.systemFont(ofSize: 28, weight: .bold)
    let style: [NSAttributedString.Key: Any] = [.font:font, .kern:-0.5,
        .foregroundColor:NSColor(srgbRed: 0.025, green: 0.082, blue: 0.16, alpha: 1)]
    title.draw(at: CGPoint(x: (size.width - title.size(withAttributes: style).width) / 2, y: 377), withAttributes: style)

    let selection = NSRect(x: 57, y: 132, width: 546, height: 216)
    let box = NSBezierPath(roundedRect: selection, xRadius: 5, yRadius: 5)
    NSColor.white.withAlphaComponent(0.78).setStroke()
    box.lineWidth = 0.8; box.stroke()
    NSColor.white.setStroke()
    for x: CGFloat in [1, -1] {
        for y: CGFloat in [1, -1] {
            let corner = NSBezierPath()
            corner.move(to: CGPoint(x: 17, y: 0))
            corner.line(to: CGPoint(x: 5, y: 0))
            corner.curve(to: CGPoint(x: 0, y: 5), controlPoint1: CGPoint(x: 2, y: 0), controlPoint2: CGPoint(x: 0, y: 2))
            corner.line(to: CGPoint(x: 0, y: 17))
            let offset = AffineTransform(translationByX: x > 0 ? selection.minX : selection.maxX,
                                         byY: y > 0 ? selection.minY : selection.maxY)
            corner.transform(using: AffineTransform(scaleByX: x, byY: y))
            corner.transform(using: offset)
            corner.lineWidth = 4.5; corner.lineCapStyle = .round; corner.stroke()
        }
    }
    let config = NSImage.SymbolConfiguration(pointSize: 36, weight: .bold)
        .applying(.init(paletteColors: [.white]))
    let arrow = NSImage(systemSymbolName: "arrow.right", accessibilityDescription: nil)!.withSymbolConfiguration(config)!
    arrow.draw(in: NSRect(x: 330 - arrow.size.width / 2, y: 249 - arrow.size.height / 2,
                          width: arrow.size.width, height: arrow.size.height))
    NSGraphicsContext.restoreGraphicsState()
    let file = scale == 1 ? "Drag.png" : "Drag@2x.png"
    try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(file))
}
