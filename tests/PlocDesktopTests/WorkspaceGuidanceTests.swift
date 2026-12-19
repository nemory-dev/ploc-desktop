import Foundation
import PlocCore
import Testing
@testable import PlocDesktop

@Test @MainActor func guidanceStorageRetryClearsOnlyRecoveredWriteFailureWithoutLaunching() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = AgentWorkspaceModel(directory: root)
    await model.load()
    await model.saveReportingError()
    let file = root.appendingPathComponent("tasks.json")
    try FileManager.default.removeItem(at: file)
    try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
    await model.saveReportingError()
    #expect(!model.canStart)
    #expect(model.storageIssue == .write)
    #expect(model.errorMessage != nil)
    try FileManager.default.removeItem(at: file)
    await model.saveReportingError()
    #expect(model.canStart)
    #expect(model.storageIssue == nil)
    #expect(model.errorMessage == nil)
    #expect(model.tasks.isEmpty && !model.hasActiveRun)

    await model.startNewTask() // Empty goal: unrelated validation failure must survive a storage-only retry.
    let validationError = model.errorMessage
    #expect(validationError != nil)
    await model.saveReportingError()
    #expect(model.errorMessage == validationError)
}

@Test @MainActor func guidanceReadFailureRetryPreservesCorruptFileAndNeverCreatesRun() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let file = root.appendingPathComponent("tasks.json")
    try Data("corrupt".utf8).write(to: file)
    let model = AgentWorkspaceModel(directory: root)
    await model.load()
    #expect(model.storageIssue == .read)
    await model.saveReportingError()
    #expect(model.storageIssue == .read)
    #expect(!model.canStart && model.tasks.isEmpty)
    #expect(try String(contentsOf: file, encoding: .utf8) == "corrupt")
}

@Test func guidanceUsesOriginalTerminalOnlyForConnectedClaudeAndDoesNotInventApproval() {
    var claude = AgentRun(provider: .claude)
    claude.state = .running
    let guidance = WorkspaceGuidance(run: claude, connected: true)
    #expect(guidance.kind == .terminal)
    #expect(guidance.usesTerminalInput)
    #expect(!guidance.canInspectChanges)
    var codex = AgentRun(provider: .codex)
    codex.state = .awaitingApproval
    #expect(WorkspaceGuidance(run: codex, connected: true).kind == .approval)
    #expect(!WorkspaceGuidance(run: codex, connected: true).usesTerminalInput)
}

@Test @MainActor func guidanceResumeChecksEveryRunOfSelectedTaskBeforeEnteringWorkspace() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let project = root.appendingPathComponent("project")
    try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    var task = AgentTask(workspace: project.path, goal: "synthetic", provider: .claude)
    task.runs[0].state = .needsReview
    var latest = AgentRun(provider: .claude)
    latest.sessionID = task.runs[0].sessionID
    latest.state = .unknown
    latest.processID = ProcessInfo.processInfo.processIdentifier
    task.runs.append(latest)
    try await AgentTaskStore(directory: root).save([task])
    let model = AgentWorkspaceModel(directory: root, lockDirectory: root.appendingPathComponent("locks"))
    await model.load()
    model.selectedRunID = task.runs[0].id
    #expect(model.selectedTaskProcessBlockReason?.contains("이전 CLI") == true)
    model.followUp = "continue"
    var enteredWorkspace = false
    model.workspaceValidator = { _ in
        enteredWorkspace = true
        throw AgentRuntimeError.message("unexpected workspace entry")
    }
    await model.resumeSelected()
    #expect(!enteredWorkspace)
    #expect(model.tasks[0].runs.count == 2)
    #expect(model.errorMessage?.contains("이전 CLI") == true)
    #expect(!model.hasActiveRun)
}

