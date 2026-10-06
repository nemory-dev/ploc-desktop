import CSQLite
import Foundation

extension SnapshotStore {
    public func threadSelections() throws -> [ThreadSelection] {
        let database = try Database(directory: directory)
        return try selections(database)
    }

    public func searchUsesFTS() throws -> Bool {
        try Database(directory: directory).state("fts_available") == 1
    }

    public func prepareSearchIndex() async throws {
        if try Database(directory: directory).state("index_generation") > 0 { return }
        try await rebuildSearchIndex()
    }

    public func rebuildSearchIndex() async throws {
        if let indexingTask { return try await indexingTask.value }
        let task = Task { try await self.buildIndex() }
        indexingTask = task
        defer { indexingTask = nil }
        try await withTaskCancellationHandler {
            try await task.value
            try Task.checkCancellation()
        } onCancel: { task.cancel() }
    }

    private func buildIndex() async throws {
        // A crash leaves only unpublished generations. Retry discards those and starts from raw.
        while true {
            try Task.checkCancellation()
            let database = try Database(directory: directory)
            let previous = try database.state("index_generation")
            let revision = try database.state("data_revision")
            let snapshots = try list()
            let generation: Int = try database.transaction {
                guard try database.state("index_generation") == previous,
                      try database.state("data_revision") == revision else { return 0 }
                let next = max(previous, try database.state("index_build_generation")) + 1
                try database.setState("index_build_generation", next)
                let statement = try database.prepare("DELETE FROM passages WHERE generation != ?")
                defer { sqlite3_finalize(statement) }
                sqlite3_bind_int64(statement, 1, Int64(previous))
                guard sqlite3_step(statement) == SQLITE_DONE else { throw PlocError.storageFailure }
                return next
            }
            if generation == 0 { continue }
            var revisionIDs: [String: [String]] = [:]
            for snapshot in snapshots {
                try Task.checkCancellation()
                let indexed = try database.transaction {
                    // A newer rebuild owns staging across actor instances and app processes.
                    guard try database.state("index_build_generation") == generation else { throw CancellationError() }
                    guard try database.state("data_revision") == revision else { return false }
                    guard let loaded = try find(snapshot.id, database: database) else { throw PlocError.notFound }
                    try index(loaded, generation: generation, database: database)
                    return true
                }
                if !indexed { break }
                revisionIDs[snapshot.threadKey, default: []].append(snapshot.id)
                // Close each transaction before yielding: old reading/search remains available.
                await Task.yield()
            }
            let published = try database.transaction {
                guard try database.state("index_build_generation") == generation else { throw CancellationError() }
                guard try database.state("data_revision") == revision,
                      try database.state("index_generation") == previous else { return false }
                for (threadID, candidateIDs) in revisionIDs {
                    if !(try selections(database).contains { $0.threadID == threadID }) {
                        let chosen = try migrationChoice(candidateIDs, database: database)
                        try setSelection(threadID: threadID, snapshotID: chosen,
                                         reason: chosen == nil ? "selection_required" : "verified_lineage",
                                         needsSelection: chosen == nil, database: database)
                    }
                }
                try database.setState("index_generation", generation)
                let statement = try database.prepare("DELETE FROM passages WHERE generation != ?")
                defer { sqlite3_finalize(statement) }
                sqlite3_bind_int64(statement, 1, Int64(generation))
                guard sqlite3_step(statement) == SQLITE_DONE else { throw PlocError.storageFailure }
                return true
            }
            if published { return }
        }
    }

    /// Used by import before its own transaction when opening a v1 database directly.
    func prepareInitialIndex(_ database: Database) throws {
        guard try database.state("index_generation") == 0 else { return }
        try database.transaction {
            guard try database.state("index_generation") == 0 else { return }
            try database.setState("index_build_generation", database.state("index_build_generation") + 1)
            try database.execute("DELETE FROM passages")
            var revisionIDs: [String: [String]] = [:]
            for snapshot in try list() {
                guard let loaded = try find(snapshot.id, database: database) else { throw PlocError.notFound }
                try index(loaded, generation: 1, database: database)
                revisionIDs[snapshot.threadKey, default: []].append(snapshot.id)
            }
            for (threadID, candidateIDs) in revisionIDs {
                let chosen = try migrationChoice(candidateIDs, database: database)
                try setSelection(threadID: threadID, snapshotID: chosen,
                                 reason: chosen == nil ? "selection_required" : "verified_lineage",
                                 needsSelection: chosen == nil, database: database)
            }
            try database.setState("index_generation", 1)
        }
    }

