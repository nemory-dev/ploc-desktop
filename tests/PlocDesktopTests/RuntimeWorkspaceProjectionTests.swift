import AppKit
import Foundation
import os
import PlocCore
import PlocRuntime
import PlocRuntimeProtocol
import Testing
@testable import PlocDesktop

@Suite(.serialized) struct RuntimeWorkspaceProjectionTests {
    @Test @MainActor func parallelClientQuitUsesOwnersDrainInsteadOfDetachedCachedRunIDs() async throws {
        _ = NSApplication.shared
        let f = try DesktopEngineFixture(terminal: true); defer { f.remove() }
        for args in [["init", "-q"], ["add", "."], ["-c", "core.hooksPath=/dev/null", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-qm", "baseline"]] {
            #expect(try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: args, directory: f.repo).exitCode == 0)
        }
        let configuration = try RuntimeSyntheticWorkspace(root: f.root, launcher: f.launcher, codex: f.codex, claude: f.claude)
        let storage = f.root.appendingPathComponent("parallel")
        let locks = f.root.appendingPathComponent("locks")
        let engine = try await configuration.openParallel(legacyDirectory: storage, lockDirectory: locks)
        let group = try await engine.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
        let model = ParallelWorkspaceModel(directory: storage, lockDirectory: locks, runtimeConfiguration: configuration, runtimeEngine: engine)
        await model.load()
        let child = try #require(model.model(for: .claude))
        let executable = URL(fileURLWithPath: group.claudePath).appendingPathComponent("fixture-claude")
        try await withFixtureExecutables([executable, f.launcher]) {
            await model.retryLane(.claude)
            for _ in 0..<500 {
                try await child.refreshRuntime()
                if child.selectedRun?.state == .running { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            let pid = try #require(child.selectedRun?.processID)
            #expect(kill(pid, 0) == 0)
            #expect(await model.prepareToQuit())
            #expect(kill(pid, 0) == -1)
        }
    }
    @Test(arguments: [false, true]) @MainActor func facadeProjectionAndMutationNeverOpenAViewStore(useXPC: Bool) async throws {
        let f = try DesktopEngineFixture(); defer { f.remove() }
        var task = AgentTask(workspace: f.repo.path, goal: "large facade UI", provider: .codex)
        task.runs[0].state = .needsReview; task.runs[0].output = String(repeating: "한글/", count: 140_000)
        ExperienceLearning.prepare(task: &task, runID: task.runs[0].id)
        try await AgentTaskStore(directory: f.legacy).save([task])
        let config = try RuntimeSyntheticWorkspace(root: f.root, launcher: f.launcher, codex: f.codex, claude: f.claude)
        let engine = try await config.open(legacyDirectory: f.legacy, lockDirectory: f.root.appendingPathComponent("locks"))
        let facade = RuntimeOperationsHost(workspace: engine, repositories: [:])
        let listener = useXPC ? RuntimeXPCListener(host: facade, policy: .init(expectedUID: getuid(), signatureCheck: { _ in true })) : nil
        defer { listener?.invalidate() }
        let transport = listener.map { RuntimeXPCClient(endpoint: $0.endpoint) }; defer { transport?.invalidate() }
        let client = RuntimeWorkspaceClient(host: transport.map { $0 as any RuntimeHost } ?? facade)
        let viewStore = f.root.appendingPathComponent("view-only")
        let model = AgentWorkspaceModel(directory: viewStore, runtimeClient: client)
        await model.load()
        #expect(model.tasks.count == 1)
        let exactOutput = model.selectedRun?.output == task.runs[0].output
        #expect(exactOutput)
        let draft = try #require(task.experiences?.first)
        await model.dismissExperience(id: draft.id)
        #expect(try await engine.state().tasks[0].experiences?[0].state == .dismissed)
        #expect(try await client.queryLastReceipt().taskID == task.id)
        #expect(!FileManager.default.fileExists(atPath: viewStore.path))
        await model.detachRuntimeProjection()
        #expect(await engine.shutdown())
    }
    @Test(arguments: [false, true]) @MainActor func syntheticWorkspaceKeepsM2M3AndExactResumeSession(useXPC: Bool) async throws {
        _ = NSApplication.shared
        let f = try DesktopEngineFixture(); defer { f.remove() }
        try await withFixtureExecutables([f.codex, f.claude, f.launcher]) {
            _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: f.repo)
            let (model, engine, listener, transport) = try await f.facadeModel(useXPC: useXPC)
            defer { listener?.invalidate(); transport?.invalidate() }
            await model.load()
            model.workspacePath = f.repo.path; model.goal = "synthetic engine"; model.provider = .codex
            await model.startNewTask()
            try await wait(model) { !$0.hasActiveRun }
            let initial = try #require(model.selectedRun)
            #expect(initial.state == .needsReview)
            #expect(initial.assistantResponse == "CODEX_EVIDENCE")
            #expect(model.codex == nil && model.terminal == nil)
            #expect(model.selectedTask?.experiences?.count == 1)
            let draft = try #require(model.selectedTask?.experiences?.first)
            await model.confirmExperience(id: draft.id, judgment: "변경을 검토한다", condition: "실행 응답이 종료됐을 때", reason: "합성 관찰")
            #expect(model.selectedTask?.experiences?.first?.state == .confirmed)
            model.followUp = "추가 요청"
            await model.resumeSelected()
            try await wait(model) { !$0.hasActiveRun }
            #expect(model.selectedRun?.sessionID == initial.sessionID)
            await model.startReview()
            try await wait(model) { !$0.hasActiveRun }
            #expect(model.selectedRun?.effectivePurpose == .review)
            #expect(model.selectedRun?.state == .needsReview)
            model.reviewResponseConfirmed = true
            await model.startFix()
            try await wait(model) { !$0.hasActiveRun }
            #expect(model.selectedRun?.effectivePurpose == .fix)
            #expect(model.selectedRun?.sessionID == initial.sessionID)
            #expect(model.selectedTask?.runs.count == 4)
            #expect(!FileManager.default.fileExists(atPath: f.legacy.appendingPathComponent("tasks.json").path))
            await model.purgeRuntimeOutput(runID: initial.id)
            #expect(model.errorMessage == nil)
            #expect(model.runtimeOutputStatuses[initial.id]?.coverage == .purged)
            let removed = try #require(model.selectedTask?.runs.first(where: { $0.id == initial.id }))
            #expect(removed.output.isEmpty && removed.assistantResponse == nil)
            #expect(model.selectedTask?.runs.allSatisfy { $0.outputContentUnavailable == true && $0.initialPrompt == nil } == true)
            model.selectedRunID = initial.id
            model.followUp = "삭제한 근거 재개 금지"
            await model.resumeSelected()
            #expect(model.selectedTask?.runs.count == 4)
            #expect(await model.prepareToQuit())
            #expect(await engine.shutdown())
        }
    }

    @Test(arguments: [false, true]) @MainActor func terminalDetachReplaysWithoutResendingKeysAndKeepsProcess(useXPC: Bool) async throws {
        _ = NSApplication.shared
        let f = try DesktopEngineFixture(terminal: true); defer { f.remove() }
        try await withFixtureExecutables([f.codex, f.claude, f.launcher]) {
            _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: f.repo)
            let (model, engine, listener, transport) = try await f.facadeModel(useXPC: useXPC)
            defer { listener?.invalidate(); transport?.invalidate() }
            await model.load()
            model.workspacePath = f.repo.path; model.goal = "terminal"; model.provider = .claude
            await model.startNewTask()
            await model.attachRuntimeTerminal() // Preparing is a deferred connection, not an error.
            #expect(model.errorMessage == nil)
            try await wait(model) { $0.selectedRun?.state == .running }
            await model.attachRuntimeTerminal()
            try await wait(model) { $0.runtimeTerminal?.transcript.contains("READY") == true }
            let pid = try #require(model.selectedRun?.processID)
            #expect(model.selectedTaskProcessBlockReason == nil)
            let obsoleteInput = model.runtimeTerminal?.onInput
            await model.detachRuntimeProjection()
            #expect(kill(pid, 0) == 0)
            try await model.reconnectRuntimeProjection()
            await model.attachRuntimeTerminal()
            #expect(model.runtimeTerminal?.transcript.contains("READY") == true)
            obsoleteInput?(Data("STALE".utf8))
            try await Task.sleep(for: .milliseconds(50))
            #expect(!FileManager.default.fileExists(atPath: f.repo.appendingPathComponent("input-effect").path))
            model.runtimeTerminal?.onInput?(Data("END".utf8))
            try await wait(model) { !$0.hasActiveRun }
            #expect(model.selectedRun?.state == .needsReview)
            #expect(try Data(contentsOf: f.repo.appendingPathComponent("input-effect")) == Data("END".utf8))
            #expect(kill(pid, 0) == -1)
            #expect(await model.prepareToQuit())
            #expect(await engine.shutdown())
        }
    }

    @Test(arguments: [false, true]) @MainActor func approvalProjectionReconnectDoesNotCreateAnotherProviderOrReplayDecision(useXPC: Bool) async throws {
        _ = NSApplication.shared
        let original = """
  send({'method':'item/agentMessage/delta','params':{'threadId':thread,'turnId':'turn','delta':'CODEX_EVIDENCE'}})
  send({'method':'turn/completed','params':{'threadId':thread,'turn':{'id':'turn','status':'completed'}}})
"""
        let replaced = """
  send({'method':'item/agentMessage/delta','params':{'threadId':thread,'turnId':'turn','delta':'BEFORE_APPROVAL'}})
  send({'id':7,'method':'item/commandExecution/requestApproval','params':{'threadId':thread,'turnId':'turn','itemId':'tool','command':'synthetic approval'}})
 elif method is None and ident==7:
  pathlib.Path('approval-effect').open('a').write('x')
  send({'method':'item/started','params':{'threadId':thread,'turnId':'turn','item':{'id':'final','type':'agentMessage'}}})
  send({'method':'item/agentMessage/delta','params':{'threadId':thread,'turnId':'turn','delta':'AFTER_APPROVAL'}})
  send({'method':'turn/completed','params':{'threadId':thread,'turn':{'id':'turn','status':'completed'}}})
"""
        let f = try DesktopEngineFixture(codexSource: handoffCodex.replacingOccurrences(of: original, with: replaced)); defer { f.remove() }
        try await withFixtureExecutables([f.codex, f.claude, f.launcher]) {
            _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: f.repo)
            let (model, engine, listener, transport) = try await f.facadeModel(useXPC: useXPC)
            defer { listener?.invalidate(); transport?.invalidate() }
            await model.load()
            model.workspacePath = f.repo.path; model.goal = "approval"
            await model.startNewTask()
            try await wait(model) { !$0.runtimeApprovals.isEmpty }
            #expect(model.selectedRun?.output.contains("BEFORE_APPROVAL") == true)
            let approval = try #require(model.runtimeApprovals.first)
            #expect(approval.scope.taskID == model.selectedTask?.id)
            let pid = try #require(model.selectedRun?.processID)
            await model.detachRuntimeProjection()
            #expect(kill(pid, 0) == 0)
            try await model.reconnectRuntimeProjection()
            #expect(model.runtimeApprovals.first?.id == approval.id)
            #expect(model.selectedRun?.processID == pid)
            await model.answerRuntimeApproval(approval, allow: true, answers: [:])
            try await wait(model) { !$0.hasActiveRun }
            await model.answerRuntimeApproval(approval, allow: true, answers: [:])
            #expect(try String(contentsOf: f.repo.appendingPathComponent("approval-effect"), encoding: .utf8) == "x")
            #expect(model.selectedRun?.assistantResponse == "AFTER_APPROVAL")
            #expect(model.tasks.flatMap(\.runs).count == 1)
            #expect(await model.prepareToQuit())
            #expect(await engine.shutdown())
        }
    }

