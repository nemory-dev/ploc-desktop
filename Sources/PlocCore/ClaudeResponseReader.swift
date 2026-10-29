import Darwin
import Foundation

public struct ClaudeResponseCursor: Codable, Sendable {
    public let file: URL
    public let sessionID: String
    public let offset: UInt64
    public let identity: String?
    public init(file: URL, sessionID: String, offset: UInt64, identity: String?) {
        self.file = file; self.sessionID = sessionID; self.offset = offset; self.identity = identity
    }
}

/// Reads only bytes appended to this app's exact CLI session during the owned run.
/// Unsupported/missing logs fall back to an evidence-only draft; never parse a PTY speaker by appearance.
public enum ClaudeResponseReader {
    public static func file(workspace: String, sessionID: String) throws -> URL {
        guard UUID(uuidString: sessionID) != nil else { throw unavailable() }
        let project = workspace.replacingOccurrences(of: "[^A-Za-z0-9]", with: "-", options: .regularExpression)
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
            .appendingPathComponent(project).appendingPathComponent(sessionID.lowercased() + ".jsonl")
    }

    private static func unavailable() -> AgentRuntimeError {
        .message("현재 Claude 실행의 구조화된 응답을 확인하지 못했습니다. 터미널 근거만 보존합니다.")
    }
    private static func openRegular(_ file: URL) throws -> (FileHandle, stat)? {
        let descriptor = open(file.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        if descriptor < 0 { if errno == ENOENT { return nil }; throw unavailable() }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size >= 0 else {
            try? handle.close(); throw unavailable()
        }
        return (handle, info)
    }
    private static func identity(_ info: stat) -> String { "\(info.st_dev):\(info.st_ino)" }

    public static func cursor(file: URL, sessionID: String) throws -> ClaudeResponseCursor {
        guard let (handle, info) = try openRegular(file) else {
            return ClaudeResponseCursor(file: file, sessionID: sessionID, offset: 0, identity: nil)
        }
        defer { try? handle.close() }
        return ClaudeResponseCursor(file: file, sessionID: sessionID, offset: UInt64(info.st_size), identity: identity(info))
    }

    public static func read(_ cursor: ClaudeResponseCursor) throws -> String {
        guard let (handle, info) = try openRegular(cursor.file) else { throw unavailable() }
        defer { try? handle.close() }
        guard cursor.identity == nil || cursor.identity == identity(info), UInt64(info.st_size) >= cursor.offset,
              UInt64(info.st_size) - cursor.offset <= 4_194_304 else { throw unavailable() }
        try handle.seek(toOffset: cursor.offset)
        let data = try handle.read(upToCount: 4_194_305) ?? Data()
        guard data.count <= 4_194_304, data.isEmpty || data.last == 10,
              let text = String(data: data, encoding: .utf8) else { throw unavailable() }
        var response = ""
        for line in text.split(separator: "\n") {
            guard let row = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { throw unavailable() }
            guard row["type"] as? String == "assistant", row["isSidechain"] as? Bool != true else { continue }
            guard (row["sessionId"] as? String)?.lowercased() == cursor.sessionID.lowercased(),
                  let message = row["message"] as? [String: Any], message["role"] as? String == "assistant" else { throw unavailable() }
            let value: String
            if let string = message["content"] as? String { value = string }
            else {
                value = (message["content"] as? [[String: Any]] ?? []).filter { $0["type"] as? String == "text" }
                    .compactMap { $0["text"] as? String }.joined(separator: "\n")
            }
            response = value
        }
        guard response.utf8.count <= 1_048_576 else { throw unavailable() }
        return response
    }
}
