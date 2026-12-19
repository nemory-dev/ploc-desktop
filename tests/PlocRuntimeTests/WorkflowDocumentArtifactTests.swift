import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowDocumentArtifactTests {
    static func content(_ role: WorkflowRole, text: String = "Selected synthetic evidence") -> WorkflowDocument {
        .init(role: role, title: "Synthetic document", sections: [.init(id: "summary", text: text)])
    }
    @Test func workflowMixedDiamondPreservesBothBranchesThroughDocumentSink() async throws {
        let original = try await WorkflowArtifactFixture.make(); defer { original.remove() }
        let a = WorkflowStep(role: .planning, allowedPaths: ["."], validationIDs: ["document"])
        let b = WorkflowStep(role: .implementation, dependencies: [a.id], allowedPaths: ["b.txt"], validationIDs: ["test"])
        let c = WorkflowStep(role: .implementation, dependencies: [a.id], allowedPaths: ["c.txt"], validationIDs: ["test"])
        let d = WorkflowStep(role: .retrospective, dependencies: [b.id, c.id], allowedPaths: ["."], validationIDs: ["document"])
        let plan = try WorkflowPlanVersion(workflowID: UUID(), version: 1, steps: [a, b, c, d])
        let f = DocumentArtifactFixture(git: .init(root: original.root, repo: original.repo, storage: original.storage,
            locks: original.locks, project: original.project, plan: plan, base: original.base))
        let artifacts = try await f.git.manager(), first = f.dispatch(0)
        _ = try await artifacts.prepare(first)
        let parent = try await artifacts.finalizeDocument(attemptID: first.attempt.id, document: Self.content(.planning))
        var codes: [WorkflowCodeArtifact] = []
        for (index, path) in [(1, "b.txt"), (2, "c.txt")] {
            let dispatch = f.dispatch(index, parents: [parent.id]), space = try await artifacts.prepare(dispatch)
            try Data(path.utf8).write(to: space.directory.appendingPathComponent(path))
            codes.append(try await artifacts.finalize(attemptID: dispatch.attempt.id))
        }
        let join = f.dispatch(3, parents: codes.map(\.id).sorted { $0.uuidString < $1.uuidString })
        _ = try await artifacts.prepare(join)
        let sink = try await artifacts.finalizeDocument(attemptID: join.attempt.id, document: Self.content(.retrospective))
        let candidate = try await artifacts.candidate(artifactIDs: [parent.id] + codes.map(\.id) + [sink.id])
        #expect(candidate.sinkArtifactIDs == [sink.id])
        let exported = try await artifacts.exportCandidate(candidate, allowedPaths: ["b.txt", "c.txt"])
        #expect(exported.files.map(\.after) == ["b.txt", "c.txt"])
        #expect(candidate.commitOID == sink.inputOID)
    }
    @Test func workflowMixedDAGRetainsCodeThroughDocumentsAndCandidate() async throws {
        let f = try await DocumentArtifactFixture.make(); defer { f.git.remove() }
        let artifacts = try await f.git.manager(), d = f.dispatch(0)
        _ = try await artifacts.prepare(d)
        let plan = try await artifacts.finalizeDocument(attemptID: d.attempt.id, document: Self.content(.planning))
        let c = f.dispatch(1, parents: [plan.id]), codeSpace = try await artifacts.prepare(c)
        try Data("a\n".utf8).write(to: codeSpace.directory.appendingPathComponent("a.txt"))
        let code = try await artifacts.finalize(attemptID: c.attempt.id)
        let r = f.dispatch(2, parents: [code.id]), retroSpace = try await artifacts.prepare(r)
        #expect(retroSpace.inputOID == code.commitOID)
        let retro = try await artifacts.finalizeDocument(attemptID: r.attempt.id, document: Self.content(.retrospective))
        let child = f.dispatch(3, parents: [retro.id]), childSpace = try await artifacts.prepare(child)
        #expect(try String(contentsOf: childSpace.directory.appendingPathComponent("a.txt"), encoding: .utf8) == "a\n")
        try Data("b\n".utf8).write(to: childSpace.directory.appendingPathComponent("b.txt"))
        let last = try await artifacts.finalize(attemptID: child.attempt.id)
        let candidate = try await artifacts.candidate(artifactIDs: [last.id, retro.id, plan.id, code.id])
        #expect(candidate.artifactIDs == [plan.id, code.id, retro.id, last.id])
        #expect(candidate.sinkArtifactIDs == [last.id])
        let exported = try await artifacts.exportCandidate(candidate, allowedPaths: ["a.txt", "b.txt"])
        #expect(exported.files.map(\.after) == ["a\n", "b\n"])
        let reopened = try await f.git.manager()
        #expect(try await reopened.document(id: plan.id) == plan)
        await #expect(throws: (any Error).self) {
            try await reopened.finalizeDocument(attemptID: d.attempt.id, document: Self.content(.planning, text: "Replaced"))
        }
        try await f.git.git(["update-ref", plan.ref, code.commitOID, plan.inputOID])
        await #expect(throws: (any Error).self) {
            try await reopened.finalizeDocument(attemptID: r.attempt.id, document: Self.content(.retrospective))
        }
        try await f.git.git(["update-ref", plan.ref, plan.inputOID, code.commitOID])
        try await f.git.git(["update-ref", retro.ref, f.git.base, retro.inputOID])
        await #expect(throws: (any Error).self) { try await artifacts.exportCandidate(candidate, allowedPaths: ["a.txt", "b.txt"]) }
        #expect(try await f.git.git(["status", "--porcelain"]).isEmpty)
    }

    @Test func workflowDocumentRejectsWrongRoleDirtySpaceAndInvalidFields() async throws {
        let f = try await DocumentArtifactFixture.make(); defer { f.git.remove() }
        let artifacts = try await f.git.manager(), d = f.dispatch(0), space = try await artifacts.prepare(d)
        await #expect(throws: (any Error).self) { try await artifacts.finalizeDocument(attemptID: d.attempt.id, document: Self.content(.retrospective)) }
        for value in [WorkflowDocument(role: .planning, title: "", sections: []), Self.content(.review),
                      Self.content(.planning, text: String(repeating: "x", count: 16_384))] {
            await #expect(throws: (any Error).self) { try await artifacts.finalizeDocument(attemptID: d.attempt.id, document: value) }
        }
        try Data("mutation".utf8).write(to: space.directory.appendingPathComponent("shared.txt"))
        await #expect(throws: (any Error).self) { try await artifacts.finalizeDocument(attemptID: d.attempt.id, document: Self.content(.planning)) }
    }

    @Test func workflowPlanningPreparationCannotProduceCodeArtifact() async throws {
        let f = try await DocumentArtifactFixture.make(); defer { f.git.remove() }
        let artifacts = try await f.git.manager(), dispatch = f.dispatch(0)
        let space = try await artifacts.prepare(dispatch)
        #expect(space.inputOID == f.git.base)
        await #expect(throws: WorkflowArtifactError.invalidBinding) {
            try await artifacts.finalize(attemptID: dispatch.attempt.id)
        }
    }

    @Test func workflowDocumentPreparationPinsContract() async throws {
        let f = try await DocumentBridgeFixture.make(); defer { f.remove() }
        let binding = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: binding)
        try await f.activate(coordinator)
        let d = try f.reserve(), preparation = try await f.bridge.prepare(d)
        #expect(preparation.documentContracts == [DocumentBridgeFixture.contract(.planning)])
        #expect(preparation.context.inputs.contains { $0.id == "document-contracts" })
        #expect(preparation.context.inputs.contains { $0.id == "document-format" && $0.text.contains("schemaVersion") })
        await binding.shutdown()
    }
    @Test func workflowDocumentContractsAreSelectedPerApprovedStep() async throws {
        let first = WorkflowStep(role: .planning, allowedPaths: ["."], validationIDs: ["design"])
        let second = WorkflowStep(role: .planning, allowedPaths: ["."], validationIDs: ["risks"])
        let f = try await DocumentBridgeFixture.make(steps: [first, second]); defer { f.remove() }
        let runtime = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: runtime)
        try await f.activate(coordinator)
        let contracts = [WorkflowDocumentContract(id: "design", role: .planning, requiredSections: ["design"]),
                         WorkflowDocumentContract(id: "risks", role: .planning, requiredSections: ["risks"])]
        let bridge = WorkflowArtifactBridge(store: f.store, artifacts: f.artifacts, runner: f.runner,
            allowedPaths: ["shared.txt"], instructions: DocumentBridgeFixture.instructions, documentContracts: contracts)
        for _ in 0..<2 {
            let dispatch = try f.reserve(), prepared = try await bridge.prepare(dispatch)
            let expected = dispatch.attempt.stepID == first.id ? contracts[0] : contracts[1]
            #expect(prepared.documentContracts == [expected])
        }
        await runtime.shutdown()
    }

    @Test func workflowDocumentCompletionUsesFullRuntimeResponseAndPinnedContract() async throws {
        let f = try await DocumentBridgeFixture.make(); defer { f.remove() }
        let binding = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: binding)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await f.bridge.prepare(d)
        await #expect(throws: (any Error).self) { try await f.bridge.finishDocument(d, runtime: binding, coordinator: coordinator) }
        try await f.execute(binding, d, p)
        let result = try await f.bridge.finishDocument(d, runtime: binding, coordinator: coordinator)
        let document = try await f.artifacts.document(id: d.attempt.id)
        #expect(document.document.sections[0].text.utf8.count > 4096)
        #expect(result.artifact == document.reference && result.validations.count == 1)
        #expect(result.validations[0].passed)
        let next = try f.reserve(), nextPreparation = try await f.bridge.prepare(next)
        #expect(nextPreparation.context.inputs.contains { $0.text.contains(document.document.sections[0].text) })
        let changed = WorkflowArtifactBridge(store: f.store, artifacts: f.artifacts, runner: f.runner,
            allowedPaths: ["shared.txt"], instructions: DocumentBridgeFixture.instructions,
            documentContracts: [.init(id: "document", version: 2, role: .planning, requiredSections: ["summary"])])
        await #expect(throws: (any Error).self) { try await changed.finishDocument(d, runtime: binding, coordinator: coordinator) }
        await binding.shutdown()
        let restored = try f.binding(), restoredCoordinator = try WorkflowCoordinator(store: f.store, driver: restored)
        #expect(try await f.bridge.finishDocument(d, runtime: restored, coordinator: restoredCoordinator) == result)
        try await restoredCoordinator.retryStep(d.workflowID, stepID: d.attempt.stepID, expectedRevision: f.store.loadWorkflow(d.workflowID).revision)
        await #expect(throws: (any Error).self) { try await f.bridge.finishDocument(d, runtime: restored, coordinator: coordinator) }
        await #expect(throws: (any Error).self) { try await f.bridge.prepare(next) }
        #expect(try await f.artifacts.document(id: d.attempt.id) == document)
        await restored.shutdown()
    }

    @Test(arguments: ["{}", #""not-json""#, #"{"schemaVersion":1,"role":"planning","title":"Wrong fields","sections":[{"id":"other","text":"present"}]}"#])
    func workflowInvalidDocumentFailsWithoutReleasingAsSuccess(response: String) async throws {
        let f = try await DocumentBridgeFixture.make(response: response); defer { f.remove() }
        let binding = try f.binding(), coordinator = try WorkflowCoordinator(store: f.store, driver: binding)
        try await f.activate(coordinator)
        let d = try f.reserve(), p = try await f.bridge.prepare(d)
        try await f.execute(binding, d, p)
        let result = try await f.bridge.finishDocument(d, runtime: binding, coordinator: coordinator)
        #expect(try f.store.loadWorkflow(d.workflowID).attempts[0].outcome == .failed)
        #expect(result.artifact == nil || result.validations.contains { !$0.passed })
        #expect(try WorkflowGraph(plan: f.git.plan).satisfiedArtifacts(in: f.store.loadWorkflow(d.workflowID)).isEmpty)
        await binding.shutdown()
    }
}

struct DocumentArtifactFixture {
    let git: WorkflowArtifactFixture
    static func make() async throws -> Self {
        let original = try await WorkflowArtifactFixture.make()
        let planning = WorkflowStep(role: .planning, allowedPaths: ["."], validationIDs: ["document"])
        let code = WorkflowStep(role: .implementation, dependencies: [planning.id], allowedPaths: ["a.txt"], validationIDs: ["test"])
        let retrospective = WorkflowStep(role: .retrospective, dependencies: [code.id], allowedPaths: ["."], validationIDs: ["document"])
        let child = WorkflowStep(role: .implementation, dependencies: [retrospective.id], allowedPaths: ["b.txt"], validationIDs: ["test"])
        let review = WorkflowStep(role: .review, dependencies: [child.id], allowedPaths: ["."], validationIDs: ["review"])
        let plan = try WorkflowPlanVersion(workflowID: UUID(), version: 1, steps: [planning, code, retrospective, child, review])
        return .init(git: .init(root: original.root, repo: original.repo, storage: original.storage, locks: original.locks,
            project: original.project, plan: plan, base: original.base))
    }
    func dispatch(_ index: Int, parents: [UUID] = []) -> WorkflowDispatch {
        let step = git.plan.steps[index]
        let attempt = WorkflowAttempt(stepID: step.id, planID: git.plan.id, provider: .codex, role: step.role)
        return .init(workflowID: git.plan.workflowID, projectID: git.project.id, planDigest: git.plan.digest, attempt: attempt,
            reservation: .init(attemptID: attempt.id, inputArtifactIDs: parents, scheduledAt: Date(),
                deadline: Date().addingTimeInterval(600), ordinal: UInt64(index + 1)))
    }
}

final class DocumentBridgeFixture: @unchecked Sendable {
    let git: WorkflowArtifactFixture
    let store: WorkflowStore
    let artifacts: WorkflowArtifacts
    let runner: WorkflowValidationRunner
    let bridge: WorkflowArtifactBridge
    let launcher: URL
    let validator: URL
    static let instructions = [WorkflowContextInstruction(id: "required", version: 1, text: "Use selected evidence; return a document matching the supplied contract for read-only roles.")]
    static func contract(_ role: WorkflowRole) -> WorkflowDocumentContract { .init(id: "document", role: role, requiredSections: ["summary"]) }
    init(git: WorkflowArtifactFixture, store: WorkflowStore, artifacts: WorkflowArtifacts, runner: WorkflowValidationRunner, launcher: URL, validator: URL) {
        self.git = git; self.store = store; self.artifacts = artifacts; self.runner = runner; self.launcher = launcher; self.validator = validator
        bridge = .init(store: store, artifacts: artifacts, runner: runner, allowedPaths: ["shared.txt"], instructions: Self.instructions,
            documentContracts: [Self.contract(.planning), Self.contract(.retrospective)])
    }
    static func make(response: String? = nil, steps: [WorkflowStep]? = nil, refinement: Bool = false) async throws -> Self {
        let initial = try await DocumentArtifactFixture.make().git
        let plan = try steps.map { try WorkflowPlanVersion(workflowID: initial.plan.workflowID, version: 1, steps: $0) } ?? initial.plan
        let original = WorkflowArtifactFixture(root: initial.root, repo: initial.repo, storage: initial.storage, locks: initial.locks,
            project: initial.project, plan: plan, base: initial.base)
        let source = original.repo.appendingPathComponent("provider.py")
        let override = try response.map { "json.loads(\(String(decoding: try JSONEncoder().encode($0), as: UTF8.self)))" } ?? "None"
        let script = provider.replacingOccurrences(of: "RESPONSE_OVERRIDE", with: override)
            .replacingOccurrences(of: "'b.txt' if pathlib.Path('a.txt').exists() else 'a.txt'",
                with: refinement ? "'a.txt'" : "'b.txt' if pathlib.Path('a.txt').exists() else 'a.txt'")
        try Data(script.utf8).write(to: source)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: source.path)
        try await original.git(["add", "."])
        try await original.git(["-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-qm", "provider"])
        let git = WorkflowArtifactFixture(root: original.root, repo: original.repo, storage: original.storage, locks: original.locks,
            project: original.project, plan: original.plan, base: try await original.git(["rev-parse", "HEAD"]))
        let store = try WorkflowStore.open(storageDirectory: git.root.appendingPathComponent("workflow"))
        let artifacts = try await git.manager()
        let launcher = URL(fileURLWithPath: RuntimePath.canonical(URL(fileURLWithPath: ".build/debug/PlocPTYLauncher")))
        let validator = git.root.appendingPathComponent("validate")
        try Data("#!/bin/sh\ntest -f a.txt\n".utf8).write(to: validator)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: validator.path)
        let runner = try WorkflowValidationRunner.openSynthetic(project: git.project, plan: git.plan,
            commands: [.init(id: "test", executable: validator, timeout: 5)], launcher: launcher,
            directory: git.root.appendingPathComponent("validation"), lockDirectory: git.locks)
        return .init(git: git, store: store, artifacts: artifacts, runner: runner, launcher: launcher, validator: validator)
    }
    func activate(_ coordinator: WorkflowCoordinator) async throws {
        try store.saveProject(git.project)
        var w = WorkflowRecord(id: git.plan.workflowID, projectID: git.project.id, goal: "Synthetic mixed workflow")
        w.plans = [git.plan]; try store.createWorkflow(w)
        try store.transitionWorkflow(w.id, to: .planning, expectedRevision: 0)
        try store.transitionWorkflow(w.id, to: .awaitingPlanApproval, expectedRevision: 1)
        try await coordinator.activateSynthetic(w.id, planID: git.plan.id, expectedRevision: 2, now: Date())
    }
    func reserve() throws -> WorkflowDispatch {
        let dispatch = try #require(try store.reserveNext(now: Date()))
        try store.markSubmissionStarted(dispatch.attempt.commandID, expectedRevision: 0); return dispatch
    }
    func binding() throws -> WorkflowRuntimeBinding {
        try WorkflowRuntimeBinding(store: store, artifacts: artifacts, launch: { [self] d in
            let p = try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self, at: git.root.appendingPathComponent("launch-\(d.attempt.id).json"))
            return try WorkflowCodexAdapter.launch(registration: .init(project: git.project, provider: .codex, role: d.attempt.role,
                directory: p.space.directory, executable: p.space.directory.appendingPathComponent("provider.py"), launcher: launcher), preparation: p)
        })
    }
    func execute(_ binding: WorkflowRuntimeBinding, _ d: WorkflowDispatch, _ p: WorkflowArtifactPreparation) async throws {
        try RuntimeStoragePolicy.write(p, at: git.root.appendingPathComponent("launch-\(d.attempt.id).json"))
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue([p.space.directory.appendingPathComponent("provider.py").path, launcher.path, "/usr/bin/sandbox-exec"]) {
            _ = try await binding.start(d)
            let deadline = ContinuousClock.now.advanced(by: .seconds(8))
            while try await binding.observe(d).holdsProviderSlot && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            #expect(try await binding.observe(d).decision == .terminationObserved)
        }
    }
    func remove() { store.close(); git.remove() }
    static let provider = #"""
