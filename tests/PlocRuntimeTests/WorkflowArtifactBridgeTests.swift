import Foundation
import PlocCore
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

struct WorkflowArtifactBridgeTests {
    static let changedInstructions = [WorkflowContextInstruction(id: "required", version: 2, text: "Changed criteria")]
    @Test func workflowUnboundDiffCannotEnterRuntime() async throws {
        let f = try WorkflowSchedulingFixture(), runtime = try RuntimeFixture()
        defer { f.remove(); runtime.remove() }
        let executable = try runtime.script("touch marker\n")
        let binding = try WorkflowRuntimeBinding(store: f.store, launch: { dispatch in
            let w = try f.store.loadWorkflow(dispatch.workflowID)
            let input = WorkflowContextInput(id: "invented-diff", projectID: w.projectID, text: "unverified bytes")
            let packet = try WorkflowContextPacket(projectID: w.projectID, workflowID: w.id, attemptID: dispatch.attempt.id,
                role: .implementation, planDigest: dispatch.planDigest, goal: w.goal, instructionVersion: 1, testConfigurationVersion: 1,
                instructions: [.init(id: "required", version: 1, text: "Use selected evidence")], artifacts: [],
                requirements: [.init(input: input, kind: .diff, required: true)], inputs: [input])
            return try WorkflowCodexAdapter.launch(registration: .init(project: f.store.project(w.projectID), provider: .codex,
                role: .implementation, directory: runtime.root, executable: executable, launcher: runtime.launcher), context: packet)
        })
        let coordinator = try WorkflowCoordinator(store: f.store, driver: WorkflowSyntheticDriver())
        _ = try await f.activate(coordinator, steps: [f.step()])
        let d = try #require(try f.store.reserveNext(now: f.now))
        try f.store.markSubmissionStarted(d.attempt.commandID, expectedRevision: 0)
        await #expect(throws: WorkflowAdapterError.invalidBinding) { try await binding.start(d) }
        #expect(!FileManager.default.fileExists(atPath: f.store.directory.appendingPathComponent("runtimes/\(d.attempt.id)/binding.json").path))
        await binding.shutdown()
    }
    @Test func workflowChildReceivesExactAncestorArtifactAndFixedEvidence() async throws {
        let f = try await ArtifactBridgeFixture.make(); defer { f.remove() }
        let binding = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: binding)
        try await f.activate(coordinator)
        let first = try f.reserve(), prepared = try await f.bridge.prepare(first)
        try await f.execute(binding, first, prepared)
        let artifact = try await f.artifacts.finalize(attemptID: first.attempt.id)
        let run = try await f.validate(artifact)
        let result = try await f.bridge.finish(first, runtime: binding, coordinator: coordinator, validationRunIDs: [run.id])
        #expect(result.artifact == artifact.reference)
        #expect(result.validations == [run.evidence])
        #expect(try await f.bridge.finish(first, runtime: binding, coordinator: coordinator, validationRunIDs: [run.id]) == result)
        let child = try f.reserve()
        let input = try await f.bridge.prepare(child)
        #expect(input.context.manifest.artifacts == [artifact.reference])
        let diff = try #require(input.context.inputs.first { $0.id.hasPrefix("git-diff-") })
        let exported = try JSONDecoder().decode(WorkflowArtifactExport.self, from: Data(diff.text.utf8))
        #expect(exported.artifact == artifact.reference)
        #expect(exported.files.contains { $0.path == "a.txt" && $0.after == "committed\n" })
        #expect(try String(contentsOf: input.space.directory.appendingPathComponent("a.txt"), encoding: .utf8) == "committed\n")
        try await f.execute(binding, child, input)
        let childArtifact = try await f.artifacts.finalize(attemptID: child.attempt.id)
        let childRun = try await f.validate(childArtifact)
        try await f.git.git(["update-ref", artifact.ref, f.git.base, artifact.commitOID])
        await #expect(throws: (any Error).self) { try await f.bridge.finish(child, runtime: binding, coordinator: coordinator, validationRunIDs: [childRun.id]) }
        try await f.git.git(["update-ref", artifact.ref, artifact.commitOID, f.git.base])
        _ = try await f.bridge.finish(child, runtime: binding, coordinator: coordinator, validationRunIDs: [childRun.id])
        #expect(try WorkflowGraph(plan: f.git.plan).satisfiedArtifacts(in: f.store.loadWorkflow(first.workflowID)).count == 2)
        #expect(try await f.git.git(["status", "--porcelain"]).isEmpty)
        await binding.shutdown()
    }

    @Test func workflowMissingForeignAndFailedValidationCannotComplete() async throws {
        let f = try await ArtifactBridgeFixture.make(), foreign = try await ArtifactBridgeFixture.make()
        defer { f.remove(); foreign.remove() }
        let binding = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: binding)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await f.bridge.prepare(d)
        try await f.execute(binding, d, p)
        let a = try await f.artifacts.finalize(attemptID: d.attempt.id)
        for ids in [[], [UUID()]] {
            await #expect(throws: (any Error).self) { try await f.bridge.finish(d, runtime: binding, coordinator: coordinator, validationRunIDs: ids) }
        }
        let r = try await f.validate(a)
        await #expect(throws: (any Error).self) { try await f.bridge.finish(d, runtime: binding, coordinator: coordinator, validationRunIDs: [r.id, r.id]) }
        #expect(try f.store.loadWorkflow(d.workflowID).execution?.results.isEmpty == true)
        let foreignBridge = WorkflowArtifactBridge(store: f.store, artifacts: foreign.artifacts, runner: foreign.runner,
            allowedPaths: ["a.txt"], instructions: ArtifactBridgeFixture.instructions)
        await #expect(throws: (any Error).self) { try await foreignBridge.finish(d, runtime: binding, coordinator: coordinator, validationRunIDs: [r.id]) }
        _ = try await f.bridge.finish(d, runtime: binding, coordinator: coordinator, validationRunIDs: [r.id])
        await binding.shutdown()
        let failed = try await ArtifactBridgeFixture.make(validationExit: 9); defer { failed.remove() }
        let failedBinding = try failed.binding(), failedCoordinator = try WorkflowCoordinator(store: failed.store, driver: failedBinding)
        try await failed.activate(failedCoordinator)
        let fd = try failed.reserve(), fp = try await failed.bridge.prepare(fd)
        try await failed.execute(failedBinding, fd, fp)
        let fa = try await failed.artifacts.finalize(attemptID: fd.attempt.id), fr = try await failed.validate(fa)
        _ = try await failed.bridge.finish(fd, runtime: failedBinding, coordinator: failedCoordinator, validationRunIDs: [fr.id])
        #expect(try failed.store.loadWorkflow(fd.workflowID).attempts.first?.outcome == .failed)
        #expect(!fr.evidence.passed)
        await failedBinding.shutdown()
    }

    @Test func workflowRetryInvalidatesPreparedChildAndHistoricalValidation() async throws {
        let f = try await ArtifactBridgeFixture.make(); defer { f.remove() }
        let binding = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: binding)
        try await f.activate(coordinator)
        let root = try f.reserve(), p = try await f.bridge.prepare(root)
        try await f.execute(binding, root, p)
        let a = try await f.artifacts.finalize(attemptID: root.attempt.id), r = try await f.validate(a)
        _ = try await f.bridge.finish(root, runtime: binding, coordinator: coordinator, validationRunIDs: [r.id])
        let child = try f.reserve(), childInput = try await f.bridge.prepare(child)
        try await coordinator.retryStep(root.workflowID, stepID: root.attempt.stepID, expectedRevision: f.store.loadWorkflow(root.workflowID).revision)
        await #expect(throws: (any Error).self) { try await f.bridge.prepare(child) }
        await #expect(throws: (any Error).self) { try await f.bridge.finish(root, runtime: binding, coordinator: coordinator, validationRunIDs: [r.id]) }
        await #expect(throws: (any Error).self) { try await f.execute(binding, child, childInput) }
        #expect(try await f.runner.result(id: r.id) == r)
        #expect(try f.store.loadWorkflow(root.workflowID).execution?.results.first?.artifact == a.reference)
        #expect(!FileManager.default.fileExists(atPath: childInput.space.directory.appendingPathComponent("b.txt").path))
        await binding.shutdown()
    }

    @Test func workflowCompletionKeepsSelectedRunIDsAcrossReopen() async throws {
        let f = try await ArtifactBridgeFixture.make(); defer { f.remove() }
        let binding = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: binding)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await f.bridge.prepare(d)
        try await f.execute(binding, d, p)
        let a = try await f.artifacts.finalize(attemptID: d.attempt.id), r = try await f.validate(a)
        let changed = WorkflowArtifactBridge(store: f.store, artifacts: f.artifacts, runner: f.runner,
            allowedPaths: ["a.txt"], instructions: Self.changedInstructions, testConfigurationVersion: 2)
        await #expect(throws: (any Error).self) { try await changed.finish(d, runtime: binding, coordinator: coordinator, validationRunIDs: [r.id]) }
        let first = try await f.bridge.finish(d, runtime: binding, coordinator: coordinator, validationRunIDs: [r.id])
        await binding.shutdown()
        let restored = try f.binding(), duplicate = try await f.validate(a)
        #expect(try await f.bridge.finish(d, runtime: restored, coordinator: coordinator, validationRunIDs: [r.id]) == first)
        await #expect(throws: (any Error).self) { try await f.bridge.finish(d, runtime: restored, coordinator: coordinator, validationRunIDs: [duplicate.id]) }
        #expect(try await f.runner.result(id: r.id) == r)
        await restored.shutdown()
    }

    @Test func workflowUnobservedOrFailedRuntimeCannotSucceedWithPassingValidation() async throws {
        for failedRuntime in [false, true] {
            let f = try await ArtifactBridgeFixture.make(providerFailure: failedRuntime); defer { f.remove() }
            let binding = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: binding)
            try await f.activate(coordinator)
            let d = try f.reserve(), p = try await f.bridge.prepare(d)
            if failedRuntime { try await f.execute(binding, d, p) }
            else { try Data("committed\n".utf8).write(to: p.space.directory.appendingPathComponent("a.txt")) }
            let a = try await f.artifacts.finalize(attemptID: d.attempt.id), r = try await f.validate(a)
            #expect(r.evidence.passed)
            if failedRuntime {
                _ = try await f.bridge.finish(d, runtime: binding, coordinator: coordinator, validationRunIDs: [r.id])
                #expect(try f.store.loadWorkflow(d.workflowID).attempts.first?.outcome == .failed)
            } else {
                await #expect(throws: (any Error).self) { try await f.bridge.finish(d, runtime: binding, coordinator: coordinator, validationRunIDs: [r.id]) }
                #expect(try f.store.loadWorkflow(d.workflowID).execution?.results.isEmpty == true)
                #expect(try f.store.commands(workflowID: d.workflowID).first?.holdsProviderSlot == true)
            }
            await binding.shutdown()
        }
    }

    @Test(arguments: [false, true]) func workflowSelfConsistentForgedPacketCannotSubstituteGitExports(instructionsOnly: Bool) async throws {
        let f = try await ArtifactBridgeFixture.make(); defer { f.remove() }
        let binding = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: binding)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await f.bridge.prepare(d), m = p.context.manifest
        let fake = WorkflowContextInput(id: "invented", projectID: d.projectID, text: "Self-consistent but not a Git export")
        let context = try WorkflowContextPacket(projectID: m.projectID, workflowID: m.workflowID, attemptID: m.attemptID,
            role: m.role, planDigest: m.planDigest, goal: m.goal, instructionVersion: m.instructionVersion,
            testConfigurationVersion: m.testConfigurationVersion, instructions: instructionsOnly ? Self.changedInstructions : m.instructions, artifacts: m.artifacts,
            requirements: instructionsOnly ? m.inputs : m.inputs + [.init(input: fake, kind: .diff, required: true)],
            inputs: instructionsOnly ? p.context.inputs : p.context.inputs + [fake])
        let forged = WorkflowArtifactPreparation(space: p.space, context: context, allowedPaths: p.allowedPaths)
        await #expect(throws: (any Error).self) { try await f.execute(binding, d, forged) }
        #expect(!FileManager.default.fileExists(atPath: f.store.directory.appendingPathComponent("runtimes/\(d.attempt.id)/binding.json").path))
        await binding.shutdown()
    }

    @Test func workflowUnpolledDeadlineCannotAdoptPassingResults() async throws {
        let f = try await ArtifactBridgeFixture.make(); defer { f.remove() }
        let binding = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: binding)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await f.bridge.prepare(d)
        try await f.execute(binding, d, p)
        let a = try await f.artifacts.finalize(attemptID: d.attempt.id), r = try await f.validate(a)
        await #expect(throws: (any Error).self) {
            try await f.bridge.finish(d, runtime: binding, coordinator: coordinator, validationRunIDs: [r.id], now: d.reservation.deadline)
        }
        #expect(try f.store.loadWorkflow(d.workflowID).execution?.results.isEmpty == true)
        _ = try await f.bridge.finish(d, runtime: binding, coordinator: coordinator, validationRunIDs: [r.id])
        await binding.shutdown()
    }

    @Test func workflowInvalidationImmediatelyBeforeGONeverDispatches() async throws {
        let f = try await ArtifactBridgeFixture.make(); defer { f.remove() }
        let reached = f.git.root.appendingPathComponent("before-go"), dispatched = f.git.root.appendingPathComponent("after-go")
        let binding = try f.binding(fault: { point in
            switch point {
            case .beforeGO:
                let w = try f.store.loadWorkflow(f.git.plan.workflowID)
                let attempt = try #require(w.attempts.last)
                try f.store.updateWorkflow(w.id, expectedRevision: w.revision) { $0.execution?.invalidatedAttemptIDs.insert(attempt.id) }
                try Data("invalidated".utf8).write(to: reached)
            case .afterGO: try Data("dispatched".utf8).write(to: dispatched)
            default: break
            }
        })
        let coordinator = try WorkflowCoordinator(store: f.store, driver: binding)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await f.bridge.prepare(d)
        try await f.execute(binding, d, p)
        #expect(FileManager.default.fileExists(atPath: reached.path))
        #expect(!FileManager.default.fileExists(atPath: dispatched.path))
        #expect(try await binding.observe(d).holdsProviderSlot == false)
        #expect(try f.store.loadWorkflow(d.workflowID).execution?.results.isEmpty == true)
        await binding.shutdown()
    }

    @Test func workflowPreparedInputTamperingFailsBeforeRuntimeBinding() async throws {
        let f = try await ArtifactBridgeFixture.make(); defer { f.remove() }
        let binding = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: binding)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await f.bridge.prepare(d)
        try Data("changed\n".utf8).write(to: p.space.directory.appendingPathComponent("shared.txt"))
        await #expect(throws: (any Error).self) { try await f.execute(binding, d, p) }
        #expect(try f.store.loadWorkflow(d.workflowID).execution?.results.isEmpty == true)
        await binding.shutdown()
    }

}

