import CSQLite
import Darwin
import Foundation

/// Each operation opens and closes its connection on this actor, off the UI executor.
public actor SnapshotStore {
    public let directory: URL
    var indexingTask: Task<Void, Error>?

    public init(directory: URL) { self.directory = directory }

    public func list() throws -> [Snapshot] {
        try Task.checkCancellation()
        let database = try Database(directory: directory)
        let statement = try database.prepare("SELECT summary FROM snapshots ORDER BY imported_at DESC, id")
        defer { sqlite3_finalize(statement) }
        var result: [Snapshot] = []
        while true {
            try Task.checkCancellation()
            let code = sqlite3_step(statement)
            if code == SQLITE_DONE { break }
            guard code == SQLITE_ROW else { throw PlocError.storageFailure }
            result.append(try decodeSummary(blob(statement, column: 0)))
        }
        return result
    }

    public func importFile(_ url: URL) throws -> ImportResult {
        let raw = try JSONLReader.readFile(url)
        let inspection = try SourceReader.parse(raw)
        try Task.checkCancellation()
        let id = digest(Data((inspection.adapterVersion + ":" + inspection.inputDigest).utf8))
        let snapshot = Snapshot(
            id: id, sourceName: url.lastPathComponent, importedAt: Date(),
            sourceVersion: inspection.sourceVersion, threadID: inspection.threadID,
            eventCount: inspection.events.count, limitations: inspection.limitations, sourceKind: inspection.sourceKind
        )
        let summary = try JSONEncoder().encode(snapshot)
        let database = try Database(directory: directory)
        try prepareInitialIndex(database)
        try database.execute("BEGIN IMMEDIATE")
        var committed = false
        defer { if !committed { try? database.execute("ROLLBACK") } }
        if let existing = try find(id, database: database) {
            // Refuse to silently accept a corrupt existing snapshot as a duplicate.
            guard existing.raw == raw else { throw PlocError.corruptEvidence }
            try Task.checkCancellation()
            try database.execute("COMMIT")
            committed = true
            return ImportResult(snapshot: existing.snapshot, duplicate: true)
        }
        let statement = try database.prepare(
            "INSERT INTO snapshots (id, adapter_version, imported_at, summary, raw) VALUES (?, ?, ?, ?, ?)"
        )
        defer { sqlite3_finalize(statement) }
        try bind(id, to: statement, at: 1)
        try bind(inspection.adapterVersion, to: statement, at: 2)
        guard sqlite3_bind_double(statement, 3, snapshot.importedAt.timeIntervalSince1970) == SQLITE_OK else {
            throw PlocError.storageFailure
        }
        try bind(summary, to: statement, at: 4)
        try bind(raw, to: statement, at: 5)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw PlocError.storageFailure }
        let loaded = LoadedSnapshot(snapshot: snapshot, raw: raw, inspection: inspection)
        let generation = try database.state("index_generation")
        try index(loaded, generation: generation, database: database)
        try selectImported(loaded, database: database)
        try database.setState("data_revision", database.state("data_revision") + 1)
        try Task.checkCancellation()
        try database.execute("COMMIT")
        committed = true
        return ImportResult(snapshot: snapshot, duplicate: false)
    }

    public func load(_ id: String) throws -> LoadedSnapshot {
        try Task.checkCancellation()
        let database = try Database(directory: directory)
        guard let result = try find(id, database: database) else { throw PlocError.notFound }
        return result
    }

    public func originalRecord(in loaded: LoadedSnapshot, eventID: String) throws -> String {
        try Task.checkCancellation()
        return try loaded.inspection.rawRecord(for: eventID, in: loaded.raw)
    }

    public func deleteAll() throws {
        try Task.checkCancellation()
        let database = try Database(directory: directory)
        // SQLite overwrites deleted payload pages. VACUUM also rebuilds the empty DB.
        // This is logical local deletion, not a guarantee about SSD/OS backup copies.
        try database.execute("PRAGMA secure_delete = ON")
        try database.execute("BEGIN IMMEDIATE")
        var committed = false
        defer { if !committed { try? database.execute("ROLLBACK") } }
        try database.execute("DELETE FROM passages")
        if try database.state("fts_available") == 1 {
            try database.execute("INSERT INTO passages_fts(passages_fts) VALUES('rebuild')")
        }
        try database.execute("DELETE FROM evidence_anchors")
        try database.execute("DELETE FROM threads")
        try database.execute("DELETE FROM snapshots")
        try database.execute("DELETE FROM app_state WHERE key NOT IN ('index_generation','data_revision','fts_available')")
        try database.setState("data_revision", database.state("data_revision") + 1)
        try Task.checkCancellation()
        try database.execute("COMMIT")
        committed = true
        do { try database.execute("VACUUM") }
        catch { throw PlocError.deletionCleanupFailure }
    }

    func find(_ id: String, database: Database) throws -> LoadedSnapshot? {
        let statement = try database.prepare("SELECT adapter_version, summary, raw FROM snapshots WHERE id = ?")
        defer { sqlite3_finalize(statement) }
        try bind(id, to: statement, at: 1)
        let code = sqlite3_step(statement)
        if code == SQLITE_DONE { return nil }
        guard code == SQLITE_ROW else { throw PlocError.storageFailure }
        let adapter = columnText(statement, 0)
        guard [SourceKind.codex.adapterVersion, SourceKind.claudeCode.adapterVersion].contains(adapter) else {
            throw PlocError.unsupportedDatabase
        }
        let snapshot = try decodeSummary(blob(statement, column: 1))
        let raw = try blob(statement, column: 2, maximum: JSONLReader.maxFileBytes)
        guard digest(Data((adapter + ":" + digest(raw)).utf8)) == id else {
            throw PlocError.corruptEvidence
        }
        let inspection = try SourceReader.parse(raw, adapterVersion: adapter)
        guard snapshot.id == id, snapshot.sourceVersion == inspection.sourceVersion,
              snapshot.threadID == inspection.threadID, snapshot.sourceKind == inspection.sourceKind, snapshot.eventCount == inspection.events.count,
              snapshot.limitations == inspection.limitations else { throw PlocError.corruptEvidence }
        return LoadedSnapshot(snapshot: snapshot, raw: raw, inspection: inspection)
    }
}
