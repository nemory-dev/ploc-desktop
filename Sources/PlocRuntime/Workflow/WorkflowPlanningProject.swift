import Foundation
import PlocCore

/// Explicit local fixture registration. No installed CLI or personal repository can be selected here.
public struct WorkflowPlanningProject: Codable, Sendable, Identifiable {
    public var id: UUID { project.id }
    public let project: WorkflowProject
    let planner: WorkflowRegistration
    let reviewer: WorkflowRegistration
    let implementation: WorkflowRegistration
    public let commands: [WorkflowValidationCommand]
    public let allowedPaths: [String]
    public let instructions: [WorkflowContextInstruction]
    public let instructionVersion: Int
    public let testConfigurationVersion: Int
    public var reviewEnabled: Bool? = nil
    public var e2eCommand: WorkflowValidationCommand? = nil

    func scope() async throws -> WorkflowPlanningScope {
        guard project.isSynthetic else { throw WorkflowAdapterError.actualGateClosed }
        let repo = URL(fileURLWithPath: project.repositoryIdentity)
        _ = try OwnedProcess.validateSyntheticRoot(repo)
        guard try await WorkflowGit.text(["symbolic-ref", "HEAD"], at: repo) == project.targetRef,
              try await WorkflowGit.text(["status", "--porcelain=v1", "--untracked-files=all"], at: repo).isEmpty
        else { throw WorkflowArtifactError.invalidBinding }
        let base = try await WorkflowGit.oid(["rev-parse", "--verify", "HEAD^{commit}"], at: repo)
        return try registeredScope(baseOID: base)
    }

    /// Restores configuration authority only. Callers must separately validate a durable integration intent.
    func registeredScope(baseOID: String) throws -> WorkflowPlanningScope {
        guard project.isSynthetic, planner.projectID == id, reviewer.projectID == id, implementation.projectID == id,
              planner.role == .planning, reviewer.role == .review, implementation.role == .implementation,
              planner.provider == .codex, reviewer.provider == .claude, implementation.provider == .codex,
              implementation.directory.path == project.repositoryIdentity,
              !commands.isEmpty, Set(commands.map(\.id)).count == commands.count else { throw WorkflowAdapterError.invalidBinding }
        for registration in [planner, reviewer, implementation] { try registration.validate() }
        var bytes = try WorkflowDigest.encode(self)
        if let e2eCommand, commands.contains(where: { $0.id == e2eCommand.id }) { throw WorkflowValidationError.invalidRegistration }
        for command in commands + [e2eCommand].compactMap({ $0 }) {
            try command.validate()
            let identity = try RuntimeFileIdentity.capture(command.executable, directory: false)
            bytes.append(Data(try WorkflowRegistration.digest(identity).utf8))
        }
        var scope = WorkflowPlanningScope(baseOID: baseOID,
            configurationDigest: WorkflowDigest.hash(bytes), instructionVersion: instructionVersion,
            testConfigurationVersion: testConfigurationVersion, instructions: instructions,
            allowedPaths: allowedPaths, validationIDs: commands.map(\.id))
        scope.reviewEnabled = reviewEnabled
        try scope.validate(); return scope
    }
}

/// Only in-memory prepared launches may be submitted by this workspace lifetime.
final class WorkflowWorkspaceLaunches: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [UUID: WorkflowRuntimeLaunch] = [:]
    func set(_ launch: WorkflowRuntimeLaunch, for id: UUID) throws {
        try lock.withLock { guard values[id] == nil else { throw WorkflowError.conflict }; values[id] = launch }
    }
    func get(_ id: UUID) throws -> WorkflowRuntimeLaunch {
        try lock.withLock { guard let launch = values[id] else { throw WorkflowAdapterError.actualGateClosed }; return launch }
    }
}
