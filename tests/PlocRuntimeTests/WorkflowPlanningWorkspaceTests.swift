import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowPlanningWorkspaceTests {
    @Test func inboxReturnFixtureReopensBeforeProviderQuestion() async throws {
        let f = try await PlanningWorkspaceFixture.make(diamond: true)
        var exported = false
        defer { if !exported { f.git.remove() } }
        try await f.grant {
            let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            let original = try await workspace.createWorkflow(projectID: f.project.id, goal: "봄 안내서 · 원래 작업")
            let owner = try await workspace.createWorkflow(projectID: f.project.id, goal: "가을 안내서 · 요청 작업")
            try await workspace.generatePlan(owner, revision: 0)
            await workspace.close()
            let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            let snapshot = try await reopened.snapshot(observing: false)
            #expect(Set(snapshot.workflows.map(\.id)) == [original, owner])
            #expect(snapshot.workflows.first(where: { $0.id == owner })?.state == .awaitingPlanApproval)
            #expect(snapshot.requests.isEmpty && snapshot.commands.isEmpty)
            await reopened.close()
            if let output = ProcessInfo.processInfo.environment["PLOC_WORKFLOW_INBOX_RETURN_UI_EXPORT"] {
                try WorkflowDigest.encode(["configuration": f.config.path, "storage": f.storage.path,
                    "original": original.uuidString, "owner": owner.uuidString]).write(to: URL(fileURLWithPath: output))
                exported = true
            }
        }
    }

    @Test(arguments: [WorkflowWorkspaceCheckpoint.afterApproval, .afterReservation, .afterPreparation])
    func workflowInitialApprovalRecoversOnlyUnsubmittedOriginalWork(checkpoint: WorkflowWorkspaceCheckpoint) async throws {
        let f = try await PlanningWorkspaceFixture.make()
        var exported = false
        defer { if !exported { f.git.remove() } }
        try await f.grant {
            let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config, checkpoint: {
                if $0 == checkpoint { throw WorkflowError.conflict }
            }))
            let id = try await workspace.createWorkflow(projectID: f.project.id, goal: "승인 뒤 중단")
            try await workspace.generatePlan(id, revision: 0)
            let approval = try await workspace.planApproval(id, dispositions: [])
            await #expect(throws: (any Error).self) { try await workspace.approvePlan(approval) }
            let before = try await workspace.snapshot(observing: false)
            #expect(try await workspace.planApprovalReceipt(approval) == .accepted)
            #expect(before.commands.allSatisfy { !$0.submissionStarted })
            await workspace.close()
            let restored = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            let detail = try await restored.inspect(id), recovery = try #require(detail.planStartRecovery)
            #expect(recovery.approval == approval)
            if checkpoint == .afterPreparation, let output = ProcessInfo.processInfo.environment["PLOC_WORKFLOW_RECOVERY_UI_EXPORT"] {
                try WorkflowDigest.encode(["configuration": f.config.path, "storage": f.storage.path]).write(to: URL(fileURLWithPath: output))
                await restored.close(); exported = true; return
            }
            let dispatches = try await restored.prepareResumedPlan(recovery)
            #expect(dispatches.count == 1)
            if let original = before.commands.first { #expect(dispatches.first?.attempt.commandID == original.id) }
            let dispatch = try #require(dispatches.first)
            let preparation = try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self,
                at: f.storage.appendingPathComponent("Workflows/v1/artifacts/preparation-\(dispatch.attempt.id).json"))
            try await CommandExecutionPolicy.$allowedTestExecutables.withValue(CommandExecutionPolicy.allowedTestExecutables.union([preparation.space.directory.appendingPathComponent("provider.py").path])) {
                try await restored.submitPrepared(dispatch)
                await #expect(throws: (any Error).self) { try await restored.resumeApprovedPlan(recovery) }
            }
            #expect(try await restored.snapshot(observing: false).commands.count == 1)
            #expect(try await f.git.git(["status", "--porcelain"]).isEmpty)
            await restored.close()
        }
    }
    @Test func workflowPlanningFixtureCanReopenBeforeInput() async throws {
        let f = try await PlanningWorkspaceFixture.make()
        var exported = false
        defer { if !exported { f.git.remove() } }
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
        #expect(try await workspace.planningProjects().count == 1)
        #expect(try await workspace.snapshot().workflows.isEmpty)
        await workspace.close()
        if let output = ProcessInfo.processInfo.environment["PLOC_WORKFLOW_PLANNING_UI_EXPORT"] {
            try WorkflowDigest.encode(["configuration": f.config.path, "storage": f.storage.path]).write(to: URL(fileURLWithPath: output))
            exported = true
        }
    }
    @Test func workflowExplicitApprovalStartsSyntheticStepOnceAndPreservesTarget() async throws {
        let f = try await PlanningWorkspaceFixture.make(); defer { f.git.remove() }
        try await f.grant {
            let head = try await f.git.git(["rev-parse", "HEAD"])
            let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            let id = try await workspace.createWorkflow(projectID: f.project.id, goal: "합성 실행")
            try await workspace.generatePlan(id, revision: 0)
            let request = try await workspace.planApproval(id, dispositions: [])
            #expect(try await workspace.planApprovalReceipt(request) == .notAccepted)
            let dispatches = try await workspace.prepareApprovedPlan(request)
            let dispatch = try #require(dispatches.first)
            #expect(try await workspace.planApprovalReceipt(request) == .accepted)
            #expect(dispatches.count == 1)
            let preparation = try RuntimeStoragePolicy.read(WorkflowArtifactPreparation.self,
                at: f.storage.appendingPathComponent("Workflows/v1/artifacts/preparation-\(dispatch.attempt.id).json"))
            let executable = preparation.space.directory.appendingPathComponent("provider.py")
            try await CommandExecutionPolicy.$allowedTestExecutables.withValue(CommandExecutionPolicy.allowedTestExecutables.union([executable.path])) {
                try await workspace.submitPrepared(dispatch)
                await #expect(throws: (any Error).self) { try await workspace.submitPrepared(dispatch) }
                try await workspace.approvePlan(request)
                let deadline = ContinuousClock.now.advanced(by: .seconds(8))
                var snapshot = try await workspace.snapshot()
                while snapshot.commands.contains(where: \.holdsProviderSlot), ContinuousClock.now < deadline {
                    try await Task.sleep(for: .milliseconds(20)); snapshot = try await workspace.snapshot()
                }
                #expect(snapshot.commands.count == 1 && snapshot.commands.first?.recovery == .terminationObserved)
                #expect(snapshot.workflows.first?.state != .completed)
                #expect(try String(contentsOf: preparation.space.directory.appendingPathComponent("src/result.txt"), encoding: .utf8) == "synthetic result")
                #expect(try await f.git.git(["rev-parse", "HEAD"]) == head)
                #expect(try await f.git.git(["status", "--porcelain"]).isEmpty)
                try Data("later external change\n".utf8).write(to: f.git.repo.appendingPathComponent("shared.txt"))
                try await workspace.approvePlan(request)
                #expect(try await workspace.snapshot().commands.count == 1)
                #expect(try String(contentsOf: f.git.repo.appendingPathComponent("shared.txt"), encoding: .utf8) == "later external change\n")
                try Data("base\n".utf8).write(to: f.git.repo.appendingPathComponent("shared.txt"))
            }
            await workspace.close()
            let reopened = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            let restored = try await reopened.snapshot()
            #expect(restored.commands.count == 1 && restored.workflows.first?.execution?.control == .paused)
            await reopened.close()
            let registration = f.storage.appendingPathComponent("Workflows/v1/execution/\(id)/runner/registration.json")
            try Data("{}".utf8).write(to: registration)
            await #expect(throws: (any Error).self) { try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config) }
        }
    }
    @Test func workflowNewTaskReachesReviewedPlanAndRejectsChangedBase() async throws {
        let f = try await PlanningWorkspaceFixture.make(); defer { f.git.remove() }
        try await f.grant {
            let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.storage, syntheticConfiguration: f.config))
            #expect(try await workspace.planningProjects().count == 1)
            let id = try await workspace.createWorkflow(projectID: f.project.id, goal: "합성 계획 입력")
            let created = try #require(try await workspace.snapshot(observing: false).workflows.first { $0.id == id })
            try await workspace.generatePlan(id, revision: created.revision)
            let ready = try #require(try await workspace.snapshot(observing: false).workflows.first { $0.id == id })
            #expect(ready.state == .awaitingPlanApproval && ready.attempts.isEmpty)
            let request = try await workspace.planApproval(id, dispositions: [])
            try Data("external\n".utf8).write(to: f.git.repo.appendingPathComponent("shared.txt"))
            await #expect(throws: (any Error).self) { try await workspace.approvePlan(request) }
            #expect(try await workspace.snapshot(observing: false).commands.isEmpty)
            await workspace.close()
        }
    }
}

