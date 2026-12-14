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
        LibrarySection(id: "edited", title: "Edited", symbol: "pencil.tip")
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
    @State private var selected: Set<UUID> = []
    @State private var showFilters = false
    @State private var showProjects = false
    @State private var projects: [Walkthrough] = []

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
        let results = store.filtered
        HStack(spacing: 0) {
            if store.sidebarVisible { sidebar; Divider() }
            VStack(spacing: 0) {
                ErrorBanner(store: store)
                controls(results)
                if results.isEmpty {
                    emptyState.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    gallery(results)
                }
                footer(results.count)
            }
            .background(Color(nsColor: .textBackgroundColor).opacity(0.65))
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { importDrop($0, store: store) }
        .onChange(of: store.filter) { _, _ in endSelection() }
        .onChange(of: store.query) { _, _ in endSelection() }
        .onChange(of: store.historyFilters) { _, _ in endSelection() }
    }

    private var sidebar: some View {
        let history = store.history
        let counts = ["all": history.count, "shelf": store.shelf.count,
                      "favorites": history.filter(\.favorite).count, "pinned": history.filter(\.isPinned).count,
                      "edited": history.filter { $0.editDocument != nil }.count]
        return VStack(alignment: .leading, spacing: 0) {
            StillWordmark(size: 25).padding(.leading, 6).padding(.bottom, 14)
            Button { AppDelegate.shared?.capture(.region) } label: {
                Label("Capture Area", systemImage: "viewfinder")
                    .font(.system(size: 14, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 25)
            }.buttonStyle(.borderedProminent).controlSize(.large).padding(.horizontal, 3)
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    sidebarLabel("Library")
                    ForEach(LibrarySection.all) { section in
                        NavigationRow(title: section.title, symbol: section.symbol, count: counts[section.id],
                                      selected: section.id == store.filter && (section.id != "all" || store.historyFilters.application.isEmpty)) {
                            navigate(to: section.id)
                        }
                    }
                    NavigationRow(title: "Walkthroughs", symbol: "list.number") {
                        projects = savedProjects
                        showProjects.toggle()
                    }
                    .popover(isPresented: $showProjects, arrowEdge: .trailing) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Walkthroughs").font(.headline)
                            if projects.isEmpty {
                                Text("Choose Select and pick screenshots to create your first walkthrough.")
                                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            } else {
                                ScrollView {
                                    LazyVStack(alignment: .leading, spacing: 4) {
                                        ForEach(projects, id: \.id) { project in
                                            NavigationRow(title: project.title, symbol: "doc") {
                                                showProjects = false
                                                WalkthroughController.show(items: [], store: store, project: project)
                                            }
                                        }
                                    }
                                }.frame(height: min(280, CGFloat(projects.count * 38)))
                            }
                        }.frame(width: 230, alignment: .leading).padding(18)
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
            Divider().padding(.bottom, 6)
            NavigationRow(title: "Quick Start", symbol: "sparkles") { AppDelegate.shared?.showGuide() }
        }
        .padding(.horizontal, 12).padding(.top, 18).padding(.bottom, 8).frame(width: 208)
        .background(.bar)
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
        store.filter = section
        store.historyFilters.application = application
        endSelection()
    }
    private func endSelection() {
        selecting = false
        selected.removeAll()
    }
    private func gallery(_ results: [Capture]) -> some View {
        let gap: CGFloat = smallThumbnails ? 12 : 18
        let columns = [GridItem(.adaptive(minimum: smallThumbnails ? 145 : 197), spacing: gap)]
        return ScrollView {
            LazyVGrid(columns: columns, alignment: .leading, spacing: gap) {
                ForEach(LibraryDay.group(results, searching: hasQuery)) { day in
                    Section {
                        ForEach(day.items) { item in
                            CaptureCard(store: store, item: item, compact: smallThumbnails, selecting: selecting)
                                .allowsHitTesting(!selecting)
                                .overlay { if selecting { selectionToggle(item) } }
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
        }.id(store.filter + store.historyFilters.application + store.query)
    }

    private func footer(_ count: Int) -> some View {
        HStack(spacing: 8) {
            Text("\(count) \(count == 1 ? "screenshot" : "screenshots")").monospacedDigit()
            if !store.indexing.isEmpty || store.visualIndexingID != nil {
                ProgressView().controlSize(.mini)
                Text(store.visualIndexingID != nil ? "Analyzing images" : "Indexing text")
            } else if hasQuery && !store.waitingForSearch && store.semanticSearchEnabled && !store.semanticAvailable {
                Text("· Exact matches only").help("The system language model is unavailable.")
            }
            Spacer()
            Button { AppDelegate.shared?.showShelf() } label: { Label("Show Shelf", systemImage: "tray") }
                .buttonStyle(.plain).help("Show the floating shelf")
        }
        .font(.system(size: 12)).foregroundStyle(.secondary)
        .padding(.horizontal, 24).frame(height: 37).overlay(alignment: .top) { Divider() }
    }

    private func controls(_ results: [Capture]) -> some View {
        let choices = selecting ? results.filter { selected.contains($0.id) } : []
        let valid = !choices.isEmpty && choices.count <= 50 && !choices.contains(where: \.isPrivate)
        return HStack(spacing: 14) {
            Text(selecting ? "\(choices.count) selected" : title)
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
                Button { showFilters.toggle() } label: {
                    Label("Filters", systemImage: store.historyFilters.active ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        .foregroundStyle(store.historyFilters.active ? accent : Color.primary)
                }.help("Filter screenshots and choose search settings")
                    .popover(isPresented: $showFilters) { HistoryFilterView(store: store).frame(width: 320).padding(18) }
                if store.historyFilters.active {
                    Button { store.historyFilters = HistoryFilters() } label: { Image(systemName: "xmark.circle.fill") }
                        .help("Clear filters").accessibilityLabel("Clear filters")
                }
            }
            Button(selecting ? "Done" : "Select") {
                if selecting { endSelection() }
                else { AppDelegate.shared?.clearHoverTarget(); selecting = true }
            }.buttonStyle(.bordered).disabled(!selecting && results.isEmpty)
        }
        .buttonStyle(.borderless).padding(.horizontal, 24).frame(height: 64)
    }

    @ViewBuilder private var emptyState: some View {
        if hasQuery && store.waitingForSearch {
            ProgressView("Searching…").controlSize(.small)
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
            ContentUnavailableView("No favorites yet", systemImage: "star", description: Text("Click the star beside a screenshot to keep it here."))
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
                    Text("Your captures are saved and searchable on this Mac.").foregroundStyle(.secondary)
                }
                Button("Capture Area") { AppDelegate.shared?.capture(.region) }
                    .controlSize(.large).buttonStyle(.borderedProminent)
            }.padding(20)
        }
    }

    private func selectionToggle(_ item: Capture) -> some View {
        let checked = selected.contains(item.id)
        return Button {
            if checked { selected.remove(item.id) } else { selected.insert(item.id) }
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
