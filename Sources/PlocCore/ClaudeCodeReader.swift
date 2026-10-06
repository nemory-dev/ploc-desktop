import CoreFoundation
import Foundation

public enum ClaudeCodeReader {
    public static let adapterVersion = "swift-claude-jsonl-v1"
    private static let metadataTypes: Set<String> = ["progress", "system", "attachment"]
    private static let nonTextTypes: Set<String> = [
        "tool_use", "tool_result", "thinking", "redacted_thinking", "image", "document",
    ]

    public static func parse(_ data: Data) throws -> Inspection {
        try Task.checkCancellation()
        guard data.count <= JSONLReader.maxFileBytes else { throw PlocError.fileTooLarge }
        guard !data.isEmpty else { throw PlocError.invalidMetadata }
        var counts = RecordCounts()
        var events: [EvidenceEvent] = []
        var limitations: Set<String> = ["experimental_format", "selected_file_only", "completion_unknown"]
        var previous: [String: (signature: String, key: String)] = [:]
        var graph = ParentGraph()
        var sessionID = "", sourceVersion = ""
        var offset = 0, line = 0
        let time = ISO8601DateFormatter()
        time.formatOptions = [.withInternetDateTime]
        let fractionalTime = ISO8601DateFormatter()
        fractionalTime.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let timestampShape = try NSRegularExpression(pattern: #"\A([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})(?:\.[0-9]+)?(?:Z|[+-]([0-9]{2}):?([0-9]{2}))\z"#)

        while offset < data.count {
            // Bound Foundation intermediates to one row while retaining parsed event values.
            try autoreleasepool {
                try Task.checkCancellation()
                let end = data[offset...].firstIndex(of: 10).map { $0 + 1 } ?? data.count
                guard end - offset <= JSONLReader.maxRecordBytes else { throw PlocError.recordTooLarge }
                let raw = data.subdata(in: offset..<end)
                line += 1
                let locator = Locator(line: line, offset: offset, length: raw.count, digest: digest(raw))
                offset = end
                guard let record = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any] else {
                    if raw.last == 10 { counts.errors += 1 } else { counts.incomplete += 1 }
                    return
                }
                if let value = record["sessionId"], !(value is NSNull) {
                    guard let id = canonicalUUID(value) else { counts.errors += 1; return }
                    guard sessionID.isEmpty || sessionID == id else { throw PlocError.invalidMetadata }
                    sessionID = id
                }
                if sourceVersion.isEmpty, let version = record["version"] as? String, !version.isEmpty {
                    sourceVersion = version
                }
                guard let type = record["type"] as? String, !type.isEmpty else { counts.errors += 1; return }
                let context = contextWarnings(record)
                limitations.formUnion(context)
                if record["subtype"] as? String == "compact_boundary" || record["logicalParentUuid"] != nil {
                    limitations.insert("compacted_history")
                }
                let uuid = canonicalUUID(record["uuid"])
                let parent = canonicalUUID(record["parentUuid"])
                if metadataTypes.contains(type) {
                    guard record["uuid"] == nil || uuid != nil,
                          record["parentUuid"] == nil || record["parentUuid"] is NSNull || parent != nil else {
                        counts.errors += 1; return
                    }
                    if let uuid { graph.register(uuid, parent: parent, limitations: &limitations) }
                    counts.ignored += 1
                    return
                }

                var kind = "unsupported", textParts: [String] = [], pointers: [String] = []
                var timestamp: Int64?
                if type == "user" || type == "assistant" {
                    guard let uuid, canonicalUUID(record["sessionId"]) != nil,
                          let message = record["message"] as? [String: Any], message["role"] as? String == type,
                          record["parentUuid"] == nil || record["parentUuid"] is NSNull || parent != nil,
                          let content = message["content"] else { counts.errors += 1; return }
                    if let value = record["timestamp"] {
                        if let value = value as? String,
                           validTimestampComponents(value, shape: timestampShape),
                           let date = fractionalTime.date(from: value) ?? time.date(from: value) {
                            let milliseconds = date.timeIntervalSince1970 * 1000
                            if milliseconds.isFinite, milliseconds >= Double(Int64.min),
                               milliseconds < Double(Int64.max) { timestamp = Int64(milliseconds.rounded()) }
                        }
                        if timestamp == nil { limitations.insert("timestamp_invalid") }
                    } else { limitations.insert("timestamp_missing") }

                    var blockTypes = Set<String>(), supported = true
                    if let text = content as? String {
                        textParts = [text]
                        pointers = ["/message/content"]
                    } else if let blocks = content as? [[String: Any]] {
                        for (index, block) in blocks.enumerated() {
                            try Task.checkCancellation()
                            guard let blockType = block["type"] as? String else { counts.errors += 1; return }
                            blockTypes.insert(blockType)
                            if blockType == "text" {
                                guard let text = block["text"] as? String else { counts.errors += 1; return }
                                textParts.append(text)
                                pointers.append("/message/content/\(index)/text")
                            } else if nonTextTypes.contains(blockType) {
                                limitations.insert("non_text_content")
                            } else { supported = false }
                        }
                    } else { counts.errors += 1; return }

                    if supported {
                        kind = type == "user" ? "UserMessage" : "AgentMessage"
                        if textParts.isEmpty {
                            if type == "user", blockTypes == ["tool_result"] { kind = "ToolResult" }
                            else if type == "assistant", blockTypes.contains("tool_use"),
                                    blockTypes.isSubset(of: ["tool_use", "thinking", "redacted_thinking"]) { kind = "ToolUse" }
                            else { kind = "ContextRecord" }
                        }
                        if !context.isEmpty { kind = "ContextRecord"; textParts = []; pointers = [] }
                    } else { textParts = []; pointers = [] }
                    graph.register(uuid, parent: parent, limitations: &limitations)
                } else if let uuid { graph.register(uuid, parent: parent, limitations: &limitations) }

                let signature = digest(try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]))
                let identity = uuid ?? "raw-line:\(line)"
                let latest = previous[identity]
                if latest?.signature == signature { counts.duplicates += 1; return }
                let supersedes = latest?.key
                let key = digest(Data(("claude-code:" + identity + ":" + signature + ":" + (supersedes ?? "")).utf8))
                if supersedes != nil { limitations.insert("event_revisions") }
                let itemData = try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
                events.append(EvidenceEvent(
                    id: key, threadID: sessionID, turnID: identity, itemID: identity,
                    kind: kind, textParts: textParts, occurredAtMS: timestamp,
                    itemJSON: String(decoding: itemData, as: UTF8.self), locator: locator,
                    inherited: context.contains("sidechain_history"), supersedes: supersedes,
                    sourceKind: .claudeCode, textPointers: pointers
                ))
                previous[identity] = (signature, key)
                if kind == "unsupported" { counts.unsupported += 1 } else { counts.events += 1 }
            }
        }
        guard !sessionID.isEmpty else { throw PlocError.invalidMetadata }
        try graph.inspect(limitations: &limitations)
        // Unsupported rows before the first identified session still belong to the selected file.
        for index in events.indices where events[index].threadID.isEmpty {
            let event = events[index]
            events[index] = EvidenceEvent(
                id: event.id, threadID: sessionID, turnID: event.turnID, itemID: event.itemID,
                kind: event.kind, textParts: event.textParts, occurredAtMS: event.occurredAtMS,
                itemJSON: event.itemJSON, locator: event.locator, inherited: event.inherited,
                supersedes: event.supersedes, sourceKind: .claudeCode, textPointers: event.textPointers
            )
        }
        if sourceVersion.isEmpty { sourceVersion = "unknown"; limitations.insert("source_version_missing") }
        if counts.errors > 0 { limitations.insert("malformed_records") }
        if counts.incomplete > 0 { limitations.insert("incomplete_tail") }
        if counts.unsupported > 0 { limitations.insert("unsupported_records") }
        try Task.checkCancellation()
        return Inspection(sourceVersion: sourceVersion, threadID: sessionID, inputDigest: digest(data),
                          events: events, counts: counts, limitations: limitations.sorted(), sourceKind: .claudeCode)
    }

    private static func canonicalUUID(_ value: Any?) -> String? {
        guard let value = value as? String, let uuid = UUID(uuidString: value) else { return nil }
        return uuid.uuidString.lowercased()
    }

    private static func validTimestampComponents(_ value: String, shape: NSRegularExpression) -> Bool {
        guard let match = shape.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) else { return false }
        let text = value as NSString
        func number(_ group: Int) -> Int {
            Int(text.substring(with: match.range(at: group))) ?? -1
        }
        let year = number(1), month = number(2), day = number(3)
        guard (1...9999).contains(year), (1...12).contains(month),
              (0..<24).contains(number(4)), (0..<60).contains(number(5)), (0..<60).contains(number(6)) else { return false }
        let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
        let days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        guard (1...days[month - 1]).contains(day) else { return false }
        if match.range(at: 7).location != NSNotFound {
            guard (0..<24).contains(number(7)), (0..<60).contains(number(8)) else { return false }
        }
        return true
    }

    private static func contextWarnings(_ record: [String: Any]) -> Set<String> {
        var warnings = Set<String>()
        for (field, warning) in [("isSidechain", "sidechain_history"), ("isMeta", "metadata_messages"),
                                 ("isCompactSummary", "compacted_history")] {
            guard let value = record[field] else { continue }
            if let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() {
                if number.boolValue { warnings.insert(warning) }
            } else {
                warnings.insert(warning)
                warnings.insert("context_flags_invalid")
            }
        }
        if let value = record["teamName"] {
            if let team = value as? String {
                if !team.isEmpty { warnings.insert("team_history") }
            } else {
                warnings.insert("team_history")
                warnings.insert("context_flags_invalid")
            }
        }
        return warnings
    }

    private struct ParentGraph {
        var nodes = Set<String>()
        var parents: [String: String] = [:]
        var roots = Set<String>()

        mutating func register(_ uuid: String, parent: String?, limitations: inout Set<String>) {
            if nodes.contains(uuid), parents[uuid] != parent { limitations.insert("branched_history") }
            nodes.insert(uuid)
            if let parent { parents[uuid] = parent; roots.remove(uuid) }
            else { parents.removeValue(forKey: uuid); roots.insert(uuid) }
        }

        func inspect(limitations: inout Set<String>) throws {
            if roots.count > 1 { limitations.insert("branched_history") }
            var children: [String: Int] = [:]
            for parent in parents.values {
                try Task.checkCancellation()
                if !nodes.contains(parent) { limitations.insert("missing_parent") }
                children[parent, default: 0] += 1
                if children[parent, default: 0] > 1 { limitations.insert("branched_history") }
            }
            var visited = Set<String>()
            for node in nodes where !visited.contains(node) {
                var path = Set<String>(), current: String? = node
                while let uuid = current, !visited.contains(uuid) {
                    try Task.checkCancellation()
                    guard path.insert(uuid).inserted else { limitations.insert("cyclic_parent_chain"); break }
                    current = parents[uuid]
                }
                visited.formUnion(path)
            }
        }
    }
}