    @Test @MainActor func invalidSyntheticOptionsNeverOpenLegacyStorage() async throws {
        let f = try DesktopEngineFixture(); defer { f.remove() }
        #expect(throws: (any Error).self) {
            try RuntimeSyntheticLaunch.configuration(arguments: ["--runtime-synthetic-root", f.root.path])
        }
        let model = AgentWorkspaceModel(directory: f.legacy, runtimeLaunchError: "invalid synthetic configuration")
        await model.load()
        #expect(!model.canStart)
        #expect(model.tasks.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: f.legacy.appendingPathComponent("tasks.json").path))
    }

    @MainActor private func wait(_ model: AgentWorkspaceModel, condition: (AgentWorkspaceModel) -> Bool) async throws {
        for _ in 0..<600 {
            try await model.refreshRuntime()
            if condition(model) { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw AgentRuntimeError.message("runtime projection timeout: " + (model.errorMessage ?? "unknown"))
    }
}

private final class DesktopEngineBundleToken {}
@MainActor private struct DesktopEngineFixture {
    let root: URL
    let repo: URL
    let legacy: URL
    let codex: URL
    let claude: URL
    let launcher: URL
    init(terminal: Bool = false, codexSource: String? = nil) throws {
        root = URL(fileURLWithPath: RuntimePath.canonical(FileManager.default.temporaryDirectory.appendingPathComponent("ploc-runtime-ui-\(UUID())")))
        repo = root.appendingPathComponent("repo"); legacy = root.appendingPathComponent("legacy")
        for directory in [root, repo, legacy] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        }
        codex = repo.appendingPathComponent("fixture-codex"); claude = repo.appendingPathComponent("fixture-claude")
        var directory = Bundle(for: DesktopEngineBundleToken.self).bundleURL.deletingLastPathComponent()
        var candidate = directory.appendingPathComponent("PlocPTYLauncher")
        for _ in 0..<8 {
            if FileManager.default.isExecutableFile(atPath: candidate.path) { break }
            directory.deleteLastPathComponent(); candidate = directory.appendingPathComponent("PlocPTYLauncher")
        }
        launcher = URL(fileURLWithPath: RuntimePath.canonical(candidate))
        try Data((codexSource ?? handoffCodex).utf8).write(to: codex)
        let body = terminal ? #"""
        #!/usr/bin/python3
        import json,sys,os,tty,time
        if 'auth' in sys.argv:
         time.sleep(.15)
         print(json.dumps({'loggedIn':True,'authMethod':'claude.ai'}));sys.exit(0)
        tty.setraw(0)
        os.write(1,b'READY')
        b=os.read(0,4096)
        with open('input-effect','wb') as f: f.write(b)
        os.write(1,b'FINAL')
        """# : #"""
        #!/usr/bin/python3
        import sys,json
        if 'auth' in sys.argv:
         print(json.dumps({'loggedIn':True,'authMethod':'claude.ai'}));sys.exit(0)
        print('CLAUDE_REVIEW_EVIDENCE',flush=True)
        """#
        try Data(body.utf8).write(to: claude)
        for file in [codex, claude] { try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path) }
    }
    func facadeModel(useXPC: Bool) async throws -> (AgentWorkspaceModel, RuntimeWorkspaceEngine, RuntimeXPCListener?, RuntimeXPCClient?) {
        let directory = root.appendingPathComponent("client-engine")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let launcher = launcher; let codex = codex; let claude = claude
        let engine = try await RuntimeWorkspaceEngine(syntheticDirectory: directory, legacyDirectory: legacy,
            lockDirectory: root.appendingPathComponent("locks")) { path, run, resuming in
            let base: any RuntimeExecution
            let workspace = URL(fileURLWithPath: path)
            if run.provider == .codex {
                base = CodexRuntimeExecution(launcher: launcher, executable: codex, directory: workspace,
                    sessionID: resuming ? run.sessionID : nil, reviewing: run.effectivePurpose == .review)
            } else {
                let session = try #require(run.sessionID)
                base = ClaudeRuntimeExecution(launcher: launcher, executable: claude, directory: workspace, sessionID: session,
                    resuming: resuming, reviewing: run.effectivePurpose == .review,
                    responseFile: workspace.appendingPathComponent("synthetic-claude-\(session).jsonl"))
            }
            return DesktopFixtureExecution(base: base, allowed: Set([launcher, codex, claude].map { RuntimePath.canonical($0) }))
        }
        let facade = RuntimeOperationsHost(workspace: engine, repositories: [:])
        let repositoryID = try await facade.registerRepository(repo)
        let listener = useXPC ? RuntimeXPCListener(host: facade, policy: .init(expectedUID: getuid(), signatureCheck: { _ in true })) : nil
        let transport = listener.map { RuntimeXPCClient(endpoint: $0.endpoint) }
        let client = RuntimeWorkspaceClient(host: transport.map { $0 as any RuntimeHost } ?? facade)
        let model = AgentWorkspaceModel(directory: root.appendingPathComponent("view-only"), runtimeClient: client, runtimeRepositoryID: repositoryID)
        return (model, engine, listener, transport)
    }
    func model() throws -> AgentWorkspaceModel {
        let config = try RuntimeSyntheticWorkspace(root: root, launcher: launcher, codex: codex, claude: claude)
        return AgentWorkspaceModel(directory: legacy, lockDirectory: root.appendingPathComponent("locks"), runtimeConfiguration: config)
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}

@Test(arguments: [false, true]) @MainActor func parallelRuntimeProjectionUsesEngineLanesAndRetainsPriorReview(useXPC: Bool) async throws {
    _ = NSApplication.shared
    let f = try DesktopEngineFixture(); defer { f.remove() }
    for args in [["init", "-q"], ["add", "."], ["-c", "core.hooksPath=/dev/null", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-qm", "baseline"]] {
        let result = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: args, directory: f.repo)
        #expect(result.exitCode == 0)
    }
    let configuration = try RuntimeSyntheticWorkspace(root: f.root, launcher: f.launcher, codex: f.codex, claude: f.claude)
    let storage = f.root.appendingPathComponent("parallel")
    let locks = f.root.appendingPathComponent("locks")
    try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    let journal = f.root.appendingPathComponent("parallel-client-engine")
    try FileManager.default.createDirectory(at: journal, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    let launcher = f.launcher; let originalCodex = f.codex; let originalClaude = f.claude
    let rejectedExecutable = OSAllocatedUnfairLock(initialState: false)
    let engine = try await RuntimeParallelEngine(syntheticRoot: f.root, syntheticDirectory: journal, legacyDirectory: storage,
        lockDirectory: locks) { group, path, run, resuming in
        let original = run.provider == .codex ? originalCodex : originalClaude
        let workspace = URL(fileURLWithPath: path)
        let executable = workspace.appendingPathComponent(original.lastPathComponent)
        guard original.deletingLastPathComponent().path == group.repository,
              executable.path == RuntimePath.canonical(executable) else { throw RuntimeFailure.invalidScope }
        guard try Data(contentsOf: original) == Data(contentsOf: executable) else {
            rejectedExecutable.withLock { $0 = true }
            throw RuntimeFailure.invalidScope
        }
        let base: any RuntimeExecution
        if run.provider == .codex {
            base = CodexRuntimeExecution(launcher: launcher, executable: executable, directory: workspace,
                sessionID: resuming ? run.sessionID : nil, reviewing: run.effectivePurpose == .review)
        } else {
            let session = try #require(run.sessionID)
            base = ClaudeRuntimeExecution(launcher: launcher, executable: executable, directory: workspace, sessionID: session,
                resuming: resuming, reviewing: run.effectivePurpose == .review,
                responseFile: workspace.appendingPathComponent("synthetic-claude-\(session).jsonl"))
        }
        return DesktopFixtureExecution(base: base, allowed: Set([launcher, executable].map { RuntimePath.canonical($0) }))
    }
    let group = try await engine.create(repository: f.repo, codexGoal: "A", claudeGoal: "B")
    let facade = RuntimeOperationsHost(parallel: engine, repositories: [:])
    let listener = useXPC ? RuntimeXPCListener(host: facade, policy: .init(expectedUID: getuid(), signatureCheck: { _ in true })) : nil
    defer { listener?.invalidate() }
    let transport = listener.map { RuntimeXPCClient(endpoint: $0.endpoint) }; defer { transport?.invalidate() }
    let client = RuntimeWorkspaceClient(host: transport.map { $0 as any RuntimeHost } ?? facade)
    let model = ParallelWorkspaceModel(directory: storage, lockDirectory: locks, runtimeConfiguration: configuration,
        runtimeEngine: engine, runtimeClient: client, runtimeFacade: facade)
    await model.load()
    #expect(model.storageAvailable)
    let a = try #require(model.model(for: .codex)); let b = try #require(model.model(for: .claude))
    let executables = [group.codexPath, group.claudePath].flatMap { path in
        [URL(fileURLWithPath: path).appendingPathComponent("fixture-codex"), URL(fileURLWithPath: path).appendingPathComponent("fixture-claude")]
    }
    let altered = URL(fileURLWithPath: group.codexPath).appendingPathComponent("fixture-codex")
    let original = try Data(contentsOf: altered)
    try Data("#!/bin/sh\nprintf forbidden\n".utf8).write(to: altered)
    await model.retryLane(.codex)
    try #require(a.tasks.isEmpty && a.errorMessage != nil)
    let rejectedID = try #require(a.runtimeReceiptCommandID)
    let codexLane = try await engine.lane(groupID: group.id, lane: .codex)
    // An XPC timeout can precede validation. Keep the file altered until the server rejects it and releases the lane.
    let deadline = ContinuousClock.now.advanced(by: .seconds(5))
    while true {
        if rejectedExecutable.withLock({ $0 }) {
            let state = try await codexLane.state()
            if !state.busy {
                try #require(state.tasks.isEmpty && state.activeRunID == nil)
                break
            }
        }
        try #require(ContinuousClock.now < deadline, "The server did not finish rejecting the altered executable")
        try await Task.sleep(for: .milliseconds(10))
    }
    try await #require(throws: RuntimeFailure.notFound) { try await facade.queryReceipt(rejectedID) }
    try original.write(to: altered)
    try await withFixtureExecutables(executables + [f.launcher]) {
        await model.retryLane(.codex)
        for _ in 0..<500 {
            try await a.refreshRuntime()
            if !a.hasActiveRun { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        // Separate explicit user action after the sibling has settled; never retry a stale command automatically.
        await model.retryLane(.claude)
        for _ in 0..<500 {
            try await a.refreshRuntime(); try await b.refreshRuntime()
            if !a.hasActiveRun && !b.hasActiveRun { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(a.errorMessage == nil && b.errorMessage == nil, "A: \(a.errorMessage ?? "") B: \(b.errorMessage ?? "")")
        #expect(a.tasks.count == 1 && b.tasks.count == 1)
        #expect(a.selectedRun?.state == .needsReview && b.selectedRun?.state == .needsReview)
        #expect(a.codex == nil && b.terminal == nil)
        let projection = RuntimeTerminalProjection(runID: try #require(b.selectedRun?.id))
        let laneEngine = try await engine.lane(groupID: group.id, lane: .claude)
        var cursor: UInt64 = 0
        while true {
            let page = try await laneEngine.events(after: cursor)
            for event in page.events { try projection.apply(event, replay: true) }
            cursor = page.nextSequence
            if !page.hasMore { break }
        }
        #expect(!projection.hasGap && projection.transcript.contains("CLAUDE_REVIEW_EVIDENCE"))
        #expect(!projection.transcript.contains("CODEX_EVIDENCE"))
        await model.confirmLane(.codex); await model.confirmLane(.claude)
        #expect(model.isLaneConfirmed(.codex) && model.isLaneConfirmed(.claude))
        await model.integrate()
        #expect(model.errorMessage == nil)
        #expect(model.selectedGroup?.state == .needsReview)
        let path = try #require(model.selectedGroup?.integrationPath)
        try await withFixtureExecutables([URL(fileURLWithPath: path).appendingPathComponent("fixture-codex"), f.launcher]) {
            await model.startIntegrationReview()
            let review = try #require(model.model(for: .integration))
            for _ in 0..<500 {
                try await review.refreshRuntime()
                if !review.hasActiveRun { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(review.errorMessage == nil && review.selectedRun?.state == .needsReview)
        }
        await model.rebuildIntegration()
        #expect(model.errorMessage == nil)
        #expect(try await model.loadPreviousIntegrationReviews(groupID: group.id, path: path).count == 1)
        #expect(!FileManager.default.fileExists(atPath: storage.appendingPathComponent("parallel-worktrees.json").path))
        #expect(await model.prepareToQuit())
    }
}

private struct DesktopFixtureExecution: RuntimeExecution {
    let base: any RuntimeExecution
    let allowed: Set<String>
    func prepare(runID: UUID, generation: UUID) async throws -> any PreparedRuntimeExecution {
        throw RuntimeFailure.invalidScope
    }
    func prepare(context: RuntimeExecutionContext) async throws -> any PreparedRuntimeExecution {
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue(allowed) {
            try await base.prepare(context: context)
        }
    }
}
