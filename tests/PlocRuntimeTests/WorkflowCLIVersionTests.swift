import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowCLIVersionTests {
    @Test(arguments: [WorkflowProvider.codex, .claude])
    func independentVersionRequiresOriginalJournalAndTerminatedChild(provider: WorkflowProvider) async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let script = try Self.python(f, "assert sys.argv[1:]==['--version']\nprint('fixture-cli 1.2.3')\n")
        let registration = try Self.registration(f, script: script, provider: provider)
        let directory = f.root.appendingPathComponent("probes"); try RuntimeStoragePolicy.privateDirectory(directory)
        let id = UUID(), probe = try WorkflowCLIVersionProbe(directory: directory)
        try await f.grant([script, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
            let result = try await probe.run(id: id, registration: registration)
            let response = try RuntimeStoragePolicy.read(WorkflowProviderResponse.self, at: directory.appendingPathComponent("\(id)/response.json"))
            #expect(response.exitCode == 0, "stdout=\(String(decoding: response.stdout, as: UTF8.self)) stderr=\(String(decoding: response.stderr, as: UTF8.self))")
            #expect(response.stderr.isEmpty, "stderr=\(String(decoding: response.stderr, as: UTF8.self))")
            #expect(result.status == .completed)
            let evidence = try #require(result.evidence)
            #expect(evidence.version == "fixture-cli 1.2.3" && evidence.provider == provider)
            try evidence.validate(projectID: registration.projectID, provider: provider, executableDigest: registration.executableDigest)
            await #expect(throws: WorkflowError.conflict) { try await probe.run(id: id, registration: registration) }
            await probe.close()
            let reopened = try WorkflowCLIVersionProbe(directory: directory)
            #expect(try await reopened.observe(id: id) == result)
            await reopened.close()
            // No executable permission is granted during the later read; it must never replay.
            let childURL = directory.appendingPathComponent("\(id)/child.json")
            let child = try RuntimeStoragePolicy.read(WorkflowRuntimeChildRecord.self, at: childURL)
            #expect(child.terminated && WorkflowRuntimeProcessProbe.observe(child.process) == .exited)
        }
        let readOnly = try WorkflowCLIVersionProbe(directory: directory)
        #expect(try await readOnly.observe(id: id).evidence?.version == "fixture-cli 1.2.3")
        await readOnly.close()
    }

    @Test(arguments: ["raise SystemExit(2)", "pass", "print('one\\ntwo')", "print('warning',file=sys.stderr);print('version')",
                      "print('\\x1bversion')", "print('0'*300)"])
    func unsuccessfulOrAmbiguousOutputCannotAttestVersion(body: String) async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let script = try Self.python(f, body + "\n"), registration = try Self.registration(f, script: script)
        let directory = f.root.appendingPathComponent("probes"); try RuntimeStoragePolicy.privateDirectory(directory)
        let probe = try WorkflowCLIVersionProbe(directory: directory), id = UUID()
        try await f.grant([script, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
            let result = try await probe.run(id: id, registration: registration)
            #expect(result.status == .failed && result.evidence == nil)
            #expect(try await probe.observe(id: id) == result)
        }
        await probe.close()
    }

    @Test func versionAuditDistinguishesMismatchFromMissingWithoutEffectiveAttestation() async throws {
        let f = try WorkflowUsageFixture(); defer { f.remove() }
        let script = try f.python(WorkflowUsageTests.codex.replacingOccurrences(of: "import json,sys", with: """
        import json,sys
        if sys.argv[1:]==['--version']:
         print('fixture-cli 1.2.3');sys.exit(0)
        """))
        let project = f.scheduling.project()
        let registration = try WorkflowRegistration(project: project, provider: .codex, role: .implementation,
            directory: f.runtime.root, executable: script, launcher: f.runtime.launcher)
        let directory = f.runtime.root.appendingPathComponent("probes"); try RuntimeStoragePolicy.privateDirectory(directory)
        let probe = try WorkflowCLIVersionProbe(directory: directory)
        try await f.runtime.grant([script, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
            let evidence = try #require(try await probe.run(id: UUID(), registration: registration).evidence)
            let binding = try f.binding(script, cliVersionEvidence: evidence)
            let dispatch = try await f.reserve(project: project)
            _ = try await binding.start(dispatch)
            try await f.wait(binding, dispatch)
            let summary = try await WorkflowUsageMeasurement(store: f.scheduling.store, reader: binding).summary(workflowID: dispatch.workflowID)
            let source = try f.scheduling.store.measurementStudySource(dispatch.workflowID)
            let call = try #require(summary.attempts.first?.report?.record.configurationEvidence)
            let json = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(call)) as? [String: Any])
            #expect((json["cliVersionEvidence"] as? [String: Any])?["version"] as? String == "fixture-cli 1.2.3")
            for version in ["fixture-cli 1.2.3", "different"] {
                let configuration = WorkflowStudyConfiguration(providers: [WorkflowRole.planning, .implementation, .review, .retrospective].map {
                    .init(role: $0, provider: $0 == .review ? .claude : .codex, requestedModel: "model", effort: "high",
                        cliVersion: version, executableDigest: call.executableDigest)
                }, policy: source.workflow.policy, instructionVersion: call.instructionVersion, instructionsDigest: call.instructionsDigest,
                    reviewCheckpoints: [.plan, .candidate], cacheState: .unobserved)
                let assignment = WorkflowStudyAssignment(blockID: UUID(), workflowID: dispatch.workflowID, projectID: dispatch.projectID,
                    baseOID: String(repeating: "a", count: 40), requirements: ["test"], rubricVersion: 1, checks: [], configuration: configuration)
                let audit = try WorkflowStudyConfigurationAudit.inspect(assignment: assignment, source: source, summary: summary)
                #expect(!audit.findings.contains { $0.issue == .cliVersionUnobserved })
                #expect(audit.findings.contains { $0.issue.rawValue == "cliVersionMismatch" } == (version == "different"))
                #expect(audit.findings.contains { $0.issue == .effectiveModelUnobserved })
                #expect(audit.hasMismatch == (version == "different"))
            }
            await binding.shutdown()
            let reopened = try f.binding(script)
            #expect(try await reopened.usage(dispatch)?.record == summary.attempts.first?.report?.record)
            await reopened.shutdown()
        }
        await probe.close()
    }

    private static func registration(_ f: RuntimeFixture, script: URL, provider: WorkflowProvider = .codex) throws -> WorkflowRegistration {
        try .init(project: .init(repositoryIdentity: "synthetic", targetRef: "refs/heads/main", isSynthetic: true),
            provider: provider, role: provider == .codex ? .implementation : .review,
            directory: f.root, executable: script, launcher: f.launcher)
    }

    @Test(arguments: [WorkflowRuntimeCheckpoint.afterPrepared, .afterChildPrepared, .beforeGO, .afterGO])
    func interruptedProbeNeverReplaysOrManufacturesEvidence(point: WorkflowRuntimeCheckpoint) async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let script = try Self.python(f, "print('version 1')\n"), registration = try Self.registration(f, script: script)
        let directory = f.root.appendingPathComponent("probes"); try RuntimeStoragePolicy.privateDirectory(directory)
        let id = UUID(), probe = try WorkflowCLIVersionProbe(directory: directory, timeout: 1, checkpoint: {
            if $0 == point { throw RuntimeFailure.storageBlocked }
        })
        try await f.grant([script, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
            do { #expect(try await probe.run(id: id, registration: registration).evidence == nil) }
            catch RuntimeFailure.storageBlocked { }
            await probe.close()
            let reopened = try WorkflowCLIVersionProbe(directory: directory)
            #expect(try await reopened.observe(id: id).evidence == nil)
            await #expect(throws: WorkflowError.conflict) { try await reopened.run(id: id, registration: registration) }
            await reopened.close()
            let childURL = directory.appendingPathComponent("\(id)/child.json")
            if try RuntimeStoragePolicy.exists(childURL) {
                let child = try RuntimeStoragePolicy.read(WorkflowRuntimeChildRecord.self, at: childURL)
                #expect(WorkflowRuntimeProcessProbe.observe(child.process) == .exited)
            }
        }
    }

    @Test(arguments: ["timeout", "cancel", "close"])
    func unfinishedProbeDrainsItsOriginalChild(mode: String) async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let script = try Self.python(f, "time.sleep(10)\nprint('version 1')\n"), registration = try Self.registration(f, script: script)
        let directory = f.root.appendingPathComponent("probes"); try RuntimeStoragePolicy.privateDirectory(directory)
        let id = UUID(), probe = try WorkflowCLIVersionProbe(directory: directory, timeout: mode == "timeout" ? 0.1 : 5, checkpoint: { _ in })
        try await f.grant([script, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
            let task = Task { try await probe.run(id: id, registration: registration) }
            let childURL = directory.appendingPathComponent("\(id)/child.json")
            let deadline = ContinuousClock.now.advanced(by: .seconds(5))
            while try !RuntimeStoragePolicy.exists(childURL), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            try #require(try RuntimeStoragePolicy.exists(childURL))
            if mode == "cancel" { task.cancel() }
            if mode == "close" { async let first: Void = probe.close(); async let second: Void = probe.close(); _ = await (first, second) }
            do {
                let result = try await task.value
                #expect(mode == "timeout" && result.evidence == nil)
            } catch is CancellationError { #expect(mode == "cancel") }
            catch { #expect(mode == "close", "\(error)") }
            await probe.close()
            let child = try RuntimeStoragePolicy.read(WorkflowRuntimeChildRecord.self, at: childURL)
            #expect(child.terminated && WorkflowRuntimeProcessProbe.observe(child.process) == .exited)
            let reopened = try WorkflowCLIVersionProbe(directory: directory)
            #expect(try await reopened.observe(id: id).evidence == nil)
            await #expect(throws: WorkflowError.conflict) { try await reopened.run(id: id, registration: registration) }
            await reopened.close()
        }
    }

    @Test(arguments: ["response", "child", "journal", "binding"])
    func changedOriginalProofInvalidatesRegistration(field: String) async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let script = try Self.python(f, "print('version 1')\n"), registration = try Self.registration(f, script: script)
        let directory = f.root.appendingPathComponent("probes"); try RuntimeStoragePolicy.privateDirectory(directory)
        let id = UUID(), probe = try WorkflowCLIVersionProbe(directory: directory)
        try await f.grant([script, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
            let evidence = try #require(try await probe.run(id: id, registration: registration).evidence)
            #expect(throws: WorkflowAdapterError.invalidBinding) {
                try evidence.validate(projectID: UUID(), provider: registration.provider, executableDigest: registration.executableDigest)
            }
            #expect(throws: WorkflowAdapterError.invalidBinding) {
                try evidence.validate(projectID: registration.projectID, provider: .claude, executableDigest: registration.executableDigest)
            }
            #expect(throws: WorkflowAdapterError.invalidBinding) {
                try evidence.validate(projectID: registration.projectID, provider: registration.provider, executableDigest: String(repeating: "a", count: 64))
            }
            let parent = directory.appendingPathComponent(id.uuidString)
            if field == "journal" {
                let original = parent.appendingPathComponent("runtime/runtime.sqlite")
                try FileManager.default.moveItem(at: original, to: parent.appendingPathComponent("original.sqlite"))
                try Data().write(to: original)
            } else if field == "response" {
                try RuntimeStoragePolicy.write(WorkflowProviderResponse(stdout: Data("version 2\n".utf8), stderr: Data(), exitCode: 0, truncated: false),
                    at: parent.appendingPathComponent("response.json"))
            } else if field == "child" {
                let url = parent.appendingPathComponent("child.json")
                var child = try RuntimeStoragePolicy.read(WorkflowRuntimeChildRecord.self, at: url); child.terminated = false
                try RuntimeStoragePolicy.write(child, at: url)
            } else {
                let url = parent.appendingPathComponent("binding.json")
                var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
                json["id"] = UUID().uuidString
                try JSONSerialization.data(withJSONObject: json).write(to: url)
            }
            #expect(throws: (any Error).self) {
                try evidence.validate(projectID: registration.projectID, provider: registration.provider, executableDigest: registration.executableDigest)
            }
        }
        await probe.close()
    }

    @Test func legacyEncodingAndConsumedEmptyDirectoryArePreserved() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let script = try f.script("exit 0\n"), registration = try Self.registration(f, script: script)
        let bytes = try WorkflowDigest.encode(registration)
        #expect(!String(decoding: bytes, as: UTF8.self).contains("cliVersionEvidence"))
        #expect(try WorkflowDigest.encode(JSONDecoder().decode(WorkflowRegistration.self, from: bytes)) == bytes)
        let directory = f.root.appendingPathComponent("probes"); try RuntimeStoragePolicy.privateDirectory(directory)
        let id = UUID(); try RuntimeStoragePolicy.privateDirectory(directory.appendingPathComponent(id.uuidString))
        let probe = try WorkflowCLIVersionProbe(directory: directory)
        #expect(throws: (any Error).self) { try WorkflowCLIVersionProbe(directory: directory) }
        #expect(try await probe.observe(id: id).status == .unknown)
        await #expect(throws: WorkflowError.conflict) { try await probe.run(id: id, registration: registration) }
        await probe.close()
    }

    @Test func unresolvedEarlierProbeBlocksFreshIDsAfterReopen() async throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let script = try Self.python(f, "print('version 1')\n"), registration = try Self.registration(f, script: script)
        let directory = f.root.appendingPathComponent("probes"); try RuntimeStoragePolicy.privateDirectory(directory)
        let unresolved = UUID(); try RuntimeStoragePolicy.privateDirectory(directory.appendingPathComponent(unresolved.uuidString))
        let probe = try WorkflowCLIVersionProbe(directory: directory)
        try await f.grant([script, URL(fileURLWithPath: "/usr/bin/sandbox-exec")]) {
            let next = UUID()
            await #expect(throws: RuntimeFailure.notReady) { try await probe.run(id: next, registration: registration) }
            let exists = try RuntimeStoragePolicy.exists(directory.appendingPathComponent(next.uuidString))
            #expect(!exists)
        }
        await probe.close()
    }

    private static func python(_ f: RuntimeFixture, _ body: String) throws -> URL {
        let url = f.root.appendingPathComponent("version.py")
        try Data(("#!/Library/Developer/CommandLineTools/usr/bin/python3\nimport sys,time\n" + body).utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }
    @Test func unverifiedVersionCannotBeDecodedAsRegistrationEvidence() throws {
        let f = try RuntimeFixture(); defer { f.remove() }
        let script = try f.script("exit 0\n")
        let registration = try WorkflowRegistration(project: .init(repositoryIdentity: "synthetic", targetRef: "refs/heads/main", isSynthetic: true),
            provider: .codex, role: .implementation, directory: f.root, executable: script, launcher: f.launcher)
        var json = try #require(JSONSerialization.jsonObject(with: WorkflowDigest.encode(registration)) as? [String: Any])
        json["cliVersionEvidence"] = ["version": "unverified-version"]
        let bytes = try JSONSerialization.data(withJSONObject: json)
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(WorkflowRegistration.self, from: bytes).validate()
        }
    }
}
