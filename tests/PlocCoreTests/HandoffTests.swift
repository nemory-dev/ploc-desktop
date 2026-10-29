import Foundation
import Testing
@testable import PlocCore

private func handoffSnapshot(_ diff: String = "change") -> WorkspaceReview {
    WorkspaceReview(capturedAt: Date(), rootPath: "/synthetic", revision: "HEAD", status: " M file", diff: diff, truncated: false)
}

@Test func handoffLegacyRunDecodesAsImplementation() throws {
    let run = AgentRun(provider: .codex)
    var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(run)) as? [String: Any])
    json.removeValue(forKey: "purpose"); json.removeValue(forKey: "context")
    let decoded = try JSONDecoder().decode(AgentRun.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(decoded.effectivePurpose == .implementation)
    #expect(decoded.context == nil)
}

@Test func handoffReviewAndFixKeepTaskSourcesAndExactImplementationSession() throws {
    for provider in AgentProvider.allCases {
        var task = AgentTask(workspace: "/synthetic", goal: "keep goal", provider: provider)
        task.runs[0].state = .needsReview; task.runs[0].sessionID = "original-session"
        task.runs[0].output = "implementation evidence"; task.runs[0].after = handoffSnapshot()
        var review = try AgentHandoff.review(task: task, source: task.runs[0], current: handoffSnapshot())
        review.sessionID = "review-session"
        #expect(review.provider != provider)
        #expect(review.effectivePurpose == .review)
        #expect(review.context?.prompt.contains("keep goal") == true)
        #expect(review.context?.prompt.contains("implementation evidence") == true)
        #expect(review.context?.sourceRunID == task.runs[0].id)
        review.state = .needsReview; review.output = "fix edge case"; review.after = handoffSnapshot()
        task.runs.append(review)
        if review.provider == .claude {
            #expect(throws: Error.self) { try AgentHandoff.fix(task: task, review: review, current: handoffSnapshot(), feedback: "") }
            review.userConfirmedReview = true
        }
        let fix = try AgentHandoff.fix(task: task, review: review, current: handoffSnapshot(), feedback: "")
        #expect(fix.provider == provider)
        #expect(fix.sessionID == "original-session")
        #expect(fix.effectivePurpose == .fix)
        #expect(fix.context?.prompt.contains("fix edge case") == true)
        #expect(throws: Error.self) { try AgentHandoff.fix(task: task, review: review, current: handoffSnapshot("changed again"), feedback: "") }
        review.state = .unknown
        #expect(throws: Error.self) { try AgentHandoff.fix(task: task, review: review, current: handoffSnapshot(), feedback: "") }
    }
}

@Test func handoffRejectsForeignRunsAndBoundsPromptWithExplicitTruncation() throws {
    var task = AgentTask(workspace: "/synthetic", goal: "goal", provider: .codex)
    task.runs[0].state = .interrupted; task.runs[0].sessionID = "original"
    task.runs[0].output = String(repeating: "한글 증거 ", count: 50_000)
    let review = try AgentHandoff.review(task: task, source: task.runs[0], current: handoffSnapshot())
    #expect(review.context?.truncated == true)
    #expect((review.context?.prompt.utf8.count ?? 0) <= 65_536)
    #expect(review.context?.prompt.contains("생략") == true)
    #expect(review.context?.sourceOutputHash.count == 64)
    #expect(throws: Error.self) { try AgentHandoff.review(task: task, source: AgentRun(provider: .claude), current: handoffSnapshot()) }
    let foreign = WorkspaceReview(capturedAt: Date(), rootPath: "/another", revision: "HEAD", status: "", diff: "", truncated: false)
    #expect(throws: Error.self) { try AgentHandoff.review(task: task, source: task.runs[0], current: foreign) }
}

@Test func claudeKeepsCustomizationsAndPinsSubscriptionWhileReviewRestrictsTools() throws {
    let args = CLIConfiguration.claudeArguments(sessionID: UUID().uuidString, resuming: false, prompt: "goal")
    #expect(!args.contains("--safe-mode"))
    let index = try #require(args.firstIndex(of: "--settings"))
    let settings = try #require(JSONSerialization.jsonObject(with: Data(args[index + 1].utf8)) as? [String: Any])
    #expect(settings["forceLoginMethod"] as? String == "claudeai")
    #expect(settings["disableAllHooks"] == nil)
    let review = CLIConfiguration.claudeArguments(sessionID: UUID().uuidString, resuming: false, prompt: "review", reviewing: true)
    #expect(review.contains("Read,Glob,Grep"))
    #expect(review.contains("--strict-mcp-config"))
    #expect(!review.contains("--dangerously-skip-permissions"))
}

