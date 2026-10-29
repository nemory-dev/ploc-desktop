import CSQLite
import Foundation
import Testing
@testable import PlocCore

private let migrationFixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("fixtures/paginated.jsonl")

private func migrationDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}
private func migrationSQL(_ directory: URL, _ body: (OpaquePointer) throws -> Void) throws {
    var database: OpaquePointer?
    guard sqlite3_open(directory.appendingPathComponent("snapshots.sqlite").path, &database) == SQLITE_OK,
          let database else { throw PlocError.storageFailure }
    defer { sqlite3_close(database) }
    try body(database)
}
private func sql(_ database: OpaquePointer, _ text: String) throws {
    guard sqlite3_exec(database, text, nil, nil, nil) == SQLITE_OK else { throw PlocError.storageFailure }
}
private func v1(_ directory: URL, raws: [Data]) throws -> [String] {
    var ids: [String] = []
    try migrationSQL(directory) { database in
        try sql(database, "CREATE TABLE snapshots(id TEXT PRIMARY KEY NOT NULL,adapter_version TEXT NOT NULL,imported_at REAL NOT NULL,summary BLOB NOT NULL,raw BLOB NOT NULL); PRAGMA user_version=1")
        for raw in raws {
            let inspection = try JSONLReader.parse(raw)
            let id = digest(Data((JSONLReader.adapterVersion + ":" + inspection.inputDigest).utf8))
            let snapshot = Snapshot(id: id, sourceName: "synthetic.jsonl", importedAt: Date(), sourceVersion: inspection.sourceVersion,
                threadID: inspection.threadID, eventCount: inspection.events.count, limitations: inspection.limitations)
            let summary = try JSONEncoder().encode(snapshot)
            var statement: OpaquePointer?
            #expect(sqlite3_prepare_v2(database, "INSERT INTO snapshots VALUES (?,?,0,?,?)", -1, &statement, nil) == SQLITE_OK)
            guard let statement else { throw PlocError.storageFailure }
            defer { sqlite3_finalize(statement) }
            try bind(id, to: statement, at: 1)
            try bind(JSONLReader.adapterVersion, to: statement, at: 2)
            try bind(summary, to: statement, at: 3)
            try bind(raw, to: statement, at: 4)
            #expect(sqlite3_step(statement) == SQLITE_DONE)
            ids.append(id)
        }
    }
    return ids
}
private func userVersion(_ directory: URL) throws -> Int32 {
    var value: Int32 = -1
    try migrationSQL(directory) { database in
        var statement: OpaquePointer?
        #expect(sqlite3_prepare_v2(database, "PRAGMA user_version", -1, &statement, nil) == SQLITE_OK)
        defer { sqlite3_finalize(statement) }
        #expect(sqlite3_step(statement) == SQLITE_ROW)
        value = sqlite3_column_int(statement, 0)
    }
    return value
}

@Test func v1MigrationPreservesRawAndOnlyPublishesVerifiedLineage() async throws {
    let directory = try migrationDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let original = try Data(contentsOf: migrationFixture)
    let appended = original + Data("{\"type\":\"turn_context\"}\n".utf8)
    let ids = try v1(directory, raws: [appended, original])
    let store = SnapshotStore(directory: directory)
    #expect(try await store.list().count == 2)
    #expect(try userVersion(directory) == 2)
    #expect(try await store.load(ids[0]).raw == appended)
    #expect(try await store.search("공개").isEmpty)
    try await store.prepareSearchIndex()
    #expect(try await store.search("공개").first?.snapshotID == ids[0])
    #expect(try await store.load(ids[1]).raw == original)
}

@Test func ambiguousV1MigrationExcludesThreadUntilUserChoosesRevision() async throws {
    let directory = try migrationDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let original = try Data(contentsOf: migrationFixture)
    let rewritten = Data(String(decoding: original, as: UTF8.self).replacingOccurrences(of: "기존 공개 API", with: "분기된 API").utf8)
    let ids = try v1(directory, raws: [original, rewritten])
    let store = SnapshotStore(directory: directory)
    try await store.prepareSearchIndex()
    #expect(try await store.search("API").isEmpty)
    #expect(try await store.threadSelections().first?.needsSelection == true)
    #expect(try await store.threadSelections().first?.activeSnapshotID == nil)
    try await store.selectActiveSnapshot(ids[1])
    #expect(try await store.search("분기된").first?.snapshotID == ids[1])
}

