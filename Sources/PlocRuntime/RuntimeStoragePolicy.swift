import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol

/// Persisted local identities are never accepted from a runtime command.
struct RuntimeFileIdentity: Codable, Equatable, Sendable {
    let path: String
    let device: UInt64
    let inode: UInt64
    static func capture(_ url: URL, directory: Bool, privateDirectory: Bool = false) throws -> Self {
        var info = stat()
        guard url.path == RuntimePath.canonical(url), !url.path.utf8.contains(0), url.path.utf8.count < 1024,
              lstat(url.path, &info) == 0,
              info.st_mode & S_IFMT == (directory ? S_IFDIR : S_IFREG),
              directory ? info.st_uid == getuid() : (info.st_uid == getuid() || info.st_uid == 0),
              info.st_mode & (privateDirectory ? 0o077 : 0o022) == 0,
              directory || (info.st_nlink == 1 && access(url.path, X_OK) == 0) else { throw RuntimeFailure.storageBlocked }
        return .init(path: url.path, device: UInt64(info.st_dev), inode: info.st_ino)
    }
    func validate(directory: Bool, privateDirectory: Bool = false) throws {
        guard try Self.capture(URL(fileURLWithPath: path), directory: directory, privateDirectory: privateDirectory) == self else {
            throw RuntimeFailure.storageBlocked
        }
    }
}

struct RuntimeLocalRegistration: Codable, Equatable, Sendable {
    let repository: RuntimeFileIdentity
    let executable: RuntimeFileIdentity
    let launcher: RuntimeFileIdentity
    let toolPaths: [String: String]
    func validate() throws {
        try repository.validate(directory: true)
        try executable.validate(directory: false)
        try launcher.validate(directory: false)
    }
}

enum RuntimeStoragePolicy {
    static func exists(_ url: URL) throws -> Bool {
        var info = stat()
        if lstat(url.path, &info) == 0 { return true }
        guard errno == ENOENT else { throw RuntimeFailure.storageBlocked }
        return false
    }
    private static func protectFile(_ url: URL) throws {
        var info = stat()
        if lstat(url.path, &info) != 0 {
            guard errno == ENOENT else { throw RuntimeFailure.storageBlocked }
            return
        }
        guard info.st_uid == getuid(), info.st_mode & S_IFMT == S_IFREG,
              info.st_mode & 0o077 == 0, info.st_nlink == 1 else { throw RuntimeFailure.storageBlocked }
    }
    static func privateDirectory(_ url: URL) throws {
        guard url.path == RuntimePath.canonical(url) else { throw RuntimeFailure.storageBlocked }
        var info = stat()
        if lstat(url.path, &info) != 0 {
            guard errno == ENOENT else { throw RuntimeFailure.storageBlocked }
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        }
        _ = try RuntimeFileIdentity.capture(url, directory: true, privateDirectory: true)
    }
    static func read<T: Decodable>(_ type: T.Type, at url: URL) throws -> T {
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw RuntimeFailure.storageBlocked }
        defer { Darwin.close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == getuid(), info.st_mode & S_IFMT == S_IFREG,
              info.st_mode & 0o077 == 0, info.st_nlink == 1, info.st_size > 0, info.st_size <= 65_536 else { throw RuntimeFailure.storageBlocked }
        var bytes = Data(count: Int(info.st_size))
        var offset = 0
        while offset < bytes.count {
            let count = bytes.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress!.advanced(by: offset), $0.count - offset) }
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { throw RuntimeFailure.storageBlocked }
            offset += count
        }
        var tail: UInt8 = 0
        var count: Int
        repeat { count = Darwin.read(fd, &tail, 1) } while count < 0 && errno == EINTR
        guard count == 0 else { throw RuntimeFailure.storageBlocked }
        do { return try JSONDecoder().decode(type, from: bytes) } catch { throw RuntimeFailure.storageBlocked }
    }
    static func write<T: Encodable>(_ value: T, at url: URL) throws {
        try protectFile(url)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(value)
        guard bytes.count <= 65_536 else { throw RuntimeFailure.storageBlocked }
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".registration-\(UUID())")
        let fd = Darwin.open(temporary.path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw RuntimeFailure.storageBlocked }
        defer { Darwin.close(fd); _ = unlink(temporary.path) }
        var offset = 0
        while offset < bytes.count {
            let count = bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress!.advanced(by: offset), $0.count - offset) }
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { throw RuntimeFailure.storageBlocked }
            offset += count
        }
        try protectFile(url)
        guard fsync(fd) == 0, rename(temporary.path, url.path) == 0 else { throw RuntimeFailure.storageBlocked }
        let directory = Darwin.open(url.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directory >= 0 else { throw RuntimeFailure.storageBlocked }
        defer { Darwin.close(directory) }
        guard fsync(directory) == 0 else { throw RuntimeFailure.storageBlocked }
    }
}
