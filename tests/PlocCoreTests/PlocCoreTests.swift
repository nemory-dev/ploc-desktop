import Foundation
import CSQLite
import Testing
@testable import PlocCore

private let fixtureURL = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("tests/fixtures/paginated.jsonl")

private func fixture() throws -> Data { try Data(contentsOf: fixtureURL) }
private func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@Test func fixtureEvidenceMatchesExactUTF8Records() throws {
    let data = try fixture()
    let result = try JSONLReader.parse(data)
    #expect(result.events.count == 3)
    #expect(result.counts.rawRecords == 7)
    #expect(result.counts.ignored == 4)
    #expect(result.limitations.isEmpty)
    #expect(result.events[0].textParts == ["합성 요청: 기존 공개 API를 유지해 주세요."])
    #expect(result.events[2].textParts == ["합성 응답: 변경 내용을 확인했습니다."])
    for event in result.events {
        let raw = try result.rawRecord(for: event.id, in: data)
        #expect(raw.contains("item_completed"))
        #expect(event.locator.line >= 4)
        #expect(Data(raw.utf8).count == event.locator.length)
    }
    var altered = data
    altered[altered.startIndex] = 32
    #expect(throws: PlocError.corruptEvidence) { try result.rawRecord(for: result.events[0].id, in: altered) }
}

@Test func partialRecordsAndUnknownItemsAreReported() throws {
    var data = try fixture()
    data.append(Data("{\"type\":\"future_record\"}\n{bad}\n{unfinished".utf8))
    let result = try JSONLReader.parse(data)
    #expect(result.events.count == 3)
    #expect(result.counts.rawRecords == 10)
    #expect(result.counts.unsupported == 1)
    #expect(result.counts.errors == 1)
    #expect(result.counts.incomplete == 1)
    #expect(result.limitations.contains("incomplete_tail"))
}

@Test func fractionalBooleanAndRoundedTimestampsAreRejected() throws {
    let text = String(decoding: try fixture(), as: UTF8.self)
    for value in ["2000.0", "2000.0000000000001", "2e3", "true", "-1"] {
        let result = try JSONLReader.parse(Data(text.replacingOccurrences(of: "\"completed_at_ms\":2000", with: "\"completed_at_ms\":" + value).utf8))
        #expect(result.events.isEmpty)
        #expect(result.counts.errors == 3)
    }
}

private func executeSQL(_ directory: URL, _ sql: String) throws {
    var database: OpaquePointer?
    let status = sqlite3_open(directory.appendingPathComponent("snapshots.sqlite").path, &database)
    defer { sqlite3_close(database) }
    #expect(status == SQLITE_OK)
    #expect(sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK)
}

@Test func databaseWriteFailureRollsBackAndDeletionFailureKeepsRecords() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    _ = try await store.importFile(fixtureURL)
    try executeSQL(directory, "CREATE TRIGGER fail_insert BEFORE INSERT ON snapshots BEGIN SELECT RAISE(ABORT, 'synthetic failure'); END")
    var data = try fixture()
    data.append(Data("{}\n".utf8))
    let changed = directory.appendingPathComponent("changed.jsonl")
    try data.write(to: changed)
    await #expect(throws: PlocError.storageFailure) { try await store.importFile(changed) }
    #expect(try await store.list().count == 1)
    try executeSQL(directory, "CREATE TRIGGER fail_delete BEFORE DELETE ON snapshots BEGIN SELECT RAISE(ABORT, 'synthetic failure'); END")
    await #expect(throws: PlocError.storageFailure) { try await store.deleteAll() }
    #expect(try await store.list().count == 1)
}

@Test func corruptRawAndFutureSchemaAreRefused() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    let imported = try await store.importFile(fixtureURL)
    try executeSQL(directory, "UPDATE snapshots SET raw = X'7b7d'")
    await #expect(throws: PlocError.corruptEvidence) { try await store.load(imported.snapshot.id) }
    try executeSQL(directory, "PRAGMA user_version = 3")
    await #expect(throws: PlocError.unsupportedDatabase) { try await store.list() }
    await #expect(throws: PlocError.unsupportedDatabase) { try await store.deleteAll() }
}

@Test func duplicateRevisionAndReturnToEarlierContentRemainDistinct() throws {
    let lines = String(decoding: try fixture(), as: UTF8.self).split(separator: "\n").map(String.init)
    let first = lines[3]
    let second = first.replacingOccurrences(of: "기존 공개 API", with: "새 공개 API")
    let data = Data(([lines[0], first, first, second, first, first].joined(separator: "\n") + "\n").utf8)
    let result = try JSONLReader.parse(data)
    #expect(result.events.count == 3)
    #expect(Set(result.events.map(\.id)).count == 3)
    #expect(result.counts.duplicates == 2)
    #expect(result.events[2].supersedes == result.events[1].id)
}

