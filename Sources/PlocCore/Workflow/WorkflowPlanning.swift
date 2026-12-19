import Foundation

public struct WorkflowPlanningScope: Codable, Equatable, Sendable {
    public let baseOID: String
    public let configurationDigest: String
    public let instructionVersion: Int
    public let testConfigurationVersion: Int
    public let instructions: [WorkflowContextInstruction]
    public let allowedPaths: [String]
    public let validationIDs: [String]
    public var reviewEnabled: Bool? = nil
    public var improvementVersion: Int? = nil
    public init(baseOID: String, configurationDigest: String, instructionVersion: Int, testConfigurationVersion: Int,
                instructions: [WorkflowContextInstruction], allowedPaths: [String], validationIDs: [String]) {
        self.baseOID = baseOID; self.configurationDigest = configurationDigest; self.instructionVersion = instructionVersion
        self.testConfigurationVersion = testConfigurationVersion; self.instructions = instructions
        self.allowedPaths = allowedPaths; self.validationIDs = validationIDs
    }
    public var digest: String { get throws { try WorkflowDigest.hash(WorkflowDigest.encode(self)) } }
    public func validate() throws {
        try WorkflowReviewBinding(planHash: configurationDigest, baseOID: baseOID, instructionVersion: instructionVersion,
            testConfigurationVersion: testConfigurationVersion, manifestDigest: configurationDigest).validate()
        try WorkflowStep(role: .implementation, allowedPaths: allowedPaths, validationIDs: validationIDs).validate()
        guard improvementVersion.map({ $0 >= 0 }) != false, !instructions.isEmpty, Set(instructions.map(\.id)).count == instructions.count,
              instructions.allSatisfy({ !$0.id.isEmpty && $0.version > 0 && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
              Set(allowedPaths).count == allowedPaths.count else { throw WorkflowError.invalidValue }
    }
    public func validate(_ plan: WorkflowPlanVersion) throws {
        try validate(); try plan.validate()
        guard plan.steps.allSatisfy({ step in
            (step.role == .implementation || (reviewEnabled == true && step.role == .review && !step.dependencies.isEmpty)) &&
            Set(step.validationIDs).isSubset(of: Set(validationIDs)) &&
            step.allowedPaths.allSatisfy { path in allowedPaths.contains { path == $0 || path.hasPrefix($0 + "/") } }
        }) else { throw WorkflowError.invalidValue }
        let reviews = plan.steps.filter { $0.role == .review }
        guard reviews.count <= 1 else { throw WorkflowError.invalidValue }
        if let review = reviews.first {
            let graph = try WorkflowGraph(plan: plan)
            guard graph.descendants(of: review.id).isEmpty,
                  plan.steps.filter({ $0.role == .implementation }).allSatisfy({ graph.descendants(of: $0.id).contains(review.id) })
            else { throw WorkflowError.invalidValue }
        }
    }
}

public struct WorkflowPlanningInvocation: Codable, Equatable, Sendable {
    public let id: UUID
    public let projectID: UUID
    public let workflowID: UUID
    public let role: WorkflowRole
    public let goal: String
    public let scope: WorkflowPlanningScope
    public let plan: WorkflowPlanVersion?
    public let feedback: WorkflowReviewResult?
    public init(id: UUID = UUID(), projectID: UUID, workflowID: UUID, role: WorkflowRole, goal: String,
                scope: WorkflowPlanningScope, plan: WorkflowPlanVersion?, feedback: WorkflowReviewResult?) {
        self.id = id; self.projectID = projectID; self.workflowID = workflowID; self.role = role
        self.goal = goal; self.scope = scope; self.plan = plan; self.feedback = feedback
    }
    public func context() throws -> WorkflowContextPacket {
        guard [.planning, .review].contains(role), role != .review || plan != nil else { throw WorkflowError.invalidValue }
        var inputs = [WorkflowContextInput(id: "scope", projectID: projectID, text: String(decoding: try WorkflowDigest.encode(scope), as: UTF8.self))]
        if let plan { inputs.append(.init(id: "plan", projectID: projectID, text: String(decoding: try WorkflowDigest.encode(plan), as: UTF8.self))) }
        if let feedback { inputs.append(.init(id: "feedback", projectID: projectID, text: String(decoding: try WorkflowDigest.encode(feedback), as: UTF8.self))) }
        return try .init(projectID: projectID, workflowID: workflowID, attemptID: id, role: role,
            planDigest: plan?.digest ?? scope.digest, goal: goal, instructionVersion: scope.instructionVersion,
            testConfigurationVersion: scope.testConfigurationVersion, instructions: scope.instructions, artifacts: [],
            requirements: inputs.map { .init(input: $0, kind: $0.id == "plan" ? .plan : .evidence, required: true) }, inputs: inputs)
    }
    public func binding() throws -> WorkflowReviewBinding {
        guard let plan else { throw WorkflowError.invalidReference }
        return try .init(planHash: plan.digest, baseOID: scope.baseOID, instructionVersion: scope.instructionVersion,
                         testConfigurationVersion: scope.testConfigurationVersion, manifestDigest: context().manifest.digest)
    }
}

public struct WorkflowPlanningReview: Codable, Equatable, Sendable {
    public let invocation: WorkflowPlanningInvocation
    public let result: WorkflowReviewResult
    public var planID: UUID? { invocation.plan?.id }
    public init(invocation: WorkflowPlanningInvocation, result: WorkflowReviewResult) { self.invocation = invocation; self.result = result }
}

public struct WorkflowPlanningState: Codable, Equatable, Sendable {
    public let scope: WorkflowPlanningScope
    public var calls: [WorkflowPlanningInvocation] = []
    public var activeCallID: UUID?
    public var reviews: [WorkflowPlanningReview] = []
    public var corrections = 0
    public var error: String?
    public var approval: WorkflowPlanApprovalRequest?
    public var resolutions: [WorkflowPlanningResolution]?
    public init(scope: WorkflowPlanningScope) { self.scope = scope }
    public func validate(in record: WorkflowRecord) throws {
        try scope.validate()
        guard (0...2).contains(corrections), Set(calls.map(\.id)).count == calls.count,
              activeCallID == nil || activeCallID == calls.last?.id,
              Set(reviews.map { $0.invocation.id }).count == reviews.count else { throw WorkflowError.invalidReference }
        for call in calls {
            guard call.workflowID == record.id, call.projectID == record.projectID, call.goal == record.goal, call.scope == scope,
                  call.plan == nil || record.plans.contains(call.plan!) else { throw WorkflowError.invalidReference }
            _ = try call.context()
        }
        for review in reviews {
            guard calls.contains(review.invocation), review.invocation.role == .review,
                  try review.result.binding == review.invocation.binding() else { throw WorkflowError.invalidReference }
            try review.result.validate()
        }
        for plan in record.plans { try scope.validate(plan) }
        let resolutions = resolutions ?? []
        guard Set(resolutions.map(\.callID)).count == resolutions.count else { throw WorkflowError.invalidReference }
        for resolution in resolutions {
            guard calls.contains(where: { $0.id == resolution.callID }), activeCallID != resolution.callID,
                  WorkflowDigest.isValid(resolution.evidenceDigest), !resolution.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  resolution.reason.utf8.count <= 4096 else { throw WorkflowError.invalidReference }
        }
        if let approval {
            guard activeCallID == nil, let plan = record.plans.last, let review = reviews.last,
                  approval.workflowID == record.id, approval.workflowRevision < record.revision,
                  approval.planID == plan.id, review.planID == plan.id,
                  approval == (try WorkflowPlanGate(plan: plan, binding: review.invocation.binding(), review: review.result,
                    scopeDigest: scope.digest, readOnlyVerified: true, inputComplete: true, dispositions: approval.dispositions)
                    .approval(workflowRevision: approval.workflowRevision)) else { throw WorkflowError.invalidReference }
        }
    }
}

public struct WorkflowPlanningResolution: Codable, Equatable, Sendable {
    public enum Outcome: String, Codable, Sendable { case completed, failed, notAccepted, abandoned }
    public let callID: UUID
    public let outcome: Outcome
    public let evidenceDigest: String
    public let reason: String
    public init(callID: UUID, outcome: Outcome, evidenceDigest: String, reason: String) {
        self.callID = callID; self.outcome = outcome; self.evidenceDigest = evidenceDigest; self.reason = reason
    }
}

public struct WorkflowPlanApprovalRequest: Codable, Equatable, Sendable {
    public let workflowID: UUID
    public let workflowRevision: UInt64
    public let planID: UUID
    public let binding: WorkflowReviewBinding
    public let reviewDigest: String
    public let scopeDigest: String
    public let dispositions: [WorkflowReviewDisposition]
}

public struct WorkflowPlanGate: Sendable {
    public let plan: WorkflowPlanVersion
    public let binding: WorkflowReviewBinding
    public let review: WorkflowReviewResult?
    public let scopeDigest: String
    public let readOnlyVerified: Bool
    public let inputComplete: Bool
    public let dispositions: [WorkflowReviewDisposition]
    public init(plan: WorkflowPlanVersion, binding: WorkflowReviewBinding, review: WorkflowReviewResult?, scopeDigest: String,
                readOnlyVerified: Bool, inputComplete: Bool, dispositions: [WorkflowReviewDisposition]) {
        self.plan = plan; self.binding = binding; self.review = review; self.scopeDigest = scopeDigest
        self.readOnlyVerified = readOnlyVerified; self.inputComplete = inputComplete; self.dispositions = dispositions
    }
    public func approval(workflowRevision: UInt64) throws -> WorkflowPlanApprovalRequest {
        try plan.validate(); try binding.validate()
        guard binding.planHash == plan.digest, binding.candidateOID == nil, WorkflowDigest.isValid(scopeDigest),
              let review, try review.contentBlockers(expected: binding, dispositions: dispositions,
                readOnlyVerified: readOnlyVerified, inputComplete: inputComplete).isEmpty
        else { throw WorkflowError.invalidTransition }
        return try .init(workflowID: plan.workflowID, workflowRevision: workflowRevision, planID: plan.id,
                         binding: binding, reviewDigest: review.digest, scopeDigest: scopeDigest, dispositions: dispositions)
    }
}
