import AppKit
import Combine
import SwiftUI
import SnapShelfCore

final class QuickSearchModel: ObservableObject {
    let store: CaptureStore
    @Published var query = "" { didSet { if query != oldValue { refresh() } } }
    @Published private(set) var results: [Capture] = []
    @Published private(set) var searching = false
    @Published private(set) var indexingRelated = false
    @Published var selection: UUID?
    @Published var error: String?
    private var pending: Task<Void, Never>?
    private var changes: AnyCancellable?
    private var resolved = ""
    var current: Capture? { results.first { $0.id == selection } }
    var actionable: Capture? {
        guard resolved == query, let current,
              let fresh = store.captures.first(where: { $0.id == current.id }),
              !fresh.isPrivate, fresh.revision == current.revision else { return nil }
        return fresh
    }

    init(store: CaptureStore) {
        self.store = store
        refresh()
        changes = Publishers.CombineLatest(store.$captures, store.$semanticSearchEnabled)
            .dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.refresh(keepSelection: true) }
    }
    deinit { pending?.cancel() }
    func stop() { pending?.cancel(); changes?.cancel() }

    func refresh(keepSelection: Bool = false) {
        pending?.cancel()
        error = nil
        let items = store.history, text = query
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            resolved = text
            apply(items, previous: keepSelection ? selection : nil)
            indexingRelated = false
            searching = false
            return
        }
        searching = true
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        pending = store.search(items: items, text: text) { [weak self] ids, state in
            guard let self, self.query == text else { return }
            let previous = keepSelection || self.resolved == text ? self.selection : nil
            self.resolved = text
            self.apply(ids.compactMap { byID[$0] }, previous: previous)
            self.indexingRelated = state?.indexing == true
            self.searching = state == nil
        }
    }
    private func apply(_ items: [Capture], previous: UUID?) {
        results = items
        selection = items.contains { $0.id == previous } ? previous : items.first?.id
    }
    func step(_ delta: Int) {
        guard !results.isEmpty, resolved == query else { return }
        let i = results.firstIndex { $0.id == selection } ?? 0
        selection = results[min(max(i + delta, 0), results.count - 1)].id
    }
}

enum SearchAction { case edit, copyImage, copyText, copyDescription }

final class QuickSearchPanel: NSPanel {
    static let size = CGSize(width: 724, height: 486)
    let model: QuickSearchModel
    private var dragging = false
    private var closing = false
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(store: CaptureStore) {
        model = QuickSearchModel(store: store)
        super.init(contentRect: CGRect(origin: .zero, size: Self.size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Search Screenshots"
        isReleasedWhenClosed = false
        isOpaque = false; backgroundColor = .clear
        level = .floating; hasShadow = true; hidesOnDeactivate = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        animationBehavior = .utilityWindow
        isMovableByWindowBackground = true
        let view = QuickSearchView(model: model, perform: { [weak self] in self?.performSelection($0) },
                                   drag: { [weak self] active, success in
            guard let self else { return }
            self.dragging = active
            if success || (!active && !self.isKeyWindow) { self.dismiss() }
        })
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        contentView = host
    }
    func present() {
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            let r = screen.visibleFrame
            let size = CGSize(width: min(Self.size.width, r.width - 20), height: min(Self.size.height, r.height - 20))
            setFrame(CGRect(x: r.midX - size.width/2, y: r.minY + (r.height - size.height) * 0.62,
                            width: size.width, height: size.height), display: true)
        }
        makeKeyAndOrderFront(nil)
    }
    override func resignKey() {
        super.resignKey()
        if !dragging && !closing && isVisible { dismiss() }
    }
    func performSelection(_ action: SearchAction) {
        guard let item = model.actionable else { return }
        switch action {
        case .edit: dismiss(); AppDelegate.shared?.edit(item)
        case .copyImage:
            if model.store.copy(item) { dismiss() }
            else { model.error = "Couldn’t copy this screenshot." }
        case .copyDescription:
            guard let description = item.currentDescription else { return }
            let board = model.store.pasteboard
            board.clearContents()
            if board.setString(description, forType: .string) { dismiss() }
            else { model.error = "Couldn’t copy the image description." }
        case .copyText:
            guard item.hasRecognizedText else { model.error = "No text detected"; return }
            if model.store.copyText(item) { dismiss() }
            else { model.error = "Couldn’t copy the text." }
        }
    }
    func dismiss() {
        guard !closing else { return }
        closing = true
        model.stop()
        orderOut(nil)
        if AppDelegate.shared?.quickSearch === self { AppDelegate.shared?.quickSearch = nil }
    }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, (firstResponder as? NSTextView)?.hasMarkedText() != true {
            switch event.keyCode {
            case 53: dismiss(); return
            case 125: model.step(1); return
            case 126: model.step(-1); return
            case 36, 76: performSelection(.copyImage); return
            case 8 where event.modifierFlags.intersection([.command, .shift, .control, .option]) == [.command, .shift]:
                performSelection(.copyText); return
            case 14 where event.modifierFlags.intersection([.command, .shift, .control, .option]) == .command:
                performSelection(.edit); return
            default: break
            }
        }
        super.sendEvent(event)
    }
}