@Test func rejectsUnsupportedMetadataAndSizeLimits() throws {
    let text = String(decoding: try fixture(), as: UTF8.self)
    #expect(throws: PlocError.unsupportedVersion) {
        try JSONLReader.parse(Data(text.replacingOccurrences(of: "0.158.0-alpha.2", with: "future").utf8))
    }
    #expect(throws: PlocError.invalidMetadata) { try JSONLReader.parse(Data()) }
    #expect(throws: PlocError.fileTooLarge) { try JSONLReader.parse(try fixture(), maxFileBytes: 100) }
    #expect(throws: PlocError.recordTooLarge) { try JSONLReader.parse(try fixture(), maxRecordBytes: 100) }
}

@Test func cancellationStopsParsing() async throws {
    let worker = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try JSONLReader.parse(try fixture())
    }
    await #expect(throws: CancellationError.self) { try await worker.value }
}

@Test func fileSelectionRejectsSymlinksAndMissingFiles() throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let link = directory.appendingPathComponent("link.jsonl")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: fixtureURL)
    #expect(throws: PlocError.unreadableFile) { try JSONLReader.readFile(link) }
    #expect(throws: PlocError.unreadableFile) { try JSONLReader.readFile(directory.appendingPathComponent("missing")) }
    #expect(try JSONLReader.readFile(fixtureURL) == fixture())
}

@Test func storageRoundTripDedupRestartAndDeletePreserveSource() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let data = try fixture()
    let store = SnapshotStore(directory: directory)
    let first = try await store.importFile(fixtureURL)
    let renamed = directory.appendingPathComponent("renamed.jsonl")
    try data.write(to: renamed)
    let second = try await store.importFile(renamed)
    #expect(!first.duplicate)
    #expect(second.duplicate)
    #expect(first.snapshot.id == second.snapshot.id)
    let restarted = SnapshotStore(directory: directory)
    let snapshots = try await restarted.list()
    #expect(snapshots.count == 1)
    let loaded = try await restarted.load(first.snapshot.id)
    #expect(loaded.raw == data)
    #expect(loaded.inspection.events.count == 3)
    await #expect(throws: PlocError.notFound) { try await restarted.load("missing") }
    try await restarted.deleteAll()
    #expect(try await store.list().isEmpty)
    #expect(try fixture() == data)
    #expect(try await restarted.list().isEmpty)
    let databaseBytes = try Data(contentsOf: directory.appendingPathComponent("snapshots.sqlite"))
    #expect(databaseBytes.range(of: Data("합성 요청".utf8)) == nil)
    #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("snapshots.sqlite-journal").path))
}

@Test func inheritedUnknownContentAndInProgressTurnsStayVisible() throws {
    let lines = String(decoding: try fixture(), as: UTF8.self).split(separator: "\n").map(String.init)
    let inherited = lines[3].replacingOccurrences(of: "01990000-0000-7000-8000-000000000020", with: "parent-thread")
    let unknown = lines[4].replacingOccurrences(of: "CommandExecution", with: "Extension")
    let result = try JSONLReader.parse(Data(([lines[0], lines[1], inherited, unknown].joined(separator: "\n") + "\n").utf8))
    #expect(result.events.count == 2)
    #expect(result.events[0].inherited)
    #expect(result.events[1].kind == "unsupported")
    #expect(result.counts.unsupported == 1)
    #expect(result.counts.rawRecords == 4)
    #expect(result.limitations.contains("inherited_history"))
    #expect(result.limitations.contains("in_progress_turn"))
}

@Test func failureAndCancellationDoNotPublishSnapshots() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    _ = try await store.importFile(fixtureURL)
    let invalid = directory.appendingPathComponent("invalid.jsonl")
    try Data("invalid".utf8).write(to: invalid)
    await #expect(throws: PlocError.invalidMetadata) { try await store.importFile(invalid) }
    let worker = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await store.importFile(fixtureURL)
    }
    await #expect(throws: CancellationError.self) { try await worker.value }
    #expect(try await store.list().count == 1)
}

@Test func changedInputIsSeparateSnapshotAndCorruptDatabaseIsNotReset() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    _ = try await store.importFile(fixtureURL)
    let changed = directory.appendingPathComponent("changed.jsonl")
    var data = try fixture()
    data.append(Data("{\"type\":\"future\"}\n".utf8))
    try data.write(to: changed)
    #expect(try await !store.importFile(changed).duplicate)
    #expect(try await store.list().count == 2)
    let brokenDirectory = directory.appendingPathComponent("broken")
    try FileManager.default.createDirectory(at: brokenDirectory, withIntermediateDirectories: true)
    let database = brokenDirectory.appendingPathComponent("snapshots.sqlite")
    let corrupt = Data("not a database".utf8)
    try corrupt.write(to: database)
    let brokenStore = SnapshotStore(directory: brokenDirectory)
    await #expect(throws: PlocError.storageFailure) { try await brokenStore.list() }
    #expect(try Data(contentsOf: database) == corrupt)
}
