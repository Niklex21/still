import AppKit
import SwiftUI

/// Artwork belongs to the first run. The workspace follows the system's
/// appearance, contrast settings and choice of accent color.
enum StillBrand {
    static let tagline = "Screenshots that stick around."
    static let ink = Color(.sRGB, red: 0.97, green: 0.17, blue: 0.08)
    static let mark = image("StillMark", extension: "png")
    static let sky = image("StillSky", extension: "jpg")
    static let samples = ["poppies", "studio", "swim"].compactMap { image($0 + "-small", extension: "webp") }

    private static func image(_ name: String, extension ext: String) -> NSImage? {
        if let url = Bundle.main.url(forResource: name, withExtension: ext) {
            return NSImage(contentsOf: url)
        }
        #if DEBUG
        // swift run uses the executable directly, outside the application bundle.
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return NSImage(contentsOf: root.appendingPathComponent("Resources/\(name).\(ext)"))
        #else
        return nil
        #endif
    }
}

struct WelcomeLandscape: View {
    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 2) {
                if let mark = StillBrand.mark {
                    Image(nsImage: mark).resizable().interpolation(.high)
                        .frame(width: 62, height: 62).accessibilityHidden(true)
                }
                Text("Still").font(.system(size: 40, weight: .heavy)).tracking(-1.7)
            }
            Text(StillBrand.tagline).font(.system(size: 17, weight: .medium)).tracking(-0.45)
        }
        .padding(.bottom, 16)
        .foregroundStyle(.black)
        .frame(maxWidth: .infinity).frame(height: 154)
        .background {
            if let sky = StillBrand.sky {
                GeometryReader { geometry in
                    Image(nsImage: sky).resizable().scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height, alignment: .bottom)
                        .accessibilityHidden(true)
                }
            }
        }
        .background(Color(red: 0.66, green: 0.84, blue: 1))
        .clipped()
        .accessibilityElement(children: .combine)
    }
}

/// The middle shot always sits in front. Side shots slide clear of it
/// instead of swapping layers halfway through a pointer movement.
enum SampleShelfLayout {
    static let size = CGSize(width: 460, height: 130)
    static let card = CGSize(width: 144, height: 93)
    static let corner: CGFloat = 11

    struct Pose {
        let center: CGPoint
        let angle: Angle
        let outline: CGPath

        init(_ index: Int, raised: Bool) {
            let side = CGFloat(index - 1)
            center = CGPoint(x: size.width / 2 + side * (raised ? 150 : 122),
                             y: size.height / 2 + (index == 1 ? -5 : 6) - (raised ? 10 : 0))
            angle = .degrees(raised ? 0 : side * 8)
            var transform = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: angle.radians)
            let rect = CGRect(x: -card.width / 2, y: -card.height / 2, width: card.width, height: card.height)
            outline = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: &transform)
        }
    }

    static let resting = (0..<3).map { Pose($0, raised: false) }
    static let lifted = (0..<3).map { Pose($0, raised: true) }

    static func target(at point: CGPoint, current: Int?) -> Int? {
        // Give every resting card priority over the moving one. The lifted
        // outline only extends the target into otherwise empty sky.
        if let index = [1, 0, 2].first(where: { resting[$0].outline.contains(point) }) { return index }
        if let current, lifted[current].outline.contains(point) { return current }
        return nil
    }
}

/// The three sample shots are bundled artwork, independent of the user's library.
struct SampleShelf: View {
    private typealias Layout = SampleShelfLayout
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var over: Int?
    var body: some View {
        ZStack {
            ForEach(StillBrand.samples.indices, id: \.self) { index in
                let raised = !reduceMotion && over == index
                let pose = raised ? Layout.lifted[index] : Layout.resting[index]
                let shape = RoundedRectangle(cornerRadius: Layout.corner, style: .continuous)
                Image(nsImage: StillBrand.samples[index])
                    .resizable().interpolation(.high).scaledToFill()
                    .frame(width: Layout.card.width, height: Layout.card.height)
                    .clipped()
                    .overlay(alignment: .bottomLeading) {
                        HStack(spacing: 4) {
                            Circle().fill(.blue).frame(width: 5, height: 5)
                            Text("9:4\(index + 1) AM").font(.system(size: 9, weight: .semibold)).foregroundStyle(.black)
                        }.padding(.vertical, 3).padding(.horizontal, 6)
                            .background(.white.opacity(0.89), in: Capsule()).padding(6)
                            .padding(.leading, index == 2 && !raised ? 25 : 0)
                    }
                    .clipShape(shape)
                    .overlay { shape.strokeBorder(.white.opacity(0.55), lineWidth: 0.7) }
                    .shadow(color: .black.opacity(0.22), radius: 9, y: 8)
                    .rotationEffect(pose.angle)
                    .position(pose.center)
                    .zIndex(index == 1 ? 1 : 0)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: Layout.size.width, height: Layout.size.height)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            let next: Int?
            switch phase {
            case .active(let point): next = Layout.target(at: point, current: over)
            case .ended: next = nil
            }
            if next != over { over = next }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.23), value: over)
        .accessibilityHidden(true)
    }
}

struct StillWordmark: View {
    var size: CGFloat = 24
    var body: some View {
        HStack(spacing: 4) {
            if let mark = StillBrand.mark {
                Image(nsImage: mark).resizable().interpolation(.high).frame(width: size * 1.42, height: size * 1.42)
                    .accessibilityHidden(true)
            }
            Text("Still").font(.system(size: size, weight: .heavy)).tracking(-size * 0.045)
        }
    }
}

struct SetupHero: View {
    var body: some View {
        VStack(spacing: 11) {
            StillWordmark(size: 30).foregroundStyle(.black)
            SampleShelf()
        }
        .frame(maxWidth: .infinity).frame(height: 238)
        .background {
            GeometryReader { geo in
                if let sky = StillBrand.sky {
                    Image(nsImage: sky).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
                        .accessibilityHidden(true)
                }
            }
        }.background(Color(red: 0.66, green: 0.84, blue: 1)).clipped()
    }
}

struct StillWorkspaceBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var solid
    var body: some View {
        let dark = scheme == .dark
        ZStack {
            dark ? Color(red: 0.085, green: 0.105, blue: 0.14) : Color(red: 0.96, green: 0.975, blue: 0.992)
            if !solid, let sky = StillBrand.sky {
                GeometryReader { geo in
                    Image(nsImage: sky).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
                        .opacity(dark ? 0.065 : 0.12).accessibilityHidden(true)
                }.clipped()
            }
        }.ignoresSafeArea().allowsHitTesting(false)
    }
}

extension View {
    @ViewBuilder func stillToolSurface(solid: Bool) -> some View {
        if solid { background(Color(nsColor: .controlBackgroundColor), in: Capsule()) }
        else if #available(macOS 26, *) {
            glassEffect(.regular, in: .capsule)
        } else { background(.regularMaterial, in: Capsule()) }
    }
}