final class ArtifactBridgeFixture: @unchecked Sendable {
    let git: WorkflowArtifactFixture
    let store: WorkflowStore
    let artifacts: WorkflowArtifacts
    let runner: WorkflowValidationRunner
    let bridge: WorkflowArtifactBridge
    let validator: URL
    let launcher: URL
    static let instructions = [WorkflowContextInstruction(id: "required", version: 1, text: "Use only selected inputs and stay in the approved paths.")]
    init(git: WorkflowArtifactFixture, store: WorkflowStore, artifacts: WorkflowArtifacts, runner: WorkflowValidationRunner, validator: URL, launcher: URL) {
        self.git = git; self.store = store; self.artifacts = artifacts; self.runner = runner; self.validator = validator; self.launcher = launcher
        bridge = WorkflowArtifactBridge(store: store, artifacts: artifacts, runner: runner, allowedPaths: ["a.txt"], instructions: Self.instructions)
    }
    static func make(validationExit: Int = 0, providerFailure: Bool = false) async throws -> ArtifactBridgeFixture {
        let original = try await WorkflowArtifactFixture.make()
        let a = WorkflowStep(role: .implementation, allowedPaths: ["a.txt"], validationIDs: ["test"])
        let b = WorkflowStep(role: .implementation, dependencies: [a.id], allowedPaths: ["b.txt"], validationIDs: ["test"])
        let plan = try WorkflowPlanVersion(workflowID: UUID(), version: 1, steps: [a, b])
        let source = original.repo.appendingPathComponent("provider.py")
        let script = providerFailure ? provider.replacingOccurrences(of: "'status':'completed'", with: "'status':'failed'") : provider
        try Data(script.utf8).write(to: source)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: source.path)
        try await original.git(["add", "."])
        try await original.git(["-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-qm", "pinned provider"])
        let git = WorkflowArtifactFixture(root: original.root, repo: original.repo, storage: original.storage, locks: original.locks,
            project: original.project, plan: plan, base: try await original.git(["rev-parse", "HEAD"]))
        let store = try WorkflowStore.open(storageDirectory: git.root.appendingPathComponent("workflow"))
        let artifacts = try await git.manager()
        let validator = git.root.appendingPathComponent("validate")
        try Data("#!/bin/sh\ntest -f a.txt || exit 8\nexit \(validationExit)\n".utf8).write(to: validator)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: validator.path)
        let launcher = URL(fileURLWithPath: RuntimePath.canonical(URL(fileURLWithPath: ".build/debug/PlocPTYLauncher")))
        let runner = try WorkflowValidationRunner.openSynthetic(project: git.project, plan: plan,
            commands: [.init(id: "test", executable: validator, timeout: 5)], launcher: launcher,
            directory: git.root.appendingPathComponent("validation"), lockDirectory: git.locks)
        return .init(git: git, store: store, artifacts: artifacts, runner: runner, validator: validator, launcher: launcher)
    }
    func activate(_ c: WorkflowCoordinator) async throws {
        try store.saveProject(git.project)
        var w = WorkflowRecord(id: git.plan.workflowID, projectID: git.project.id, goal: "Synthetic artifact integration")
        w.plans = [git.plan]; try store.createWorkflow(w)
        try store.transitionWorkflow(w.id, to: .planning, expectedRevision: 0)
        try store.transitionWorkflow(w.id, to: .awaitingPlanApproval, expectedRevision: 1)
        try await c.activateSynthetic(w.id, planID: git.plan.id, expectedRevision: 2, now: Date())
    }
    func reserve() throws -> WorkflowDispatch {
        let d = try #require(try store.reserveNext(now: Date()))
        try store.markSubmissionStarted(d.attempt.commandID, expectedRevision: 0)
        return d
    }
    func binding(fault: @escaping @Sendable (WorkflowRuntimeCheckpoint) throws -> Void = { _ in }) throws -> WorkflowRuntimeBinding {
        try WorkflowRuntimeBinding(store: store, artifacts: artifacts, launch: { [self] d in
            let preparation = try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self,
                at: git.root.appendingPathComponent("launch-\(d.attempt.id).json"))
            let r = try WorkflowRegistration(project: git.project, provider: .codex, role: .implementation,
                directory: preparation.space.directory, executable: preparation.space.directory.appendingPathComponent("provider.py"), launcher: launcher)
            return try WorkflowCodexAdapter.launch(registration: r, preparation: preparation)
        }, fault: fault)
    }
    func execute(_ binding: WorkflowRuntimeBinding, _ d: WorkflowDispatch, _ preparation: WorkflowArtifactPreparation) async throws {
        try RuntimeStoragePolicy.write(preparation, at: git.root.appendingPathComponent("launch-\(d.attempt.id).json"))
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue([preparation.space.directory.appendingPathComponent("provider.py").path, launcher.path]) {
            _ = try await binding.start(d)
            let deadline = ContinuousClock.now.advanced(by: .seconds(8))
            while try await binding.observe(d).holdsProviderSlot && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            #expect(try await binding.observe(d).decision == .terminationObserved)
        }
    }
    func validate(_ a: WorkflowCodeArtifact) async throws -> WorkflowValidationResult {
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue([validator.path, launcher.path]) {
            try await runner.run(id: UUID(), artifactID: a.id, validationID: "test", artifacts: artifacts)
        }
    }
    func remove() { store.close(); git.remove() }
    static let provider = #"""
