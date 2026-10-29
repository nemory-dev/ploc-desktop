import Foundation
import Testing
@testable import PlocCore

@Test func subscriptionEnvironmentDropsKeysOverridesAndNestedAgentIdentity() {
    let env = CLIConfiguration.environment(source: [
        "PATH": "/opt/homebrew/bin", "HOME": "/synthetic", "OPENAI_API_KEY": "secret",
        "ANTHROPIC_API_KEY": "secret", "ANTHROPIC_BASE_URL": "https://other.invalid",
        "CODEX_HOME": "/other", "CLAUDE_CONFIG_DIR": "/other", "CLAUDECODE": "1",
        "CLAUDE_CODE_USE_BEDROCK": "1", "CLAUDE_CODE_OAUTH_TOKEN": "secret"
    ], directory: "/work")
    #expect(env["HOME"] == "/synthetic")
    #expect(env["PWD"] == "/work")
    #expect(env["OPENAI_API_KEY"] == nil)
    #expect(env["ANTHROPIC_API_KEY"] == nil)
    #expect(env["ANTHROPIC_BASE_URL"] == nil)
    #expect(env["CODEX_HOME"] == nil)
    #expect(env["CLAUDE_CONFIG_DIR"] == nil)
    #expect(env["CLAUDECODE"] == nil)
    #expect(env["CLAUDE_CODE_OAUTH_TOKEN"] == nil)
}

@Test func subscriptionAuthenticationRequiresExplicitProviderProof() throws {
    try CLIConfiguration.validateAuthentication(.codex, output: "Logged in using ChatGPT")
    try CLIConfiguration.validateAuthentication(.claude, output: #"{"loggedIn":true,"authMethod":"claude.ai","apiProvider":"firstParty","apiKeySource":"none"}"#)
    #expect(throws: Error.self) { try CLIConfiguration.validateAuthentication(.codex, output: "Logged in using an API key") }
    #expect(throws: Error.self) { try CLIConfiguration.validateAuthentication(.claude, output: #"{"loggedIn":false}"#) }
    #expect(throws: Error.self) { try CLIConfiguration.validateAuthentication(.claude, output: #"{"loggedIn":true,"authMethod":"api_key"}"#) }
    #expect(throws: Error.self) { try CLIConfiguration.validateAuthentication(.claude, output: #"{"loggedIn":true,"authMethod":"claude.ai","apiKeySource":"apiKeyHelper"}"#) }
}

@Test func cliArgumentsKeepPromptAsDataAndResumeExactSession() {
    let id = UUID().uuidString
    let prompt = "$(touch /tmp/never); --dangerously-skip-permissions"
    let args = CLIConfiguration.claudeArguments(sessionID: id, resuming: false, prompt: prompt)
    #expect(args.suffix(2) == ["--", prompt])
    #expect(args.contains("--session-id"))
    #expect(!args.contains("--dangerously-skip-permissions"))
    #expect(CLIConfiguration.claudeArguments(sessionID: id, resuming: true, prompt: "").contains(id))
    #expect(!CLIConfiguration.claudeArguments(sessionID: id, resuming: true, prompt: "").contains("--continue"))
    #expect(CLIConfiguration.codexArguments.contains("forced_login_method=\"chatgpt\""))
}

@Test func interruptedRunCannotBecomeSuccessfulFromLateCompletion() {
    var run = AgentRun(provider: .codex)
    run.state = .running
    run.requestStop()
    run.finish(.completed)
    #expect(run.state == .needsReview)
    run.state = .interrupted
    run.finish(.completed)
    #expect(run.state == .interrupted)
    run.state = .running
    run.finish(.failed)
    #expect(run.state == .failed)
}

@Test func taskStoreRestoresWithoutAutomaticallyResumingAndRejectsCorruption() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = AgentTaskStore(directory: root)
    var task = AgentTask(workspace: "/work", goal: "fix", provider: .codex)
    task.runs[0].state = .awaitingApproval
    task.runs[0].sessionID = "thread-owned-by-task"
    try await store.save([task])
    let restored = try await AgentTaskStore(directory: root).load()
    #expect(restored.first?.runs.first?.state == .unknown)
    #expect(restored.first?.runs.first?.sessionID == "thread-owned-by-task")
    let mode = try FileManager.default.attributesOfItem(atPath: root.appendingPathComponent("tasks.json").path)[.posixPermissions] as? NSNumber
    #expect(mode?.intValue == 0o600)
    try Data("broken".utf8).write(to: root.appendingPathComponent("tasks.json"))
    await #expect(throws: Error.self) { try await store.load() }
}

@Test func workspaceLeaseRejectsDuplicateAndReleasesExplicitly() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let first = try WorkspaceLease(directory: root, lockDirectory: root)
    #expect(throws: Error.self) { try WorkspaceLease(directory: root, lockDirectory: root) }
    first.release()
    let next = try WorkspaceLease(directory: root, lockDirectory: root)
    next.release()
}

@Test func workspaceLeaseKeepsIdentityWhenFutureDirectoryIsCreated() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let future = root.appendingPathComponent("future")
    let first = try WorkspaceLease(directory: future, lockDirectory: root.appendingPathComponent("locks"))
    let before = RuntimePath.canonical(future)
    try FileManager.default.createDirectory(at: future, withIntermediateDirectories: true)
    #expect(before == RuntimePath.canonical(future))
    #expect(throws: Error.self) { try WorkspaceLease(directory: future, lockDirectory: root.appendingPathComponent("locks")) }
    first.release()
}

@Test func jsonLineFramingHandlesSplitUTF8AndRefusesOversizedFrames() throws {
    var frames = JSONLineFramer(limit: 64)
    let bytes = Data("{\"text\":\"한글\"}\n{}\n".utf8)
    #expect(try frames.append(bytes.prefix(12)).isEmpty)
    #expect(try frames.append(bytes.dropFirst(12)).count == 2)
    #expect(throws: Error.self) { try frames.append(Data(repeating: 65, count: 65)) }
}
