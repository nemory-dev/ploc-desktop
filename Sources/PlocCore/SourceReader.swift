import Foundation

/// Source detection never loads other files or relaxes an adapter's own validation.
public enum SourceReader {
    public static func parse(_ data: Data, adapterVersion: String? = nil) throws -> Inspection {
        try Task.checkCancellation()
        guard data.count <= JSONLReader.maxFileBytes else { throw PlocError.fileTooLarge }
        if let adapterVersion {
            switch adapterVersion {
            case SourceKind.codex.adapterVersion: return try JSONLReader.parse(data)
            case SourceKind.claudeCode.adapterVersion: return try ClaudeCodeReader.parse(data)
            default: throw PlocError.unsupportedDatabase
            }
        }
        var offset = 0
        while offset < data.count {
            try Task.checkCancellation()
            let end = data[offset...].firstIndex(of: 10) ?? data.endIndex
            guard end - offset <= JSONLReader.maxRecordBytes else { throw PlocError.recordTooLarge }
            let kind: SourceKind? = autoreleasepool {
                guard let row = try? JSONSerialization.jsonObject(with: data.subdata(in: offset..<end)) as? [String: Any] else { return nil }
                if row["type"] as? String == "session_meta" { return .codex }
                if let type = row["type"] as? String, ["user", "assistant"].contains(type),
                   let sessionID = row["sessionId"] as? String, UUID(uuidString: sessionID) != nil,
                   let uuid = row["uuid"] as? String, UUID(uuidString: uuid) != nil,
                   let message = row["message"] as? [String: Any], message["role"] as? String == type,
                   message["content"] is String || message["content"] is [[String: Any]] { return .claudeCode }
                return nil
            }
            if let kind { return try parse(data, adapterVersion: kind.adapterVersion) }
            offset = end == data.endIndex ? end : end + 1
        }
        throw PlocError.invalidMetadata
    }
}
