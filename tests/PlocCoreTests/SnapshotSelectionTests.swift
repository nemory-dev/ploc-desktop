import Foundation
import Testing
@testable import PlocCore

private let selectionThreadID = "01990000-0000-7000-8000-000000000020"

private func selectionMetadata(threadID: String = selectionThreadID) -> String {
    "{\"type\":\"session_meta\",\"payload\":{\"id\":\"\(threadID)\",\"cli_version\":\"0.158.0-alpha.2\",\"history_mode\":\"paginated\"}}\n"
}

private func selectionMessage(id: String, text: String, timestamp: Int = 2000,
                              kind: String = "UserMessage") -> String {
    "{\"type\":\"event_msg\",\"payload\":{\"type\":\"item_completed\",\"thread_id\":\"\(selectionThreadID)\",\"turn_id\":\"turn-1\",\"completed_at_ms\":\(timestamp),\"item\":{\"type\":\"\(kind)\",\"id\":\"\(id)\",\"content\":[{\"type\":\"text\",\"text\":\"\(text)\"}]}}}\n"
}

private func selectionRevision(_ id: String, _ raw: String) throws -> SnapshotRevision {
    let data = Data(raw.utf8)
    return SnapshotRevision(id: id, raw: data, inspection: try JSONLReader.parse(data))
}

private func selectionBase() -> String {
    selectionMetadata() + selectionMessage(id: "first", text: "합성 요청")
}

@Test func selectionIdenticalRawPreservesPartialRevisionIdentity() throws {
    let raw = selectionBase() + "{unfinished"
    let current = try selectionRevision("current", raw)
    let incoming = try selectionRevision("incoming", raw)
    #expect(SnapshotSelection.relationship(current: current, incoming: incoming) == .identical)
}

@Test func selectionExactCompletedRecordPrefixIsAppend() throws {
    let current = try selectionRevision("current", selectionBase())
    let incoming = try selectionRevision("incoming", selectionBase() + selectionMessage(id: "second", text: "추가 요청"))
    #expect(SnapshotSelection.relationship(current: current, incoming: incoming) == .append)
}

@Test func selectionShorterCompletedPrefixIsOlder() throws {
    let older = try selectionRevision("older", selectionBase())
    let current = try selectionRevision("current", selectionBase() + selectionMessage(id: "second", text: "추가 요청"))
    #expect(SnapshotSelection.relationship(current: current, incoming: older) == .older)
}

@Test func selectionMiddleRewriteIsDivergentDespiteMoreEventsAndLaterTime() throws {
    let current = try selectionRevision("current", selectionBase())
    let rewritten = selectionMetadata() + selectionMessage(id: "first", text: "수정된 요청", timestamp: 9000)
        + selectionMessage(id: "second", text: "추가 요청", timestamp: 10000)
    let incoming = try selectionRevision("incoming", rewritten)
    #expect(incoming.inspection.events.count > current.inspection.events.count)
    #expect(SnapshotSelection.relationship(current: current, incoming: incoming) == .divergent)
}

@Test func selectionForkWithInheritedEventsIsDifferentThread() throws {
    let current = try selectionRevision("current", selectionBase())
    let forkRaw = selectionMetadata(threadID: "01990000-0000-7000-8000-000000000021")
        + selectionMessage(id: "first", text: "합성 요청")
        + selectionMessage(id: "second", text: "fork 요청")
    let incoming = try selectionRevision("fork", forkRaw)
    #expect(incoming.inspection.limitations.contains("inherited_history"))
    #expect(SnapshotSelection.relationship(current: current, incoming: incoming) == .divergent)
    #expect(SnapshotSelection.migrationChoice([current, incoming]) == nil)
}

@Test func selectionCompletingExistingIncompleteTailCannotAutomaticallyAppend() throws {
    let complete = selectionMessage(id: "second", text: "추가 요청")
    let current = try selectionRevision("current", selectionBase() + String(complete.dropLast(4)))
    let incoming = try selectionRevision("incoming", selectionBase() + complete)
    #expect(current.inspection.counts.incomplete == 1)
    #expect(incoming.inspection.counts.incomplete == 0)
    #expect(SnapshotSelection.relationship(current: current, incoming: incoming) == .incomplete)
}

@Test func selectionAppendRequiresExactRecordBoundary() throws {
    let current = try selectionRevision("current", String(selectionBase().dropLast()))
    let incoming = try selectionRevision("incoming", selectionBase() + selectionMessage(id: "second", text: "추가 요청"))
    #expect(current.inspection.counts.incomplete == 0)
    #expect(SnapshotSelection.relationship(current: current, incoming: incoming) == .incomplete)
}

@Test(arguments: ["{bad}\n", "{\"type\":\"future_record\"}\n", "{unfinished"])
func selectionNewDamagedUnsupportedOrIncompleteRecordBlocksAppend(tail: String) throws {
    let current = try selectionRevision("current", selectionBase())
    let incoming = try selectionRevision("incoming", selectionBase() + tail)
    #expect(SnapshotSelection.relationship(current: current, incoming: incoming) == .incomplete)
}

@Test func selectionNewInProgressTurnBlocksAppend() throws {
    let current = try selectionRevision("current", selectionBase())
    let incoming = try selectionRevision("incoming", selectionBase()
        + "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\",\"turn_id\":\"turn-2\"}}\n")
    #expect(incoming.inspection.limitations.contains("in_progress_turn"))
    #expect(SnapshotSelection.relationship(current: current, incoming: incoming) == .incomplete)
}

