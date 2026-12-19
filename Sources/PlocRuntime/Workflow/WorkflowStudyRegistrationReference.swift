import Foundation
import PlocCore

/// Read-only registration evidence. A manual draft has no frozen base until human preregistration.
public struct WorkflowStudyRegistrationReference: Equatable, Sendable {
    public let workflowID: UUID
    public let revision: UInt64
    public let project: WorkflowProject
    public let scope: WorkflowPlanningScope
    public let baseWasFrozen: Bool
    public let commands: [WorkflowValidationCommand]
    public let checks: [WorkflowStudyCheck]
}
