import CryptoKit
import Darwin
import Foundation

public actor AgentTaskStore {
    public let directory: URL
    public init(directory: URL) { self.directory = directory }

    public func load() throws -> [AgentTask] {
        let file = directory.appendingPathComponent("tasks.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 64 * 1_024 * 1_024 else { throw AgentRuntimeError.message("작업 기록이 허용 크기를 초과했습니다.") }
        var tasks = try JSONDecoder().decode([AgentTask].self, from: Data(contentsOf: file))
        for i in tasks.indices {
            for j in tasks[i].runs.indices where tasks[i].runs[j].state.isActive {
                tasks[i].runs[j].state = .unknown
                tasks[i].runs[j].notice = "앱 연결이 종료되었습니다. 현재 변경을 먼저 검토한 뒤 명시적으로 재개하세요."
            }
        }
        return tasks
    }

    public func save(_ tasks: [AgentTask]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        let data = try JSONEncoder().encode(tasks)
        guard data.count <= 64 * 1_024 * 1_024 else { throw AgentRuntimeError.message("작업 기록 저장 한도를 초과했습니다. 기존 기록을 보존했습니다.") }
        let file = directory.appendingPathComponent("tasks.json")
        let temporary = directory.appendingPathComponent(".tasks-\(UUID().uuidString).tmp")
        guard FileManager.default.createFile(atPath: temporary.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw AgentRuntimeError.message("작업 기록 임시 파일을 만들 수 없습니다.")
        }
        defer { try? FileManager.default.removeItem(at: temporary) }
        let handle = try FileHandle(forWritingTo: temporary)
        do {
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
        } catch { try? handle.close(); throw error }
        guard rename(temporary.path, file.path) == 0 else {
            throw AgentRuntimeError.message("작업 기록을 교체하지 못했습니다. 기존 파일을 보존했습니다.")
        }
    }
}

/// OS lock is released on process exit. No lock file or Git index in the user's checkout is changed.
public final class WorkspaceLease: @unchecked Sendable {
    private let mutex = NSLock()
    private var descriptor: Int32

    public init(directory: URL, lockDirectory: URL) throws {
        try FileManager.default.createDirectory(at: lockDirectory, withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        let canonical = RuntimePath.canonical(directory)
        let key = SHA256.hash(data: Data(canonical.utf8)).map { String(format: "%02x", $0) }.joined()
        let path = lockDirectory.appendingPathComponent(key + ".lock").path
        let fd = open(path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw AgentRuntimeError.message("작업 공간 잠금을 만들 수 없습니다.") }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            throw AgentRuntimeError.message("이 작업 공간은 다른 Ploc 실행에서 사용 중입니다.")
        }
        descriptor = fd
    }

    public func release() {
        mutex.lock()
        defer { mutex.unlock() }
        if descriptor >= 0 { flock(descriptor, LOCK_UN); close(descriptor); descriptor = -1 }
    }
    deinit { release() }
}
