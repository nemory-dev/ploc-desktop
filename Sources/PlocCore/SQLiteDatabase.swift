import CSQLite
import Darwin
import Foundation

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

func bind(_ value: String, to statement: OpaquePointer, at index: Int32) throws {
    guard value.utf8.count <= Int(Int32.max),
          value.withCString({ sqlite3_bind_text(statement, index, $0, Int32(value.utf8.count), sqliteTransient) }) == SQLITE_OK else {
        throw PlocError.storageFailure
    }
}

func bind(_ value: Data, to statement: OpaquePointer, at index: Int32) throws {
    guard value.count <= Int(Int32.max) else { throw PlocError.storageFailure }
    let code = value.withUnsafeBytes { sqlite3_bind_blob(statement, index, $0.baseAddress, Int32(value.count), sqliteTransient) }
    guard code == SQLITE_OK else { throw PlocError.storageFailure }
}

func blob(_ statement: OpaquePointer, column: Int32, maximum: Int = 1024 * 1024) throws -> Data {
    let count = Int(sqlite3_column_bytes(statement, column))
    guard count > 0, count <= maximum, let bytes = sqlite3_column_blob(statement, column) else {
        throw PlocError.corruptEvidence
    }
    return Data(bytes: bytes, count: count)
}

func columnText(_ statement: OpaquePointer, _ column: Int32) -> String {
    guard let bytes = sqlite3_column_text(statement, column) else { return "" }
    let count = Int(sqlite3_column_bytes(statement, column))
    return String(decoding: UnsafeBufferPointer(start: bytes, count: count), as: UTF8.self)
}

func decodeSummary(_ data: Data) throws -> Snapshot {
    do { return try JSONDecoder().decode(Snapshot.self, from: data) }
    catch { throw PlocError.corruptEvidence }
}

/// SQLite FULLMUTEX serializes connection calls. Statements never escape a synchronous
/// store operation, and every indexing transaction is closed before the actor yields.
/// This C API wrapper has no Swift mutable state after initialization.
final class Database: @unchecked Sendable {
    private var handle: OpaquePointer?

    init(directory: URL) throws {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        } catch { throw PlocError.storageFailure }
        guard let resolved = realpath(directory.path, nil) else { throw PlocError.storageFailure }
        let filePath = String(cString: resolved) + "/snapshots.sqlite"
        free(resolved)
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX | SQLITE_OPEN_NOFOLLOW
        guard sqlite3_open_v2(filePath, &handle, flags, nil) == SQLITE_OK else {
            sqlite3_close(handle); handle = nil
            throw PlocError.storageFailure
        }
        do {
            // Opening/schema reads also contend with another connection's commit lock.
            sqlite3_busy_timeout(handle, 2000)
            let version = try integer("PRAGMA user_version")
            guard (0...2).contains(version) else { throw PlocError.unsupportedDatabase }
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: filePath)
            try execute("PRAGMA journal_mode = DELETE")
            try execute("PRAGMA synchronous = FULL")
            try execute("PRAGMA temp_store = MEMORY")
            try execute("PRAGMA foreign_keys = ON")
            if version < 2 { try migrate() }
        } catch {
            sqlite3_close(handle); handle = nil
            throw (error as? PlocError) ?? PlocError.storageFailure
        }
    }

    deinit { sqlite3_close(handle) }

    private func migrate() throws {
        try transaction {
            // Recheck after taking the write lock, so two app instances cannot migrate twice.
            let version = try integer("PRAGMA user_version")
            guard version < 2 else { return }
            try execute("""
                CREATE TABLE IF NOT EXISTS snapshots (
                    id TEXT PRIMARY KEY NOT NULL, adapter_version TEXT NOT NULL,
                    imported_at REAL NOT NULL, summary BLOB NOT NULL, raw BLOB NOT NULL
                );
                CREATE TABLE threads (
                    thread_id TEXT PRIMARY KEY NOT NULL,
                    active_snapshot_id TEXT REFERENCES snapshots(id),
                    selection_reason TEXT NOT NULL,
                    needs_selection INTEGER NOT NULL DEFAULT 0
                );
                CREATE TABLE evidence_anchors (
                    id TEXT PRIMARY KEY NOT NULL,
                    snapshot_id TEXT NOT NULL REFERENCES snapshots(id), data BLOB NOT NULL
                );
                CREATE TABLE passages (
                    id INTEGER PRIMARY KEY,
                    snapshot_id TEXT NOT NULL REFERENCES snapshots(id),
                    event_id TEXT NOT NULL, part_index INTEGER NOT NULL,
                    event_order INTEGER NOT NULL, kind TEXT NOT NULL,
                    normalized_text TEXT NOT NULL,
                    anchor_id TEXT NOT NULL REFERENCES evidence_anchors(id),
                    generation INTEGER NOT NULL,
                    UNIQUE(generation, snapshot_id, event_id, part_index)
                );
                CREATE INDEX passages_generation ON passages(generation, snapshot_id);
                CREATE TABLE app_state (key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL);
                INSERT INTO app_state VALUES ('index_generation', '0'), ('data_revision', '0');
                """)
            // FTS5/trigram is optional: identical literal matching remains available without it.
            do {
                try execute("CREATE VIRTUAL TABLE passages_fts USING fts5(normalized_text, content='passages', content_rowid='id', tokenize='trigram')")
            } catch {
                guard sqlite3_errcode(handle) == SQLITE_ERROR,
                      let message = sqlite3_errmsg(handle),
                      String(cString: message).contains("no such module") || String(cString: message).contains("no such tokenizer") else { throw error }
                try setState("fts_available", 0)
            }
            if try state("fts_available", default: 1) == 1 {
                try execute("""
                    CREATE TRIGGER passages_insert AFTER INSERT ON passages BEGIN
                        INSERT INTO passages_fts(rowid, normalized_text) VALUES (new.id, new.normalized_text);
                    END;
                    CREATE TRIGGER passages_delete AFTER DELETE ON passages BEGIN
                        INSERT INTO passages_fts(passages_fts, rowid, normalized_text) VALUES ('delete', old.id, old.normalized_text);
                    END;
                    """)
                try setState("fts_available", 1)
            }
            try Task.checkCancellation()
            try execute("PRAGMA user_version = 2")
        }
    }

    func transaction<T>(_ body: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE")
        var committed = false
        defer { if !committed { try? execute("ROLLBACK") } }
        let result = try body()
        try Task.checkCancellation()
        try execute("COMMIT")
        committed = true
        return result
    }

    func execute(_ sql: String) throws {
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw PlocError.storageFailure }
    }
    func prepare(_ sql: String) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            sqlite3_finalize(statement)
            throw PlocError.storageFailure
        }
        return statement
    }
    func integer(_ sql: String) throws -> Int {
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { throw PlocError.storageFailure }
        return Int(sqlite3_column_int64(statement, 0))
    }
    func state(_ key: String, default fallback: Int = 0) throws -> Int {
        let statement = try prepare("SELECT value FROM app_state WHERE key = ?")
        defer { sqlite3_finalize(statement) }
        try bind(key, to: statement, at: 1)
        let code = sqlite3_step(statement)
        if code == SQLITE_DONE { return fallback }
        guard code == SQLITE_ROW, let value = Int(columnText(statement, 0)) else { throw PlocError.corruptEvidence }
        return value
    }
    func setState(_ key: String, _ value: Int) throws {
        let statement = try prepare("INSERT INTO app_state(key,value) VALUES (?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value")
        defer { sqlite3_finalize(statement) }
        try bind(key, to: statement, at: 1)
        try bind(String(value), to: statement, at: 2)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw PlocError.storageFailure }
    }
}
