import CryptoKit
import Foundation

/// Derived data only. Each file contains a fingerprint, integrity digest and
/// normalized vectors. Never store OCR, image bytes, or a user's search terms.
struct VectorCache {
    let directory: URL

    init(root: URL) {
        directory = root.appendingPathComponent("SearchVectors", isDirectory: true)
    }

    func file(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".vec") }

    func reconcile(_ documents: [SearchDocument]) {
        let manager = FileManager.default
        if !manager.fileExists(atPath: directory.path) {
            try? manager.createDirectory(at: directory, withIntermediateDirectories: false,
                                         attributes: [.posixPermissions: 0o700])
        }
        var folder = directory
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try? folder.setResourceValues(attributes)
        let keep = Set(documents.map(\.id))
        for url in (try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            where url.pathExtension == "vec" {
            if let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent), !keep.contains(id) {
                try? manager.removeItem(at: url)
            }
        }
    }

    static func fingerprint(_ doc: SearchDocument, model: Int, dimension: Int) -> Data {
        var hash = SHA256()
        for field in ["en-v1", String(model), String(dimension), String(doc.revision)] + doc.fields {
            hash.update(data: Data("\(field.utf8.count):".utf8))
            hash.update(data: Data(field.utf8))
        }
        return Data(hash.finalize())
    }

    func read(_ id: UUID, key: Data, dimension: Int) -> [Float]? {
        guard let bytes = try? Data(contentsOf: file(id), options: .mappedIfSafe),
              dimension > 0, bytes.count >= 64, bytes.count <= 64 + 32 * dimension * MemoryLayout<Float>.size,
              (bytes.count - 64).isMultiple(of: dimension * MemoryLayout<Float>.size),
              bytes.prefix(32) == key else { return nil }
        let body = bytes.dropFirst(64)
        guard Data(SHA256.hash(data: body)) == bytes[32..<64] else { return nil }
        var vectors = [Float](repeating: 0, count: body.count / MemoryLayout<Float>.size)
        _ = vectors.withUnsafeMutableBytes { body.copyBytes(to: $0) }
        return vectors
    }

    func write(_ id: UUID, key: Data, vectors: [Float]) {
        let body = vectors.withUnsafeBytes { Data($0) }
        let bytes = key + Data(SHA256.hash(data: body)) + body
        let url = file(id)
        do {
            try bytes.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            // A read-only or full volume must not make search unavailable.
        }
    }
}
