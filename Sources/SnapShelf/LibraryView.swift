import SwiftUI
import SnapShelfCore

struct LibrarySection: Identifiable {
    let id: String
    let title: String
    let symbol: String
    static let all = [
        LibrarySection(id: "all", title: "All Screenshots", symbol: "photo.on.rectangle"),
        LibrarySection(id: "shelf", title: "Queue", symbol: "tray"),
        LibrarySection(id: "favorites", title: "Favorites", symbol: "star"),
        LibrarySection(id: "pinned", title: "Pinned", symbol: "pin"),
        LibrarySection(id: "edited", title: "Edited", symbol: "pencil.tip"),
        LibrarySection(id: "walkthroughs", title: "Walkthroughs", symbol: "list.number")
    ]
}

struct LibraryDay: Identifiable {
    let id: Date
    let items: [Capture]
    var title: String {
        if Calendar.current.isDateInToday(id) { return "Today" }
        if Calendar.current.isDateInYesterday(id) { return "Yesterday" }
        return id.formatted(date: .abbreviated, time: .omitted)
    }
    static func group(_ items: [Capture], searching: Bool) -> [LibraryDay] {
        // Search is ranked by relevance. Regrouping those results would
        // bury the strongest older matches behind newer screenshots.
        if searching { return [.init(id: .distantPast, items: items)] }
        let calendar = Calendar.current
        let days = Dictionary(grouping: items) { calendar.startOfDay(for: $0.createdAt) }
        return days.keys.sorted(by: >).map { LibraryDay(id: $0, items: days[$0]!) }
    }
}

struct LibraryView: View {
    @ObservedObject var store: CaptureStore
    @AppStorage("library.smallThumbnails") private var smallThumbnails = false
    @State private var selecting = false
    @State private var beginWalkthrough = false
    private struct Scope: Equatable {
        var section: String
        var query: String
        var filters: HistoryFilters
    }
    @State private var selection = LibrarySelection()
    @State private var frames: [UUID: CGRect] = [:]
    @State private var box: CGRect?
    @State private var originalSelection: Set<UUID> = []
    @State private var projects: [Walkthrough] = []

