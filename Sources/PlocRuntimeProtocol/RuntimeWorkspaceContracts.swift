import Foundation

public enum RuntimeAgentProvider: String, Codable, Sendable { case codex, claude }
public enum RuntimeLane: String, Codable, Sendable { case codex, claude, integration }
public enum RuntimeExperienceFeedback: String, Codable, Sendable { case helpful, notApplicable }

/// Repository IDs are registered locally. Commands cannot choose executables, files or environment.
public enum RuntimeWorkspaceRoute: Codable, Equatable, Sendable {
    case single
    case lane(groupID: UUID, lane: RuntimeLane)
    case previousIntegration(groupID: UUID, index: Int)
}

public enum RuntimeWorkspaceMutation: Codable, Sendable {
    case start(repositoryID: UUID, goal: String, provider: RuntimeAgentProvider, excluding: [UUID])
    case resume(taskID: UUID, runID: UUID, request: String)
    case review(taskID: UUID, runID: UUID)
    case fix(taskID: UUID, runID: UUID, feedback: String, confirmed: Bool)
    case refresh(taskID: UUID, runID: UUID)
    case confirm(taskID: UUID, experienceID: UUID, judgment: String, condition: String, reason: String)
    case dismiss(taskID: UUID, experienceID: UUID)
    case feedback(taskID: UUID, runID: UUID, experienceID: UUID, value: RuntimeExperienceFeedback)

    public var kind: RuntimeCommand.Kind {
        switch self {
        case .start: .startTask
        case .resume: .resumeRun
        case .review: .startReview
        case .fix: .startFix
        case .refresh: .refreshDiff
        case .confirm: .confirmExperience
        case .dismiss: .dismissExperience
        case .feedback: .recordFeedback
        }
    }
}

public enum RuntimeParallelMutation: Codable, Sendable {
    case create(repositoryID: UUID, codexGoal: String, claudeGoal: String)
    case confirm(groupID: UUID, lane: RuntimeLane, taskID: UUID, runID: UUID)
    case integrate(groupID: UUID)
    case rebuild(groupID: UUID)
    case continueIntegration(groupID: UUID)
}

/// Each document is bounded, encoded using the corresponding versioned local task/group model.
/// This is a projection, never a file-read or a document-write API.
public struct RuntimeWorkspaceProjection: Codable, Sendable {
    public let tasks: [Data]
    public let groups: [Data]
    public let activeRunID: UUID?
    public let healthy: Bool
    public let busy: Bool
    public let notice: String?
    public init(tasks: [Data], groups: [Data] = [], activeRunID: UUID?, healthy: Bool, busy: Bool, notice: String?) {
        self.tasks = tasks; self.groups = groups; self.activeRunID = activeRunID
        self.healthy = healthy; self.busy = busy; self.notice = notice
    }
}

/// A cursor binds exact document bytes to one storage, epoch, route and committed state.
/// Offsets are byte offsets, so UTF-8 is decoded only after the document is complete.
public struct RuntimeWorkspaceCursor: Codable, Equatable, Sendable {
    public var storageID: UUID
    public var workspaceID: UUID
    public var serviceEpoch: UUID
    public var revision: UInt64
    public var eventSequence: UInt64
    public var route: RuntimeWorkspaceRoute
    public var digest: String
    public var document: Int
    public var offset: Int
    public init(storageID: UUID, workspaceID: UUID, serviceEpoch: UUID, revision: UInt64,
                eventSequence: UInt64, route: RuntimeWorkspaceRoute, digest: String, document: Int = 0, offset: Int = 0) {
        self.storageID = storageID; self.workspaceID = workspaceID; self.serviceEpoch = serviceEpoch
        self.revision = revision; self.eventSequence = eventSequence; self.route = route; self.digest = digest
        self.document = document; self.offset = offset
    }
}

public struct RuntimeWorkspacePage: Codable, Sendable {
    public let cursor: RuntimeWorkspaceCursor
    public let nextCursor: RuntimeWorkspaceCursor?
    public let bytes: Data
    public let documentComplete: Bool
    public let taskCount: Int
    public let groupCount: Int
    public let activeRunID: UUID?
    public let healthy: Bool
    public let busy: Bool
    public let notice: String?
    public let status: RuntimeWorkspaceStatus?
    public init(cursor: RuntimeWorkspaceCursor, nextCursor: RuntimeWorkspaceCursor?, bytes: Data, documentComplete: Bool,
                taskCount: Int, groupCount: Int, activeRunID: UUID?, healthy: Bool, busy: Bool, notice: String?, status: RuntimeWorkspaceStatus? = nil) {
        self.cursor = cursor; self.nextCursor = nextCursor; self.bytes = bytes; self.documentComplete = documentComplete
        self.taskCount = taskCount; self.groupCount = groupCount; self.activeRunID = activeRunID
        self.healthy = healthy; self.busy = busy; self.notice = notice
        self.status = status
    }
}

/// Scope contains no goals, responses, patches or provider log paths.
public struct RuntimeWorkspaceScope: Codable, Equatable, Sendable {
    public let storageID: UUID
    public let workspaceID: UUID
    public let serviceEpoch: UUID
    public let revision: UInt64
    public let eventSequence: UInt64
    public init(storageID: UUID, workspaceID: UUID, serviceEpoch: UUID, revision: UInt64, eventSequence: UInt64) {
        self.storageID = storageID; self.workspaceID = workspaceID; self.serviceEpoch = serviceEpoch
        self.revision = revision; self.eventSequence = eventSequence
    }
}

/// Explicit status summary. Exact goals, output and evidence are read from task documents.
public struct RuntimeWorkspaceRunStatus: Codable, Sendable {
    public let id: UUID
    public let generation: UUID
    public let commandID: UUID
    public let state: RuntimeRunSnapshot.State
    public let process: RuntimeProcessRecord?
    public let outputStatus: RuntimeOutputStatus?
    public init(_ run: RuntimeRunSnapshot) {
        id = run.id; generation = run.generation; commandID = run.commandID
        state = run.state; process = run.process; outputStatus = run.outputStatus
    }
}
public struct RuntimeWorkspaceStatus: Codable, Sendable {
    public let runs: [RuntimeWorkspaceRunStatus]
    public let approvals: [RuntimeApproval]
    public init(runs: [RuntimeWorkspaceRunStatus], approvals: [RuntimeApproval]) { self.runs = runs; self.approvals = approvals }
}