    private func migrationChoice(_ ids: [String], database: Database) throws -> String? {
        // Keep only the longest input and one comparison in memory, regardless of file count.
        var longestID: String?
        var longestLength = -1
        for id in ids {
            let statement = try database.prepare("SELECT length(raw) FROM snapshots WHERE id=?")
            defer { sqlite3_finalize(statement) }
            try bind(id, to: statement, at: 1)
            guard sqlite3_step(statement) == SQLITE_ROW else { throw PlocError.notFound }
            let length = Int(sqlite3_column_int64(statement, 0))
            if length > longestLength { longestID = id; longestLength = length }
        }
        guard let longestID, let longest = try find(longestID, database: database) else { return nil }
        let target = SnapshotRevision(id: longestID, raw: longest.raw, inspection: longest.inspection)
        for id in ids where id != longestID {
            try Task.checkCancellation()
            guard let candidate = try find(id, database: database) else { throw PlocError.notFound }
            let current = SnapshotRevision(id: id, raw: candidate.raw, inspection: candidate.inspection)
            switch SnapshotSelection.relationship(current: current, incoming: target) {
            case .identical: return nil
            case .append: break
            case .older, .divergent, .incomplete: return nil
            }
        }
        return longestID
    }

    func index(_ loaded: LoadedSnapshot, generation: Int, database: Database) throws {
        let superseded = Set(loaded.inspection.events.compactMap(\.supersedes))
        for (order, event) in loaded.inspection.events.enumerated() {
            try Task.checkCancellation()
            // Superseded revisions remain in original reading but are not independent search hits.
            if superseded.contains(event.id) { continue }
            for (partIndex, text) in event.textParts.enumerated() {
                try autoreleasepool {
                    let anchor = try EvidenceAnchor.make(snapshotID: loaded.snapshot.id, raw: loaded.raw, event: event, partIndex: partIndex, normalizedUTF8Range: nil, verifiedSnapshotDigest: loaded.inspection.inputDigest)
                    let anchorStatement = try database.prepare("INSERT OR IGNORE INTO evidence_anchors(id,snapshot_id,data) VALUES (?,?,?)")
                    defer { sqlite3_finalize(anchorStatement) }
                    try bind(anchor.id, to: anchorStatement, at: 1)
                    try bind(loaded.snapshot.id, to: anchorStatement, at: 2)
                    try bind(JSONEncoder().encode(anchor), to: anchorStatement, at: 3)
                    guard sqlite3_step(anchorStatement) == SQLITE_DONE else { throw PlocError.storageFailure }
                    let passage = try database.prepare("INSERT INTO passages(snapshot_id,event_id,part_index,event_order,kind,normalized_text,anchor_id,generation) VALUES (?,?,?,?,?,?,?,?)")
                    defer { sqlite3_finalize(passage) }
                    try bind(loaded.snapshot.id, to: passage, at: 1)
                    try bind(event.id, to: passage, at: 2)
                    sqlite3_bind_int64(passage, 3, Int64(partIndex))
                    sqlite3_bind_int64(passage, 4, Int64(order))
                    try bind(event.kind, to: passage, at: 5)
                    try bind(SearchText.normalize(text), to: passage, at: 6)
                    try bind(anchor.id, to: passage, at: 7)
                    sqlite3_bind_int64(passage, 8, Int64(generation))
                    guard sqlite3_step(passage) == SQLITE_DONE else { throw PlocError.storageFailure }
                }
            }
        }
    }

