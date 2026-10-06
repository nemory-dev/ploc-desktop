import Foundation

public enum SnapshotRelationship: String, Sendable {
    case identical, append, older, divergent, incomplete
}

public struct SnapshotRevision: Sendable {
    public let id: String
    public let raw: Data
    public let inspection: Inspection

    public init(id: String, raw: Data, inspection: Inspection) {
        self.id = id
        self.raw = raw
        self.inspection = inspection
    }
}

public enum SnapshotSelection {
    public static func relationship(current: SnapshotRevision, incoming: SnapshotRevision) -> SnapshotRelationship {
        guard verified(current), verified(incoming) else { return .incomplete }
        return classify(current: current, incoming: incoming)
    }

    private static func classify(current: SnapshotRevision, incoming: SnapshotRevision) -> SnapshotRelationship {
        guard current.inspection.threadKey == incoming.inspection.threadKey else { return .divergent }
        if current.raw == incoming.raw { return .identical }

        if incoming.raw.starts(with: current.raw) {
            // A parsed final JSON object without LF still changes its record locator when extended.
            // Only an unchanged, terminated record sequence proves a safe append.
            guard current.raw.last == 10, current.inspection.counts.incomplete == 0,
                  incoming.inspection.counts.errors <= current.inspection.counts.errors,
                  incoming.inspection.counts.unsupported <= current.inspection.counts.unsupported,
                  incoming.inspection.counts.incomplete == 0,
                  !incoming.inspection.limitations.contains("in_progress_turn"),
                  !hasUnverifiedClaudeLineage(incoming.inspection),
                  addedRecordsAreSupported(current: current, incoming: incoming) else { return .incomplete }
            return .append
        }
        if current.raw.starts(with: incoming.raw) {
            guard incoming.raw.last == 10, incoming.inspection.counts.incomplete == 0 else { return .incomplete }
            return .older
        }
        let counts = incoming.inspection.counts
        if counts.errors > 0 || counts.unsupported > 0 || counts.incomplete > 0
            || incoming.inspection.limitations.contains("in_progress_turn") { return .incomplete }
        return .divergent
    }

    public static func migrationChoice(_ revisions: [SnapshotRevision]) -> String? {
        guard let longest = revisions.max(by: { $0.raw.count < $1.raw.count }),
              revisions.allSatisfy(verified) else { return nil }

        var rawByID: [String: Data] = [:]
        for revision in revisions {
            if let previous = rawByID[revision.id], previous != revision.raw { return nil }
            rawByID[revision.id] = revision.raw
            switch classify(current: revision, incoming: longest) {
            case .identical, .append: break
            case .older, .divergent, .incomplete: return nil
            }
        }

        // Identical longest bytes under different IDs do not prove which pointer to publish.
        let longestIDs = Set(revisions.filter { $0.raw.count == longest.raw.count }.map(\.id))
        return longestIDs.count == 1 ? longest.id : nil
    }

    private static func verified(_ revision: SnapshotRevision) -> Bool {
        !revision.raw.isEmpty && digest(revision.raw) == revision.inspection.inputDigest
    }

    private static func hasUnverifiedClaudeLineage(_ inspection: Inspection) -> Bool {
        guard inspection.sourceKind == .claudeCode else { return false }
        let unsafe: Set<String> = ["missing_parent", "branched_history", "cyclic_parent_chain", "compacted_history",
                                   "sidechain_history", "metadata_messages", "team_history", "context_flags_invalid"]
        return inspection.limitations.contains { unsafe.contains($0) }
    }

    private static func addedRecordsAreSupported(current: SnapshotRevision, incoming: SnapshotRevision) -> Bool {
        guard current.inspection.counts.unsupported > 0 else { return true }
        guard let metadataEnd = current.raw.firstIndex(of: 10) else { return false }
        var addedRecords = Data(current.raw.prefix(through: metadataEnd))
        addedRecords.append(incoming.raw.dropFirst(current.raw.count))
        // The full parser counts an identical unsupported item as a duplicate. Parsing only
        // the appended records prevents that duplicate from bypassing the unsupported gate.
        guard let inspection = try? SourceReader.parse(addedRecords, adapterVersion: incoming.inspection.adapterVersion) else { return false }
        return inspection.counts.unsupported == 0
    }
}
