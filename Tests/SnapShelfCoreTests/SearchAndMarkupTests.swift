import AppKit
import XCTest
@testable import SnapShelfCore

final class SearchAndMarkupTests: XCTestCase {
    func testIndexKeepsLiteralOrderAndInvalidatesChangedFields() async {
        let index = TextSearchIndex()
        var shot = Capture(title: "Document", width: 20, height: 20)
        shot.text = "Café menu"
        shot.metadata = CaptureMetadata(application: "Preview", tags: ["Lunch"])
        shot.visualIndex = VisualIndex(summary: "Two yellow flowers", keywords: ["daisies"], revision: 0)
        var second = Capture(title: "CafÉ", width: 20, height: 20)
        var secret = shot
        secret.id = UUID()
        secret.privateCapture = true
        let items = [secret, shot, second]
        let matches = await index.ids(in: items, query: "CAFÉ")
        XCTAssertEqual(matches, [shot.id, second.id])
        let mixed = await index.ids(in: items, query: "daisies preview CAFE lunch")
        XCTAssertEqual(mixed, [shot.id])
        shot.text = "Changed"
        shot.revision += 1
        second.title = "Renamed"
        for word in ["cafe", "daisies", "yellow"] {
            let stale = await index.ids(in: [shot, second], query: word)
            XCTAssertTrue(stale.isEmpty)
        }
        let current = await index.ids(in: [shot], query: "changed")
        XCTAssertEqual(current, [shot.id])
    }

    func testSemanticCacheSurvivesRestartAndRejectsStaleOrCorruptEntries() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let engine = SemanticSearch(root: root)
        guard engine.available else { throw XCTSkip("System sentence model unavailable") }
        var car = Capture(title: "Sample", width: 200, height: 200)
        car.text = "An automobile driving along a highway."
        var secret = car
        secret.id = UUID()
        secret.privateCapture = true
        let cache = VectorCache(root: root)
        engine.prepare([secret, car].compactMap(SearchDocument.init))
        let file = cache.file(car.id)
        let first = try Data(contentsOf: file)
        XCTAssertGreaterThan(first.count, 64)
        XCTAssertNil(first.range(of: Data(car.text.utf8)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.file(secret.id).path))
        XCTAssertEqual(SemanticSearch(root: root).rank([secret, car], query: "car on a road").map(\.id), [car.id])
        XCTAssertEqual(SemanticSearch(root: root).rank([secret, car], query: "highway").map(\.id), [car.id])
        var corrupt = first
        corrupt[64] ^= 1
        try corrupt.write(to: file)
        let reopened = SemanticSearch(root: root)
        reopened.prepare([try XCTUnwrap(SearchDocument(car))])
        XCTAssertNotEqual(try Data(contentsOf: file), corrupt)
        car.text = "A bowl of fresh salad with vegetables."
        reopened.prepare([try XCTUnwrap(SearchDocument(car))])
        XCTAssertNotEqual(try Data(contentsOf: file), first)
        XCTAssertTrue(SemanticSearch(root: root).rank([car], query: "car on a road").isEmpty)
        reopened.prepare([])
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testSemanticCacheFingerprintsModelMetadataAndRevision() throws {
        var shot = Capture(title: "Plant", width: 200, height: 200)
        shot.visualIndex = VisualIndex(summary: "A poppy", keywords: ["flower"], revision: 0)
        func fingerprint(_ model: Int = 1) throws -> Data {
            VectorCache.fingerprint(try XCTUnwrap(SearchDocument(shot)), model: model, dimension: 4)
        }
        let saved = try fingerprint()
        XCTAssertNotEqual(saved, try fingerprint(2))
        shot.metadata = CaptureMetadata(tags: ["red"])
        XCTAssertNotEqual(saved, try fingerprint())
        let tagged = try fingerprint()
        shot.revision += 1
        XCTAssertNotEqual(tagged, try fingerprint())
        XCTAssertNil(SearchDocument(shot)?.visual)
    }

    func testSnippetsUseOriginalCharacterOffsets() throws {
        var shot = Capture(title: "Untitled", width: 1, height: 1)
        shot.text = String(repeating: "🌸 Welcome\n", count: 140) + "San José — notes"
        let terms = SearchTerms("jose")
        let line = try XCTUnwrap(terms.excerpt(for: shot))
        XCTAssertFalse(line.contains("\n"))
        XCTAssertEqual((line as NSString).substring(with: try XCTUnwrap(terms.matches(in: line).first)), "José")
        shot.visualIndex = VisualIndex(summary: "A sailboat on the sea.", keywords: ["marina"], revision: 0)
        XCTAssertTrue(SearchTerms("sailboat").excerpt(for: shot)?.contains("sailboat") == true)
        shot.privateCapture = true
        XCTAssertNil(terms.excerpt(for: shot))
    }

    func testLabeledIdentifiersAndSeparatedValue() {
        for text in ["My SSN is 00000000", "SSN: ***-**-1111", "Social Security number 000 0O 0000", "S.S.N. 00000"] {
            XCTAssertTrue(SensitiveText.contains(text))
        }
        XCTAssertFalse(SensitiveText.contains("Invoice 00000000"))
        XCTAssertFalse(SensitiveText.contains("December 15"))
        let label = TextRegion(text: "SSN", rect: CGRect(x: 5, y: 50, width: 30, height: 10))
        let value = TextRegion(text: "00000000", rect: CGRect(x: 40, y: 50, width: 87, height: 10))
        let far = TextRegion(text: "00000000", rect: CGRect(x: 80, y: 250, width: 30, height: 10))
        XCTAssertEqual(SensitiveText.suggestions(in: [label, value, far]), [value])
    }

    func testTransparentCornersAreOptionalAndLegacySettingsDecode() throws {
        let saved = #"{"background":"solid","padding":0.1,"colorHex":"ABCDEF","shadow":false,"dimming":0.1}"#
        let style = try JSONDecoder().decode(WindowAppearance.self, from: Data(saved.utf8))
        XCTAssertEqual(style.cornerFraction, 0.02)
        let bitmapContext = try XCTUnwrap(CGContext(data: nil, width: 300, height: 220, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        bitmapContext.setFillColor(CGColor(gray: 1, alpha: 1))
        bitmapContext.fill(CGRect(x: 0, y: 0, width: 300, height: 220))
        let source = try XCTUnwrap(bitmapContext.makeImage())
        for rounding in [0.0, 0.02, 0.12] {
            let clear = try Imaging.frameWindow(source, style: .transparent, padding: 0, shadow: false, rounding: rounding)
            XCTAssertEqual(clear.width, source.width)
            let bitmap = NSBitmapImageRep(cgImage: clear)
            XCTAssertEqual(bitmap.colorAt(x: 0, y: 0)?.alphaComponent, rounding == 0 ? 1 : 0)
            XCTAssertEqual(bitmap.colorAt(x: 130, y: 110)?.alphaComponent, 1)
        }
    }
}