@Test func selectionCompletedTurnCanExtendInitiallyInProgressSnapshot() throws {
    let started = selectionBase()
        + "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\",\"turn_id\":\"turn-2\"}}\n"
    let current = try selectionRevision("current", started)
    let incoming = try selectionRevision("incoming", started
        + "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_complete\",\"turn_id\":\"turn-2\"}}\n")
    #expect(SnapshotSelection.relationship(current: current, incoming: incoming) == .append)
}

@Test(arguments: ["{bad}\n", "{\"type\":\"future_record\"}\n"])
func selectionExistingPartialWarningDoesNotBlockNewCompleteRecords(warning: String) throws {
    let partial = selectionBase() + warning
    let current = try selectionRevision("current", partial)
    let incoming = try selectionRevision("incoming", partial + selectionMessage(id: "second", text: "추가 요청"))
    #expect(SnapshotSelection.relationship(current: current, incoming: incoming) == .append)
    #expect(incoming.inspection.limitations == current.inspection.limitations)
}

@Test func selectionDuplicateUnsupportedItemStillBlocksAppend() throws {
    let unknown = selectionMessage(id: "unknown", text: "미지원 항목", kind: "Extension")
    let current = try selectionRevision("current", selectionBase() + unknown)
    let incoming = try selectionRevision("incoming", selectionBase() + unknown + unknown)
    #expect(incoming.inspection.counts.unsupported == current.inspection.counts.unsupported)
    #expect(incoming.inspection.counts.duplicates == 1)
    #expect(SnapshotSelection.relationship(current: current, incoming: incoming) == .incomplete)
    #expect(SnapshotSelection.migrationChoice([current, incoming]) == nil)
}

@Test func selectionRawInspectionMismatchCannotProveAppend() throws {
    let current = try selectionRevision("current", selectionBase())
    let raw = Data((selectionBase() + "{bad}\n").utf8)
    let incoming = SnapshotRevision(id: "incoming", raw: raw, inspection: current.inspection)
    #expect(SnapshotSelection.relationship(current: current, incoming: incoming) == .incomplete)
    #expect(SnapshotSelection.migrationChoice([incoming]) == nil)
}

@Test func selectionMigrationEmptyInputRequiresChoice() {
    #expect(SnapshotSelection.migrationChoice([]) == nil)
}

@Test func selectionMigrationSinglePartialSnapshotCanBeActive() throws {
    let only = try selectionRevision("only", selectionBase() + "{unfinished")
    #expect(SnapshotSelection.migrationChoice([only]) == "only")
}

@Test func selectionMigrationChoosesLongestProvenChainIndependentOfInputOrderOrEvents() throws {
    let short = try selectionRevision("short", selectionBase())
    let middle = try selectionRevision("middle", selectionBase()
        + selectionMessage(id: "second", text: "과거 시각의 추가 요청", timestamp: 1))
    let long = try selectionRevision("long", String(decoding: middle.raw, as: UTF8.self)
        + "{\"type\":\"token_usage_record\"}\n")
    #expect(long.inspection.events.count == middle.inspection.events.count)
    #expect(SnapshotSelection.migrationChoice([middle, long, short]) == "long")
    #expect(SnapshotSelection.migrationChoice([long, short, middle]) == "long")
}

@Test func selectionMigrationDivergentBranchesRequireChoice() throws {
    let short = try selectionRevision("short", selectionBase())
    let first = try selectionRevision("first", selectionBase() + selectionMessage(id: "second", text: "첫 분기"))
    let second = try selectionRevision("second", selectionBase() + selectionMessage(id: "second", text: "두 번째 분기"))
    #expect(SnapshotSelection.migrationChoice([short, first, second]) == nil)
}

@Test func selectionMigrationCompletedLongestCanResolveIntermediateInProgressTurn() throws {
    let short = try selectionRevision("short", selectionBase())
    let startedRaw = selectionBase()
        + "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\",\"turn_id\":\"turn-2\"}}\n"
    let started = try selectionRevision("started", startedRaw)
    let complete = try selectionRevision("complete", startedRaw
        + "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_complete\",\"turn_id\":\"turn-2\"}}\n")
    #expect(SnapshotSelection.migrationChoice([started, complete, short]) == "complete")
}

@Test(arguments: ["{bad}\n", "{\"type\":\"future_record\"}\n", "{unfinished",
    "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\",\"turn_id\":\"turn-2\"}}\n"])
func selectionMigrationIncompleteExtensionRequiresChoice(tail: String) throws {
    let short = try selectionRevision("short", selectionBase())
    let long = try selectionRevision("long", selectionBase() + tail)
    #expect(SnapshotSelection.migrationChoice([short, long]) == nil)
}

@Test func selectionMigrationEqualLongestRawWithDifferentIDsRequiresChoice() throws {
    let first = try selectionRevision("first", selectionBase())
    let second = try selectionRevision("second", selectionBase())
    #expect(SnapshotSelection.migrationChoice([first, second]) == nil)
    #expect(SnapshotSelection.migrationChoice([first, first]) == "first")
}

@Test func selectionMigrationSameIDWithDifferentRawRequiresChoice() throws {
    let short = try selectionRevision("conflicting-id", selectionBase())
    let long = try selectionRevision("conflicting-id", selectionBase() + selectionMessage(id: "second", text: "추가 요청"))
    #expect(SnapshotSelection.migrationChoice([short, long]) == nil)
}