@Test @MainActor func guidanceReusedPIDDoesNotBlockWhenRecordedStartIdentityDiffers() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    var task = AgentTask(workspace: "/synthetic", goal: "synthetic", provider: .codex)
    task.runs[0].state = .unknown
    task.runs[0].processID = ProcessInfo.processInfo.processIdentifier
    let store = AgentTaskStore(directory: root)
    try await store.save([task])
    // This process has the same PID but cannot have started at the synthetic recorded time.
    var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode([task])) as? [[String: Any]])
    var runs = try #require(json[0]["runs"] as? [[String: Any]])
    runs[0]["processIdentity"] = ["startSeconds": 1, "startMicroseconds": 0]
    json[0]["runs"] = runs
    try JSONSerialization.data(withJSONObject: json).write(to: root.appendingPathComponent("tasks.json"))
    let model = AgentWorkspaceModel(directory: root, lockDirectory: root.appendingPathComponent("locks"))
    await model.load()
    #expect(model.selectedTaskProcessBlockReason == nil)
    #expect(model.selectedRun?.processID == ProcessInfo.processInfo.processIdentifier)
    #expect(!model.hasActiveRun)
}

@Test @MainActor func guidanceRefreshPreservesPastRunEvidenceAndUpdatesOnlyLatestIdleRun() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let project = root.appendingPathComponent("project")
    try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let result = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: project)
    #expect(result.exitCode == 0)
    var task = AgentTask(workspace: project.path, goal: "synthetic", provider: .codex)
    task.runs[0].state = .needsReview
    task.runs[0].after = try await WorkspaceReview.capture(directory: project)
    let original = try #require(task.runs[0].after)
    var latest = AgentRun(provider: .codex)
    latest.state = .needsReview
    latest.after = original
    task.runs.append(latest)
    try await AgentTaskStore(directory: root.appendingPathComponent("state")).save([task])
    let model = AgentWorkspaceModel(directory: root.appendingPathComponent("state"), lockDirectory: root.appendingPathComponent("locks"))
    await model.load()
    try Data("later change".utf8).write(to: project.appendingPathComponent("later.txt"))
    model.selectedRunID = task.runs[0].id
    await model.refreshSelectedReview()
    #expect(model.selectedRun?.after?.capturedAt == original.capturedAt)
    #expect(model.selectedRun?.after?.fingerprint == original.fingerprint)
    model.selectedRunID = latest.id
    await model.refreshSelectedReview()
    #expect(model.selectedRun?.after?.fingerprint != original.fingerprint)
    let saved = try await AgentTaskStore(directory: root.appendingPathComponent("state")).load()
    #expect(saved[0].runs[0].after?.fingerprint == original.fingerprint)
}

@Test @MainActor func guidanceRefreshDoesNotCaptureWhileAnotherExecutionIsPreparing() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    var task = AgentTask(workspace: root.path, goal: "old", provider: .claude)
    task.runs[0].state = .needsReview
    try await AgentTaskStore(directory: root).save([task])
    let model = AgentWorkspaceModel(directory: root, lockDirectory: root.appendingPathComponent("locks"))
    await model.load()
    var release = false, captures = 0
    model.workspaceValidator = { _ in
        captures += 1
        while !release { try await Task.sleep(for: .milliseconds(10)) }
        throw AgentRuntimeError.message("synthetic preparation failure")
    }
    model.goal = "new"; model.workspacePath = root.path
    let starting = Task { @MainActor in await model.startNewTask() }
    while captures == 0 { try await Task.sleep(for: .milliseconds(10)) }
    // A second capture would wait on the same gate; release only after it can be observed.
    let refreshing = Task { @MainActor in await model.refreshSelectedReview() }
    for _ in 0..<20 where captures == 1 { try await Task.sleep(for: .milliseconds(10)) }
    let capturedDuringPreparation = captures
    release = true
    await refreshing.value; await starting.value
    #expect(capturedDuringPreparation == 1)
    #expect(model.tasks[0].runs[0].after == nil)
}