struct QuickSearchView: View {
    @ObservedObject var model: QuickSearchModel
    var perform: (SearchAction) -> Void = { _ in }
    var drag: (Bool, Bool) -> Void = { _, _ in }
    @FocusState private var typing: Bool
    private var status: String {
        if let error = model.error { return error }
        if model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Recent screenshots" }
        if model.searching && model.results.isEmpty { return "Searching…" }
        if model.indexingRelated { return "Indexing related screenshots…" }
        return model.results.count == 1 ? "1 result" : "\(model.results.count) results"
    }
    @Environment(\.accessibilityReduceTransparency) private var solid

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search screenshots by text, app or subject", text: $model.query)
                    .textFieldStyle(.plain).focused($typing)
                if !model.query.isEmpty {
                    Button { model.query = ""; typing = true } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Clear search")
                }
            }.font(.system(size: 19)).padding(.horizontal, 20).frame(height: 59)
            Divider()
            if model.results.isEmpty {
                if model.searching { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
                else if model.indexingRelated {
                    ContentUnavailableView("No text matches", systemImage: "magnifyingglass",
                                           description: Text("Related screenshots will appear as Still indexes them."))
                } else {
                    ContentUnavailableView(model.query.isEmpty ? "No screenshots yet" : "No matches",
                                           systemImage: "photo.on.rectangle",
                                           description: Text(model.query.isEmpty ? "Your saved screenshots will appear here." : "Try another word or app name."))
                }
            } else {
                HStack(spacing: 0) {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 3) {
                                ForEach(model.results) { item in
                                    Button {
                                        model.selection = item.id
                                        typing = true
                                    } label: {
                                        HStack(spacing: 10) {
                                            SearchThumbnail(item: item, store: model.store)
                                                .frame(width: 53, height: 38).clipShape(RoundedRectangle(cornerRadius: 5))
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(item.metadata?.application ?? item.title).fontWeight(.medium).lineLimit(1)
                                                SearchSnippet(item: item, query: model.query)
                                                    .font(.callout).lineLimit(1)
                                                Text(item.createdAt.formatted(date: .abbreviated, time: .shortened))
                                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                            }
                                            Spacer(minLength: 0)
                                        }.padding(7).background(item.id == model.selection ? Color.accentColor.opacity(0.18) : .clear,
                                                               in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
                                    }.buttonStyle(.plain).id(item.id)
                                }
                            }.padding(8)
                        }
                        .onChange(of: model.selection) { _, id in if let id { proxy.scrollTo(id) } }
                    }.frame(width: 287)
                    Divider()
                    if let item = model.current {
                        VStack(alignment: .leading, spacing: 0) {
                            SearchThumbnail(item: item, store: model.store, drag: drag, doubleClick: { perform(.copyImage) })
                                .padding(15)
                            SearchDetail(item: item, query: model.query, perform: perform)
                        }.id(item.id)
                    } else { Spacer() }
                }
            }
            Divider()
            HStack(spacing: 17) {
                Text(status).foregroundStyle(.secondary)
                Spacer()
                if model.current != nil {
                    Button("Edit  ⌘E") { perform(.edit) }
                    if model.current?.hasRecognizedText == true {
                        Button("Copy Text  ⇧⌘C") { perform(.copyText) }
                    }
                    Button("Copy Image  ↩") { perform(.copyImage) }.fontWeight(.semibold)
                }
            }.font(.callout).buttonStyle(.plain).frame(height: 40).padding(.horizontal, 18)
        }
        .background { if solid { Color(nsColor: .windowBackgroundColor) } else { Rectangle().fill(.regularMaterial) } }
        .background(StillWorkspaceBackground().opacity(0.75))
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.primary.opacity(0.11)))
        .onAppear { typing = true }
    }
}

