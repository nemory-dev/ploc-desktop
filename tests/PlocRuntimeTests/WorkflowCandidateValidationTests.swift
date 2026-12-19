import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowCandidateValidationTests {
    @Test func workflowValidationLegacyResultAndRecoveryEncodingStayUnchanged() async throws {
        let f = try await CandidateValidationFixture.make("exit 0\n"); defer { f.git.remove() }
        let runner = try f.runner()
        let result = try await f.grant { try await runner.run(id: UUID(), artifactID: f.code.id, validationID: "test", artifacts: f.artifacts) }
        let bytes = try WorkflowDigest.encode(result)
        let unified = try JSONDecoder().decode(WorkflowValidationRunResult<WorkflowValidationTarget>.self, from: bytes)
        #expect(try WorkflowDigest.encode(unified) == bytes)
        #expect(try unified.mapArtifact { try $0.code() } == result)
        let snapshot = try await runner.recovery(id: result.id, artifact: f.code, validationID: "test")
        #expect(try WorkflowDigest.encode(snapshot.mapArtifact(WorkflowValidationTarget.code)) == WorkflowDigest.encode(snapshot))
        let candidate = try await f.grant { try await runner.runCandidate(id: UUID(), target: f.target, validationID: "integration", artifacts: f.artifacts) }
        #expect(throws: (any Error).self) { try JSONDecoder().decode(WorkflowValidationResult.self, from: WorkflowDigest.encode(candidate)) }
        await #expect(throws: WorkflowValidationError.invalidBinding) {
            try await runner.runCandidate(id: result.id, target: f.target, validationID: "integration", artifacts: f.artifacts)
        }
    }

    @Test func workflowCandidateValidationCancellationAndTimeoutKeepPartialEvidence() async throws {
        for cancel in [true, false] {
            let f = try await CandidateValidationFixture.make("printf partial; printf ready > \"$1\"; exec /bin/sleep 30\n")
            defer { f.git.remove() }
            let ready = f.git.root.appendingPathComponent("ready")
            let runner = try f.runner(arguments: [ready.path], timeout: cancel ? 5 : 2)
            let id = UUID()
            let result = try await f.grant {
                let task = Task { try await runner.runCandidate(id: id, target: f.target, validationID: "integration", artifacts: f.artifacts) }
                if cancel {
                    // Git ancestry/snapshot preparation is outside the command's execution timeout.
                    // Observe that boundary before measuring the unchanged five-second start window.
                    let preparationDeadline = ContinuousClock.now.advanced(by: .seconds(30))
                    while ContinuousClock.now < preparationDeadline {
                        let state = try await runner.state(id: id)
                        if state == .running || state == .finished { break }
                        try await Task.sleep(for: .milliseconds(10))
                    }
                    let deadline = ContinuousClock.now.advanced(by: .seconds(5))
                    while !FileManager.default.fileExists(atPath: ready.path) && ContinuousClock.now < deadline {
                        if try await runner.state(id: id) == .finished { break }
                        try await Task.sleep(for: .milliseconds(10))
                    }
                    let observedState = try await runner.state(id: id)
                    do {
                        try #require(FileManager.default.fileExists(atPath: ready.path), "state: \(String(describing: observedState))")
                    } catch {
                        task.cancel(); _ = try? await task.value; throw error
                    }
                    task.cancel()
                }
                return try await task.value
            }
            #expect(result.outcome == (cancel ? .cancelled : .timedOut))
            #expect(try !result.evidence.passed)
            #expect(result.stdout == Data("partial".utf8))
            #expect(result.terminationConfirmed)
            #expect(try await runner.candidateResult(id: id) == result)
        }
    }
    @Test func workflowCandidateValidationSnapshotRejectsChangedEvidenceBeforeGO() async throws {
        let f = try await CandidateValidationFixture.make("exit 0\n"); defer { f.git.remove() }
        let runner = try f.runner()
        let result = try await f.grant { try await runner.runCandidate(id: UUID(), target: f.target, validationID: "integration", artifacts: f.artifacts) }
        let snapshot = try await runner.candidateRecordSnapshot(result)
        try snapshot.validate()
        let file = f.storage.appendingPathComponent("validation-\(result.id).json")
        let original = try Data(contentsOf: file)
        try Data("{}".utf8).write(to: file)
        #expect(throws: (any Error).self) { try snapshot.validate() }
        try original.write(to: file)
        try snapshot.validate()
    }
    @Test func workflowCandidateValidationRunsCombinedTreeAndPreservesOriginalResult() async throws {
        let f = try await CandidateValidationFixture.make("cat a.txt b.txt; printf err >&2\n")
        defer { f.git.remove() }
        let runner = try f.runner(), id = UUID()
        let result = try await f.grant { try await runner.runCandidate(id: id, target: f.target, validationID: "integration", artifacts: f.artifacts) }
        #expect(try result.evidence.passed)
        #expect(result.artifact == f.target)
        #expect(try result.evidence.attemptID == f.target.attemptID)
        #expect(try result.evidence.targetDigest == (try f.target.digest))
        #expect(result.stdout == Data("left\nright\n".utf8))
        #expect(result.stderr == Data("err".utf8))
        #expect(!FileManager.default.fileExists(atPath: result.directory.appendingPathComponent(".git").path))
        let restored = try f.runner()
        #expect(try await restored.candidateResult(id: id) == result)
        #expect(try await restored.runCandidate(id: id, target: f.target, validationID: "integration", artifacts: f.artifacts) == result)
        await #expect(throws: WorkflowValidationError.invalidBinding) { try await runner.result(id: id) }
        let otherAttempt = WorkflowCandidateValidationTarget(candidate: f.target.candidate, stepID: f.target.stepID, attemptID: UUID())
        await #expect(throws: WorkflowValidationError.invalidBinding) {
            try await runner.runCandidate(id: id, target: otherAttempt, validationID: "integration", artifacts: f.artifacts)
        }
        #expect(try await f.git.git(["rev-parse", "HEAD"]) == f.git.base)
        #expect(try await f.git.git(["status", "--porcelain"]).isEmpty)
    }

    @Test func workflowCandidateValidationRejectsForeignUnregisteredAndChangedReference() async throws {
        let f = try await CandidateValidationFixture.make("exit 0\n"), other = try await CandidateValidationFixture.make("exit 0\n")
        defer { f.git.remove(); other.git.remove() }
        let runner = try f.runner()
        await #expect(throws: (any Error).self) {
            try await runner.runCandidate(id: UUID(), target: other.target, validationID: "integration", artifacts: other.artifacts)
        }
        for (step, check) in [(f.target.stepID, "test"), (f.code.stepID, "integration")] {
            let target = WorkflowCandidateValidationTarget(candidate: f.target.candidate, stepID: step, attemptID: f.target.attemptID)
            await #expect(throws: (any Error).self) {
                try await runner.runCandidate(id: UUID(), target: target, validationID: check, artifacts: f.artifacts)
            }
        }
        try await f.git.git(["update-ref", f.target.candidate.ref, f.git.base, f.target.candidate.commitOID])
        await #expect(throws: (any Error).self) {
            try await runner.runCandidate(id: UUID(), target: f.target, validationID: "integration", artifacts: f.artifacts)
        }
    }

    @Test func workflowCandidateValidationUnknownBlocksBothKindsUntilExplicitRelease() async throws {
        let f = try await CandidateValidationFixture.make("printf once >> \"$1\"\n"); defer { f.git.remove() }
        let marker = f.git.root.appendingPathComponent("executions"), runner = try f.runner(arguments: [marker.path]), id = UUID()
        _ = try await f.grant { try await runner.runCandidate(id: id, target: f.target, validationID: "integration", artifacts: f.artifacts) }
        let file = f.storage.appendingPathComponent("validation-\(id).json")
        var record = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        record.removeValue(forKey: "result"); record.removeValue(forKey: "resultDigest"); record["state"] = "running"
        try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]).write(to: file)
        let restored = try f.runner(arguments: [marker.path])
        await #expect(throws: WorkflowValidationError.incomplete) {
            try await restored.runCandidate(id: UUID(), target: f.target, validationID: "integration", artifacts: f.artifacts)
        }
        await #expect(throws: WorkflowValidationError.incomplete) {
            try await restored.run(id: UUID(), artifactID: f.code.id, validationID: "test", artifacts: f.artifacts)
        }
        let snapshot = try await restored.recovery(id: id, candidate: f.target, validationID: "integration")
        #expect(!snapshot.resolved)
        let confirmation = WorkflowTerminationConfirmation(processesStopped: true, note: "합성 검증 종료를 확인함")
        let release = try await restored.confirmTermination(snapshot, confirmation: confirmation)
        #expect(try await restored.candidateTerminationRelease(id: id) == release)
        #expect(try await restored.confirmTermination(snapshot, confirmation: confirmation) == release)
        await #expect(throws: WorkflowValidationError.incomplete) {
            try await restored.runCandidate(id: id, target: f.target, validationID: "integration", artifacts: f.artifacts)
        }
        let next = try await f.grant { try await restored.run(id: UUID(), artifactID: f.code.id, validationID: "test", artifacts: f.artifacts) }
        #expect(next.evidence.passed)
        #expect(try Data(contentsOf: marker) == Data("onceonce".utf8))
    }

    @Test func workflowCandidateValidationFailureAndMutationCannotPass() async throws {
        for script in ["printf partial; exit 7\n", "printf changed > a.txt\n"] {
            let f = try await CandidateValidationFixture.make(script); defer { f.git.remove() }
            let runner = try f.runner()
            let result = try await f.grant { try await runner.runCandidate(id: UUID(), target: f.target, validationID: "integration", artifacts: f.artifacts) }
            #expect(try !result.evidence.passed)
            #expect(result.outcome == .failed)
            #expect(result.terminationConfirmed)
            #expect(try await runner.candidateResult(id: result.id) == result)
        }
    }
}