struct PlanningWorkspaceFixture {
    let git: WorkflowArtifactFixture
    let storage: URL
    let config: URL
    let project: WorkflowPlanningProject
    let retrospective: WorkflowRegistration
    static func make(reviewStep: Bool = false, waitsForCompletion: Bool = false, diamond: Bool = false,
                     gatedCandidateValidation: Bool = false, completeUsage: Bool = false,
                     modelRequest: WorkflowModelRequest? = nil, observeCLIVersion: Bool = false) async throws -> Self {
        let git = try await WorkflowArtifactFixture.make()
        let providerRoot = git.root.appendingPathComponent("providers")
        try FileManager.default.createDirectory(at: providerRoot, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        func versioned(_ body: String) -> String {
            guard observeCLIVersion, let newline = body.firstIndex(of: "\n") else { return body }
            let split = body.index(after: newline)
            return String(body[..<split]) + "import sys\nif sys.argv[1:]==['--version']:\n print('synthetic-v1');sys.exit(0)\n" + body[split...]
        }
        func pinnedCodex(_ body: String) throws -> String {
            guard let modelRequest else { return body }
            let request = String(decoding: try WorkflowDigest.encode(modelRequest), as: UTF8.self)
            return body.replacingOccurrences(of: " elif method=='thread/start':", with:
                " elif method=='thread/start':\n  expected=\(request)\n  assert p.get('model')==expected['model'] and p.get('config',{}).get('model_reasoning_effort')==expected['effort']")
                .replacingOccurrences(of: " elif method=='turn/start':", with:
                    " elif method=='turn/start':\n  assert p.get('model')==expected['model'] and p.get('effort')==expected['effort']")
        }
        var codexBody = try pinnedCodex(WorkflowPlanningRuntimeTests.codex)
        if completeUsage {
            codexBody = codexBody.replacingOccurrences(of: "  send({'method':'turn/completed'", with:
                "  counts={'inputTokens':120,'cachedInputTokens':20,'outputTokens':10,'reasoningOutputTokens':0,'totalTokens':130}\n  send({'method':'thread/tokenUsage/updated','params':{'threadId':'synthetic-planner','turnId':'turn-1','tokenUsage':{'total':counts,'last':counts}}})\n  send({'method':'turn/completed'")
        }
        var planner = codexBody
        if diamond {
            planner = planner.replacingOccurrences(of: "  send({'method':'turn/started'", with:
                "  for n,parents in [(2,[1]),(3,[1]),(4,[2,3]),(5,[4])]: steps.append({'id':'00000000-0000-0000-0000-%012d'%n,'role':'review' if n==5 else 'implementation','dependencies':['00000000-0000-0000-0000-%012d'%p for p in parents],'allowedPaths':['src'],'validationIDs':['test']})\n  send({'method':'turn/started'")
        } else if reviewStep {
            planner = planner.replacingOccurrences(of: "  send({'method':'turn/started'", with:
                "  steps.append({'id':'00000000-0000-0000-0000-000000000002','role':'review','dependencies':[steps[0]['id']],'allowedPaths':['src'],'validationIDs':['test']})\n  send({'method':'turn/started'")
        }
        let codex = try planningScript(versioned(planner), name: "codex.py", root: providerRoot)
        let retrospectiveExecutable = try planningScript(versioned(pinnedCodex(WorkflowRetrospectiveRuntimeTests.codex)), name: "retrospective.py", root: providerRoot)
        var claudeBody = completeUsage ? WorkflowPlanningRuntimeTests.claude.replacingOccurrences(of: " 'permission_denials':[]", with:
            " 'usage':{'input_tokens':100,'cache_creation_input_tokens':10,'cache_read_input_tokens':20,'output_tokens':5},'permission_denials':[]") : WorkflowPlanningRuntimeTests.claude
        if let modelRequest {
            let request = String(decoding: try WorkflowDigest.encode(modelRequest), as: UTF8.self)
            claudeBody = claudeBody.replacingOccurrences(of: "assert args", with:
                "expected=\(request)\nassert args[args.index('--model')+1]==expected['model'] and args[args.index('--effort')+1]==expected['effort']\nassert args")
        }
        let claude = try planningScript(versioned(claudeBody), name: "claude.py", root: providerRoot)
        var implementationBody = codexBody
            .replacingOccurrences(of: "p['sandbox']=='read-only' and p['approvalPolicy']=='never'", with: "p['sandbox']=='workspace-write' and p['approvalPolicy']=='on-request'")
            .replacingOccurrences(of: "'type':'readOnly'", with: "'type':'workspaceWrite'")
            .replacingOccurrences(of: "'approvalPolicy':'never'", with: "'approvalPolicy':'on-request'")
            .replacingOccurrences(of: "  try: open('forbidden','w')\n  except PermissionError: pass\n  else: raise RuntimeError('write allowed')", with: "  import pathlib; pathlib.Path('src').mkdir(exist_ok=True); pathlib.Path('src/result.txt').write_text('synthetic result')")
            .replacingOccurrences(of: "=='planning'", with: "=='implementation'")
        if waitsForCompletion {
            implementationBody = implementationBody.replacingOccurrences(of: "  packet=json.loads", with:
                "  import time, pathlib; gate=pathlib.Path('src/continue'); gate.parent.mkdir(exist_ok=True)\n  while not gate.exists(): time.sleep(.01)\n  gate.unlink()\n  packet=json.loads")
        }
        if diamond {
            implementationBody = implementationBody.replacingOccurrences(of: "  import pathlib; pathlib.Path('src').mkdir(exist_ok=True); pathlib.Path('src/result.txt').write_text('synthetic result')", with: "")
                .replacingOccurrences(of: "  send({'method':'item/agentMessage/delta'", with: "  send({'id':77,'method':'item/tool/requestUserInput','params':{'threadId':'synthetic-planner','turnId':'turn-1','questions':[{'id':'q','question':'합성 diamond 질문','isSecret':True}]}})\n  answer=json.loads(sys.stdin.readline()); assert answer['id']==77 and answer['result']['answers']['q']['answers']==['fixture-answer']\n  import pathlib; pathlib.Path('src').mkdir(exist_ok=True)\n  for artifact in packet['manifest']['artifacts']: assert list(pathlib.Path('src').glob('*.txt'))\n  pathlib.Path('src',packet['manifest']['attemptID']+'.txt').write_text(packet['manifest']['projectID'])\n  send({'method':'item/agentMessage/delta'")
        }
        let implementation = try planningScript(versioned(implementationBody), name: "provider.py", root: git.repo)
        try await git.git(["add", "provider.py"])
        try await git.git(["-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-qm", "synthetic provider"])
        let validator = providerRoot.appendingPathComponent("test.sh")
        let validationBody = gatedCandidateValidation ? """
        #!/bin/sh
        root='\(providerRoot.path)'
        if [ -f "$root/validation-first" ]; then
          touch "$root/candidate-started"
          while [ ! -f "$root/candidate-continue" ]; do sleep .01; done
        else
          touch "$root/validation-first"
        fi
        exit 0

        """ : "#!/bin/sh\nexit 0\n"
        try Data(validationBody.utf8).write(to: validator)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: validator.path)
        let launcher = URL(fileURLWithPath: RuntimePath.canonical(URL(fileURLWithPath: ".build/debug/PlocPTYLauncher")))
        func registration(_ role: WorkflowRole, executable: URL, directory: URL) async throws -> WorkflowRegistration {
            let provider: WorkflowProvider = role == .review ? .claude : .codex
            let registration = try WorkflowRegistration(project: git.project, provider: provider, role: role,
                directory: directory, executable: executable, launcher: launcher, modelRequest: modelRequest)
            guard observeCLIVersion else { return registration }
            let probeRoot = providerRoot.appendingPathComponent("versions-\(role.rawValue)")
            try RuntimeStoragePolicy.privateDirectory(probeRoot)
            let probe = try WorkflowCLIVersionProbe(directory: probeRoot)
            do {
                let evidence = try await CommandExecutionPolicy.$allowedTestExecutables.withValue(Set([executable.path, launcher.path, "/usr/bin/sandbox-exec"])) {
                    try #require(try await probe.run(id: UUID(), registration: registration).evidence)
                }
                await probe.close()
                return try .init(project: git.project, provider: provider, role: role, directory: directory, executable: executable,
                    launcher: launcher, modelRequest: modelRequest, cliVersionEvidence: evidence)
            } catch { await probe.close(); throw error }
        }
        var project = try await WorkflowPlanningProject(project: git.project,
            planner: registration(.planning, executable: codex, directory: providerRoot),
            reviewer: registration(.review, executable: claude, directory: providerRoot),
            implementation: registration(.implementation, executable: implementation, directory: git.repo),
            commands: [.init(id: "test", executable: validator, timeout: 5)], allowedPaths: ["src"],
            instructions: planningScope().instructions, instructionVersion: 1, testConfigurationVersion: 1)
        if reviewStep || diamond { project.reviewEnabled = true }
        let storage = git.root.appendingPathComponent("workflow")
        let store = try WorkflowStore.open(storageDirectory: storage); store.close()
        let config = storage.appendingPathComponent("planning-ui.json")
        let retrospective = try await registration(.retrospective, executable: retrospectiveExecutable, directory: providerRoot)
        try RuntimeStoragePolicy.write(WorkflowWorkspaceLaunch(storageDirectory: storage, registrations: [], planningProjects: [project], retrospectiveRegistrations: [retrospective]), at: config)
        return .init(git: git, storage: storage, config: config, project: project, retrospective: retrospective)
    }
    func grant<T>(_ body: () async throws -> T) async rethrows -> T {
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue(Set([retrospective.executable.path, project.planner.executable.path, project.reviewer.executable.path,
            project.planner.launcher.path, "/usr/bin/sandbox-exec"] + project.commands.map { $0.executable.path }), operation: body)
    }
}