@Test func reviewSandboxDeniesProjectAndGitWritesButAllowsRuntimeStorage() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let workspace = root.appendingPathComponent("project")
    try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: workspace)
    let plan = try await ReviewSandbox.wrap(executable: URL(fileURLWithPath: "/usr/bin/touch"),
                                             arguments: [workspace.appendingPathComponent("forbidden").path], directory: workspace)
    let denied = try await BoundedCommand.run(executable: plan.executable, arguments: plan.arguments, directory: workspace)
    #expect(denied.exitCode != 0)
    #expect(!FileManager.default.fileExists(atPath: workspace.appendingPathComponent("forbidden").path))
    let outside = root.appendingPathComponent("runtime-state").path
    let allowed = try await ReviewSandbox.wrap(executable: URL(fileURLWithPath: "/usr/bin/touch"), arguments: [outside], directory: workspace)
    #expect(try await BoundedCommand.run(executable: allowed.executable, arguments: allowed.arguments, directory: workspace).exitCode == 0)
}

@Test func handoffFingerprintDetectsChangedUntrackedBinary() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: root)
    let file = root.appendingPathComponent("asset.bin")
    try Data([0, 1, 2]).write(to: file)
    let before = try await WorkspaceReview.capture(directory: root)
    try Data([0, 2, 3]).write(to: file)
    let after = try await WorkspaceReview.capture(directory: root)
    #expect(before.fingerprint != after.fingerprint)
}

@Test func handoffKeepsLaterUserConstraintsAndRecordsActualResumePrompt() throws {
    var task = AgentTask(workspace: "/synthetic", goal: "original goal", provider: .codex)
    task.runs[0].state = .unknown; task.runs[0].sessionID = "owned"
    let original = task.runs[0]
    var resumed = AgentRun(provider: .codex)
    resumed.sessionID = "owned"; resumed.state = .needsReview; resumed.output = "new implementation"
    resumed.context = try AgentHandoff.continuation(task: task, source: original, current: handoffSnapshot(), request: "Do not add libraries")
    #expect(resumed.context?.prompt.contains("Do not add libraries") == true)
    task.runs.append(resumed)
    let review = try AgentHandoff.review(task: task, source: resumed, current: handoffSnapshot())
    #expect(review.context?.prompt.contains("Do not add libraries") == true)
    #expect(review.context?.sourceRunID == resumed.id)
}

@Test func handoffTreatsSelectedFixRequestAsUserDirectionAndKeepsItForNextReview() throws {
    var task = AgentTask(workspace: "/synthetic", goal: "inspect without edits", provider: .claude)
    task.runs[0].sessionID = "implementation"; task.runs[0].state = .interrupted
    task.runs[0].output = "inspected"
    var review = try AgentHandoff.review(task: task, source: task.runs[0], current: handoffSnapshot())
    review.state = .needsReview; review.sessionID = "review"; review.output = "remove side effect"
    review.after = handoffSnapshot(); task.runs.append(review)
    #expect(throws: Error.self) {
        try AgentHandoff.fix(task: task, review: review, current: handoffSnapshot(),
                             feedback: String(repeating: "a", count: 16_384) + " do not touch other files")
    }
    var fix = try AgentHandoff.fix(task: task, review: review, current: handoffSnapshot(), feedback: "This stage authorizes edits to file.py only")
    let context = try #require(fix.context)
    #expect(context.prompt.hasSuffix("사용자가 지정한 수정 요청:\nThis stage authorizes edits to file.py only"))
    #expect(context.userRequest == "This stage authorizes edits to file.py only")
    fix.state = .interrupted; fix.output = "changed file.py"; task.runs.append(fix)
    let next = try AgentHandoff.review(task: task, source: fix, current: handoffSnapshot())
    #expect(next.context?.prompt.contains("This stage authorizes edits to file.py only") == true)
}

@Test func handoffPrefersFullAssistantResponseToPartialTerminalScreen() throws {
    var task = AgentTask(workspace: "/synthetic", goal: "goal", provider: .claude)
    task.runs[0].state = .interrupted; task.runs[0].sessionID = "source"
    task.runs[0].output = "last screen only"
    task.runs[0].assistantResponse = "full response: preserve the first finding"
    let review = try AgentHandoff.review(task: task, source: task.runs[0], current: handoffSnapshot())
    #expect(review.context?.prompt.contains("preserve the first finding") == true)
    #expect(review.context?.sourceResponseHash == AgentHandoff.hash(task.runs[0].assistantResponse!))
    #expect(review.context?.sourceOutputHash == AgentHandoff.hash(task.runs[0].output))
}
