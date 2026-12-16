import SwiftUI
import SnapShelfCore

/// Short, local demonstrations using the same artwork as the welcome screen.
/// No screen access, capture history or network is needed to try the tour.
struct SetupTour: View {
    enum Scene: String, CaseIterable { case capture = "Capture", edit = "Mark up", search = "Search" }
    @ObservedObject var shortcuts: GlobalShortcutManager
    @ObservedObject var usage: UsageStats
    @ObservedObject var setup: SetupSession
    @State var scene: Scene = .capture
    @State private var hasRaycast = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func key(_ action: ShortcutAction) -> String? {
        shortcuts.errors[action] == nil ? shortcuts.bindings[action]?.displayName : nil
    }
    private var shortcut: String? {
        switch scene {
        case .capture: return setup.allowed ? key(.region) : nil
        case .edit: return nil
        case .search: return key(.library)
        }
    }
    private var caption: String {
        switch scene {
        case .capture:
            if !setup.allowed { return "Enable screen access later in Settings → General." }
            return shortcut == nil ? "Choose Capture Area from the Still menu." : "Drag to capture an area."
        case .edit: return "Double-click a screenshot to mark it up."
        case .search:
            return shortcut == nil ? "Choose Search Screenshots from the Still menu." : "Search your saved screenshots from any app."
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            Text(setup.allowed ? "You’re all set" : "A quick tour")
                .font(.system(size: 28, weight: .bold)).tracking(-0.8)
                .accessibilityAddTraits(.isHeader)
            Picker("Quick tips", selection: $scene) {
                ForEach(Scene.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 300).padding(.top, 20)
            TourClip(scene: scene, reduced: reduceMotion, shelf: setup.autoShelf)
                .id(scene).frame(height: 184).clipped().accessibilityHidden(true)
                .padding(.top, 16)
            HStack(spacing: 9) {
                if let shortcut {
                    Text(shortcut).font(.system(size: 13, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                }
                Text(caption).font(.system(size: 14)).multilineTextAlignment(.center)
            }
            .accessibilityElement(children: .combine).frame(minHeight: 38).padding(.top, 12)
            Group {
                switch scene {
                case .capture:
                    Button("Customize the shelf…") { AppDelegate.shared?.showSettings(pane: .shelf) }
                case .edit:
                    Button("Customize quick actions…") { AppDelegate.shared?.showSettings(pane: .controls) }
                case .search:
                    if hasRaycast {
                        Link("Set up Still for Raycast ↗", destination: URL(string: "https://still.nikanov.me/guide/#raycast")!)
                    }
                }
            }.buttonStyle(.link).padding(.top, 3)
            Spacer(minLength: 8)
            if usage.available {
                UsageConsent(usage: usage, compact: true)
            }
        }
        .padding(.horizontal, 44).padding(.top, 44).padding(.bottom, 23)
        .onAppear { hasRaycast = setup.services.hasRaycast() }
    }
}

private struct TourClip: View {
    let scene: SetupTour.Scene
    let reduced: Bool
    let shelf: Bool
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduced)) { time in
            let phase = reduced ? 0.75 : max(0, time.date.timeIntervalSince(start)).truncatingRemainder(dividingBy: 5) / 5
            let progress = min(1, max(0, (phase - 0.06) / 0.42), max(0, (1 - phase) / 0.13))
            let ease = progress * progress * (3 - 2 * progress)
            ZStack {
                if let sky = StillBrand.sky {
                    Image(nsImage: sky).resizable().scaledToFill().frame(width: 416, height: 184).clipped()
                }
                switch scene {
                case .capture:
                    let settling = shelf ? min(1, max(0, (progress - 0.65) / 0.35)) : 0
                    let reveal = settling * settling * (3 - 2 * settling)
                    let draw = min(1, ease / 0.72)
                    if shelf {
                        tile(2, width: 116).offset(x: 128 * reveal).opacity(reveal)
                        tile(1, width: 116).opacity(reveal)
                    }
                    tile(0)
                        .overlay(alignment: .topLeading) {
                            RoundedRectangle(cornerRadius: 9).strokeBorder(.white, lineWidth: 2)
                                .frame(width: 160 * draw, height: 104 * draw)
                                .opacity(draw == 1 ? 0 : 1)
                        }
                        .overlay(alignment: .topLeading) {
                            Image(systemName: draw == 1 ? "cursorarrow" : "scope")
                                .font(.system(size: 22, weight: .bold)).foregroundStyle(.white).shadow(radius: 2)
                                .offset(x: draw * 148 - 9, y: draw * 97 - 10)
                        }
                        .scaleEffect(1 - 0.275 * reveal)
                        .offset(x: -128 * reveal)
                case .edit:
                    tile(0)
                        .overlay {
                            Ellipse().trim(from: 0, to: ease).stroke(StillBrand.ink, style: .init(lineWidth: 3.5, lineCap: .round))
                                .frame(width: 91, height: 58).rotationEffect(.degrees(-14)).offset(x: 22, y: -19)
                        }
                case .search:
                    VStack(spacing: 8) {
                        HStack {
                            Image(systemName: "magnifyingglass")
                            Text(String("red flowers".prefix(Int(ease * 11)))).fontWeight(.medium)
                            Spacer()
                        }.padding(.horizontal, 12).frame(width: 248,height: 30).background(.regularMaterial, in: Capsule())
                        let match = min(1, max(0, (ease - 0.68) / 0.32))
                        ZStack {
                            tile(2, width: 88).offset(x: 95).opacity(1 - match)
                            tile(1, width: 88).opacity(1 - match)
                            tile(0, width: 88).offset(x: -95 * (1 - match))
                        }
                    }
                }
            }.frame(width: 416, height: 184)
                .clipShape(RoundedRectangle(cornerRadius: 16))
        }
    }
    @ViewBuilder private func tile(_ index: Int, width: CGFloat = 160) -> some View {
        if StillBrand.samples.indices.contains(index) {
            Image(nsImage: StillBrand.samples[index]).resizable().scaledToFill()
                .frame(width: width, height: width * 0.65).clipShape(RoundedRectangle(cornerRadius: 9))
                .shadow(color: .black.opacity(0.18), radius: 5, y: 4)
        }
    }
}
