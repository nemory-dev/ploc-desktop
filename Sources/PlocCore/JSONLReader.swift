import CoreFoundation
import Darwin
import Foundation

public enum JSONLReader {
    public static let adapterVersion = "swift-paginated-v1"
    public static let maxFileBytes = 64 * 1024 * 1024
    public static let maxRecordBytes = 16 * 1024 * 1024
    private static let supportedVersions: Set<String> = ["0.155.0-alpha.9.2", "0.158.0-alpha.2"]
    private static let itemKinds: Set<String> = [
        "UserMessage", "AgentMessage", "CommandExecution", "FileChange", "McpToolCall",
        "FunctionCallOutput", "Reasoning", "SubAgentActivity", "CollabAgentToolCall",
        "ImageView", "ContextCompaction",
    ]
    private static let ignoredRecords: Set<String> = [
        "response_item", "turn_context", "world_state", "token_usage_record", "inter_agent_communication_metadata",
    ]

    public static func readFile(_ url: URL) throws -> Data {
        try Task.checkCancellation()
        let descriptor = url.withUnsafeFileSystemRepresentation { path in
            path.map { Darwin.open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK) } ?? -1
        }
        guard descriptor >= 0 else { throw PlocError.unreadableFile }
        defer { Darwin.close(descriptor) }
        var before = stat()
        guard fstat(descriptor, &before) == 0, (before.st_mode & S_IFMT) == S_IFREG else {
            throw PlocError.unreadableFile
        }
        guard before.st_size <= maxFileBytes else { throw PlocError.fileTooLarge }
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 1024 * 1024)
        while true {
            try Task.checkCancellation()
            let count = Darwin.read(descriptor, &buffer, buffer.count)
            if count < 0 {
                if errno == EINTR { continue }
                throw PlocError.unreadableFile
            }
            if count == 0 { break }
            guard result.count + count <= maxFileBytes else { throw PlocError.fileTooLarge }
            result.append(contentsOf: buffer.prefix(count))
        }
        var after = stat()
        guard fstat(descriptor, &after) == 0,
              before.st_size == after.st_size, before.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec,
              before.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec,
              before.st_ctimespec.tv_sec == after.st_ctimespec.tv_sec,
              before.st_ctimespec.tv_nsec == after.st_ctimespec.tv_nsec else { throw PlocError.sourceChanged }
        return result
    }

    public static func parse(_ data: Data, maxFileBytes: Int = maxFileBytes,
                             maxRecordBytes: Int = maxRecordBytes) throws -> Inspection {
        try Task.checkCancellation()
        guard data.count <= maxFileBytes else { throw PlocError.fileTooLarge }
        guard !data.isEmpty else { throw PlocError.invalidMetadata }
        var counts = RecordCounts()
        var events: [EvidenceEvent] = []
        var limitations = Set<String>()
        var previous: [[String]: (signature: String, key: String)] = [:]
        var active = Set<String>()
        var version = "", threadID = ""
        var offset = 0, line = 0
        while offset < data.count {
            // Bound Foundation intermediates to one record while retaining parsed event values.
            try autoreleasepool {
                try Task.checkCancellation()
                let end = data[offset...].firstIndex(of: 10).map { $0 + 1 } ?? data.count
                guard end - offset <= maxRecordBytes else { throw PlocError.recordTooLarge }
                let raw = data.subdata(in: offset..<end)
                line += 1
                let locator = Locator(line: line, offset: offset, length: raw.count, digest: digest(raw))
                offset = end
                guard let record = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any] else {
                    if line == 1 { throw PlocError.invalidMetadata }
                    if raw.last == 10 { counts.errors += 1 } else { counts.incomplete += 1 }
                    return
                }
                if line == 1 {
                    guard record["type"] as? String == "session_meta",
                          let meta = record["payload"] as? [String: Any],
                          let id = meta["id"] as? String, UUID(uuidString: id) != nil else {
                        throw PlocError.invalidMetadata
                    }
                    guard let sourceVersion = meta["cli_version"] as? String,
                          supportedVersions.contains(sourceVersion) else { throw PlocError.unsupportedVersion }
                    guard meta["history_mode"] as? String == "paginated" else { throw PlocError.unsupportedHistory }
                    version = sourceVersion
                    threadID = id
                    counts.ignored += 1
                    return
                }
                guard let kind = record["type"] as? String else { counts.errors += 1; return }
                if kind == "compacted" {
                    limitations.insert("compacted_history")
                    counts.ignored += 1
                } else if ignoredRecords.contains(kind) {
                    counts.ignored += 1
                } else if kind == "event_msg", let payload = record["payload"] as? [String: Any] {
                    guard let subtype = payload["type"] as? String else { counts.errors += 1; return }
                    if subtype == "item_completed" {
                        guard let item = payload["item"] as? [String: Any], let type = item["type"] as? String,
                              let itemID = item["id"] as? String, !itemID.isEmpty,
                              let owner = payload["thread_id"] as? String, !owner.isEmpty,
                              let turn = payload["turn_id"] as? String, !turn.isEmpty else {
                            counts.errors += 1; return
                        }
                        var timestamp: Int64?
                        if let value = payload["completed_at_ms"], !(value is NSNull) {
                            guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                                  !["f", "d"].contains(String(cString: number.objCType)),
                                  let integer = Int64(number.stringValue), integer >= 0 else {
                                counts.errors += 1; return
                            }
                            timestamp = integer
                        }
                        var textParts: [String] = []
                        if type == "UserMessage" || type == "AgentMessage" {
                            guard let content = item["content"] as? [[String: Any]] else { counts.errors += 1; return }
                            var valid = true
                            for part in content {
                                guard let partType = part["type"] as? String else { valid = false; break }
                                if partType == "text" || partType == "Text" {
                                    guard let text = part["text"] as? String else { valid = false; break }
                                    textParts.append(text)
                                } else { limitations.insert("non_text_content") }
                            }
                            guard valid else { counts.errors += 1; return }
                        }
                        let identity = [owner, turn, itemID]
                        let semantic: [String: Any] = [
                            "identity": identity, "item": item,
                            "completed": payload["completed_at_ms"] ?? NSNull(),
                            "started": payload["started_at_ms"] ?? NSNull(),
                        ]
                        let signature = digest(try JSONSerialization.data(withJSONObject: semantic, options: [.sortedKeys]))
                        let latest = previous[identity]
                        if latest?.signature == signature { counts.duplicates += 1; return }
                        let supersedes = latest?.key
                        let key = digest(Data((signature + ":" + (supersedes ?? "")).utf8))
                        if supersedes != nil { limitations.insert("event_revisions") }
                        if owner != threadID { limitations.insert("inherited_history") }
                        if type == "ContextCompaction" { limitations.insert("compacted_history") }
                        let supported = itemKinds.contains(type)
                        let itemData = try JSONSerialization.data(withJSONObject: item, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
                        events.append(EvidenceEvent(
                            id: key, threadID: owner, turnID: turn, itemID: itemID,
                            kind: supported ? type : "unsupported", textParts: textParts, occurredAtMS: timestamp,
                            itemJSON: String(decoding: itemData, as: UTF8.self), locator: locator,
                            inherited: owner != threadID, supersedes: supersedes
                        ))
                        previous[identity] = (signature, key)
                        if supported { counts.events += 1 } else { counts.unsupported += 1 }
                    } else if ["task_started", "task_complete", "turn_aborted"].contains(subtype) {
                        guard let turn = payload["turn_id"] as? String, !turn.isEmpty else { counts.errors += 1; return }
                        if subtype == "task_started" { active.insert(turn) } else { active.remove(turn) }
                        counts.ignored += 1
                    } else if ["token_count", "thread_settings_applied"].contains(subtype) {
                        counts.ignored += 1
                    } else { counts.unsupported += 1 }
                } else { counts.unsupported += 1 }
            }
        }
        if !active.isEmpty { limitations.insert("in_progress_turn") }
        if counts.errors > 0 { limitations.insert("malformed_records") }
        if counts.incomplete > 0 { limitations.insert("incomplete_tail") }
        if counts.unsupported > 0 { limitations.insert("unsupported_records") }
        return Inspection(sourceVersion: version, threadID: threadID, inputDigest: digest(data),
                          events: events, counts: counts, limitations: limitations.sorted())
    }
}
