import Darwin
import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowValidationTests {
    @Test func workflowValidationBindsArtifactCommandAndBothLogs() async throws {
        let f = try await ValidationFixture.make("printf '%s|%s|' \"$1\" \"$LANG\"; cat a.txt; printf err >&2\n")
        defer { f.remove() }
        let runner = try await f.runner(arguments: ["literal;echo not-a-shell"], environment: ["LANG": "C"])
        let id = UUID()
        let result = try await f.grant { try await runner.run(id: id, artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        #expect(result.evidence.passed)
        #expect(result.evidence.targetDigest == f.artifact.reference.digest)
        #expect(result.evidence.attemptID == f.artifact.attemptID)
        #expect(result.stdout == Data("literal;echo not-a-shell|C|committed\n".utf8))
        #expect(result.stderr == Data("err".utf8))
        #expect(result.terminationConfirmed)
        #expect(result.exitCode == 0)
        #expect(result.arguments == ["literal;echo not-a-shell"])
        #expect(result.environment["HOME"] == nil)
        #expect(result.environment["PWD"] == result.directory.path)
        #expect(result.process != nil)
        #expect(try await runner.result(id: id) == result)
        let duplicate = try await runner.run(id: id, artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts)
        #expect(duplicate == result)
        let next = try await f.grant { try await runner.run(id: UUID(), artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        #expect(next.evidence.passed)
        #expect(next.id != result.id)
        #expect(next.process?.pid != result.process?.pid)
        #expect(try await f.git.git(["status", "--porcelain"]).isEmpty)
    }

    @Test func workflowValidationFailureTimeoutAndCancellationKeepEvidence() async throws {
        for mode in ["failed", "timeout", "cancel"] {
            let body = mode == "failed" ? "printf partial; printf error >&2; exit 7\n" : "printf partial; printf error >&2; if [ -n \"$1\" ]; then printf ready > \"$1\"; fi; exec /bin/sleep 30\n"
            let f = try await ValidationFixture.make(body); defer { f.remove() }
            let ready = f.git.root.appendingPathComponent("ready")
            let runner = try await f.runner(arguments: [ready.path], timeout: mode == "timeout" ? 2 : 5)
            let id = UUID()
            let result = try await f.grant {
                let task = Task { try await runner.run(id: id, artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
                if mode == "cancel" {
                    let deadline = ContinuousClock.now.advanced(by: .seconds(5))
                    while !FileManager.default.fileExists(atPath: ready.path) && ContinuousClock.now < deadline {
                        if try await runner.state(id: id) == .finished { break }
                        try await Task.sleep(for: .milliseconds(10))
                    }
                    #expect(FileManager.default.fileExists(atPath: ready.path))
                    task.cancel()
                }
                return try await task.value
            }
            #expect(!result.evidence.passed)
            #expect(result.stdout == Data("partial".utf8))
            #expect(result.stderr == Data("error".utf8))
            #expect(result.terminationConfirmed)
            #expect(result.outcome == (mode == "failed" ? .failed : mode == "timeout" ? .timedOut : .cancelled))
            #expect(result.evidence.timedOut == (mode == "timeout"))
            #expect(result.timedOut == (mode == "timeout"))
            #expect(result.cancelled == (mode == "cancel"))
            #expect(try await runner.result(id: id) == result)
        }
    }

    @Test func workflowValidationRefusesUnknownCommandForeignArtifactAndChangedExecutable() async throws {
        let f = try await ValidationFixture.make("exit 0\n"), other = try await ValidationFixture.make("exit 0\n")
        defer { f.remove(); other.remove() }
        let runner = try await f.runner()
        await #expect(throws: (any Error).self) { try await runner.run(id: UUID(), artifactID: f.artifact.id, validationID: "unregistered", artifacts: f.artifacts) }
        await #expect(throws: (any Error).self) { try await runner.run(id: UUID(), artifactID: other.artifact.id, validationID: "test", artifacts: other.artifacts) }
        try Data("#!/bin/sh\nprintf changed\n".utf8).write(to: f.executable)
        await #expect(throws: (any Error).self) { try await f.grant { try await runner.run(id: UUID(), artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) } }
    }

    @Test func workflowValidationRejectsMutationAndTruncatedLogsEvenWithExitZero() async throws {
        for script in ["printf changed > a.txt\n", "i=0; while [ $i -lt 2000 ]; do printf '01234567890123456789'; i=$((i+1)); done\n"] {
            let f = try await ValidationFixture.make(script); defer { f.remove() }
            let runner = try await f.runner()
            let r = try await f.grant { try await runner.run(id: UUID(), artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
            #expect(r.exitCode == 0)
            #expect(!r.evidence.passed)
            #expect(r.outcome == .failed)
            #expect(r.failure != nil)
            #expect(try await f.artifacts.artifact(id: f.artifact.id) == f.artifact)
        }
    }

    @Test func workflowValidationStoredResultRejectsCorruptedLogsEnvironmentAndCWD() async throws {
        let f = try await ValidationFixture.make("printf original\n"); defer { f.remove() }
        let runner = try await f.runner(), id = UUID()
        _ = try await f.grant { try await runner.run(id: id, artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        let file = f.storage.appendingPathComponent("validation-\(id).json"), original = try Data(contentsOf: file)
        for field in ["stdout", "environment", "directory"] {
            var record = try #require(JSONSerialization.jsonObject(with: original) as? [String: Any])
            var result = try #require(record["result"] as? [String: Any])
            if field == "stdout" { result[field] = Data("forged".utf8).base64EncodedString() }
            else if field == "environment" { result[field] = ["HOME": "/tmp/unregistered"] }
            else { result[field] = "file:///private/tmp/foreign" }
            record["result"] = result
            try JSONSerialization.data(withJSONObject: record).write(to: file)
            await #expect(throws: (any Error).self) { try await runner.result(id: id) }
        }
        try original.write(to: file)
        #expect(try await runner.result(id: id)?.evidence.passed == true)
    }

    @Test func workflowValidationReopenPreservesResultsAndNeverReplaysInterruptedIntent() async throws {
        let f = try await ValidationFixture.make("printf once >> \"$1\"\n"); defer { f.remove() }
        let marker = f.git.root.appendingPathComponent("count"), id = UUID()
        let runner = try await f.runner(arguments: [marker.path])
        let first = try await f.grant { try await runner.run(id: id, artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        let restored = try await f.runner(arguments: [marker.path])
        #expect(try await restored.run(id: id, artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) == first)
        let file = f.storage.appendingPathComponent("validation-\(id).json")
        var record = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        record.removeValue(forKey: "result"); record.removeValue(forKey: "resultDigest"); record["state"] = "running"
        try JSONSerialization.data(withJSONObject: record).write(to: file)
        await #expect(throws: WorkflowValidationError.incomplete) { try await restored.run(id: id, artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        await #expect(throws: WorkflowValidationError.incomplete) { try await restored.result(id: id) }
        await #expect(throws: WorkflowValidationError.incomplete) {
            try await f.grant { try await restored.run(id: UUID(), artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        }
        #expect(try String(contentsOf: marker, encoding: .utf8) == "once")
    }

    @Test func workflowValidationCancellationBeforeIntentDoesNotLaunch() async throws {
        let f = try await ValidationFixture.make("printf must-not-run\n"); defer { f.remove() }
        let runner = try await f.runner(), id = UUID()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await runner.run(id: id, artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try await runner.state(id: id) == nil)
    }

    @Test func workflowValidationRejectsInvalidRegistrationAndActualProject() async throws {
        let f = try await ValidationFixture.make("exit 0\n"); defer { f.remove() }
        for command in [
            WorkflowValidationCommand(id: "test", executable: f.executable, workingDirectory: "../escape", timeout: 1),
            WorkflowValidationCommand(id: "test", executable: f.executable, environment: ["OPENAI_API_KEY": "synthetic"], timeout: 1),
            WorkflowValidationCommand(id: "test", executable: f.executable, arguments: ["a\0b"], timeout: 1),
            WorkflowValidationCommand(id: "test", executable: f.executable, timeout: .infinity)
        ] {
            #expect(throws: WorkflowValidationError.invalidRegistration) {
                try WorkflowValidationRunner.openSynthetic(project: f.git.project, plan: f.git.plan, commands: [command], launcher: f.launcher,
                    directory: f.storage, lockDirectory: f.git.locks)
            }
        }
        #expect(throws: WorkflowAdapterError.actualGateClosed) {
            try WorkflowValidationRunner.openSynthetic(project: .init(repositoryIdentity: f.git.repo.path, targetRef: "refs/heads/main"),
                plan: f.git.plan, commands: [], launcher: f.launcher, directory: f.storage, lockDirectory: f.git.locks)
        }
    }

    @Test func workflowValidationDoesNotAcceptOrSignalRetiredLeaderWithDescendant() async throws {
        let f = try await ValidationFixture.make("/bin/sleep 1 >&- 2>&- &\nprintf child; exit 0\n"); defer { f.remove() }
        let runner = try await f.runner()
        let r = try await f.grant { try await runner.run(id: UUID(), artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        #expect(r.exitCode == 0)
        #expect(!r.terminationConfirmed)
        #expect(!r.evidence.passed)
        #expect(r.stdout == Data("child".utf8))
        await #expect(throws: WorkflowValidationError.incomplete) {
            try await f.grant { try await runner.run(id: UUID(), artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        }
        try await Task.sleep(for: .seconds(1))
    }

    @Test func workflowValidationRegistrationCannotWriteIntoSourceRepository() async throws {
        let f = try await ValidationFixture.make("exit 0\n"); defer { f.remove() }
        #expect(throws: WorkflowValidationError.invalidRegistration) {
            try WorkflowValidationRunner.openSynthetic(project: f.git.project, plan: f.git.plan,
                commands: [.init(id: "test", executable: f.executable, timeout: 1)], launcher: f.launcher,
                directory: f.git.repo, lockDirectory: f.git.locks)
        }
        #expect(try await f.git.git(["status", "--porcelain"]).isEmpty)
    }

    @Test func workflowValidationSerializesSameStoreAndSeparatesProjects() async throws {
        let f = try await ValidationFixture.make("printf ready > \"$1\"; exec /bin/sleep 30\n")
        let other = try await ValidationFixture.make("printf other\n")
        defer { f.remove(); other.remove() }
        let ready = f.git.root.appendingPathComponent("ready"), id = UUID()
        let runner = try await f.runner(arguments: [ready.path]), otherRunner = try await other.runner()
        let r = try await f.grant {
            let task = Task { try await runner.run(id: id, artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
            let deadline = ContinuousClock.now.advanced(by: .seconds(5))
            while !FileManager.default.fileExists(atPath: ready.path) && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            #expect(FileManager.default.fileExists(atPath: ready.path))
            await #expect(throws: WorkflowValidationError.busy) { try await runner.run(id: id, artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
            await #expect(throws: (any Error).self) { try await f.runner(arguments: [ready.path]) }
            // Complete this cancellation before waiting on an unrelated project's execution.
            // Its fixed timeout must not become a budget for the other project's Git setup.
            task.cancel()
            let cancelled = try await task.value
            let otherResult = try await other.grant { try await otherRunner.run(id: id, artifactID: other.artifact.id, validationID: "test", artifacts: other.artifacts) }
            #expect(otherResult.evidence.passed)
            #expect(otherResult.stdout == Data("other".utf8))
            #expect(otherResult.artifact.projectID == other.git.project.id)
            return cancelled
        }
        #expect(r.outcome == .cancelled)
        #expect(r.artifact.projectID == f.git.project.id)
    }

    @Test func workflowValidationStorageReplacementCannotPublishSuccessOrReplay() async throws {
        let f = try await ValidationFixture.make("mv \"$1\" \"$1-moved\"; mkdir \"$1\"; chmod 700 \"$1\"; printf completed\n")
        defer { f.remove() }
        let runner = try await f.runner(arguments: [f.storage.path]), id = UUID()
        await #expect(throws: (any Error).self) { try await f.grant { try await runner.run(id: id, artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) } }
        await #expect(throws: (any Error).self) { try await runner.result(id: id) }
        await #expect(throws: (any Error).self) { try await runner.run(id: id, artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.storage.path).isEmpty)
        let moved = URL(fileURLWithPath: f.storage.path + "-moved").appendingPathComponent("validation-\(id).json")
        let record = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: moved)) as? [String: Any])
        #expect(record["state"] as? String == "running")
        #expect(record["result"] == nil)
    }

    @Test func workflowValidationUsesRegisteredSubdirectoryAndMissingCWDFailsClosed() async throws {
        let f = try await ValidationFixture.make("cat fixture.txt; printf '%s' \"$PWD\"\n", nested: true); defer { f.remove() }
        let runner = try await f.runner(workingDirectory: "checks")
        let r = try await f.grant { try await runner.run(id: UUID(), artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        #expect(r.evidence.passed)
        #expect(r.directory.lastPathComponent == "checks")
        #expect(r.stdout == Data(("nested\n" + r.directory.path).utf8))
        await #expect(throws: WorkflowValidationError.invalidRegistration) { try await f.runner(workingDirectory: ".") }
        let other = try await ValidationFixture.make("exit 0\n"); defer { other.remove() }
        let missing = try await other.runner(workingDirectory: "missing")
        let failed = try await other.grant { try await missing.run(id: UUID(), artifactID: other.artifact.id, validationID: "test", artifacts: other.artifacts) }
        #expect(!failed.evidence.passed)
        #expect(failed.process == nil)
        #expect(failed.failure != nil)
    }

    @Test func workflowValidationMovedArtifactRefCannotPassDespiteExitZero() async throws {
        let f = try await ValidationFixture.make("/usr/bin/git -C \"$1\" update-ref \"$2\" \"$3\"\n"); defer { f.remove() }
        let runner = try await f.runner(arguments: [f.git.repo.path, f.artifact.ref, f.git.base])
        let r = try await f.grant { try await runner.run(id: UUID(), artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        #expect(r.exitCode == 0)
        #expect(!r.evidence.passed)
        #expect(r.artifact == f.artifact)
        #expect(r.failure != nil)
        await #expect(throws: (any Error).self) { try await runner.run(id: UUID(), artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        #expect(try await f.git.git(["rev-parse", "HEAD"]) == f.git.base)
    }

    @Test func workflowValidationBinaryOutputAndBothLogLimitsArePreserved() async throws {
        let f = try await ValidationFixture.make("printf '\\000\\377'; i=0; while [ $i -lt 1800 ]; do printf '0123456789' ; printf 'abcdefghij' >&2; i=$((i+1)); done\n")
        defer { f.remove() }
        let runner = try await f.runner(), id = UUID()
        let r = try await f.grant { try await runner.run(id: id, artifactID: f.artifact.id, validationID: "test", artifacts: f.artifacts) }
        #expect(r.exitCode == 0)
        #expect(r.stdout.prefix(2) == Data([0, 255]))
        #expect(r.stdout.count == 16_384)
        #expect(r.stderr.count == 16_384)
        #expect(r.truncated)
        #expect(!r.evidence.passed)
        #expect(try await runner.result(id: id) == r)
    }
}

struct ValidationFixture: Sendable {
    let git: WorkflowArtifactFixture
    let artifacts: WorkflowArtifacts
    let artifact: WorkflowCodeArtifact
    let executable: URL
    let launcher: URL
    let storage: URL
    static func make(_ script: String, nested: Bool = false) async throws -> Self {
        let git = try await WorkflowArtifactFixture.make()
        if nested {
            let checks = git.repo.appendingPathComponent("checks")
            try FileManager.default.createDirectory(at: checks, withIntermediateDirectories: false)
            try Data("nested\n".utf8).write(to: checks.appendingPathComponent("fixture.txt"))
            try await git.git(["add", "."])
            try await git.git(["-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-qm", "nested fixture"])
        }
        let artifacts = try await git.manager()
        let artifact = try await git.complete(artifacts, index: 0, path: "a.txt", text: "committed\n")
        let executable = git.root.appendingPathComponent("validate")
        try Data(("#!/bin/sh\n" + script).utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let runtime = try RuntimeFixture(); defer { runtime.remove() }
        let launcher = runtime.launcher
        return Self(git: git, artifacts: artifacts, artifact: artifact, executable: executable, launcher: launcher,
                    storage: git.root.appendingPathComponent("validation"))
    }
    func runner(arguments: [String] = [], environment: [String: String] = [:], timeout: TimeInterval = 3, workingDirectory: String = ".") async throws -> WorkflowValidationRunner {
        try WorkflowValidationRunner.openSynthetic(project: git.project, plan: git.plan,
            commands: [.init(id: "test", executable: executable, arguments: arguments, workingDirectory: workingDirectory, environment: environment, timeout: timeout)],
            launcher: launcher, directory: storage, lockDirectory: git.locks)
    }
    func grant<T: Sendable>(_ body: () async throws -> T) async rethrows -> T {
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue([executable.path, launcher.path], operation: body)
    }
    func remove() { git.remove() }
}
