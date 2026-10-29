import CryptoKit
import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol

struct RuntimeParallelManifest: Codable, Equatable, Sendable {
    let root: String
    let files: [RuntimeLegacyManifest]
}

/// Captures every legacy lane and prior review before one atomic import. Never writes a source file.
struct RuntimeParallelSource {
    let manifest: RuntimeParallelManifest
    let groups: [ParallelWorktreeGroup]
    let tasks: [AgentTask]
    let storagePaths: [String]

    init(directory: URL) throws {
        guard directory.path == RuntimePath.canonical(directory) else { throw RuntimeFailure.invalidScope }
        let file = directory.appendingPathComponent("parallel-worktrees.json")
        let data = try Self.read(file)
        struct Legacy: Decodable { let version: Int; let groups: [ParallelWorktreeGroup] }
        if let data {
            let decoded = try JSONDecoder().decode(Legacy.self, from: data)
            guard decoded.version == 1, decoded.groups.count <= 200,
                  Set(decoded.groups.map(\.id)).count == decoded.groups.count else { throw RuntimeFailure.malformed }
            groups = decoded.groups
        } else { groups = [] }
        var stores: [String: String] = [:]
        for group in groups {
            let root = directory.appendingPathComponent("worktrees/" + group.id.uuidString.lowercased()).path
            guard group.codexPath == root + "/codex", group.claudePath == root + "/claude",
                  group.repository == RuntimePath.canonical(URL(fileURLWithPath: group.repository)),
                  group.baseRevision.allSatisfy(\.isHexDigit), [40, 64].contains(group.baseRevision.count) else { throw RuntimeFailure.invalidScope }
            guard !directory.path.hasPrefix(group.repository + "/"), directory.path != group.repository,
                  !group.repository.hasPrefix(directory.path + "/") else { throw RuntimeFailure.invalidScope }
            _ = try OwnedProcess.validateSyntheticRoot(URL(fileURLWithPath: group.repository))
            let session = directory.appendingPathComponent("sessions/" + group.id.uuidString.lowercased())
            stores[session.appendingPathComponent("codex").path] = group.codexPath
            stores[session.appendingPathComponent("claude").path] = group.claudePath
            let reviews = group.previousIntegrationPaths + (group.integrationPath.map { [$0] } ?? [])
            guard Set(reviews).count == reviews.count else { throw RuntimeFailure.invalidScope }
            for path in [group.codexPath, group.claudePath] + reviews {
                guard path == RuntimePath.canonical(URL(fileURLWithPath: path)) else { throw RuntimeFailure.invalidScope }
            }
            for path in reviews {
                let prefix = root + "/integration-"
                guard path.hasPrefix(prefix), UUID(uuidString: String(path.dropFirst(prefix.count))) != nil else { throw RuntimeFailure.invalidScope }
                stores[session.appendingPathComponent("reviews/" + URL(fileURLWithPath: path).lastPathComponent).path] = path
            }
            if !group.snapshots.isEmpty {
                guard group.snapshots.count == 2, Set(group.snapshots.map { $0.source.provider }).count == 2 else { throw RuntimeFailure.malformed }
                for snapshot in group.snapshots {
                    guard snapshot.patch.count <= 16 * 1024 * 1024, snapshot.patchHash == Self.hash(snapshot.patch),
                          snapshot.baseRevision == group.baseRevision,
                          snapshot.workspacePath == (snapshot.source.provider == .codex ? group.codexPath : group.claudePath) else { throw RuntimeFailure.malformed }
                }
            }
        }
        // Unknown stores must never be silently omitted from a group-wide migration.
        let sessions = directory.appendingPathComponent("sessions")
        if FileManager.default.fileExists(atPath: sessions.path) {
            guard sessions.path == RuntimePath.canonical(sessions) else { throw RuntimeFailure.storageBlocked }
            var pending = [sessions]; var count = 0
            while let folder = pending.popLast() {
                for entry in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isSymbolicLinkKey, .isDirectoryKey]) {
                    count += 1
                    let values = try entry.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
                    guard count <= 4_000, values.isSymbolicLink != true else { throw RuntimeFailure.storageBlocked }
                    if values.isDirectory == true { pending.append(entry) }
                    if entry.lastPathComponent == "tasks.json", stores[entry.deletingLastPathComponent().path] == nil { throw RuntimeFailure.storageBlocked }
                }
            }
        }
        var files = [RuntimeLegacyManifest(source: file.path, hash: data.map(Self.hash), count: groups.count)]
        var all: [AgentTask] = []
        var totalBytes = data?.count ?? 0
        for path in stores.keys.sorted() {
            let source = try RuntimeLegacySource(directory: URL(fileURLWithPath: path))
            guard source.tasks.allSatisfy({ task in
                task.workspace == stores[path] && !task.runs.contains(where: \.hasUnresolvedProcess) &&
                (!path.contains("/reviews/") || task.runs.allSatisfy { $0.effectivePurpose == .review })
            }) else { throw RuntimeFailure.invalidScope }
            totalBytes += source.byteCount
            guard totalBytes <= 64 * 1024 * 1024 else { throw RuntimeFailure.quotaExceeded }
            files.append(source.manifest); all += source.tasks
        }
        guard all.count <= 200, Set(all.map(\.id)).count == all.count,
              Set(all.flatMap(\.runs).map(\.id)).count == all.flatMap(\.runs).count else { throw RuntimeFailure.malformed }
        tasks = all; storagePaths = ([directory.path] + stores.keys).sorted()
        manifest = .init(root: directory.path, files: files.sorted { $0.source < $1.source })
        guard try JSONEncoder().encode(manifest).count <= 262_144 else { throw RuntimeFailure.quotaExceeded }
    }
    static func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    static func read(_ file: URL) throws -> Data? {
        guard file.path == RuntimePath.canonical(file) else { throw RuntimeFailure.invalidScope }
        let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if fd < 0 { guard errno == ENOENT else { throw RuntimeFailure.storageBlocked }; return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true); defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(), info.st_nlink == 1,
              info.st_size >= 0, info.st_size <= 64 * 1024 * 1024 else { throw RuntimeFailure.storageBlocked }
        let data = try handle.read(upToCount: 64 * 1024 * 1024 + 1) ?? Data()
        guard data.count <= 64 * 1024 * 1024 else { throw RuntimeFailure.quotaExceeded }; return data
    }
}
