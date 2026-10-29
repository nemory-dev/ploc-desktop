import CryptoKit
import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol

struct RuntimeLegacyManifest: Codable, Equatable, Sendable {
    let source: String
    let hash: String?
    let count: Int
}

/// One task store only. Group-wide migration stays closed until its separate gate passes.
struct RuntimeLegacySource {
    let manifest: RuntimeLegacyManifest
    let tasks: [AgentTask]
    let byteCount: Int
    init(directory: URL) throws {
        guard directory.path == RuntimePath.canonical(directory) else { throw RuntimeFailure.invalidScope }
        let file = directory.appendingPathComponent("tasks.json")
        let descriptor = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if descriptor < 0 {
            guard errno == ENOENT else { throw RuntimeFailure.storageBlocked }
            manifest = .init(source: file.path, hash: nil, count: 0); tasks = []; byteCount = 0; return
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == getuid(), info.st_nlink == 1, info.st_size >= 0, info.st_size <= 64 * 1024 * 1024 else { throw RuntimeFailure.storageBlocked }
        let data = try handle.read(upToCount: 64 * 1024 * 1024 + 1) ?? Data()
        guard data.count <= 64 * 1024 * 1024 else { throw RuntimeFailure.quotaExceeded }
        var decoded = try JSONDecoder().decode([AgentTask].self, from: data)
        guard decoded.count <= 200, Set(decoded.map(\.id)).count == decoded.count,
              Set(decoded.flatMap(\.runs).map(\.id)).count == decoded.flatMap(\.runs).count else { throw RuntimeFailure.malformed }
        for i in decoded.indices {
            for j in decoded[i].runs.indices where decoded[i].runs[j].state.isActive {
                decoded[i].runs[j].state = .unknown
                decoded[i].runs[j].notice = "이전 실행 결과 미확인 · 현재 변경과 프로세스를 먼저 확인하세요."
            }
        }
        byteCount = data.count
        tasks = decoded
        manifest = .init(source: file.path, hash: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(), count: decoded.count)
    }

    static func reconcileMarker<T: Codable & Equatable>(directory: URL, manifest: T, name: String = "runtime-owner.json") throws {
        let marker = directory.appendingPathComponent(name)
        var info = stat()
        if lstat(marker.path, &info) == 0 {
            let descriptor = open(marker.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard descriptor >= 0 else { throw RuntimeFailure.storageBlocked }
            let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            defer { try? handle.close() }
            var opened = stat()
            guard fstat(descriptor, &opened) == 0, opened.st_dev == info.st_dev, opened.st_ino == info.st_ino,
                  opened.st_mode & S_IFMT == S_IFREG, opened.st_uid == getuid(), opened.st_nlink == 1,
                  opened.st_size >= 0, opened.st_size <= 262_144, opened.st_mode & 0o077 == 0 else { throw RuntimeFailure.storageBlocked }
            let data = try handle.read(upToCount: 262_145) ?? Data()
            guard data.count <= 262_144, try JSONDecoder().decode(T.self, from: data) == manifest else { throw RuntimeFailure.storageBlocked }
            return
        }
        guard errno == ENOENT else { throw RuntimeFailure.storageBlocked }
        let temporary = directory.appendingPathComponent(".owner-\(UUID()).tmp")
        let fd = open(temporary.path, O_CREAT | O_EXCL | O_NOFOLLOW | O_WRONLY | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw RuntimeFailure.storageBlocked }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close(); try? FileManager.default.removeItem(at: temporary) }
        try handle.write(contentsOf: JSONEncoder().encode(manifest)); try handle.synchronize(); try handle.close()
        guard rename(temporary.path, marker.path) == 0 else { throw RuntimeFailure.storageBlocked }
        let parent = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard parent >= 0 else { throw RuntimeFailure.storageBlocked }
        defer { Darwin.close(parent) }
        guard fsync(parent) == 0 else { throw RuntimeFailure.storageBlocked }
    }
}
