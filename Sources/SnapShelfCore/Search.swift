import Accelerate
import Combine
import Foundation
import NaturalLanguage

public struct HistoryFilters: Equatable {
    public var application = ""
    public var kind = ""
    public var tag = ""
    public var days = 0
    public var hasText = false
    public init() {}
    public func includes(_ item: Capture, now: Date = Date()) -> Bool {
        (application.isEmpty || item.metadata?.application == application) &&
        (kind.isEmpty || item.metadata?.kind == kind) &&
        (tag.isEmpty || (item.metadata?.tags ?? []).contains { $0.localizedCaseInsensitiveContains(tag) }) &&
        (days == 0 || item.createdAt >= now.addingTimeInterval(-Double(days) * 86400)) &&
        (!hasText || !item.text.isEmpty)
    }
    public var active: Bool { self != HistoryFilters() }
}

/// The background writer prepares each document once. Readers only need the
/// query embedding and a dot product against each normalized, current vector.
public final class SemanticSearch {
    private struct Entry {
        let document: SearchDocument
        let vectors: [Float]
    }
    private let writer = NSLock()
    private let state = NSLock()
    private var entries: [UUID: Entry] = [:]
    private let changes = CurrentValueSubject<Void, Never>(())
    private let disk: VectorCache?
    // Only hold this lock for a single model call. A new query never waits
    // behind a library pass, or even a multi-paragraph OCR document.
    private let modelLock = NSLock()
    private lazy var model = NLEmbedding.sentenceEmbedding(for: .english)

    public init(root: URL? = nil) { disk = root.map(VectorCache.init) }
    public var available: Bool { modelLock.withLock { model != nil } }

    private func vector(_ text: String) -> [Float]? {
        guard !text.isEmpty, let values = modelLock.withLock({ model?.vector(for: text) }) else { return nil }
        let length = sqrt(vDSP.sumOfSquares(values))
        guard length > 0 else { return nil }
        return vDSP.doubleToFloat(vDSP.divide(values, length))
    }

    private func encode(_ doc: SearchDocument) -> [Float] {
        var chunks = [doc.visual?.summary, doc.visual?.keywords.joined(separator: " "),
                      doc.metadata?.searchText, doc.title].compactMap { $0 }.filter { !$0.isEmpty }
        // Split long lines too. Otherwise long sentences near the bottom of
        // scrolling captures fall outside the first 400 characters.
        var rest = doc.text[...]
        while !rest.isEmpty && chunks.count < 32 {
            let part = rest.prefix(400)
            let end = part.endIndex == rest.endIndex ? part.endIndex :
                (part.dropFirst(200).lastIndex(where: \.isWhitespace).map { rest.index(after: $0) } ?? part.endIndex)
            chunks.append(String(rest[..<end]))
            rest = rest[end...]
        }
        var vectors: [Float] = []
        for chunk in chunks {
            if Task.isCancelled { break }
            if let v = vector(chunk) { vectors.append(contentsOf: v) }
        }
        return vectors
    }

    public func prepare(_ documents: [SearchDocument], enabled: Bool = true, writeCache: Bool = true) {
        writer.lock(); defer { writer.unlock() }
        guard !Task.isCancelled else { return }
        let current = Dictionary(uniqueKeysWithValues: documents.map { ($0.id, $0) })
        state.withLock { entries = entries.filter { current[$0.key] == $0.value.document } }
        if writeCache { disk?.reconcile(enabled ? documents : []) }
        if !enabled { state.withLock { entries.removeAll() } }
        defer { changes.send(()) }
        guard enabled, !documents.isEmpty,
              let (version, size) = modelLock.withLock({ model.map { ($0.revision, $0.dimension) } }) else { return }

        // Load all saved results before computing the first missing document.
        var pending: [(SearchDocument, Data)] = []
        for doc in documents {
            guard !Task.isCancelled else { return }
            if state.withLock({ entries[doc.id] != nil }) { continue }
            let key = VectorCache.fingerprint(doc, model: version, dimension: size)
            if let vectors = disk?.read(doc.id, key: key, dimension: size) {
                state.withLock { entries[doc.id] = Entry(document: doc, vectors: vectors) }
            } else {
                if writeCache, let disk, FileManager.default.fileExists(atPath: disk.file(doc.id).path) {
                    try? FileManager.default.removeItem(at: disk.file(doc.id))
                }
                pending.append((doc, key))
            }
        }
        guard !pending.isEmpty else { return }
        changes.send(())
        var last = ProcessInfo.processInfo.systemUptime
        for (doc, key) in pending {
            guard !Task.isCancelled else { return }
            let vectors = encode(doc)
            guard !Task.isCancelled else { return }
            state.withLock { entries[doc.id] = Entry(document: doc, vectors: vectors) }
            if writeCache { disk?.write(doc.id, key: key, vectors: vectors) }
            let now = ProcessInfo.processInfo.systemUptime
            if now - last > 0.12 { changes.send(()); last = now }
        }
    }

    public struct Matches {
        public let ids: [UUID]
        public let available: Bool
        public let indexing: Bool
        public init(ids: [UUID], available: Bool, indexing: Bool) {
            self.ids = ids; self.available = available; self.indexing = indexing
        }
    }

    private func score(_ documents: [SearchDocument], with query: [Float]) -> (hits: [(id: UUID, score: Double)], missing: Bool) {
        let snapshot = state.withLock { entries }
        var hits: [(id: UUID, score: Double)] = []
        var missing = false
        for doc in documents {
            guard !Task.isCancelled else { break }
            guard let entry = snapshot[doc.id], entry.document == doc else { missing = true; continue }
            var best: Float = 0
            entry.vectors.withUnsafeBufferPointer { data in
                guard let start = data.baseAddress else { return }
                for offset in stride(from: 0, to: data.count, by: query.count) {
                    var dot: Float = 0
                    vDSP_dotpr(query, 1, start.advanced(by: offset), 1, &dot, vDSP_Length(query.count))
                    best = max(best, dot)
                }
            }
            if best >= 0.52 { hits.append((doc.id, Double(best))) }
        }
        return (hits.sorted { $0.score > $1.score }, missing)
    }

    /// A partial result is live during first-run indexing. The stream's
    /// initial tick prevents missing a write between snapshot and subscription.
    public func related(_ documents: [SearchDocument], query: String, receive: (Matches) -> Void) async {
        guard let vector = vector(query.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            receive(Matches(ids: [], available: available, indexing: false))
            return
        }
        let (ticks, sender) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let token = changes.sink { sender.yield(()) }
        defer { token.cancel(); sender.finish() }
        for await _ in ticks {
            if Task.isCancelled { return }
            let result = score(documents, with: vector)
            receive(Matches(ids: result.hits.map(\.id), available: true, indexing: result.missing))
            if !result.missing { return }
        }
    }

    /// One-shot clients such as Raycast can reuse the library's cache without
    /// ever modifying it while the running app is writing or deleting an entry.
    public func rank(_ captures: [Capture], query: String, semantic: Bool = true) -> [(id: UUID, score: Double)] {
        let items = captures.filter { !$0.isPrivate }
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return items.map { ($0.id, 0) } }
        let exact = items.filter { $0.matches(query) }.map { (id: $0.id, score: 2.0) }
        guard semantic, let vector = vector(query) else { return exact }
        let skip = Set(exact.map(\.id))
        let documents = items.filter { !skip.contains($0.id) }.compactMap(SearchDocument.init)
        prepare(documents, writeCache: false)
        return exact + score(documents, with: vector).hits
    }
}
