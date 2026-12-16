import AppKit
import CoreImage
import SwiftUI
import SnapShelfCore

struct CurvedArrowIcon: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 1, y: 13))
        p.addCurve(to: CGPoint(x: 7, y: 8), control1: .init(x: 10, y: 13), control2: .init(x: 12, y: 5))
        p.addCurve(to: CGPoint(x: 15, y: 4), control1: .init(x: 2, y: 13), control2: .init(x: 4, y: 1))
        p.move(to: .init(x: 12, y: 1)); p.addLine(to: .init(x: 15, y: 4)); p.addLine(to: .init(x: 11, y: 6))
        return p
    }
}

enum MarkupEffects {
    /// Trim by distance from the tip instead of using the last two input
    /// samples. Small reversals as the finger lifts won't flip the arrowhead.
    static func curvedArrow(_ points: [CGPoint], width: CGFloat) {
        guard let start = points.first, let tip = points.last else { return }
        let length = max(14, width * 3.5)
        var pivot = tip, distance: CGFloat = 0, stop = 0
        for i in points.indices.reversed() {
            let p = points[i], d = hypot(p.x - tip.x, p.y - tip.y)
            if d > distance { pivot = p; distance = d; stop = i }
            if d >= length { break }
        }
        guard distance > 0 else { return }
        let dx = (tip.x - pivot.x) / distance, dy = (tip.y - pivot.y) / distance
        let head = min(length, distance * (stop == 0 ? 0.7 : 1))
        let base = CGPoint(x: tip.x - head * dx, y: tip.y - head * dy)
        let wing = max(width, head * 0.52)
        let shaft = CGMutablePath()
        shaft.move(to: start)
        var previous = start
        for point in points.prefix(stop + 1).dropFirst() {
            shaft.addQuadCurve(to: CGPoint(x: (previous.x + point.x) / 2, y: (previous.y + point.y) / 2),
                               control: previous)
            previous = point
        }
        shaft.addQuadCurve(to: base, control: previous)
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.setLineWidth(width); context.setLineJoin(.round); context.setLineCap(.round)
        context.addPath(shaft); context.strokePath()
        context.move(to: CGPoint(x: base.x + dy * wing, y: base.y - dx * wing))
        context.addLine(to: tip)
        context.addLine(to: CGPoint(x: base.x - dy * wing, y: base.y + dx * wing))
        context.closePath(); context.fillPath()
        context.restoreGState()
    }

    static func focus(_ windows: [CGRect], in bounds: CGRect) {
        guard !windows.isEmpty, let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.setFillColor(CGColor(gray: 0, alpha: 0.58)); context.fill(bounds)
        context.setBlendMode(.clear)
        for rect in windows {
            let radius = min(9, min(rect.width, rect.height) * 0.16)
            context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.fillPath()
        }
        context.endTransparencyLayer()
        context.restoreGState()
    }

    private static let context = CIContext(options: [.cacheIntermediates: false])
    static func blurred(_ image: CGImage, rect: CGRect, strength: CGFloat) -> NSImage? {
        guard let crop = image.cropping(to: rect) else { return nil }
        let input = CIImage(cgImage: crop)
        let blurred = input.clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: max(6, strength * 2.4)])
        guard let output = context.createCGImage(blurred, from: input.extent) else { return nil }
        return NSImage(cgImage: output, size: .zero)
    }
}

extension Mark {
    var rect: CGRect {
        guard let p = points.first, let q = points.last else { return .zero }
        return CGRect(x: min(p.x, q.x), y: min(p.y, q.y), width: abs(q.x - p.x), height: abs(q.y - p.y))
    }
}

extension MarkTool {
    var snapsToWords: Bool { self == .highlight || self == .blur || self == .focus }
    var usesCorners: Bool { self == .rectangle || self == .filledRectangle }
    var freehand: Bool { self == .pen || self == .curvedArrow }
}

/// Use Vision's reading order, including backwards drags. Join neighboring
/// words on one line without painting the gaps between columns.
enum WordSelection {
    static func spans(_ words: [TextRegion], from start: CGPoint, to end: CGPoint) -> [CGRect] {
        guard let first = words.firstIndex(where: { $0.rect.insetBy(dx: -2, dy: -2).contains(start) }) else { return [] }
        let last = words.indices.min { distance(words[$0].rect, to: end) < distance(words[$1].rect, to: end) } ?? first
        var lines: [CGRect] = []
        for word in words[min(first, last)...max(first, last)] {
            let r = word.rect
            if let line = lines.last, abs(line.midY - r.midY) < max(line.height, r.height) * 0.5,
               max(r.minX - line.maxX, line.minX - r.maxX) <= max(line.height, r.height) * 1.6 {
                lines[lines.count - 1] = line.union(r)
            } else { lines.append(r) }
        }
        return lines.map { $0.insetBy(dx: -max(2, $0.height * 0.10), dy: -max(1, $0.height * 0.06)) }
    }
    private static func distance(_ rect: CGRect, to point: CGPoint) -> CGFloat {
        let dx = max(rect.minX - point.x, point.x - rect.maxX, 0)
        let dy = max(rect.minY - point.y, point.y - rect.maxY, 0)
        return dx * dx + dy * dy
    }
}