    func selectImported(_ incoming: LoadedSnapshot, database: Database) throws {
        let threadID = incoming.snapshot.threadKey
        let selection = try selections(database).first { $0.threadID == threadID }
        guard let selection else {
            try setSelection(threadID: threadID, snapshotID: incoming.snapshot.id, reason: "first_import", needsSelection: false, database: database)
            return
        }
        guard let activeID = selection.activeSnapshotID else { return }
        guard let current = try find(activeID, database: database), current.snapshot.threadKey == threadID else {
            throw PlocError.corruptEvidence
        }
        let relationship = SnapshotSelection.relationship(
            current: SnapshotRevision(id: current.snapshot.id, raw: current.raw, inspection: current.inspection),
            incoming: SnapshotRevision(id: incoming.snapshot.id, raw: incoming.raw, inspection: incoming.inspection))
        switch relationship {
        case .identical, .older: break
        case .append:
            try setSelection(threadID: threadID, snapshotID: incoming.snapshot.id, reason: "verified_append", needsSelection: false, database: database)
        case .divergent, .incomplete:
            try setSelection(threadID: threadID, snapshotID: activeID, reason: relationship.rawValue, needsSelection: true, database: database)
        }
    }

    public func selectActiveSnapshot(_ snapshotID: String) throws {
        try Task.checkCancellation()
        let database = try Database(directory: directory)
        try prepareInitialIndex(database)
        guard let loaded = try find(snapshotID, database: database) else { throw PlocError.notFound }
        try database.transaction {
            try setSelection(threadID: loaded.snapshot.threadKey, snapshotID: snapshotID, reason: "user_selected", needsSelection: false, database: database)
            try database.setState("data_revision", database.state("data_revision") + 1)
        }
    }

    func selections(_ database: Database) throws -> [ThreadSelection] {
        let statement = try database.prepare("SELECT thread_id,active_snapshot_id,selection_reason,needs_selection FROM threads ORDER BY thread_id")
        defer { sqlite3_finalize(statement) }
        var result: [ThreadSelection] = []
        while true {
            try Task.checkCancellation()
            let code = sqlite3_step(statement)
            if code == SQLITE_DONE { return result }
            guard code == SQLITE_ROW else { throw PlocError.storageFailure }
            result.append(ThreadSelection(threadID: columnText(statement, 0),
                activeSnapshotID: sqlite3_column_type(statement, 1) == SQLITE_NULL ? nil : columnText(statement, 1),
                reason: columnText(statement, 2), needsSelection: sqlite3_column_int(statement, 3) != 0))
        }
    }

