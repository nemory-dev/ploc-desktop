import Foundation
import PlocCore

/// A human-authored plan before study registration. This request grants no execution authority.
public struct WorkflowManualDraftRequest: Equatable, Sendable {
    public let workflowID: UUID
    public let projectID: UUID
    public let goal: String
    public let plan: WorkflowPlanVersion
    public init(workflowID: UUID, projectID: UUID, goal: String, planID: UUID, steps: [WorkflowStep]) throws {
        self.workflowID = workflowID; self.projectID = projectID; self.goal = goal
        plan = try .init(id: planID, workflowID: workflowID, version: 1, steps: steps)
        try plan.validate()
    }
    public func record() -> WorkflowRecord {
        var value = WorkflowRecord(id: workflowID, projectID: projectID, goal: goal)
        value.plans = [plan]
        return value
    }
}
