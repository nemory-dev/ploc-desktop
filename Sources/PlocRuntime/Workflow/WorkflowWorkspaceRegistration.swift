import Foundation
import PlocCore

/// Explicit synthetic UI launch input. Existing artifact/runner registrations remain authoritative.
/// This file cannot enable provider submission or register new runner commands.
struct WorkflowWorkspaceRegistration: Codable, Sendable {
    let workflowID: UUID
    let planID: UUID
    let artifacts: URL
    let runner: URL
    let locks: URL
    let launcher: URL
    let commands: [WorkflowValidationCommand]
    let allowedPaths: [String]
    let instructions: [WorkflowContextInstruction]
    let instructionVersion: Int
    let testConfigurationVersion: Int
    let documentContracts: [WorkflowDocumentContract]
    var e2eCommand: WorkflowValidationCommand? = nil
}

struct WorkflowWorkspaceLaunch: Codable, Sendable {
    let storageDirectory: URL
    let registrations: [WorkflowWorkspaceRegistration]
    var planningProjects: [WorkflowPlanningProject]? = nil
    var retrospectiveRegistrations: [WorkflowRegistration]? = nil
}

extension WorkflowWorkspace {
    public static func openIfPresent(storageDirectory: URL, syntheticConfiguration: URL? = nil) async throws -> WorkflowWorkspace? {
        try await openIfPresent(storageDirectory: storageDirectory, syntheticConfiguration: syntheticConfiguration, checkpoint: { _ in })
    }
    static func openIfPresent(storageDirectory: URL, syntheticConfiguration: URL?,
                              checkpoint: @escaping @Sendable (WorkflowWorkspaceCheckpoint) throws -> Void,
                              storeFault: @escaping @Sendable (WorkflowStoreFaultPoint) throws -> Void = { _ in },
                              decorateExecution: @escaping @Sendable (any RuntimeExecution, WorkflowRegistration) -> any RuntimeExecution = { execution, _ in execution }) async throws -> WorkflowWorkspace? {
        if syntheticConfiguration == nil,
           try !RuntimeStoragePolicy.exists(storageDirectory.appendingPathComponent("Workflows")) { return nil }
        var registrations: [WorkflowWorkspaceRegistration] = []
        var projects: [WorkflowPlanningProject] = []
        var retrospectiveRegistrations: [WorkflowRegistration] = []
        if let file = syntheticConfiguration {
            let root = RuntimePath.canonical(storageDirectory)
            let temporary = RuntimePath.canonical(FileManager.default.temporaryDirectory)
            guard storageDirectory.path == root, root.hasPrefix("/private/tmp/") || root.hasPrefix(temporary + "/"),
                  file.path.hasPrefix(root + "/"), file.path == RuntimePath.canonical(file)
            else { throw WorkflowArtifactError.invalidBinding }
            let launch = try RuntimeStoragePolicy.read(WorkflowWorkspaceLaunch.self, at: file)
            // Directory hints change URL equality, but not the canonical local storage path.
            guard launch.storageDirectory == URL(fileURLWithPath: root, isDirectory: launch.storageDirectory.hasDirectoryPath),
                  launch.registrations.count <= 32,
                  Set(launch.registrations.map(\.workflowID)).count == launch.registrations.count
            else { throw WorkflowArtifactError.invalidBinding }
            registrations = launch.registrations
            projects = launch.planningProjects ?? []
            retrospectiveRegistrations = launch.retrospectiveRegistrations ?? []
            guard retrospectiveRegistrations.count <= 32,
                  Set(retrospectiveRegistrations.map(\.projectID)).count == retrospectiveRegistrations.count,
                  retrospectiveRegistrations.allSatisfy({ $0.provider == .codex && $0.role == .retrospective })
            else { throw WorkflowAdapterError.invalidBinding }
            for registration in retrospectiveRegistrations { try registration.validate() }
            guard projects.count <= 32, Set(projects.map(\.id)).count == projects.count else { throw WorkflowAdapterError.invalidBinding }

        }
        // Partial/missing stores are errors, not permission to replace them with an empty inbox.
        guard try RuntimeStoragePolicy.exists(storageDirectory.appendingPathComponent("Workflows/v1/owner.json"))
        else { throw WorkflowStoreError.corrupt }
        let store = try WorkflowStore.open(storageDirectory: storageDirectory, fault: storeFault)
        var runtime: WorkflowRuntimeBinding?
        do {
            var bridges: [UUID: WorkflowArtifactBridge] = [:]
            var integrations: [UUID: WorkflowMergeIntent] = [:]
            for workflow in try store.workflows() {
                let file = WorkflowMergeIntent.file(workflow.id, store: store)
                if try RuntimeStoragePolicy.exists(file) {
                    let intent = try RuntimeStoragePolicy.read(WorkflowMergeIntent.self, at: file)
                    try intent.validate(store: store); integrations[workflow.id] = intent
                }
            }
            for project in projects where !integrations.values.contains(where: { $0.dispatch.projectID == project.id }) {
                _ = try await project.scope()
            }
            // Reopen only previously registered execution resources. Missing/corrupt files never create fresh runners.
            for workflow in try store.workflows() where workflow.planning?.approval != nil {
                guard let project = projects.first(where: { $0.id == workflow.projectID }) else { continue }
                var scope: WorkflowPlanningScope
                if (integrations[workflow.id] != nil || WorkflowRestartDraftPreview.eligible(workflow)), let original = workflow.planning?.scope {
                    scope = try project.registeredScope(baseOID: original.baseOID)
                } else { scope = try await project.scope() }
                scope = try store.improvementHistory(project.id).scope(scope, version: workflow.planning?.scope.improvementVersion)
                guard !registrations.contains(where: { $0.workflowID == workflow.id }),
                      let planID = workflow.acceptedPlanID, planID == workflow.planning?.approval?.planID,
                      scope == workflow.planning?.scope else { throw WorkflowAdapterError.invalidBinding }
                let root = store.directory.appendingPathComponent("execution/\(workflow.id)")
                registrations.append(.init(workflowID: workflow.id, planID: planID,
                    artifacts: root.appendingPathComponent("artifacts"), runner: root.appendingPathComponent("runner"),
                    locks: root.appendingPathComponent("locks"), launcher: URL(fileURLWithPath: project.implementation.launcher.path),
                    commands: project.commands, allowedPaths: project.allowedPaths, instructions: scope.instructions,
                    instructionVersion: scope.instructionVersion, testConfigurationVersion: project.testConfigurationVersion, documentContracts: [], e2eCommand: project.e2eCommand))
            }
            // A manual plan has no automatic approval. Only its explicit durable resource
            // registration may reopen a bridge; partial preparation remains an explicit action.
            for workflow in try store.workflows() {
                guard let resources = try WorkflowManualExecutionResources.read(workflow.id, store: store),
                      let project = projects.first(where: { $0.id == workflow.projectID }) else { continue }
                guard !registrations.contains(where: { $0.workflowID == workflow.id }) else { throw WorkflowArtifactError.invalidBinding }
                let config = try resources.registration(project: project, store: store)
                if resources.ready { registrations.append(config) }
            }
            for config in registrations {
                let workflow = try store.loadWorkflow(config.workflowID), project = try store.project(workflow.projectID)
                guard project.isSynthetic, workflow.acceptedPlanID == config.planID,
                      let plan = workflow.plans.first(where: { $0.id == config.planID }),
                      try RuntimeStoragePolicy.exists(config.artifacts.appendingPathComponent("registration.json")),
                      try RuntimeStoragePolicy.exists(config.runner.appendingPathComponent("registration.json")),
                      try RuntimeStoragePolicy.exists(config.runner.appendingPathComponent("active.json"))
                else { throw WorkflowArtifactError.invalidBinding }
                let artifacts: WorkflowArtifacts
                if let intent = integrations[workflow.id] {
                    artifacts = try await WorkflowArtifacts.openIntegration(project: project, plan: plan, directory: config.artifacts,
                        lockDirectory: config.locks, intent: intent, store: store)
                } else if workflow.planning != nil, WorkflowRestartDraftPreview.eligible(workflow) {
                    artifacts = try await WorkflowArtifacts.openRestartHistory(project: project, plan: plan, directory: config.artifacts,
                        lockDirectory: config.locks, source: workflow)
                } else {
                    // Manual resources retain their original base; an expired manual run
                    // has no automatic planning scope to lend to restart-history restoration.
                    artifacts = try await WorkflowArtifacts.openSynthetic(project: project, plan: plan,
                        repository: URL(fileURLWithPath: project.repositoryIdentity), directory: config.artifacts, lockDirectory: config.locks)
                }
                let runner = try WorkflowValidationRunner.openSynthetic(project: project, plan: plan, commands: config.commands,
                    launcher: config.launcher, directory: config.runner, lockDirectory: config.locks, e2eCommand: config.e2eCommand)
                bridges[workflow.id] = WorkflowArtifactBridge(store: store, artifacts: artifacts, runner: runner,
                    allowedPaths: config.allowedPaths, instructions: config.instructions, instructionVersion: config.instructionVersion,
                    testConfigurationVersion: config.testConfigurationVersion, documentContracts: config.documentContracts)
            }
            let launches = WorkflowWorkspaceLaunches()
            let binding = try WorkflowRuntimeBinding(store: store, launch: { try launches.get($0.attempt.id) }, fault: { _ in },
                decorateExecution: decorateExecution)
            runtime = binding
            let planning = projects.isEmpty ? nil : WorkflowPlanningService(store: store,
                provider: WorkflowPlanningRuntime(directory: store.directory.appendingPathComponent("planning-calls"),
                    registrations: projects.flatMap { [$0.planner, $0.reviewer] }))
            for registration in retrospectiveRegistrations {
                guard try projects.contains(where: { $0.id == registration.projectID && $0.project.isSynthetic }) || store.project(registration.projectID).isSynthetic else { throw WorkflowAdapterError.actualGateClosed }
            }
            let retrospective = WorkflowRetrospectiveGenerator(store: store,
                provider: WorkflowRetrospectiveRuntime(directory: store.directory.appendingPathComponent("retrospective-calls"), registrations: retrospectiveRegistrations))
            return try WorkflowWorkspace(store: store, runtime: binding, coordinator: WorkflowCoordinator(store: store, driver: binding), bridges: bridges,
                planning: planning, projects: projects, launches: launches, retrospective: retrospective,
                retrospectiveProjects: Set(retrospectiveRegistrations.map(\.projectID)), checkpoint: checkpoint)
        } catch {
            await runtime?.shutdown(); store.close(); throw error
        }
    }
}