    func setSelection(threadID: String, snapshotID: String?, reason: String, needsSelection: Bool, database: Database) throws {
        let statement = try database.prepare("INSERT INTO threads(thread_id,active_snapshot_id,selection_reason,needs_selection) VALUES (?,?,?,?) ON CONFLICT(thread_id) DO UPDATE SET active_snapshot_id=excluded.active_snapshot_id,selection_reason=excluded.selection_reason,needs_selection=excluded.needs_selection")
        defer { sqlite3_finalize(statement) }
        try bind(threadID, to: statement, at: 1)
        if let snapshotID { try bind(snapshotID, to: statement, at: 2) }
        else { sqlite3_bind_null(statement, 2) }
        try bind(reason, to: statement, at: 3)
        sqlite3_bind_int(statement, 4, needsSelection ? 1 : 0)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw PlocError.storageFailure }
    }

    public func search(_ input: String, requestsOnly: Bool = false, limit: Int = 100) throws -> [SearchResult] {
        try Task.checkCancellation()
        let query = SearchText.normalize(input.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !query.isEmpty, limit > 0 else { return [] }
        let database = try Database(directory: directory)
        // Pin generation, active pointers, FTS rows and raw evidence to one read snapshot.
        try database.execute("BEGIN")
        defer { try? database.execute("ROLLBACK") }
        let generation = try database.state("index_generation")
        guard generation > 0 else { return [] }
        // FTS is a candidate accelerator; literal NFC ranges always decide the final matches.
        // Non-ASCII case folding differs between Foundation and SQLite, so those queries scan.
        let useFTS = try database.state("fts_available") == 1 && query.unicodeScalars.count >= 3 &&
            query.unicodeScalars.allSatisfy { ($0.isASCII && $0.value >= 32) || (0xAC00...0xD7A3).contains($0.value) }
        let statement = try database.prepare("""
            SELECT p.snapshot_id,p.event_id,p.part_index,p.normalized_text,t.thread_id,s.summary
            FROM passages p JOIN threads t ON t.active_snapshot_id=p.snapshot_id
            JOIN snapshots s ON s.id=p.snapshot_id
            \(useFTS ? "JOIN passages_fts f ON f.rowid=p.id" : "")
            WHERE p.generation=? \(useFTS ? "AND passages_fts MATCH ?" : "")
            \(requestsOnly ? "AND p.kind='UserMessage'" : "")
            ORDER BY t.thread_id,p.event_order,p.part_index
            """)
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, Int64(generation))
        if useFTS { try bind("\"" + query.replacingOccurrences(of: "\"", with: "\"\"") + "\"", to: statement, at: 2) }
        var grouped: [String: (snapshot: Snapshot, count: Int, matches: [SearchMatch])] = [:]
        var order: [String] = []
        var loadedCache: LoadedSnapshot?
        var cachedEvents: [String: EvidenceEvent] = [:]
        while true {
            try Task.checkCancellation()
            let code = sqlite3_step(statement)
            if code == SQLITE_DONE { break }
            guard code == SQLITE_ROW else { throw PlocError.storageFailure }
            let text = columnText(statement, 3)
            let matched = try SearchText.matches(in: text, query: query)
            guard matched.count > 0 else { continue }
            let ranges = matched.ranges
            let snapshotID = columnText(statement, 0), threadID = columnText(statement, 4)
            if grouped[threadID] == nil {
                guard order.count < min(limit, 1000) else { continue }
                grouped[threadID] = (try decodeSummary(blob(statement, column: 5)), 0, [])
                order.append(threadID)
            }
            if loadedCache?.snapshot.id != snapshotID {
                loadedCache = try find(snapshotID, database: database)
                cachedEvents = Dictionary(uniqueKeysWithValues: (loadedCache?.inspection.events ?? []).map { ($0.id, $0) })
            }
            guard let loaded = loadedCache, loaded.snapshot.threadKey == threadID,
                  let event = cachedEvents[columnText(statement, 1)],
                  event.sourceKind == loaded.snapshot.sourceKind,
                  !requestsOnly || event.kind == "UserMessage" else { throw PlocError.corruptEvidence }
            guard sqlite3_column_type(statement, 2) == SQLITE_INTEGER,
                  let partIndex = Int(exactly: sqlite3_column_int64(statement, 2)),
                  event.textParts.indices.contains(partIndex),
                  SearchText.normalize(event.textParts[partIndex]).utf8.elementsEqual(text.utf8) else { throw PlocError.corruptEvidence }
            grouped[threadID]!.count += matched.count
            guard grouped[threadID]!.matches.count < 3 else { continue }
            for range in ranges.prefix(3 - grouped[threadID]!.matches.count) {
                let anchor = try EvidenceAnchor.make(snapshotID: snapshotID, raw: loaded.raw, event: event,
                                                     partIndex: partIndex, normalizedUTF8Range: range, verifiedSnapshotDigest: loaded.inspection.inputDigest)
                grouped[threadID]!.matches.append(SearchMatch(id: anchor.id, eventID: event.id,
                                                             excerpt: SearchText.excerpt(text, range: range), anchor: anchor))
            }
        }
        return order.compactMap { threadID in
            guard let group = grouped[threadID] else { return nil }
            return SearchResult(threadID: threadID, snapshotID: group.snapshot.id, generation: generation,
                                title: group.snapshot.sourceName, limitations: group.snapshot.limitations,
                                matchCount: group.count, matches: group.matches)
        }.sorted { $0.matchCount > $1.matchCount }
    }
}
