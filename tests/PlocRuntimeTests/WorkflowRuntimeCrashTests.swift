import CSQLite
import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct WorkflowRuntimeCrashTests {
    @Test func workflowParentSIGKILLRecoversWithoutReplay() async throws {
        let environment = ProcessInfo.processInfo.environment
        if let path = environment["PLOC_WORKFLOW_CRASH_CONTROL"], let point = environment["PLOC_WORKFLOW_CRASH_POINT"] {
            try await crashParent(control: URL(fileURLWithPath: path), point: point)
            Issue.record("Crash checkpoint did not terminate the isolated parent")
            return
        }
        let runner = URL(fileURLWithPath: CommandLine.arguments[0])
        let bundle = try #require(Bundle(for: WorkflowCrashBundleToken.self).executableURL)
        for point in ["afterPrepared", "afterSubmissionStarted", "afterRuntimeAccepted", "afterChildPrepared", "beforeGO", "afterGO", "afterTerminal"] {
            let control = try RuntimeFixture(); defer { control.remove() }
            var childEnvironment = environment.filter { ["DYLD_FRAMEWORK_PATH", "DYLD_LIBRARY_PATH"].contains($0.key) }
            childEnvironment["PLOC_TEST_MODE"] = "1"
            childEnvironment["PLOC_WORKFLOW_CRASH_CONTROL"] = control.root.path
            childEnvironment["PLOC_WORKFLOW_CRASH_POINT"] = point
            let result = try await CommandExecutionPolicy.$allowedTestExecutables.withValue([RuntimePath.canonical(runner)]) {
                try await BoundedCommand.run(executable: runner,
                    arguments: ["--test-bundle-path", bundle.path, "--testing-library", "swift-testing",
                                "--filter", "workflowParentSIGKILLRecoversWithoutReplay"],
                    directory: control.root, environment: childEnvironment, timeout: 10, limit: 65_536)
            }
            let manifest = try RuntimeStoragePolicy.read(WorkflowCrashManifest.self, at: control.root.appendingPathComponent("manifest.json"))
            defer {
                try? Data().write(to: manifest.runtime.appendingPathComponent("release"))
                try? FileManager.default.removeItem(at: manifest.storage)
                try? FileManager.default.removeItem(at: manifest.runtime)
            }
            #expect(result.exitCode == SIGKILL, "\(point): \(result.exitCode), \(result.stdout) \(result.stderr)")
            #expect(!result.truncated)
            let store = try WorkflowStore.open(storageDirectory: manifest.storage); defer { store.close() }
            let binding = try WorkflowRuntimeBinding(store: store, launch: { _ in
                Issue.record("A restored intent must not call the launch factory")
                throw WorkflowAdapterError.invalidBinding
            })
            let coordinator = try WorkflowCoordinator(store: store, driver: binding)
            let before = try store.commands(workflowID: manifest.dispatch.workflowID)[0]
            #expect(before.holdsProviderSlot && before.submissionStarted)
            let deadline = ContinuousClock.now.advanced(by: .seconds(4))
            var observed = try await binding.start(manifest.dispatch)
            if point == "afterGO" {
                #expect(observed.decision == .acceptedRunning && observed.holdsProviderSlot)
                // Restoring and interrupting must not signal a PID the new host does not own.
                observed = try await binding.interrupt(manifest.dispatch)
                #expect(observed.decision == .acceptedRunning && observed.holdsProviderSlot)
            }
            try Data().write(to: manifest.runtime.appendingPathComponent("release"))
            while observed.holdsProviderSlot && ContinuousClock.now < deadline && !["afterSubmissionStarted", "afterRuntimeAccepted"].contains(point) {
                try await Task.sleep(for: .milliseconds(10)); observed = try await binding.observe(manifest.dispatch)
            }
            switch point {
            case "afterPrepared": #expect(observed.decision == .notSubmitted && !observed.holdsProviderSlot)
            case "afterSubmissionStarted": #expect(observed.decision == .undecidable && observed.holdsProviderSlot)
            case "afterChildPrepared": #expect(observed.decision == .acceptedNotDispatched && !observed.holdsProviderSlot)
            case "beforeGO", "afterGO", "afterTerminal": #expect(observed.decision == .terminationObserved && !observed.holdsProviderSlot)
            default: break // Acceptance and asynchronous preparation race; keep the observed evidence.
            }
            let starts = try? Data(contentsOf: manifest.runtime.appendingPathComponent("starts"))
            if ["afterPrepared", "afterSubmissionStarted", "afterChildPrepared", "beforeGO"].contains(point) { #expect(starts == nil) }
            if ["afterGO", "afterTerminal"].contains(point) { #expect(starts == Data("start\n".utf8)) }
            try await coordinator.observe(manifest.dispatch, expectedCommandRevision: before.revision, evidence: observed)
            _ = try await binding.start(manifest.dispatch)
            #expect((try? Data(contentsOf: manifest.runtime.appendingPathComponent("starts"))) == starts)
            let workflow = try store.loadWorkflow(manifest.dispatch.workflowID)
            #expect(workflow.execution?.control == .paused && workflow.execution?.results.isEmpty == true)
            #expect(workflow.attempts.count == 1 && workflow.attempts[0].outcome != .succeeded)
            await binding.shutdown()
            let childURL = store.directory.appendingPathComponent("runtimes/\(manifest.dispatch.attempt.id)/child.json")
            if try RuntimeStoragePolicy.exists(childURL) {
                let child = try RuntimeStoragePolicy.read(WorkflowRuntimeChildRecord.self, at: childURL)
                let cleanupDeadline = ContinuousClock.now.advanced(by: .seconds(4))
                while WorkflowRuntimeProcessProbe.observe(child.process) != .exited && ContinuousClock.now < cleanupDeadline {
                    try await Task.sleep(for: .milliseconds(10))
                }
                #expect(WorkflowRuntimeProcessProbe.observe(child.process) == .exited)
            }
        }
    }

    @Test func workflowJournalQueryErrorsRetainIntentAndRetryObservation() async throws {
        let f = try WorkflowSchedulingFixture(), runtime = try RuntimeFixture()
        defer { f.remove(); runtime.remove() }
        let script = try runtime.script("printf 'start\\n' >> starts\n")
        try await runtime.grant([script]) {
            let binding = try WorkflowRuntimeBinding(store: f.store, launch: { dispatch in
                .init(registration: try .init(project: f.store.project(dispatch.projectID), provider: .codex,
                    role: .implementation, directory: runtime.root, executable: script, launcher: runtime.launcher),
                    capabilities: .init(provider: .codex, supported: [.implementation]), prompt: "synthetic")
            })
            let coordinator = try WorkflowCoordinator(store: f.store, driver: binding)
            let workflow = try await f.activate(coordinator, steps: [f.step()])
            let dispatch = try #require(try f.store.reserveNext(now: f.now))
            try f.store.markSubmissionStarted(dispatch.attempt.commandID, expectedRevision: 0)
            _ = try await binding.start(dispatch)
            let deadline = ContinuousClock.now.advanced(by: .seconds(4))
            while try await binding.observe(dispatch).decision != .terminationObserved && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            let command = try f.store.commands(workflowID: workflow.id)[0]
            let database = f.store.directory.appendingPathComponent("runtimes/\(dispatch.attempt.id)/runtime/runtime.sqlite")
            var db: OpaquePointer?
            try #require(sqlite3_open(database.path, &db) == SQLITE_OK); defer { sqlite3_close(db) }
            for table in ["receipts", "events"] {
                try #require(sqlite3_exec(db, "CREATE TEMP TABLE saved AS SELECT * FROM \(table); UPDATE \(table) SET payload=x'00'", nil, nil, nil) == SQLITE_OK)
                await #expect(throws: (any Error).self) { try await binding.observe(dispatch) }
                #expect(try f.store.commands(workflowID: workflow.id)[0] == command)
                #expect(command.holdsProviderSlot)
                try #require(sqlite3_exec(db, "DELETE FROM \(table); INSERT INTO \(table) SELECT * FROM saved; DROP TABLE saved", nil, nil, nil) == SQLITE_OK)
                #expect(try await binding.observe(dispatch).decision == .terminationObserved)
            }
            let evidence = try await binding.observe(dispatch)
            try await coordinator.observe(dispatch, expectedCommandRevision: command.revision, evidence: evidence)
            #expect(try !f.store.commands(workflowID: workflow.id)[0].holdsProviderSlot)
            #expect(try String(contentsOf: runtime.root.appendingPathComponent("starts"), encoding: .utf8) == "start\n")
            await binding.shutdown()
        }
    }

    private func crashParent(control: URL, point: String) async throws {
        let f = try WorkflowSchedulingFixture(), runtime = try RuntimeFixture()
        let script = try runtime.script("printf 'start\\n' >> starts\n" + (point == "afterTerminal" ? "" : "i=0; while [ ! -f release ] && [ $i -lt 250 ]; do /bin/sleep 0.02; i=$((i + 1)); done\n"))
        try await runtime.grant([script]) {
            let binding = try WorkflowRuntimeBinding(store: f.store, launch: { dispatch in
                .init(registration: try .init(project: f.store.project(dispatch.projectID), provider: .codex,
                    role: .implementation, directory: runtime.root, executable: script, launcher: runtime.launcher),
                    capabilities: .init(provider: .codex, supported: [.implementation]), prompt: "synthetic")
            }, fault: { checkpoint in
                guard String(describing: checkpoint) == point else { return }
                if point == "afterGO" {
                    let deadline = Date().addingTimeInterval(3)
                    while !FileManager.default.fileExists(atPath: runtime.root.appendingPathComponent("starts").path), Date() < deadline {
                        Thread.sleep(forTimeInterval: 0.005)
                    }
                }
                guard kill(getpid(), SIGKILL) == 0 else { throw RuntimeFailure.notReady }
                // kill queues delivery; never return to start() and accidentally send GO.
                while true { pause() }
            })
            let coordinator = try WorkflowCoordinator(store: f.store, driver: binding)
            _ = try await f.activate(coordinator, steps: [f.step()])
            let dispatch = try #require(try f.store.reserveNext(now: f.now))
            try f.store.markSubmissionStarted(dispatch.attempt.commandID, expectedRevision: 0)
            try RuntimeStoragePolicy.write(WorkflowCrashManifest(storage: f.root, runtime: runtime.root, dispatch: dispatch),
                at: control.appendingPathComponent("manifest.json"))
            _ = try await binding.start(dispatch)
            let deadline = ContinuousClock.now.advanced(by: .seconds(5))
            while ContinuousClock.now < deadline {
                if point == "afterTerminal", try await binding.observe(dispatch).decision == .terminationObserved { kill(getpid(), SIGKILL) }
                try await Task.sleep(for: .milliseconds(10))
            }
            await binding.shutdown(); f.remove(); runtime.remove()
        }
    }
}

private struct WorkflowCrashManifest: Codable {
    let storage: URL
    let runtime: URL
    let dispatch: WorkflowDispatch
}
private final class WorkflowCrashBundleToken: NSObject {}