#!/Library/Developer/CommandLineTools/usr/bin/python3
import json,sys,pathlib
override=RESPONSE_OVERRIDE
def send(x): print(json.dumps(x),flush=True)
for line in sys.stdin:
 m=json.loads(line); method=m.get('method'); p=m.get('params',{}); ident=m.get('id')
 if method=='initialize': send({'id':ident,'result':{}})
 elif method=='account/read': send({'id':ident,'result':{'account':{'type':'chatgpt'}}})
 elif method=='config/read': send({'id':ident,'result':{'config':{'features':{'apps':False,'hooks':False,'plugins':False,'enable_mcp_apps':False}}}})
 elif method=='mcpServerStatus/list': send({'id':ident,'result':{'data':[]}})
 elif method=='thread/start': send({'id':ident,'result':{'thread':{'id':'synthetic-thread','turns':[]},'sandbox':{'type':'readOnly' if p['sandbox']=='read-only' else 'workspaceWrite'},'approvalPolicy':p['approvalPolicy']}})
 elif method=='turn/start':
  packet=json.loads(p['input'][0]['text']); role=packet['manifest']['role']
  if role=='implementation': pathlib.Path('b.txt' if pathlib.Path('a.txt').exists() else 'a.txt').write_text('code\n')
  document={'schemaVersion':1,'role':role,'title':'Synthetic document','sections':[{'id':'summary','text':'Evidence '+('x'*5000)}]}
  send({'method':'turn/started','params':{'threadId':'synthetic-thread','turn':{'id':'turn-1'}}})
  send({'id':ident,'result':{'turn':{'id':'turn-1'}}})
  send({'method':'item/agentMessage/delta','params':{'threadId':'synthetic-thread','turnId':'turn-1','delta':override if isinstance(override,str) else json.dumps(override if override is not None else document)}})
  send({'method':'turn/completed','params':{'threadId':'synthetic-thread','turn':{'id':'turn-1','status':'completed'}}})
"""#
}
