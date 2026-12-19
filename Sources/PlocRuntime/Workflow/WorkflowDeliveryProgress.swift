import Foundation

public enum WorkflowDeliveryState: Sendable {
    case beforeApplication, notApplied, applicationCancelled, branchOnly, needsAttention, unknown
    case e2eNotConfigured, e2eNotRun, e2eIncomplete, completed, e2eFailed, e2eTimedOut, e2eCancelled
}

/// An explicit observation, not an execution grant or a rewrite of implementation history.
public struct WorkflowDeliveryProgress: Sendable {
    public let merge: WorkflowMergeSnapshot?
    public let e2e: WorkflowE2ESnapshot?
    public let followUpID: UUID?

    public init(merge: WorkflowMergeSnapshot?, e2e: WorkflowE2ESnapshot?, followUpID: UUID? = nil) {
        self.merge = merge; self.e2e = e2e; self.followUpID = followUpID
    }
    public var state: WorkflowDeliveryState {
        guard let merge else { return e2e == nil ? .beforeApplication : .unknown }
        switch merge.state {
        case .notApplied: return merge.cancellation == nil ? .notApplied : .applicationCancelled
        case .branchOnly: return .branchOnly
        case .needsAttention: return .needsAttention
        case .unknown: return .unknown
        case .applied: break
        }
        guard let e2e, e2e.mergeID == merge.intent.id, e2e.candidateOID == merge.intent.candidate.commitOID else { return .unknown }
        if [.failed, .timedOut, .cancelled].contains(e2e.state), e2e.commands.contains(where: { !$0.terminationConfirmed }) {
            return .e2eIncomplete
        }
        switch e2e.state {
        case .notConfigured: return .e2eNotConfigured
        case .notRun: return .e2eNotRun
        case .incomplete: return .e2eIncomplete
        case .passed:
            guard e2e.targetPreserved == true, e2e.failure == nil, e2e.command != nil, e2e.worktree != nil,
                  e2e.commands.map(\.kind) == [.worktree, .validation], e2e.commands.allSatisfy(\.succeeded)
            else { return .unknown }
            return .completed
        case .failed: return .e2eFailed
        case .timedOut: return .e2eTimedOut
        case .cancelled: return .e2eCancelled
        }
    }
}