#!/Library/Developer/CommandLineTools/usr/bin/python3
import json,sys,pathlib
def send(x): print(json.dumps(x),flush=True)
for line in sys.stdin:
 m=json.loads(line); method=m.get('method'); p=m.get('params',{}); ident=m.get('id')
 if method=='initialize': send({'id':ident,'result':{}})
 elif method=='account/read': send({'id':ident,'result':{'account':{'type':'chatgpt'}}})
 elif method=='config/read': send({'id':ident,'result':{'config':{'features':{'apps':False,'hooks':False,'plugins':False,'enable_mcp_apps':False}}}})
 elif method=='mcpServerStatus/list': send({'id':ident,'result':{'data':[]}})
 elif method=='thread/start': send({'id':ident,'result':{'thread':{'id':'synthetic-thread','turns':[]},'sandbox':{'type':'workspaceWrite'},'approvalPolicy':'on-request'}})
 elif method=='turn/start':
  context=json.loads(p['input'][0]['text'])
  path='b.txt' if context['manifest']['artifacts'] else 'a.txt'
  if path=='b.txt': assert pathlib.Path('a.txt').read_text()=='committed\n'
  pathlib.Path(path).write_text('committed\n')
  send({'method':'turn/started','params':{'threadId':'synthetic-thread','turn':{'id':'turn-1'}}})
  send({'id':ident,'result':{'turn':{'id':'turn-1'}}})
  send({'method':'item/agentMessage/delta','params':{'threadId':'synthetic-thread','turnId':'turn-1','delta':p['input'][0]['text']}})
  send({'method':'turn/completed','params':{'threadId':'synthetic-thread','turn':{'id':'turn-1','status':'completed'}}})
"""#
}
