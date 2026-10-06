import Foundation
import PlocCore
import Testing
@testable import PlocDesktop

private let reviewFixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("fixtures/paginated.jsonl")

private func reviewDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}

private enum ReviewWaitError: Error { case timedOut }

@MainActor
private func waitForReview(_ condition: @MainActor () async throws -> Bool) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(5))
    while clock.now < deadline {
        if try await condition() { return }
        try await Task.sleep(for: .milliseconds(10))
    }
    throw ReviewWaitError.timedOut
}

@Test @MainActor func reviewSearchKeepsLatestQueryAndClearsPendingResults() async throws {
    let directory = try reviewDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    _ = try await store.importFile(reviewFixture)
    let model = ReviewModel(store: store)
    await model.start()
    model.query = "공개"
    model.query = "변경"
    #expect(model.searchResults.isEmpty)
    #expect(model.isSearching)
    try await waitForReview { !model.isSearching }
    let result = try #require(model.searchResults.first)
    #expect(result.matches.first?.excerpt.contains("【변경】") == true)
    #expect(model.searchError == nil)

    model.requestsOnly = true
    #expect(model.searchResults.isEmpty)
    try await waitForReview { !model.isSearching }
    #expect(model.searchResults.isEmpty)
    #expect(model.searchError == nil)

    model.query = "공개"
    model.searchNow()
    model.query = ""
    #expect(!model.isSearching)
    #expect(model.searchResults.isEmpty)
    // Let the canceled request pass its debounce deadline; it must not republish a result.
    try await Task.sleep(for: .milliseconds(250))
    #expect(model.searchResults.isEmpty)
    #expect(model.searchError == nil)
    await model.deleteAll()
}

@Test @MainActor func reviewHitAndReturnPreserveSearchThenRestoreReadingPosition() async throws {
    let directory = try reviewDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    _ = try await store.importFile(reviewFixture)
    let model = ReviewModel(store: store)
    await model.start()
    model.query = "변경"
    try await waitForReview { !model.isSearching }
    let result = try #require(model.searchResults.first)
    let match = try #require(result.matches.first)
    model.open(result, match: match)
    try await waitForReview { model.loaded?.snapshot.id == result.snapshotID }
    #expect(model.targetEventID == match.eventID)
    #expect(model.targetAnchor == match.anchor)
    #expect(!model.showSearch)
    model.returnToSearch()
    #expect(model.query == "변경")
    #expect(model.searchResults.first?.matches.first?.anchor == match.anchor)
    #expect(model.selectedResultID == result.id)

    model.open(result, match: match)
    try await waitForReview {
        let state = try await store.readingState()
        return state?.snapshotID == result.snapshotID && state?.eventID == match.eventID
    }
    let restarted = ReviewModel(store: SnapshotStore(directory: directory))
    await restarted.start()
    #expect(restarted.query == "변경")
    #expect(restarted.loaded?.snapshot.id == result.snapshotID)
    #expect(restarted.readingEventID == match.eventID)
    #expect(!restarted.showSearch)
    // Re-entering the view must not apply the old persisted state again.
    restarted.query = "공개"
    await restarted.start()
    #expect(restarted.query == "공개")
    #expect(restarted.showSearch)
    await restarted.deleteAll()
}

@Test @MainActor func reviewMissingRestoreTargetExplainsFallbackAndStillAllowsReading() async throws {
    let directory = try reviewDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    let imported = try await store.importFile(reviewFixture)
    try await store.saveReadingState(ReadingState(snapshotID: "missing-snapshot", eventID: "missing-event",
                                                query: "공개", requestsOnly: true))
    let missingSnapshot = ReviewModel(store: store)
    await missingSnapshot.start()
    #expect(missingSnapshot.showSearch)
    #expect(missingSnapshot.loaded == nil)
    #expect(missingSnapshot.query == "공개")
    #expect(missingSnapshot.requestsOnly)
    #expect(missingSnapshot.notice?.contains("이전에 읽던 기록이 없어") == true)
    // Finish its search before opening another model against the same synthetic store.
    try await waitForReview { !missingSnapshot.isSearching }

    try await store.saveReadingState(ReadingState(snapshotID: imported.snapshot.id, eventID: "missing-event"))
    let missingEvent = ReviewModel(store: store)
    await missingEvent.start()
    #expect(missingEvent.loaded?.snapshot.id == imported.snapshot.id)
    #expect(missingEvent.targetEventID == nil)
    #expect(missingEvent.readingEventID == nil)
    #expect(missingEvent.notice?.contains("이전에 읽던 메시지가 없어") == true)
    #expect(missingEvent.errorMessage == nil)
    await missingEvent.deleteAll()
}

@Test @MainActor func reviewDeletionCancelsPendingSearchAndReadingStateWrites() async throws {
    let directory = try reviewDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SnapshotStore(directory: directory)
    let imported = try await store.importFile(reviewFixture)
    let model = ReviewModel(store: store)
    await model.start()
    model.browse(imported.snapshot.id)
    try await waitForReview { model.loaded?.snapshot.id == imported.snapshot.id }
    model.query = "공개"
    model.savePosition()
    await model.deleteAll()
    #expect(model.snapshots.isEmpty)
    #expect(model.loaded == nil)
    #expect(model.query.isEmpty)
    #expect(model.searchResults.isEmpty)
    #expect(model.selectedID == nil)
    #expect(model.targetAnchor == nil)
    #expect(!model.isSearching)
    #expect(!model.needsDeletionRetry)
    // Both canceled timers would have fired by now if deletion had not invalidated them.
    try await Task.sleep(for: .milliseconds(250))
    #expect(try await store.list().isEmpty)
    #expect(try await store.readingState() == nil)
    #expect(model.searchResults.isEmpty)
    #expect(model.errorMessage == nil)
}