@Test func guidanceInterruptedWithoutSessionDoesNotPromiseResume() {
    var run = AgentRun(provider: .codex)
    run.state = .interrupted
    let guidance = WorkspaceGuidance(run: run, connected: false)
    #expect(!guidance.nextStep.contains("같은 세션에서 이어갈 수"))
    #expect(guidance.nextStep.contains("세션 ID"))
}

@Test func guidanceInterruptedInRestrictedLaneExplainsRestriction() {
    var run = AgentRun(provider: .claude)
    run.state = .interrupted
    let restricted = WorkspaceGuidance(run: run, connected: false, executionAllowed: false)
    #expect(!restricted.nextStep.contains("같은 세션에서 이어갈 수"))
    #expect(restricted.nextStep.contains("추가 실행이 제한"))
    #expect(WorkspaceGuidance(run: run, connected: false).nextStep.contains("같은 세션에서 이어갈 수"))
}

@Test @MainActor func guidanceStorageRecoveryPreservesLaterExecutionFailure() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = AgentWorkspaceModel(directory: root, lockDirectory: root.appendingPathComponent("locks"))
    await model.load()
    await model.saveReportingError()
    var entered = false, release = false
    model.workspaceValidator = { _ in
        entered = true
        while !release { try await Task.sleep(for: .milliseconds(10)) }
        throw AgentRuntimeError.message("workspace unavailable")
    }
    model.goal = "synthetic"; model.workspacePath = root.path
    let starting = Task { @MainActor in await model.startNewTask() }
    while !entered { try await Task.sleep(for: .milliseconds(10)) }
    let file = root.appendingPathComponent("tasks.json")
    try FileManager.default.removeItem(at: file)
    try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
    await model.saveReportingError()
    #expect(model.storageIssue == .write)
    release = true
    await starting.value
    #expect(model.errorMessage == "workspace unavailable")
    try FileManager.default.removeItem(at: file)
    await model.saveReportingError()
    #expect(model.storageIssue == nil)
    #expect(model.errorMessage == "workspace unavailable")
    #expect(model.tasks.isEmpty && !model.hasActiveRun)
}

@Test @MainActor func guidanceStorageRecoveryClearsWriteFailureReportedDuringLaunch() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let project = root.appendingPathComponent("project")
    try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let result = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: project)
    #expect(result.exitCode == 0)
    let model = AgentWorkspaceModel(directory: root.appendingPathComponent("state"), lockDirectory: root.appendingPathComponent("locks"))
    await model.load()
    await model.saveReportingError()
    let file = model.recordFileURL
    var captures = 0
    model.workspaceValidator = { _ in
        captures += 1
        if captures == 2 {
            try FileManager.default.removeItem(at: file)
            try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        }
    }
    model.goal = "synthetic"; model.workspacePath = project.path
    // Reach the storage failure with a valid executable. Nothing can launch before persistence.
    let cli = root.appendingPathComponent("codex")
    try Data(handoffCodex.utf8).write(to: cli)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
    await withFixtureExecutables([cli]) {
        model.cliPaths[.codex] = cli.path
        await model.startNewTask()
    }
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("codex.calls").path))
    #expect(model.storageIssue == .write)
    #expect(model.errorMessage != nil)
    #expect(model.codex == nil && model.terminal == nil)
    try FileManager.default.removeItem(at: file)
    await model.saveReportingError()
    #expect(model.storageIssue == nil)
    #expect(model.errorMessage == nil)
    #expect(model.tasks.count == 1 && !model.hasActiveRun)
}

@Test(arguments: [AgentRunState.interrupted, .unknown, .failed, .needsReview])
func guidanceAfterTerminationLeadsToInspectionRatherThanNewExecution(state: AgentRunState) {
    var run = AgentRun(provider: .claude)
    run.state = state
    let guidance = WorkspaceGuidance(run: run, connected: false)
    #expect(guidance.canInspectChanges)
    #expect(!guidance.usesTerminalInput)
    #expect(guidance.kind != .running && guidance.kind != .terminal && guidance.kind != .approval)
}
