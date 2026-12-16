import Foundation

/// The search index uses folded strings, but matches shown to the user always
/// use offsets in the original text. Folding can change the number of characters.
public struct SearchTerms {
    private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
    private let words: [String]
    public init(_ query: String) {
        words = query.split(whereSeparator: \.isWhitespace).map(String.init)
    }
    static func folded(_ text: String) -> String {
        text.folding(options: options, locale: .current)
    }
    var foldedWords: [String] { words.map(Self.folded) }

    public func matches(in text: String, limit: Int = 100) -> [NSRange] {
        guard !words.isEmpty, !text.isEmpty else { return [] }
        let source = text as NSString
        var found: [NSRange] = []
        // Bound work for large OCR documents and repeated or pasted queries.
        for word in words.prefix(16) {
            var start = 0
            for _ in 0..<limit {
                let range = source.range(of: word, options: Self.options,
                                         range: NSRange(location: start, length: source.length - start), locale: .current)
                if range.location == NSNotFound || range.length == 0 { break }
                found.append(range)
                start = NSMaxRange(range)
                if start == source.length { break }
            }
        }
        return found.sorted { $0.location < $1.location }
    }

    public func excerpt(for item: Capture) -> String? {
        guard !item.isPrivate else { return nil }
        let sources = [item.text, item.visualSearchText, item.metadata?.searchText ?? "", item.title]
        if !words.isEmpty {
            for text in sources {
                if let hit = matches(in: text, limit: 1).first, let range = Range(hit, in: text) {
                    var start = text.index(range.lowerBound, offsetBy: -10, limitedBy: text.startIndex) ?? text.startIndex
                    if start > text.startIndex, !text[text.index(before: start)].isWhitespace,
                       let gap = text[start..<range.lowerBound].firstIndex(where: \.isWhitespace) {
                        start = text.index(after: gap)
                    }
                    return Self.line(text[start...])
                }
            }
        }
        for text in sources.prefix(2) {
            let line = Self.line(text[...])
            if !line.isEmpty { return line }
        }
        return nil
    }
    private static func line(_ text: Substring) -> String {
        text.prefix(90).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// Only searchable fields participate in invalidation. Comparing unchanged
/// strings shares their Swift storage, even on a long scrolling capture.
public struct SearchDocument: Equatable {
    public let id: UUID
    let revision: Int
    let title: String
    let text: String
    let visual: VisualIndex?
    let metadata: CaptureMetadata?

    public init?(_ item: Capture) {
        guard !item.isPrivate else { return nil }
        id = item.id
        revision = item.revision
        title = item.title
        text = item.text
        visual = item.hasVisualIndex ? item.visualIndex : nil
        metadata = item.metadata
    }

    var fields: [String] {
        [title, text, visual?.summary ?? "", visual?.keywords.joined(separator: " ") ?? "", metadata?.searchText ?? ""]
    }
}

/// Normalization runs once per changed document. Lookups are independent of
/// the sentence model, and also work before a background warm-up has run.
public actor TextSearchIndex {
    private var entries: [UUID: (document: SearchDocument, folded: NSString)] = [:]
    public init() {}

    public func ids(in items: [Capture], query: String) -> [UUID] {
        ids(in: items.compactMap(SearchDocument.init), query: query)
    }

    public func ids(in documents: [SearchDocument], query: String) -> [UUID] {
        let terms = SearchTerms(query).foldedWords
        var matches: [UUID] = []
        var seen: Set<UUID> = []
        for doc in documents {
            guard !Task.isCancelled else { return [] }
            seen.insert(doc.id)
            let folded: NSString
            if let cached = entries[doc.id], cached.document == doc {
                folded = cached.folded
            } else {
                folded = SearchTerms.folded(doc.fields.joined(separator: " ")) as NSString
                entries[doc.id] = (doc, folded)
            }
            if terms.allSatisfy({ folded.range(of: $0, options: .literal).location != NSNotFound }) {
                matches.append(doc.id)
            }
        }
        if entries.count != seen.count { entries = entries.filter { seen.contains($0.key) } }
        return matches
    }
}
