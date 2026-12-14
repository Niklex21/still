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

/// The three sample shots are the same scenes as the interactive web shelf.
/// They are bundled artwork, independent of the user's screenshot library.
struct SampleShelf: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var over: Int?
    var body: some View {
        ZStack {
            ForEach(StillBrand.samples.indices, id: \.self) { index in
                let side = CGFloat(index - 1)
                let raised = over == index
                Image(nsImage: StillBrand.samples[index])
                    .resizable().interpolation(.high).scaledToFill()
                    .frame(width: 144, height: 93)
                    .clipped()
                    .overlay(alignment: .bottomLeading) {
                        HStack(spacing: 4) {
                            Circle().fill(.blue).frame(width: 5, height: 5)
                            Text("9:4\(index + 1) AM").font(.system(size: 9, weight: .semibold)).foregroundStyle(.black)
                        }.padding(.vertical, 3).padding(.horizontal, 6)
                            .background(.white.opacity(0.89), in: Capsule()).padding(6)
                            .padding(.leading, index == 2 ? 25 : 0)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(.white.opacity(0.55), lineWidth: 0.7) }
                    .shadow(color: .black.opacity(0.22), radius: 9, y: 8)
                    .rotationEffect(.degrees(raised ? 0 : side * 8))
                    .offset(x: side * 122, y: (index == 1 ? -5 : 6) - (raised ? 10 : 0))
                    .zIndex(raised ? 3 : index == 1 ? 2 : 1)
                    .onHover { inside in
                        if !reduceMotion { withAnimation(.snappy(duration: 0.24)) {
                            if inside { over = index } else if over == index { over = nil }
                        } }
                    }
            }
        }.frame(width: 410, height: 130).accessibilityHidden(true)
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
