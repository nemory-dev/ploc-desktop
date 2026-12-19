import Foundation
import PlocCore

public enum WorkflowPlanningRecoveryStatus: String, Codable, Sendable { case completed, failed, notAccepted, unknown, alive }
public enum WorkflowPlanApprovalReceipt: Sendable { case accepted, notAccepted }
enum WorkflowWorkspaceCheckpoint: Sendable { case afterApproval, afterReservation, afterPreparation, afterSubmissionStarted, afterManualResourceIntent, afterManualResourceFiles, afterManualResourceReady, afterManualInputIntent, afterManualInputArtifacts, afterManualInputReady }

public struct WorkflowPlanStartRecovery: Equatable, Sendable {
    public let approval: WorkflowPlanApprovalRequest
    public let workflowRevision: UInt64
    public let commands: [WorkflowCommandIntent]
}

public struct WorkflowPlanningRecovery: Codable, Equatable, Sendable {
    public let workflowID: UUID
    public let workflowRevision: UInt64
    public let callID: UUID
    public let status: WorkflowPlanningRecoveryStatus
    public let evidenceDigest: String
    public let message: String
    public var canConfirmTermination = false
    public var canResolve: Bool { [.completed, .failed, .notAccepted].contains(status) }
}

struct WorkflowPlanningObservation: Sendable {
    let status: WorkflowPlanningRecoveryStatus
    let output: WorkflowPlanningOutput?
    let evidenceDigest: String
    let message: String
    var canConfirmTermination = false
}