struct CandidateValidationFixture: Sendable {
    let git: WorkflowArtifactFixture
    let artifacts: WorkflowArtifacts
    let code: WorkflowCodeArtifact
    let target: WorkflowCandidateValidationTarget
    let executable: URL
    let launcher: URL
    var storage: URL { git.root.appendingPathComponent("validation") }
    static func make(_ script: String) async throws -> Self {
        let original = try await WorkflowArtifactFixture.make()
        let a = WorkflowStep(role: .implementation, allowedPaths: ["a.txt"], validationIDs: ["test"])
        let b = WorkflowStep(role: .implementation, allowedPaths: ["b.txt"], validationIDs: ["test"])
        let review = WorkflowStep(role: .review, dependencies: [a.id, b.id], allowedPaths: ["."], validationIDs: ["integration"])
        let plan = try WorkflowPlanVersion(workflowID: original.plan.workflowID, version: 1, steps: [a, b, review])
        let git = WorkflowArtifactFixture(root: original.root, repo: original.repo, storage: original.storage,
            locks: original.locks, project: original.project, plan: plan, base: original.base)
        let artifacts = try await git.manager()
        let left = try await git.complete(artifacts, index: 0, path: "a.txt", text: "left\n")
        let right = try await git.complete(artifacts, index: 1, path: "b.txt", text: "right\n")
        let target = try await WorkflowCandidateValidationTarget(candidate: artifacts.candidate(artifactIDs: [left.id, right.id]),
            stepID: review.id, attemptID: UUID())
        let executable = git.root.appendingPathComponent("validate")
        try Data(("#!/bin/sh\n" + script).utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let runtime = try RuntimeFixture(); defer { runtime.remove() }
        return .init(git: git, artifacts: artifacts, code: left, target: target, executable: executable, launcher: runtime.launcher)
    }
    func runner(arguments: [String] = [], timeout: TimeInterval = 3) throws -> WorkflowValidationRunner {
        try WorkflowValidationRunner.openSynthetic(project: git.project, plan: git.plan,
            commands: ["test", "integration"].map { .init(id: $0, executable: executable, arguments: arguments, timeout: timeout) },
            launcher: launcher, directory: storage, lockDirectory: git.locks)
    }
    func grant<T: Sendable>(_ body: () async throws -> T) async rethrows -> T {
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue([executable.path, launcher.path], operation: body)
    }
}