struct SearchThumbnail: View {
    let item: Capture
    let store: CaptureStore
    var drag: ((Bool, Bool) -> Void)?
    var doubleClick: () -> Void = {}
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Color.clear
            if let image {
                if let drag {
                    ScreenshotDragView(image: image, url: store.disk.url(item), onClick: { if $0 == 2 { doubleClick() } },
                                       onBegin: {
                                           store.beginShelfDrag(item.id)
                                           drag(true, false)
                                       }, onEnd: { success in
                                           store.finishShelfDrag(item.id, succeeded: success)
                                           drag(false, success)
                                       })
                } else {
                    Image(nsImage: image).resizable().scaledToFit().accessibilityHidden(true)
                }
            }
        }.task(id: "\(item.id)-\(item.revision)") {
            image = nil
            let result = await store.loadShelfThumbnail(item)
            if !Task.isCancelled { image = result }
        }
    }
}


extension Capture {
    var currentDescription: String? {
        guard !isPrivate, hasVisualIndex, let description = visualIndex?.summary, !description.isEmpty else { return nil }
        return description
    }
    var hasRecognizedText: Bool { !isPrivate && text.contains { !$0.isWhitespace } }
}

struct SearchSnippet: View {
    let item: Capture
    let query: String
    var body: some View {
        let terms = SearchTerms(query)
        if let line = terms.excerpt(for: item) {
            Text(Self.highlight(line, terms: terms))
                .foregroundStyle(.secondary).lineLimit(1)
        }
    }

    static func highlight(_ line: String, terms: SearchTerms) -> AttributedString {
        var result = AttributedString(line)
        for match in terms.matches(in: line) {
            if let range = Range(match, in: line), let target = Range(range, in: result) {
                result[target].backgroundColor = Color.yellow.opacity(0.45)
                result[target].foregroundColor = Color.primary
            }
        }
        return result
    }
}

private struct SearchDetail: View {
    let item: Capture
    let query: String
    var perform: (SearchAction) -> Void
    var body: some View {
        let recognized = item.hasRecognizedText
        let description = item.currentDescription
        if recognized || description != nil {
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                if let description {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            Image(systemName: "sparkles").foregroundStyle(.blue)
                            Text("AI description")
                            Spacer()
                            Button { perform(.copyDescription) } label: {
                                Image(systemName: "doc.on.doc").frame(width: 22, height: 18).contentShape(Rectangle())
                            }.buttonStyle(.plain).help("Copy AI description").accessibilityLabel("Copy AI description")
                        }.font(.callout.weight(.medium)).foregroundStyle(.secondary)
                        SearchTextView(text: description, query: query, label: "AI description")
                            .frame(height: description.count > 110 ? 50 : 34)
                    }
                }
                if recognized {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Recognized text").font(.callout.weight(.medium)).foregroundStyle(.secondary)
                        SearchTextView(text: item.text, query: query, label: "Recognized text")
                            .frame(height: 82)
                    }
                }
            }.padding(.horizontal, 18).padding(.vertical, 12)
        }
    }
}

/// NSTextView keeps selection and line breaks intact and can reveal an OCR hit
/// even when it occurs hundreds of lines below the top of the screenshot.
struct SearchTextView: NSViewRepresentable {
    let text: String
    let query: String
    let label: String
    final class Coordinator { var query: String? }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        let view = scroll.documentView as! NSTextView
        view.isEditable = false
        view.isRichText = false
        view.isSelectable = true
        view.drawsBackground = false
        view.font = .systemFont(ofSize: 13)
        view.textColor = .labelColor
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.setAccessibilityLabel(label)
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView,
              view.string != text || context.coordinator.query != query else { return }
        context.coordinator.query = query
        if view.string != text { view.string = text }
        let matches = SearchTerms(query).matches(in: text)
        let layout = view.layoutManager
        layout?.removeTemporaryAttribute(.backgroundColor, forCharacterRange: NSRange(location: 0, length: view.string.utf16.count))
        for match in matches {
            layout?.addTemporaryAttribute(.backgroundColor, value: NSColor.systemYellow.withAlphaComponent(0.45), forCharacterRange: match)
        }
        // SwiftUI sets the document width after the first update.
        DispatchQueue.main.async { [weak view, coordinator = context.coordinator] in
            guard let view, coordinator.query == query, view.string == text else { return }
            view.scrollRangeToVisible(matches.first ?? NSRange(location: 0, length: 0))
        }
    }
}
