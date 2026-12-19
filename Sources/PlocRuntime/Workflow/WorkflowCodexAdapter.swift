import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol

public struct WorkflowCodexAdapter: RuntimeExecution {
    let registration: WorkflowRegistration
    var usage: WorkflowUsageCollector? = nil
    public static func launch(registration: WorkflowRegistration, context: WorkflowContextPacket) throws -> WorkflowRuntimeLaunch {
        guard registration.provider == .codex, [.planning, .implementation, .retrospective].contains(registration.role),
              registration.role == context.manifest.role else { throw WorkflowAdapterError.unsupportedCapability }
        let capabilities: Set<WorkflowProviderCapability> = registration.role == .implementation ? [.implementation, .approvals, .questions] :
            registration.role == .planning ? [.planning] : [.retrospective]
        return .init(registration: registration, capabilities: .init(provider: .codex, supported: capabilities),
            prompt: try context.validatedPrompt(), adapter: .codex, context: context, reviewBinding: nil)
    }
    public static func launch(registration: WorkflowRegistration, preparation: WorkflowArtifactPreparation,
                              artifacts: WorkflowArtifacts? = nil) throws -> WorkflowRuntimeLaunch {
        let launch = try launch(registration: registration, context: preparation.context)
        guard registration.role == preparation.space.dispatch.attempt.role, registration.directory.path == preparation.space.directory.path
        else { throw WorkflowAdapterError.invalidBinding }
        return .init(registration: registration, capabilities: launch.capabilities, prompt: launch.prompt,
            adapter: .codex, context: preparation.context, reviewBinding: nil, artifactPreparation: preparation, artifactManager: artifacts)
    }
    public func prepare(runID: UUID, generation: UUID) async throws -> any PreparedRuntimeExecution { throw RuntimeFailure.invalidScope }
    public func prepare(context: RuntimeExecutionContext) async throws -> any PreparedRuntimeExecution {
        try Task.checkCancellation(); try registration.validate()
        let readOnly = registration.role != .implementation
        guard registration.provider == .codex, registration.role != .review else { throw WorkflowAdapterError.unsupportedCapability }
        let directory = URL(fileURLWithPath: registration.directory.path), arguments = CodexProvider.arguments(reviewing: readOnly)
        let launch = try readOnly ? WorkflowReadOnlySandbox.wrap(registration, arguments: arguments) :
            RuntimeLaunch(executable: URL(fileURLWithPath: registration.executable.path), arguments: arguments)
        let process = try OwnedProcess.prepareSynthetic(launcher: URL(fileURLWithPath: registration.launcher.path),
            executable: launch.executable, arguments: launch.arguments, directory: directory, mode: .stdio)
        return WorkflowCodexPrepared(process: process, provider: CodexProvider(process: process, context: context,
            directory: directory, sessionID: nil, reviewing: readOnly, requestTimeout: 20, approvalTimeout: 600, usage: usage,
            modelRequest: registration.modelRequest))
    }
}

private struct WorkflowCodexPrepared: PreparedRuntimeExecution {
    let process: OwnedProcess
    let provider: CodexProvider
    var identity: RuntimeProcessRecord { process.workflowIdentity }
    func start() throws { try process.sendGO() }
    func collect() async throws -> RuntimeExecutionResult { try await provider.run() }
    func interrupt() async { await provider.interrupt() }
    func stop() -> Bool { process.close() && kill(-process.identity.pgid, 0) == -1 && errno == ESRCH }
}

extension OwnedProcess {
    var workflowIdentity: RuntimeProcessRecord {
        let p = identity
        return .init(pid: p.pid, pgid: p.pgid, uid: p.uid, startSeconds: p.start.startSeconds,
                     startMicroseconds: p.start.startMicroseconds, bootID: p.bootID)
    }
}