    private let footerHeight: CGFloat = 48
    private var browsingProjects: Bool { store.filter == "walkthroughs" }
    private var hasQuery: Bool { !store.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var title: String {
        if hasQuery { return "Search results" }
        if store.filter == "all", !store.historyFilters.application.isEmpty { return store.historyFilters.application }
        return LibrarySection.all.first { $0.id == store.filter }?.title ?? "All Screenshots"
    }
    private var sources: [String] {
        var seen = Set<String>()
        var names = [String]()
        for item in store.history {
            if let app = item.metadata?.application, !app.isEmpty, seen.insert(app).inserted {
                names.append(app)
                if names.count == 5 { break }
            }
        }
        return names
    }

    var body: some View {
        let results = browsingProjects ? [] : store.filtered
        HStack(spacing: 0) {
            if store.sidebarVisible { sidebar; Divider() }
            VStack(spacing: 0) {
                ErrorBanner(store: store)
                if browsingProjects {
                    walkthroughs
                } else {
                    controls(results)
                    if results.isEmpty { emptyState.frame(maxWidth: .infinity, maxHeight: .infinity) }
                    else { gallery(results) }
                    footer(results.count)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(StillWorkspaceBackground())
        .onAppear { if browsingProjects { projects = savedProjects } }
        .onReceive(NotificationCenter.default.publisher(for: .stillWalkthroughSaved)) { _ in
            if browsingProjects { projects = savedProjects }
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { importDrop($0, store: store) }
        // Treat changes to the section, query and filters as one navigation.
        // Creating a guide clears all three and must leave the picker open.
        .onChange(of: Scope(section: store.filter, query: store.query, filters: store.historyFilters)) { old, new in
            endSelection()
            if beginWalkthrough && new.section == "all" { selecting = true }
            beginWalkthrough = false
            if old.section != new.section {
                AppDelegate.shared?.librarySearchField?.placeholderString = browsingProjects ? "Search walkthroughs" : "Search screenshots"
                if browsingProjects { projects = savedProjects }
            }
        }
    }

    private var sidebar: some View {
        let history = store.history
        let counts = ["all": history.count, "shelf": store.shelf.count,
                      "favorites": history.filter(\.favorite).count, "pinned": history.filter(\.isPinned).count,
                      "edited": history.filter { $0.editDocument != nil }.count]
        return VStack(alignment: .leading, spacing: 0) {
            StillWordmark(size: 25).padding(.leading, 6).padding(.bottom, 14)
            LibraryCaptureButton().padding(.horizontal, 2)
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    sidebarLabel("Library")
                    ForEach(LibrarySection.all) { section in
                        NavigationRow(title: section.title, symbol: section.symbol, count: counts[section.id],
                                      selected: section.id == store.filter && (section.id != "all" || store.historyFilters.application.isEmpty)) {
                            navigate(to: section.id)
                        }
                    }
                    if !sources.isEmpty {
                        sidebarLabel("Recent apps")
                        ForEach(sources, id: \.self) { name in
                            NavigationRow(title: name, symbol: "macwindow", selected: store.filter == "all" && store.historyFilters.application == name,
                                          appID: history.first { $0.metadata?.application == name }?.metadata?.bundleIdentifier) {
                                navigate(to: "all", application: name)
                            }.help("Screenshots from \(name)")
                        }
                    }
                }.padding(.bottom, 10)
            }.scrollIndicators(.never)
            NavigationRow(title: "Settings", symbol: "gearshape") { AppDelegate.shared?.showSettings() }
                .help("Settings (⌘,)")
                .frame(height: footerHeight)
                .overlay(alignment: .top) { Divider().padding(.horizontal, -12) }
        }
        .padding(.horizontal, 12).padding(.top, 18).frame(width: 208)
        .background(Color.accentColor.opacity(0.052))
        .onMoveCommand { direction in
            let ids = LibrarySection.all.map(\.id)
            guard let index = ids.firstIndex(of: store.filter) else { return }
            if direction == .up { navigate(to: ids[max(0, index - 1)]) }
            if direction == .down { navigate(to: ids[min(ids.count - 1, index + 1)]) }
        }
    }
    private func sidebarLabel(_ text: String) -> some View {
        Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            .padding(.leading, 9).padding(.top, 18).padding(.bottom, 5)
    }
    private func navigate(to section: String, application: String = "") {
        if browsingProjects || section == "walkthroughs" {
            store.query = ""
            AppDelegate.shared?.librarySearchField?.stringValue = ""
        }
        store.filter = section
        store.historyFilters.application = application
        endSelection()
    }
    private func endSelection() {
        selecting = false
        selection = LibrarySelection()
        box = nil
    }
    private func gallery(_ results: [Capture]) -> some View {
        let gap: CGFloat = smallThumbnails ? 12 : 18
        let columns = [GridItem(.adaptive(minimum: smallThumbnails ? 145 : 197), spacing: gap)]
        return ScrollView {
            LazyVGrid(columns: columns, alignment: .leading, spacing: gap) {
                ForEach(LibraryDay.group(results, searching: hasQuery)) { day in
                    Section {
                        ForEach(day.items) { item in
                            CaptureCard(store: store, item: item, compact: smallThumbnails, selecting: selecting,
                                        select: { select(item.id, flags: $0, results: results) })
                                .allowsHitTesting(!selecting)
                                .overlay { if selecting { selectionToggle(item, results) } }
                                .background {
                                    GeometryReader { geo in
                                        Color.clear.preference(key: LibraryCardFrames.self, value: [item.id: geo.frame(in: .named("gallery"))])
                                    }
                                }
                        }
                    } header: {
                        if !hasQuery {
                            Text(day.title).font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
                                .padding(.top, 5).padding(.bottom, -6)
                        }
                    }
                }
            }.padding(.horizontal, 24).padding(.bottom, 24).padding(.top, 4)
        }
        .coordinateSpace(name: "gallery")
        .onPreferenceChange(LibraryCardFrames.self) { frames = $0 }
        .overlay(alignment: .topLeading) {
            if let box {
                Rectangle().fill(Color.accentColor.opacity(0.12)).border(Color.accentColor.opacity(0.7))
                    .frame(width: box.width, height: box.height).offset(x: box.minX, y: box.minY)
                    .allowsHitTesting(false)
            }
        }
        .clipped()
        .simultaneousGesture(DragGesture(minimumDistance: 5, coordinateSpace: .named("gallery"))
            .onChanged { value in
                if box == nil {
                    guard !frames.values.contains(where: { $0.contains(value.startLocation) }) else { return }
                    originalSelection = NSEvent.modifierFlags.contains(.command) ? selection.ids : []
                    AppDelegate.shared?.clearHoverTarget()
                }
                let rect = CGRect(origin: value.startLocation, size: value.translation).standardized
                box = rect
                selection.ids = originalSelection.union(LibrarySelection.boxed(rect, frames: frames))
                selecting = !selection.ids.isEmpty
            }
            .onEnded { _ in
                if box != nil { selection.anchor = results.first(where: { selection.ids.contains($0.id) })?.id }
                box = nil
            })
        .id(store.filter + store.historyFilters.application + store.query)
    }

    private func footer(_ count: Int, noun: String = "screenshot") -> some View {
        HStack(spacing: 8) {
            Text("\(count) \(noun)\(count == 1 ? "" : "s")").monospacedDigit()
            if !store.indexing.isEmpty || store.visualIndexingID != nil {
                ProgressView().controlSize(.mini)
                Text(store.visualIndexingID != nil ? "Analyzing images" : "Indexing text")
            } else if hasQuery && store.indexingRelated {
                Text("Indexing related screenshots…")
            } else if hasQuery && !store.waitingForSearch && store.semanticSearchEnabled && !store.semanticAvailable {
                Text("· Exact matches only").help("The system language model is unavailable.")
            }
            Spacer()
            if let interaction = AppDelegate.shared?.shelfInteraction { LibraryShelfToggle(interaction: interaction) }
            else { Label("Show Shelf", systemImage: "tray") }
        }
        .font(.system(size: 12)).foregroundStyle(.secondary)
        .padding(.horizontal, 24).frame(height: footerHeight).overlay(alignment: .top) { Divider() }
    }

    private func controls(_ results: [Capture]) -> some View {
        let choices = selecting ? results.filter { selection.ids.contains($0.id) } : []
        let valid = !choices.isEmpty && choices.count <= 50 && !choices.contains(where: \.isPrivate)
        return HStack(spacing: 14) {
            Text(selecting ? (choices.isEmpty ? "Choose screenshots" : "\(choices.count) selected") : title)
                .font(.system(size: selecting ? 19 : 25, weight: .bold)).tracking(-0.7)
                .lineLimit(1).minimumScaleFactor(0.75).accessibilityAddTraits(.isHeader)
            if store.searching && !results.isEmpty { ProgressView().controlSize(.mini) }
            Spacer(minLength: 4)
            if selecting {
                if choices.count == 2 && valid {
                    Button("Compare") { WalkthroughController.show(items: choices, store: store, compare: true) }
                }
                Button("New Walkthrough…") { WalkthroughController.show(items: choices, store: store) }
                    .disabled(!valid).help("Choose up to 50 saved screenshots.")
            } else {
                Picker("Thumbnail size", selection: $smallThumbnails) {
                    Image(systemName: "square.grid.2x2").tag(false).accessibilityLabel("Large thumbnails")
                    Image(systemName: "square.grid.3x3").tag(true).accessibilityLabel("Small thumbnails")
                }.pickerStyle(.segmented).labelsHidden().frame(width: 74).help("Thumbnail size")
                if store.historyFilters.active {
                    Button { store.historyFilters = HistoryFilters() } label: { Image(systemName: "xmark.circle.fill") }
                        .help("Clear filters").accessibilityLabel("Clear filters")
                }
            }
            if selecting {
                Button("Done", action: endSelection).buttonStyle(.bordered).keyboardShortcut(.cancelAction)
            }
        }
        .buttonStyle(.borderless).padding(.horizontal, 24).frame(height: 64)
    }

    @ViewBuilder private var emptyState: some View {
        if hasQuery && store.waitingForSearch {
            ProgressView("Searching…").controlSize(.small)
        } else if hasQuery && store.indexingRelated {
            ContentUnavailableView("No text matches", systemImage: "magnifyingglass",
                                   description: Text("Related screenshots will appear as Still indexes them."))
        } else if hasQuery || store.historyFilters.active {
            ContentUnavailableView {
                Label("No matching screenshots", systemImage: "magnifyingglass")
            } description: {
                Text("Try another word or broaden your filters.")
            } actions: {
                if hasQuery {
                    Button("Clear Search") {
                        store.query = ""
                        AppDelegate.shared?.librarySearchField?.stringValue = ""
                    }
                }
                if store.historyFilters.active { Button("Reset Filters") { store.historyFilters = HistoryFilters() } }
            }
        } else if store.filter == "favorites" {
            ContentUnavailableView("No favorites yet", systemImage: "star", description: Text("Star a screenshot to keep it here and protect it from automatic cleanup."))
        } else if store.filter == "pinned" {
            ContentUnavailableView("No pinned shots", systemImage: "pin", description: Text("Pin a screenshot to keep it above other windows."))
        } else if store.filter == "edited" {
            ContentUnavailableView("No edits yet", systemImage: "pencil.tip", description: Text("Double-click a screenshot to add markup."))
        } else if store.filter == "shelf" {
            ContentUnavailableView("Your queue is empty", systemImage: "tray", description: Text("New screenshots stay here until you use or dismiss them."))
        } else {
            VStack(spacing: 16) {
                WelcomeLandscape()
                    .frame(maxWidth: 408)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                VStack(spacing: 5) {
                    Text("Take your first screenshot").font(.title2.bold())
                    Text("Your Library keeps your screenshots searchable on this Mac.").foregroundStyle(.secondary)
                }
                Button("Capture Area") { AppDelegate.shared?.capture(.region) }
                    .controlSize(.large).buttonStyle(.borderedProminent)
            }.padding(20)
        }
    }

    private func select(_ id: UUID, flags: NSEvent.ModifierFlags, results: [Capture]) {
        AppDelegate.shared?.clearHoverTarget()
        selection.click(id, ordered: results.map(\.id), flags: flags)
        selecting = !selection.ids.isEmpty
    }
    private func selectionToggle(_ item: Capture, _ results: [Capture]) -> some View {
        let checked = selection.ids.contains(item.id)
        return Button {
            select(item.id, flags: NSEvent.modifierFlags, results: results)
        } label: {
            RoundedRectangle(cornerRadius: 12)
                .fill(checked ? accent.opacity(0.12) : Color.clear)
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(checked ? accent : .clear, lineWidth: 2))
                .overlay(alignment: .topLeading) {
                    Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                        .symbolRenderingMode(.palette).foregroundStyle(checked ? accent : .secondary, .white)
                        .font(.title2).background(.regularMaterial, in: Circle()).padding(8)
                }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.isPrivate ? "Private capture" : item.title)
        .accessibilityValue(checked ? "Selected" : "Not selected")
    }

    private func newWalkthrough() {
        beginWalkthrough = true
        navigate(to: "all")
        store.historyFilters = HistoryFilters()
    }

    private var walkthroughs: some View {
        let matches = projects.filter { !hasQuery || $0.title.localizedCaseInsensitiveContains(store.query) }
        return VStack(spacing: 0) {
            HStack {
                Text("Walkthroughs").font(.system(size: 25, weight: .bold)).tracking(-0.7)
                Spacer()
                if !matches.isEmpty && !store.history.isEmpty { Button("New Walkthrough…", action: newWalkthrough) }
            }.frame(height: 64).padding(.horizontal, 24)
            if matches.isEmpty {
                ContentUnavailableView {
                    Label(hasQuery ? "No matching walkthroughs" : "No walkthroughs yet", systemImage: "list.number")
                } description: {
                    Text(hasQuery ? "Try a different title." : "Turn a few screenshots into a step-by-step guide.")
                } actions: {
                    if !hasQuery {
                        if store.history.isEmpty {
                            Button("Capture Area") { AppDelegate.shared?.capture(.region) }
                        } else { Button("Choose Screenshots…", action: newWalkthrough) }
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(matches) { project in
                            Button {
                                WalkthroughController.show(items: [], store: store, project: project)
                            } label: {
                                HStack(spacing: 14) {
                                    if let first = store.history.first(where: { $0.id == project.steps.first?.id }) {
                                        SearchThumbnail(item: first, store: store)
                                            .frame(width: 90, height: 58).clipShape(RoundedRectangle(cornerRadius: 7))
                                    } else { Image(systemName: "list.number").frame(width: 90, height: 58) }
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(project.title).font(.headline).lineLimit(1)
                                        Text("\(project.steps.count) \(project.steps.count == 1 ? "step" : "steps")").foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                                }.padding(10).background(.background, in: RoundedRectangle(cornerRadius: 12))
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal,24)
                }
            }
            footer(matches.count, noun: "walkthrough")
        }
    }

    var savedProjects: [Walkthrough] {
        let folder = store.disk.root.appendingPathComponent("Walkthroughs")
        return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }.compactMap { url in
            guard let data = try? Data(contentsOf: url), let project = try? JSONDecoder().decode(Walkthrough.self, from: data), project.version == 1 else { return nil }; return project
        }.sorted { $0.title < $1.title }
    }
}

struct HistoryFilterView: View {
    @ObservedObject var store: CaptureStore
    var body: some View {
        Form {
            Picker("Application", selection: $store.historyFilters.application) {
                Text("Any").tag("")
                ForEach(Array(Set(store.captures.compactMap { $0.metadata?.application })).sorted(), id: \.self) { Text($0).tag($0) }
            }
            Picker("Capture type", selection: $store.historyFilters.kind) {
                Text("Any").tag("")
                ForEach(Array(Set(store.captures.compactMap { $0.metadata?.kind })).sorted(), id: \.self) { Text($0).tag($0) }
            }
            Picker("Captured", selection: $store.historyFilters.days) { Text("Any time").tag(0); Text("Last 24 hours").tag(1); Text("Last 7 days").tag(7); Text("Last 30 days").tag(30) }
            TextField("Tag", text: $store.historyFilters.tag)
            Toggle("Contains text", isOn: $store.historyFilters.hasText)
            Divider()
            Toggle("Smart Search", isOn: $store.semanticSearchEnabled)
                .help("Use on-device sentence similarity alongside exact matches")
            Button("Reset Filters") { store.historyFilters = HistoryFilters() }.disabled(!store.historyFilters.active)
        }
    }
}
