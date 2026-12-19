import Foundation
import PlocCore
import PlocRuntimeProtocol

/// Storage of exact workflow runtime bindings, including packets repeated in command/task fields.
enum WorkflowRuntimeRecordStorage {
    private struct Probe: Decodable { let storage: String? }
    private struct Manifest: Codable {
        let storage: String
        let byteCount: Int
        let digest: String
        let parts: [String]
    }
    private struct Part: Codable { let bytes: Data }
    private static let format = "ploc-workflow-binding-parts-v1"
    private static let partSize = 16_384
    private static let maximumSize = 524_288

    static func write<T: Encodable>(_ value: T, at url: URL) throws {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(value)
        guard !data.isEmpty, data.count <= maximumSize else { throw RuntimeFailure.storageBlocked }
        guard !(try RuntimeStoragePolicy.exists(url)) else { throw RuntimeFailure.conflict }
        if data.count <= 65_536 { try RuntimeStoragePolicy.write(value, at: url); return }
        let digest = WorkflowDigest.hash(data)
        var hashes: [String] = []
        for offset in stride(from: 0, to: data.count, by: partSize) {
            let bytes = data.subdata(in: offset..<min(data.count, offset + partSize))
            let file = partURL(url, digest: digest, index: hashes.count)
            guard !(try RuntimeStoragePolicy.exists(file)) else { throw RuntimeFailure.storageBlocked }
            try RuntimeStoragePolicy.write(Part(bytes: bytes), at: file)
            hashes.append(WorkflowDigest.hash(bytes))
        }
        // The manifest is the publication point. Partial writes stay incomplete, never replayed.
        try RuntimeStoragePolicy.write(Manifest(storage: format, byteCount: data.count, digest: digest, parts: hashes), at: url)
    }
    static func read<T: Decodable>(_ type: T.Type, at url: URL) throws -> T {
        guard let storage = try RuntimeStoragePolicy.read(Probe.self, at: url).storage else {
            return try RuntimeStoragePolicy.read(type, at: url)
        }
        guard storage == format else { throw RuntimeFailure.storageBlocked }
        let manifest = try RuntimeStoragePolicy.read(Manifest.self, at: url)
        guard manifest.byteCount > 65_536, manifest.byteCount <= maximumSize,
              WorkflowDigest.isValid(manifest.digest), manifest.parts.allSatisfy(WorkflowDigest.isValid),
              manifest.parts.count == (manifest.byteCount + partSize - 1) / partSize else { throw RuntimeFailure.storageBlocked }
        var data = Data()
        for (index, hash) in manifest.parts.enumerated() {
            let part = try RuntimeStoragePolicy.read(Part.self, at: partURL(url, digest: manifest.digest, index: index))
            guard part.bytes.count == min(partSize, manifest.byteCount - data.count), WorkflowDigest.hash(part.bytes) == hash
            else { throw RuntimeFailure.storageBlocked }
            data.append(part.bytes)
        }
        guard data.count == manifest.byteCount, WorkflowDigest.hash(data) == manifest.digest else { throw RuntimeFailure.storageBlocked }
        do { return try JSONDecoder().decode(type, from: data) } catch { throw RuntimeFailure.storageBlocked }
    }
    private static func partURL(_ url: URL, digest: String, index: Int) -> URL {
        url.deletingLastPathComponent().appendingPathComponent("binding-part-\(digest)-\(index).json")
    }
}
