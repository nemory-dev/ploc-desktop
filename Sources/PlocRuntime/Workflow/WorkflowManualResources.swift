import Foundation
import PlocCore

public struct WorkflowManualExecutionResources: Codable, Equatable, Sendable {
    public let workflowID: UUID
    public let projectID: UUID
    public let planID: UUID
    public let planDigest: String
    public let studyID: UUID
    public let trialID: UUID
    public let manifestDigest: String
    public let scope: WorkflowPlanningScope
    public let documentContracts: [WorkflowDocumentContract]
    public var ready: Bool
}

extension WorkflowManualExecutionResources {
    static func validatePreparation(_ record: WorkflowRecord, expectedRevision: UInt64, now: Date) throws {
        guard now.timeIntervalSince1970.isFinite, record.revision == expectedRevision, record.planning == nil,
              let execution = record.execution, [.running, .paused].contains(execution.control),
              now >= execution.startedAt, now < execution.deadline else { throw WorkflowError.conflict }
    }
    static func file(_ id: UUID, store: WorkflowStore) -> URL {
        store.directory.appendingPathComponent("execution/\(id)/manual-resources.json")
    }
    static func read(_ id: UUID, store: WorkflowStore) throws -> Self? {
        let path = file(id, store: store)
        guard try RuntimeStoragePolicy.exists(path) else { return nil }
        let value = try RuntimeStoragePolicy.read(Self.self, at: path)
        guard value.workflowID == id else { throw WorkflowArtifactError.invalidBinding }
        try value.validate(store: store)
        if value.ready { try requireFiles(id, store: store) }
        return value
    }
    static func requireFiles(_ id: UUID, store: WorkflowStore) throws {
        struct Registration: Decodable { let project: WorkflowProject; let plan: WorkflowPlanVersion }
        struct Active: Decodable { let id: UUID? }
        let record = try store.loadWorkflow(id), root = store.directory.appendingPathComponent("execution/\(id)")
        for path in ["artifacts/registration.json", "runner/registration.json"] {
            let registration = try RuntimeStoragePolicy.read(Registration.self, at: root.appendingPathComponent(path))
            guard registration.project == (try store.project(record.projectID)),
                  record.plans.contains(registration.plan), registration.plan.id == record.execution?.planID
            else { throw WorkflowArtifactError.invalidBinding }
        }
        _ = try RuntimeStoragePolicy.read(Active.self, at: root.appendingPathComponent("runner/active.json"))
    }
    static func validateContracts(_ contracts: [WorkflowDocumentContract], plan: WorkflowPlanVersion) throws {
        var expected = Set<String>()
        for step in plan.steps where [.planning, .retrospective].contains(step.role) {
            for id in step.validationIDs { expected.insert("\(step.role.rawValue):\(id)") }
        }
        let keys = contracts.map { "\($0.role.rawValue):\($0.id)" }
        guard keys.count == Set(keys).count, Set(keys) == expected else { throw WorkflowError.invalidReference }
        for contract in contracts { try contract.validate() }
        guard try WorkflowDigest.encode(contracts).count <= 32_768 else { throw WorkflowError.invalidValue }
    }
    func validate(store: WorkflowStore) throws {
        let record = try store.loadWorkflow(workflowID)
        guard try store.project(projectID).isSynthetic, record.projectID == projectID,
              record.planning == nil, record.acceptedPlanID == planID, record.execution?.planID == planID,
              let plan = record.plans.first(where: { $0.id == planID }), plan.digest == planDigest,
              let study = try store.measurementStudies().first(where: { $0.id == studyID }),
              try study.manifest.digest == manifestDigest,
              let trial = study.manifest.assignments.first(where: { $0.id == trialID }),
              trial.workflowID == workflowID, trial.projectID == projectID,
              study.isManual(workflowID), trial.baseOID == scope.baseOID
        else { throw WorkflowArtifactError.invalidBinding }
        try scope.validate(); try Self.validateContracts(documentContracts, plan: plan)
        guard plan.steps.allSatisfy({ step in
            Set(step.validationIDs).isSubset(of: Set(scope.validationIDs)) &&
            step.allowedPaths.allSatisfy { path in scope.allowedPaths.contains { path == $0 || path.hasPrefix($0 + "/") } }
        }) else { throw WorkflowError.invalidReference }
    }
    func registration(project: WorkflowPlanningProject, store: WorkflowStore) throws -> WorkflowWorkspaceRegistration {
        try validate(store: store)
        guard project.id == projectID, try project.registeredScope(baseOID: scope.baseOID) == scope else {
            throw WorkflowArtifactError.invalidBinding
        }
        let root = store.directory.appendingPathComponent("execution/\(workflowID)")
        return .init(workflowID: workflowID, planID: planID, artifacts: root.appendingPathComponent("artifacts"),
            runner: root.appendingPathComponent("runner"), locks: root.appendingPathComponent("locks"),
            launcher: URL(fileURLWithPath: project.implementation.launcher.path), commands: project.commands,
            allowedPaths: scope.allowedPaths, instructions: scope.instructions, instructionVersion: scope.instructionVersion,
            testConfigurationVersion: scope.testConfigurationVersion, documentContracts: documentContracts, e2eCommand: project.e2eCommand)
    }
}