@Test func migrationFailureRollsBackSchemaAndRawWithoutBackup() async throws {
    let directory = try migrationDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let raw = try Data(contentsOf: migrationFixture)
    let ids = try v1(directory, raws: [raw])
    try migrationSQL(directory) { try sql($0, "CREATE TABLE passages(synthetic INTEGER)") }
    let store = SnapshotStore(directory: directory)
    await #expect(throws: PlocError.storageFailure) { try await store.list() }
    #expect(try userVersion(directory) == 1)
    try migrationSQL(directory) { database in
        var statement: OpaquePointer?
        #expect(sqlite3_prepare_v2(database, "SELECT COUNT(*) FROM sqlite_master WHERE name='threads'", -1, &statement, nil) == SQLITE_OK)
        #expect(sqlite3_step(statement) == SQLITE_ROW)
        #expect(sqlite3_column_int(statement, 0) == 0)
        sqlite3_finalize(statement)
        try sql(database, "DROP TABLE passages")
    }
    #expect(try await store.load(ids[0]).raw == raw)
}

@Test func failedReindexKeepsPublishedGenerationAndRestartRetries() async throws {
    let directory = try migrationDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    _ = try await store.importFile(migrationFixture)
    let before = try await store.search("공개")
    try migrationSQL(directory) { try sql($0, "CREATE TRIGGER fail_index BEFORE INSERT ON passages BEGIN SELECT RAISE(ABORT,'synthetic'); END") }
    await #expect(throws: PlocError.storageFailure) { try await store.rebuildSearchIndex() }
    #expect(try await store.search("공개").first?.generation == before.first?.generation)
    try migrationSQL(directory) { try sql($0, "DROP TRIGGER fail_index") }
    let restarted = SnapshotStore(directory: directory)
    try await restarted.rebuildSearchIndex()
    #expect(try await restarted.search("공개").first!.generation > before.first!.generation)
}

@Test func cancelledReindexDoesNotPublishAndFailedImportKeepsSearch() async throws {
    let directory = try migrationDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    _ = try await store.importFile(migrationFixture)
    let before = try await store.search("공개")
    let worker = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        try await store.rebuildSearchIndex()
    }
    await #expect(throws: CancellationError.self) { try await worker.value }
    #expect(try await store.search("공개").first?.generation == before.first?.generation)
    try migrationSQL(directory) { try sql($0, "CREATE TRIGGER fail_index BEFORE INSERT ON passages BEGIN SELECT RAISE(ABORT,'synthetic'); END") }
    let extended = directory.appendingPathComponent("extended.jsonl")
    try (Data(contentsOf: migrationFixture) + Data("{\"type\":\"turn_context\"}\n".utf8)).write(to: extended)
    await #expect(throws: PlocError.storageFailure) { try await store.importFile(extended) }
    #expect(try await store.list().count == 1)
    #expect(try await store.search("공개").first?.snapshotID == before.first?.snapshotID)
}

@Test func concurrentStoreRebuildsPublishOnlyOneCompleteGeneration() async throws {
    let directory = try migrationDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    let text = try String(contentsOf: migrationFixture, encoding: .utf8)
    for index in 0..<12 {
        let input = directory.appendingPathComponent("sample-\(index).jsonl")
        let source = text.replacingOccurrences(of: "01990000-0000-7000-8000-000000000020", with: UUID().uuidString)
        try Data(source.utf8).write(to: input)
        _ = try await store.importFile(input)
    }
    let other = SnapshotStore(directory: directory)
    let first = Task {
        do { try await store.rebuildSearchIndex(); return true }
        catch is CancellationError { return false }
    }
    let second = Task {
        do { try await other.rebuildSearchIndex(); return true }
        catch is CancellationError { return false }
    }
    let outcomes = try await [first.value, second.value]
    #expect(outcomes.contains(true))
    let results = try await store.search("공개")
    #expect(results.count == 12)
    #expect(Set(results.map(\.generation)).count == 1)
    #expect(try await other.search("확인").count == 12)
}

@Test func databaseOpeningWaitsForConcurrentWriterBeforeReadingSchemaVersion() async throws {
    let directory = try migrationDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    _ = try Database(directory: directory)
    let started = DispatchSemaphore(value: 0)
    let finished = DispatchSemaphore(value: 0)
    var reader: Task<Int, Error>?
    try migrationSQL(directory) { writer in
        try sql(writer, "BEGIN EXCLUSIVE")
        defer { try? sql(writer, "ROLLBACK") }
        reader = Task.detached {
            defer { finished.signal() }
            started.signal()
            return try Database(directory: directory).integer("PRAGMA user_version")
        }
        started.wait()
        #expect(finished.wait(timeout: .now() + 0.2) == .timedOut)
        try sql(writer, "COMMIT")
    }
    #expect(try await reader?.value == 2)
}
