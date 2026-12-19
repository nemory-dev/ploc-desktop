import Darwin
import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowValidationRecoveryTests {
    @Test func workflowValidationRetiredLeaderDoesNotAllowLiveGroupRelease() async throws {
        // Keep the descendant alive until the recovery assertion, independently of suite load.
        // Directory removal also releases it on test failure; the loop has a bounded watchdog.
        let f = try await ValidationFixture.make("""
            fixture_root="$(/usr/bin/dirname "$0")"
            (remaining=600; while [ -d "$fixture_root" ] && [ ! -f "$fixture_root/release-descendant" ] && [ "$remaining" -gt 0 ]; do
                /bin/sleep 0.1; remaining=$((remaining - 1))
            done) >&- 2>&- &
            printf descendant; exit 0
            """); defer { f.remove() }
        let runner = try await f.runner(), id = UUID()
        let result = try await f.grant { try await runner.run(id: id, artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        try #require(!result.terminationConfirmed && result.exitCode == 0)
        let snapshot = try await runner.recovery(id: id, artifact: f.artifact, validationID: "test")
        try #require(snapshot.observation == .unknown)
        let confirmation = WorkflowTerminationConfirmation(processesStopped: true, note: "잘못된 종료 확인")
        await #expect(throws: WorkflowValidationError.invalidBinding) { try await runner.confirmTermination(snapshot, confirmation: confirmation) }
        #expect(try await runner.terminationRelease(id: id) == nil)
        try Data().write(to: f.git.root.appendingPathComponent("release-descendant"))
        var exited = snapshot
        let deadline = ContinuousClock.now.advanced(by: .seconds(6))
        while exited.observation != .exited && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
            exited = try await runner.recovery(id: id, artifact: f.artifact, validationID: "test")
        }
        try #require(exited.observation == .exited)
        _ = try await runner.confirmTermination(exited, confirmation: .init(processesStopped: true, note: "후손의 자연 종료 관측 뒤 확인"))
        #expect(try await runner.result(id: id) == result)
        #expect(!result.evidence.passed)
    }
    @Test func workflowValidationDifferentBootAndMissingActiveRemainUnknown() async throws {
        let f = try await ValidationFixture.make("exit 0\n"); defer { f.remove() }
        let runner = try await f.runner(), id = UUID()
        let result = try await f.grant { try await runner.run(id: id, artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        try #require(result.evidence.passed)
        let file = f.storage.appendingPathComponent("validation-\(id).json")
        var record = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        record.removeValue(forKey: "result"); record.removeValue(forKey: "resultDigest"); record["state"] = "running"
        var process = try #require(record["process"] as? [String: Any]); process["bootID"] = UUID().uuidString; record["process"] = process
        try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]).write(to: file)
        let snapshot = try await runner.recovery(id: id, artifact: f.artifact, validationID: "test")
        #expect(snapshot.observation == .unknown && !snapshot.resolved)
        await #expect(throws: WorkflowValidationError.incomplete) { try await runner.run(id: UUID(), artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        let active = f.storage.appendingPathComponent("active.json"), original = try Data(contentsOf: active)
        try FileManager.default.removeItem(at: active)
        await #expect(throws: (any Error).self) { try await runner.confirmTermination(snapshot, confirmation: .init(processesStopped: true, note: "기록 누락")) }
        try original.write(to: active)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: active.path)
        let release = try await runner.confirmTermination(snapshot, confirmation: .init(processesStopped: true, note: "합성 boot 불일치에 대한 명시 확인"))
        #expect(release.snapshot.observation == .unknown)
        #expect(try await runner.recovery(id: id, artifact: f.artifact, validationID: "test").observation == .unknown)
        await #expect(throws: WorkflowValidationError.incomplete) { try await runner.result(id: id) }
    }
    @Test func workflowValidationMissingRecordNeedsExactExplicitConfirmation() async throws {
        let f = try await ValidationFixture.make("exit 0\n"); defer { f.remove() }
        let runner = try await f.runner(), id = UUID()
        let active = f.storage.appendingPathComponent("active.json")
        try JSONSerialization.data(withJSONObject: ["id": id.uuidString]).write(to: active)
        let snapshot = try await runner.recovery(id: id, artifact: f.artifact, validationID: "test")
        #expect(snapshot.observation == .unknown && snapshot.recordDigest == nil)
        for confirmation in [WorkflowTerminationConfirmation(processesStopped: false, note: "미확인"), .init(processesStopped: true, note: " ")] {
            await #expect(throws: WorkflowValidationError.invalidBinding) { try await runner.confirmTermination(snapshot, confirmation: confirmation) }
        }
        let confirmation = WorkflowTerminationConfirmation(processesStopped: true, note: "합성 누락 기록의 종료 확인")
        _ = try await runner.confirmTermination(snapshot, confirmation: confirmation)
        let next = try await f.grant { try await runner.run(id: UUID(), artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        #expect(next.evidence.passed)
        // The old ID stays retired even after active.json moves to a new execution.
        #expect(try await runner.terminationRelease(id: id)?.snapshot == snapshot)
        await #expect(throws: WorkflowValidationError.incomplete) { try await runner.run(id: id, artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        let other = try await ValidationFixture.make("exit 0\n"); defer { other.remove() }
        await #expect(throws: WorkflowValidationError.invalidBinding) { try await other.runner().confirmTermination(snapshot, confirmation: confirmation) }
        // Reappearing history contradicts the absence that the person confirmed.
        try Data("{}".utf8).write(to: f.storage.appendingPathComponent("validation-\(id).json"))
        await #expect(throws: (any Error).self) { try await runner.terminationRelease(id: id) }
        await #expect(throws: (any Error).self) { try await runner.confirmTermination(snapshot, confirmation: confirmation) }
    }

    @Test func workflowValidationChangedHistoryRejectsStaleHumanConfirmation() async throws {
        let f = try await ValidationFixture.make("exit 0\n"); defer { f.remove() }
        let runner = try await f.runner(), id = UUID()
        let missing = try await runner.recovery(id: id, artifact: f.artifact, validationID: "test")
        let result = try await f.grant { try await runner.run(id: id, artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        try #require(result.evidence.passed)
        let confirmation = WorkflowTerminationConfirmation(processesStopped: true, note: "오래된 화면")
        await #expect(throws: WorkflowValidationError.invalidBinding) { try await runner.confirmTermination(missing, confirmation: confirmation) }
        let complete = try await runner.recovery(id: id, artifact: f.artifact, validationID: "test")
        #expect(complete.resolved)
        await #expect(throws: WorkflowValidationError.invalidBinding) { try await runner.confirmTermination(complete, confirmation: confirmation) }
        #expect(try await runner.result(id: id) == result)
        #expect(try await runner.terminationRelease(id: id) == nil)
    }
    @Test func workflowValidationHumanReleasePreservesUnknownAndPreventsReplay() async throws {
        let f = try await ValidationFixture.make("printf once >> \"$1\"\n"); defer { f.remove() }
        let marker = f.git.root.appendingPathComponent("starts"), id = UUID()
        let runner = try await f.runner(arguments: [marker.path])
        let first = try await f.grant { try await runner.run(id: id, artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        try #require(first.evidence.passed, "\(String(describing: first.failure))")
        let file = f.storage.appendingPathComponent("validation-\(id).json")
        var record = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        record.removeValue(forKey: "result"); record.removeValue(forKey: "resultDigest"); record["state"] = "running"
        try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]).write(to: file)
        let original = try Data(contentsOf: file)
        let restored = try await f.runner(arguments: [marker.path])
        await #expect(throws: WorkflowValidationError.incomplete) {
            try await f.grant { try await restored.run(id: UUID(), artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        }
        let snapshot = try await restored.recovery(id: id, artifact: f.artifact, validationID: "test")
        #expect(snapshot.observation == .exited && !snapshot.resolved)
        let confirmation = WorkflowTerminationConfirmation(processesStopped: true, note: "합성 자식과 그룹 종료 확인")
        let release = try await restored.confirmTermination(snapshot, confirmation: confirmation)
        #expect(try await restored.confirmTermination(snapshot, confirmation: confirmation) == release)
        #expect(try Data(contentsOf: file) == original)
        await #expect(throws: WorkflowValidationError.incomplete) { try await restored.result(id: id) }
        await #expect(throws: WorkflowValidationError.incomplete) {
            try await f.grant { try await restored.run(id: id, artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        }
        let reopened = try await f.runner(arguments: [marker.path])
        let next = try await f.grant { try await reopened.run(id: UUID(), artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        #expect(next.evidence.passed)
        #expect(try String(contentsOf: marker, encoding: .utf8) == "onceonce")
    }
}
