import CSQLite
import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol

private let workflowTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public enum WorkflowStoreError: Error, Equatable, Sendable {
    case storageBlocked, writerBusy, unsupportedVersion, corrupt, conflict, missing
}
enum WorkflowStoreFaultPoint: Sendable, Equatable { case afterRecordWrite, beforeCommit, afterCommit }

public struct WorkflowMigrationBoundary: Codable, Equatable, Sendable {
    public let entityID: UUID
    public let kind: String
    public let timestamp: Date
}

/// A separate schema-1 sidecar. No statement/transaction crosses an await.
/// A failed or uncertain write quarantines this instance; reopening observes the durable result.
public final class WorkflowStore: @unchecked Sendable {
    public let directory: URL
    private let mutex = NSRecursiveLock()
    private var database: OpaquePointer?
    private var lease: WorkspaceLease?
    private var identities: [String: FileIdentity] = [:]
    private let epoch = UUID()
    private var blocked = false
    private var closed = false
    private let fault: @Sendable (WorkflowStoreFaultPoint) throws -> Void
    private enum Value { case text(String), blob(Data), integer(Int64) }
    private struct FileIdentity: Codable, Equatable {
        let device: dev_t
        let inode: ino_t
        let directory: Bool
    }
    private struct Owner: Codable {
        let version: Int
        let storageID: UUID
        let identities: [String: FileIdentity]
    }

    public var storageBlocked: Bool { mutex.lock(); defer { mutex.unlock() }; return blocked }
    public static func open(storageDirectory: URL, maximumDatabasePages: Int = 65_536) throws -> WorkflowStore {
        try .init(storageDirectory: storageDirectory, maximumDatabasePages: maximumDatabasePages, fault: { _ in })
    }
    static func open(storageDirectory: URL, maximumDatabasePages: Int = 65_536,
                     fault: @escaping @Sendable (WorkflowStoreFaultPoint) throws -> Void) throws -> WorkflowStore {
        try .init(storageDirectory: storageDirectory, maximumDatabasePages: maximumDatabasePages, fault: fault)
    }
    private init(storageDirectory: URL, maximumDatabasePages: Int,
                 fault: @escaping @Sendable (WorkflowStoreFaultPoint) throws -> Void) throws {
        directory = storageDirectory.appendingPathComponent("Workflows/v1", isDirectory: true)
        self.fault = fault
        let workflows = storageDirectory.appendingPathComponent("Workflows", isDirectory: true)
        let locks = storageDirectory.appendingPathComponent("locks", isDirectory: true)
        let artifacts = directory.appendingPathComponent("artifacts", isDirectory: true)
        let ownerURL = directory.appendingPathComponent("owner.json", isDirectory: false)
        let databaseURL = directory.appendingPathComponent("workflow.sqlite", isDirectory: false)
        do {
            guard (32...65_536).contains(maximumDatabasePages) else { throw WorkflowError.invalidValue }
            try RuntimeStoragePolicy.privateDirectory(storageDirectory)
            try RuntimeStoragePolicy.privateDirectory(workflows)
            try RuntimeStoragePolicy.privateDirectory(directory)
            let existing = try RuntimeStoragePolicy.exists(ownerURL)
            if !existing {
                guard try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty else { throw WorkflowStoreError.corrupt }
            }
            try RuntimeStoragePolicy.privateDirectory(locks)
            do { lease = try WorkspaceLease(directory: directory, lockDirectory: locks) }
            catch { throw WorkflowStoreError.writerBusy }
            if existing {
                let owner = try RuntimeStoragePolicy.read(Owner.self, at: ownerURL)
                guard owner.version == 1 else { throw WorkflowStoreError.unsupportedVersion }
                // Persisted inode bindings detect replacement even across a closed/reopened store.
                identities = owner.identities
                let expectedPaths = Set([storageDirectory.path, workflows.path, directory.path, locks.path, artifacts.path, databaseURL.path])
                guard Set(identities.keys) == expectedPaths else { throw WorkflowStoreError.corrupt }
                try validateIdentities()
            } else {
                try RuntimeStoragePolicy.privateDirectory(artifacts)
                let fd = Darwin.open(databaseURL.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
                guard fd >= 0 else { throw WorkflowStoreError.storageBlocked }
                Darwin.close(fd)
                for url in [storageDirectory, workflows, directory, locks, artifacts] { try track(url, directory: true) }
                try track(databaseURL, directory: false)
            }
            let lockName = WorkflowDigest.hash(Data(RuntimePath.canonical(directory).utf8)) + ".lock"
            let lockURL = locks.appendingPathComponent(lockName, isDirectory: false)
            // The lease pathname must remain bound for this instance, even if another process unlinks it.
            let lockIdentity = try capture(lockURL, directory: false)
            try protectFiles()
            guard sqlite3_open_v2(databaseURL.path, &database, SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX | SQLITE_OPEN_NOFOLLOW, nil) == SQLITE_OK
            else { throw WorkflowStoreError.storageBlocked }
            sqlite3_busy_timeout(database, 1_000)
            let version = try scalar("PRAGMA user_version"), application = try scalar("PRAGMA application_id")
            if existing {
                guard version == 1 else { throw WorkflowStoreError.unsupportedVersion }
                guard application == 1_347_177_027, try text("PRAGMA quick_check") == "ok" else { throw WorkflowStoreError.corrupt }
            } else {
                guard version == 0, application == 0, try scalar("SELECT count(*) FROM sqlite_master") == 0 else { throw WorkflowStoreError.corrupt }
            }
            try sql("PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL; PRAGMA fullfsync=ON; PRAGMA checkpoint_fullfsync=ON; PRAGMA foreign_keys=ON; PRAGMA temp_store=MEMORY; PRAGMA secure_delete=ON")
            guard try text("PRAGMA journal_mode") == "wal", try scalar("PRAGMA synchronous") == 2,
                  try scalar("PRAGMA fullfsync") == 1, try scalar("PRAGMA checkpoint_fullfsync") == 1,
                  try scalar("PRAGMA foreign_keys") == 1 else { throw WorkflowStoreError.storageBlocked }
            guard try scalar("PRAGMA max_page_count=\(maximumDatabasePages)") == maximumDatabasePages else { throw WorkflowStoreError.storageBlocked }
            if !existing {
                try sql("BEGIN IMMEDIATE")
                do {
                    try sql("""
                        CREATE TABLE metadata(key TEXT PRIMARY KEY NOT NULL, payload BLOB NOT NULL);
                        CREATE TABLE projects(id TEXT PRIMARY KEY NOT NULL, payload BLOB NOT NULL);
                        CREATE TABLE workflows(id TEXT PRIMARY KEY NOT NULL, project_id TEXT NOT NULL REFERENCES projects(id), payload BLOB NOT NULL);
                        CREATE TABLE commands(id TEXT PRIMARY KEY NOT NULL, workflow_id TEXT NOT NULL REFERENCES workflows(id), payload_hash TEXT NOT NULL, payload BLOB NOT NULL);
                        CREATE TABLE requests(id TEXT PRIMARY KEY NOT NULL, workflow_id TEXT NOT NULL REFERENCES workflows(id), payload BLOB NOT NULL);
                        CREATE TABLE studies(id TEXT PRIMARY KEY NOT NULL, payload BLOB NOT NULL);
                        CREATE TABLE trials(id TEXT PRIMARY KEY NOT NULL, study_id TEXT NOT NULL REFERENCES studies(id), workflow_id TEXT NOT NULL REFERENCES workflows(id), payload BLOB NOT NULL);
                        CREATE TABLE events(sequence INTEGER PRIMARY KEY AUTOINCREMENT, id TEXT NOT NULL UNIQUE,
                            workflow_id TEXT NOT NULL REFERENCES workflows(id), source TEXT NOT NULL, source_event_id TEXT NOT NULL,
                            payload BLOB NOT NULL, UNIQUE(source, source_event_id));
                        CREATE INDEX events_workflow ON events(workflow_id, sequence);
                        PRAGMA application_id=1347177027;
                        PRAGMA user_version=1;
                        """)
                    try protectFiles(); try sql("COMMIT")
                } catch { _ = sqlite3_exec(database, "ROLLBACK", nil, nil, nil); throw error }
                try RuntimeStoragePolicy.write(Owner(version: 1, storageID: UUID(), identities: identities), at: ownerURL)
            }
            identities[lockURL.path] = lockIdentity
            try track(ownerURL, directory: false)
            try protectFiles()
            try validateStoredRecords()
            try recoverRequests()
            let fd = Darwin.open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { throw WorkflowStoreError.storageBlocked }
            let synced = fsync(fd) == 0; Darwin.close(fd)
            guard synced else { throw WorkflowStoreError.storageBlocked }
        } catch {
            close()
            if let error = error as? WorkflowStoreError { throw error }
            if let error = error as? WorkflowError { throw error }
            throw WorkflowStoreError.storageBlocked
        }
    }

    public func close() {
        mutex.lock(); defer { mutex.unlock() }
        closed = true
        if let database { sqlite3_close(database); self.database = nil }
        lease?.release(); lease = nil
    }
    deinit { close() }

    public func saveProject(_ project: WorkflowProject) throws {
        try access {
            try project.validate()
            let prior: [WorkflowProject] = try rows("SELECT payload FROM projects WHERE id=?", [.text(project.id.uuidString)])
            if let prior = prior.first {
                guard prior == project else { throw WorkflowStoreError.conflict }; return
            }
            try transaction {
                try write("INSERT INTO projects VALUES(?,?)", [.text(project.id.uuidString), .blob(try encode(project))])
                if !project.isSynthetic { try markMigrationBoundary(id: project.id, kind: "project") }
            }
        }
    }
    public func createWorkflow(_ workflow: WorkflowRecord) throws {
        try access {
            let project = try loadProject(workflow.projectID)
            try workflow.validate(project: project)
            guard workflow.revision == 0, workflow.state == .draft, workflow.attempts.isEmpty else { throw WorkflowError.invalidValue }
            let prior: [WorkflowRecord] = try rows("SELECT payload FROM workflows WHERE id=?", [.text(workflow.id.uuidString)])
            if let prior = prior.first { guard prior == workflow else { throw WorkflowStoreError.conflict }; return }
            if let origin = workflow.failureOrigin {
                guard try loadWorkflow(origin.sourceWorkflowID).projectID == workflow.projectID else { throw WorkflowError.invalidReference }
                guard try failureFollowUp(origin) == nil else { throw WorkflowStoreError.conflict }
            }
            if let origin = workflow.restartOrigin {
                try validateRestartSource(origin, projectID: workflow.projectID)
                guard try restartDraft(sourceID: origin.sourceWorkflowID) == nil else { throw WorkflowStoreError.conflict }
            }
            try transaction {
                try write("INSERT INTO workflows VALUES(?,?,?)", [.text(workflow.id.uuidString), .text(workflow.projectID.uuidString), .blob(try encode(workflow))])
                try fault(.afterRecordWrite)
                try append(workflowID: workflow.id, kind: .workflowCreated, key: "workflow:\(workflow.id)")
            }
        }
    }
    public func loadWorkflow(_ id: UUID) throws -> WorkflowRecord {
        try access {
            let record: WorkflowRecord = try one("SELECT payload FROM workflows WHERE id=?", [.text(id.uuidString)])
            guard record.id == id else { throw WorkflowStoreError.corrupt }
            do { try record.validate(project: loadProject(record.projectID)) }
            catch { throw WorkflowStoreError.corrupt }
            return record
        }
    }
    func failureFollowUp(_ origin: WorkflowFailureOrigin) throws -> WorkflowRecord? {
        try access {
            let key = try origin.deduplicationKey
            let matches = try workflows().filter {
                guard let prior = $0.failureOrigin else { return false }
                return try prior.e2eID == origin.e2eID || prior.deduplicationKey == key
            }
            guard matches.count <= 1, matches.first.map({ $0.failureOrigin == origin }) != false
            else { throw WorkflowStoreError.conflict }
            return matches.first
        }
    }
    /// The store lock covers deduplication and the existing atomic draft/event insertion.
    func createFailureFollowUp(_ draft: WorkflowRecord, source: WorkflowRecord) throws -> WorkflowRecord {
        try access {
            guard let origin = draft.failureOrigin, origin.sourceWorkflowID == source.id,
                  draft.projectID == source.projectID, draft.plans.isEmpty, draft.execution == nil,
                  draft.planning?.calls.isEmpty == true, draft.planning?.approval == nil,
                  try loadProject(draft.projectID).isSynthetic else { throw WorkflowError.invalidReference }
            if let existing = try failureFollowUp(origin) { return existing }
            guard try loadWorkflow(source.id) == source else { throw WorkflowError.conflict }
            try createWorkflow(draft)
            return draft
        }
    }
    func restartDraft(sourceID: UUID) throws -> WorkflowRecord? {
        try access {
            let matches = try workflows().filter { $0.restartOrigin?.sourceWorkflowID == sourceID }
            guard matches.count <= 1 else { throw WorkflowStoreError.corrupt }
            return matches.first
        }
    }
    private func validateRestartSource(_ origin: WorkflowRestartOrigin, projectID: UUID) throws {
        let source = try loadWorkflow(origin.sourceWorkflowID)
        guard source.projectID == projectID, source.revision == origin.sourceRevision,
              source.execution?.planID == origin.sourcePlanID, source.execution?.deadline == origin.originalDeadline,
              WorkflowRestartOrigin.reviewDeadline(source) == origin.originalReviewDeadline,
              source.attempts.map(\.id).sorted(by: { $0.uuidString < $1.uuidString }) == origin.attemptIDs,
              source.execution?.results.compactMap({ $0.artifact?.id }).sorted(by: { $0.uuidString < $1.uuidString }) == origin.artifactIDs,
              source.execution?.reservations.count == origin.reservationCount,
              try WorkflowRestartOrigin.digest(source) == origin.sourceDigest
        else { throw WorkflowError.conflict }
    }
    func createRestartDraft(_ draft: WorkflowRecord, source: WorkflowRecord) throws -> WorkflowRecord {
        try access {
            guard let origin = draft.restartOrigin, origin.sourceWorkflowID == source.id,
                  draft.projectID == source.projectID, draft.plans.isEmpty, draft.execution == nil,
                  draft.planning?.calls.isEmpty == true, draft.planning?.approval == nil,
                  try loadProject(draft.projectID).isSynthetic, try loadWorkflow(source.id) == source
            else { throw WorkflowError.conflict }
            try validateRestartSource(origin, projectID: draft.projectID)
            if let existing = try restartDraft(sourceID: source.id) {
                guard existing.restartOrigin == origin else { throw WorkflowError.conflict }
                return existing
            }
            try createWorkflow(draft)
            return draft
        }
    }
    public func transitionWorkflow(_ id: UUID, to state: WorkflowState, expectedRevision: UInt64) throws {
        try access {
            guard try !archives().contains(where: { $0.workflowID == id }) else { throw WorkflowError.invalidTransition }
            var record = try loadWorkflow(id)
            try record.transition(to: state, expectedRevision: expectedRevision)
            try transaction {
                try write("UPDATE workflows SET payload=? WHERE id=?", [.blob(try encode(record)), .text(id.uuidString)])
                try fault(.afterRecordWrite)
                try append(workflowID: id, kind: .workflowTransitioned, key: "workflow:\(id):\(record.revision)")
            }
        }
    }
    public func project(_ id: UUID) throws -> WorkflowProject { try access { try loadProject(id) } }
    public func workflows() throws -> [WorkflowRecord] {
        try access {
            let records: [WorkflowRecord] = try rows("SELECT payload FROM workflows ORDER BY rowid")
            return try records.map { try loadWorkflow($0.id) }
        }
    }
    /// A single CAS for the aggregate, its immutable execution history and an optional new command.
    /// The closure only edits values; runtime submission is always outside this transaction.
    public func updateWorkflow(_ id: UUID, expectedRevision: UInt64, intent: WorkflowCommandIntent? = nil,
                               changes: (inout WorkflowRecord) throws -> Void) throws {
        try access {
            guard try !archives().contains(where: { $0.workflowID == id }) else { throw WorkflowError.invalidTransition }
            let prior = try loadWorkflow(id)
            guard prior.revision == expectedRevision else { throw WorkflowError.conflict }
            var next = prior; try changes(&next)
            if next.revision == prior.revision { try next.advanceRevision(expectedRevision: expectedRevision) }
            try validateUpdate(prior: prior, next: next)
            try next.validate(project: loadProject(next.projectID))
            if let intent {
                guard intent.workflowID == id, intent.revision == 0, !intent.submissionStarted, intent.evidence == nil,
                      !intent.payload.isEmpty, intent.payload.count <= 524_288,
                      next.attempts.count == prior.attempts.count + 1, next.attempts.last?.commandID == intent.id,
                      try commands(workflowID: id).allSatisfy({ $0.id != intent.id })
                else { throw WorkflowError.invalidValue }
            } else if next.attempts.count != prior.attempts.count { throw WorkflowError.invalidValue }
            try transaction {
                try write("UPDATE workflows SET payload=? WHERE id=?", [.blob(try encode(next)), .text(id.uuidString)])
                try fault(.afterRecordWrite)
                if let intent {
                    try write("INSERT INTO commands VALUES(?,?,?,?)", [.text(intent.id.uuidString), .text(id.uuidString),
                        .text(intent.payloadHash), .blob(try encode(intent))])
                    try append(workflowID: id, kind: .commandAccepted, key: "command:\(intent.id)", commandID: intent.id)
                }
                try append(workflowID: id, kind: .workflowTransitioned, key: "workflow:\(id):\(next.revision)")
            }
        }
    }
    private func validateUpdate(prior: WorkflowRecord, next: WorkflowRecord) throws {
        guard next.id == prior.id, next.projectID == prior.projectID, next.goal == prior.goal, next.policy == prior.policy,
              next.failureOrigin == prior.failureOrigin,
              next.restartOrigin == prior.restartOrigin,
              next.revision == prior.revision + 1, next.state == prior.state || prior.state.permits(next.state),
              next.plans.starts(with: prior.plans), next.attempts.count >= prior.attempts.count
        else { throw WorkflowError.invalidTransition }
        for (old, new) in zip(prior.attempts, next.attempts) {
            guard old.id == new.id, old.stepID == new.stepID, old.planID == new.planID, old.commandID == new.commandID,
                  old.provider == new.provider, old.role == new.role, old.runtime == nil || old.runtime == new.runtime,
                  old.outcome == new.outcome || [.unknown, .running].contains(old.outcome)
            else { throw WorkflowError.invalidTransition }
            if old.outcome != new.outcome && [.succeeded, .failed, .cancelled].contains(new.outcome) {
                guard try commands(workflowID: prior.id).first(where: { $0.id == new.commandID })?.recovery == .terminationObserved
                else { throw WorkflowError.invalidTransition }
            }
        }
        if let old = prior.execution {
            guard let new = next.execution, next.acceptedPlanID == prior.acceptedPlanID,
                  old.planID == new.planID, old.startedAt == new.startedAt, old.deadline == new.deadline,
                  new.reservations.starts(with: old.reservations), new.results.starts(with: old.results),
                  old.invalidatedAttemptIDs.isSubset(of: new.invalidatedAttemptIDs),
                  old.retryAuthorizedAttemptIDs.isSubset(of: new.retryAuthorizedAttemptIDs),
                  (new.refinements ?? []).starts(with: old.refinements ?? []),
                  old.timedOutAttemptIDs.isSubset(of: new.timedOutAttemptIDs)
            else { throw WorkflowError.invalidTransition }
        }
        if let old = prior.planning {
            guard let new = next.planning, new.scope == old.scope, new.calls.starts(with: old.calls),
                  new.reviews.starts(with: old.reviews), new.corrections >= old.corrections,
                  (new.resolutions ?? []).starts(with: old.resolutions ?? []),
                  old.approval == nil || new == old else { throw WorkflowError.invalidTransition }
        }
    }

    /// Selection and reservation share the store lock, including when multiple callers race.
    func reserveNext(now: Date, workflowID: UUID? = nil, eligibleWorkflowIDs: Set<UUID>? = nil) throws -> WorkflowDispatch? {
        try access {
            guard try retrospectiveCalls().allSatisfy({ $0.resolution != nil }) else { return nil }
            let archived = Set(try archives().map(\.workflowID))
            let snapshots = try schedulingSnapshots().filter { !archived.contains($0.workflow.id) }
            let manual = Set(try measurementStudies().flatMap { study in
                study.manifest.assignments.filter { study.isManual($0.workflowID) }.map(\.workflowID)
            })
            let eligible = Set(snapshots.map(\.workflow.id)).subtracting(manual)
                .intersection(eligibleWorkflowIDs ?? Set(snapshots.map(\.workflow.id)))
            guard let selection = try WorkflowScheduler.next(in: snapshots, now: now, workflowID: workflowID, eligibleWorkflowIDs: eligible) else { return nil }
            let record = selection.workflow, step = selection.step
            guard let execution = record.execution, let plan = record.plans.first(where: { $0.id == execution.planID })
            else { throw WorkflowError.invalidReference }
            let graph = try WorkflowGraph(plan: plan)
            let artifacts = graph.satisfiedArtifacts(in: record)
            let latest = graph.latestAttempt(for: step.id, in: record)
            let selectedRefinement = execution.refinements?.first { $0.artifact.attemptID == latest?.id }
                ?? execution.reservations.first { $0.attemptID == latest?.id }?.refinement
            let dependencies = step.dependencies.compactMap { artifacts[$0]?.id }.sorted { $0.uuidString < $1.uuidString }
            let refinement = selectedRefinement?.dependencyArtifactIDs == dependencies ? selectedRefinement : nil
            let attempt = WorkflowAttempt(stepID: step.id, planID: plan.id, provider: step.role == .review ? .claude : .codex, role: step.role)
            let ordinal = UInt64(try scalar("SELECT COALESCE((SELECT seq FROM sqlite_sequence WHERE name='events'),0)")) + 1
            let reservation = WorkflowReservation(attemptID: attempt.id,
                inputArtifactIDs: refinement.map { [$0.artifact.id] }
                    ?? step.dependencies.compactMap { artifacts[$0]?.id }.sorted { $0.uuidString < $1.uuidString },
                scheduledAt: now, deadline: min(execution.deadline, now.addingTimeInterval(TimeInterval(record.policy.timeoutSeconds(for: step.role)))),
                ordinal: ordinal, refinement: refinement)
            let dispatch = WorkflowDispatch(workflowID: record.id, projectID: record.projectID, planDigest: plan.digest,
                                            attempt: attempt, reservation: reservation)
            let intent = WorkflowCommandIntent(id: attempt.commandID, workflowID: record.id, payload: try WorkflowDigest.encode(dispatch))
            try updateWorkflow(record.id, expectedRevision: record.revision, intent: intent) {
                $0.attempts.append(attempt); $0.execution?.reservations.append(reservation)
            }
            return dispatch
        }
    }
    func schedulingSnapshots() throws -> [WorkflowSchedulingSnapshot] {
        try access {
            try workflows().map { record in
                .init(project: try loadProject(record.projectID), workflow: record, commands: try commands(workflowID: record.id))
            }
        }
    }

    func isManualMeasurement(_ workflowID: UUID) throws -> Bool {
        try access { try measurementStudies().contains { $0.isManual(workflowID) } }
    }
    func manualAssignment(studyID: UUID, trialID: UUID, now: Date) throws
        -> (WorkflowMeasurementStudy, WorkflowStudyAssignment, Date) {
        guard now.timeIntervalSince1970.isFinite,
              let study = try measurementStudies().first(where: { $0.id == studyID }),
              let assignment = study.manifest.assignments.first(where: { $0.id == trialID }), study.isManual(assignment.workflowID),
              let block = study.manifest.blocks.first(where: { $0.id == assignment.blockID }),
              let start = study.startedAt(blockID: block.id), now >= start,
              now < start.addingTimeInterval(block.durationSeconds) else { throw WorkflowError.invalidTransition }
        return (study, assignment, start.addingTimeInterval(block.durationSeconds))
    }
    /// The supplied plan is a human call specification. Activating it is not result acceptance.
    /// Intermediate transitions are durable; a caller can explicitly continue after reopening.
    func beginManualMeasurement(studyID: UUID, trialID: UUID, planID: UUID, expectedRevision: UInt64, now: Date) throws {
        try access {
            let (_, assignment, _) = try manualAssignment(studyID: studyID, trialID: trialID, now: now)
            var workflow = try loadWorkflow(assignment.workflowID)
            guard workflow.revision == expectedRevision, workflow.planning == nil, workflow.execution == nil,
                  workflow.attempts.isEmpty, workflow.plans.contains(where: { $0.id == planID }),
                  [.draft, .planning, .awaitingPlanApproval].contains(workflow.state) else { throw WorkflowError.conflict }
            for state in [WorkflowState.planning, .awaitingPlanApproval] {
                if workflow.state == .draft || (workflow.state == .planning && state == .awaitingPlanApproval) {
                    try transitionWorkflow(workflow.id, to: state, expectedRevision: workflow.revision)
                    workflow = try loadWorkflow(workflow.id)
                }
            }
            try activateSynthetic(workflow.id, planID: planID, expectedRevision: workflow.revision, now: now)
        }
    }
    /// Uses the existing command/slot/termination ledger, but never chooses a step or supplies input.
    func reserveManualMeasurement(studyID: UUID, trialID: UUID, stepID: UUID, inputArtifactIDs: [UUID], callID: UUID,
                                  expectedRevision: UInt64, now: Date) throws -> WorkflowDispatch {
        try access {
            let (study, assignment, blockDeadline) = try manualAssignment(studyID: studyID, trialID: trialID, now: now)
            let workflow = try loadWorkflow(assignment.workflowID)
            let binding = WorkflowManualDispatchBinding(studyID: studyID, trialID: trialID,
                manifestDigest: try study.manifest.digest, workflowRevision: expectedRevision, blockDeadline: blockDeadline)
            if let command = try commands(workflowID: workflow.id).first(where: { $0.id == callID }) {
                let dispatch = try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload)
                guard dispatch.manualMeasurement == binding, dispatch.attempt.stepID == stepID,
                      dispatch.reservation.inputArtifactIDs == inputArtifactIDs else { throw WorkflowError.conflict }
                return dispatch
            }
            guard workflow.revision == expectedRevision, workflow.planning == nil,
                  let execution = workflow.execution, now >= execution.startedAt, now < execution.deadline,
                  let plan = workflow.plans.first(where: { $0.id == execution.planID }),
                  let step = plan.steps.first(where: { $0.id == stepID }) else { throw WorkflowError.invalidReference }
            guard try project(workflow.projectID).isSynthetic,
                  try retrospectiveCalls().allSatisfy({ $0.resolution != nil }),
                  try workflows().allSatisfy({ $0.planning?.activeCallID == nil }) else { throw WorkflowError.conflict }
            let graph = try WorkflowGraph(plan: plan), commands = try commands(workflowID: workflow.id)
            guard graph.readySteps(in: workflow, commands: commands).contains(step) else { throw WorkflowError.conflict }
            let artifacts = graph.satisfiedArtifacts(in: workflow)
            let dependencies = step.dependencies.compactMap { artifacts[$0]?.id }.sorted { $0.uuidString < $1.uuidString }
            let latest = graph.latestAttempt(for: step.id, in: workflow)
            let selected = execution.refinements?.first { $0.artifact.attemptID == latest?.id }
                ?? execution.reservations.first { $0.attemptID == latest?.id }?.refinement
            let refinement = selected?.dependencyArtifactIDs == dependencies ? selected : nil
            let expected = refinement.map { [$0.artifact.id] } ?? dependencies
            guard inputArtifactIDs == expected else { throw WorkflowError.invalidReference }
            let provider: WorkflowProvider = step.role == .review ? .claude : .codex
            let occupied = try schedulingSnapshots().reduce(0) { count, snapshot in
                count + snapshot.workflow.attempts.filter { attempt in
                    attempt.provider == provider && snapshot.commands.first { $0.id == attempt.commandID }?.holdsProviderSlot != false
                }.count
            }
            guard occupied < (provider == .codex ? workflow.policy.codexLimit : workflow.policy.claudeLimit) else { throw WorkflowError.conflict }
            let attempt = WorkflowAttempt(id: callID, stepID: stepID, planID: plan.id, commandID: callID, provider: provider, role: step.role)
            let reservation = WorkflowReservation(attemptID: callID, inputArtifactIDs: inputArtifactIDs, scheduledAt: now,
                deadline: min(blockDeadline, execution.deadline, now.addingTimeInterval(TimeInterval(workflow.policy.timeoutSeconds(for: step.role)))),
                ordinal: UInt64(try scalar("SELECT COALESCE((SELECT seq FROM sqlite_sequence WHERE name='events'),0)")) + 1,
                refinement: refinement)
            let dispatch = WorkflowDispatch(workflowID: workflow.id, projectID: workflow.projectID, planDigest: plan.digest,
                attempt: attempt, reservation: reservation, manualMeasurement: binding)
            let intent = WorkflowCommandIntent(id: callID, workflowID: workflow.id, payload: try WorkflowDigest.encode(dispatch))
            try updateWorkflow(workflow.id, expectedRevision: expectedRevision, intent: intent) {
                $0.attempts.append(attempt); $0.execution?.reservations.append(reservation)
            }
            return dispatch
        }
    }
    /// Capture one workflow's cost population atomically, including retired attempts.
    func usageMeasurementSnapshot(_ id: UUID) throws -> WorkflowSchedulingSnapshot {
        try access {
            let workflow = try loadWorkflow(id)
            return .init(project: try loadProject(workflow.projectID), workflow: workflow,
                         commands: try commands(workflowID: id))
        }
    }
    func activateSynthetic(_ id: UUID, planID: UUID, expectedRevision: UInt64, now: Date, approval: WorkflowPlanApprovalRequest? = nil) throws {
        try access {
            let record = try loadWorkflow(id), project = try loadProject(record.projectID)
            guard project.isSynthetic, record.execution == nil, now.timeIntervalSince1970.isFinite,
                  record.plans.contains(where: { $0.id == planID }) else { throw WorkflowError.invalidValue }
            if let planning = record.planning {
                guard let approval, approval.workflowID == id, approval.planID == planID,
                      approval.workflowRevision == expectedRevision, planning.activeCallID == nil,
                      let plan = record.plans.last, plan.id == planID, let review = planning.reviews.last, review.planID == planID,
                      approval == (try WorkflowPlanGate(plan: plan, binding: review.invocation.binding(), review: review.result,
                        scopeDigest: planning.scope.digest, readOnlyVerified: true, inputComplete: true, dispositions: approval.dispositions)
                        .approval(workflowRevision: expectedRevision)) else { throw WorkflowError.invalidTransition }
            } else if approval != nil { throw WorkflowError.invalidValue }
            guard try commands(workflowID: id).allSatisfy({ !$0.holdsProviderSlot }) else { throw WorkflowError.invalidTransition }
            let conflicts = try schedulingSnapshots().contains { snapshot in
                guard snapshot.workflow.id != id,
                      snapshot.project.id == project.id || snapshot.project.repositoryIdentity == project.repositoryIdentity else { return false }
                return snapshot.workflow.execution != nil && ![.completed, .failed, .cancelled, .archived].contains(snapshot.workflow.state)
                    || snapshot.workflow.attempts.contains { attempt in
                        snapshot.commands.first { $0.id == attempt.commandID }?.holdsProviderSlot != false
                    }
            }
            guard !conflicts else { throw WorkflowError.conflict }
            try updateWorkflow(id, expectedRevision: expectedRevision) {
                $0.planning?.approval = approval
                $0.acceptedPlanID = planID; $0.execution = .init(planID: planID, startedAt: now, policy: $0.policy)
                try $0.transition(to: .running, expectedRevision: expectedRevision)
            }
        }
    }
    @discardableResult public func accept(_ intent: WorkflowCommandIntent) throws -> WorkflowCommandIntent {
        try access {
            let prior: [WorkflowCommandIntent] = try rows("SELECT payload FROM commands WHERE id=?", [.text(intent.id.uuidString)])
            if let prior = prior.first {
                guard prior.id == intent.id else { throw WorkflowStoreError.corrupt }
                try validateCommand(prior)
                guard prior.payloadHash == intent.payloadHash else { throw WorkflowStoreError.conflict }
                return prior
            }
            _ = try loadWorkflow(intent.workflowID)
            guard !intent.payload.isEmpty, intent.payload.count <= 524_288, intent.revision == 0, !intent.submissionStarted, intent.evidence == nil
            else { throw WorkflowError.invalidValue }
            return try transaction {
                try write("INSERT INTO commands VALUES(?,?,?,?)", [.text(intent.id.uuidString), .text(intent.workflowID.uuidString), .text(intent.payloadHash), .blob(try encode(intent))])
                try fault(.afterRecordWrite)
                try append(workflowID: intent.workflowID, kind: .commandAccepted, key: "command:\(intent.id)", commandID: intent.id)
                return intent
            }
        }
    }
    /// Persist uncertainty before calling runtime. A crash cannot turn absence of a receipt into permission to replay.
    public func markSubmissionStarted(_ id: UUID, expectedRevision: UInt64) throws {
        try access {
            guard try retrospectiveCalls().allSatisfy({ $0.resolution != nil }) else { throw WorkflowError.conflict }
            var command: WorkflowCommandIntent = try one("SELECT payload FROM commands WHERE id=?", [.text(id.uuidString)])
            guard command.id == id else { throw WorkflowStoreError.corrupt }
            try validateCommand(command)
            guard command.revision == expectedRevision else { throw WorkflowError.conflict }
            guard !command.submissionStarted, command.revision < UInt64(Int64.max) - 1 else { throw WorkflowError.invalidTransition }
            command.submissionStarted = true; command.evidence = nil; command.revision += 1
            try transaction {
                try write("UPDATE commands SET payload=? WHERE id=?", [.blob(try encode(command)), .text(id.uuidString)])
                try fault(.afterRecordWrite)
                try append(workflowID: command.workflowID, kind: .commandUnknown, key: "command:\(id):submission", commandID: id)
            }
        }
    }
    public func commands(workflowID: UUID) throws -> [WorkflowCommandIntent] {
        try access {
            let commands: [WorkflowCommandIntent] = try rows("SELECT payload FROM commands WHERE workflow_id=? ORDER BY rowid", [.text(workflowID.uuidString)])
            for command in commands { try validateCommand(command) }
            return commands
        }
    }
    /// Saves adapter observations only. This never submits a process or creates a replacement command.
    public func recordRecovery(_ id: UUID, payloadHash: String, expectedRevision: UInt64, evidence: WorkflowRecoveryEvidence) throws {
        try access {
            var command: WorkflowCommandIntent = try one("SELECT payload FROM commands WHERE id=?", [.text(id.uuidString)])
            guard command.id == id else { throw WorkflowStoreError.corrupt }
            try validateCommand(command)
            guard command.payloadHash == payloadHash else { throw WorkflowStoreError.conflict }
            guard !(command.submissionStarted && evidence.submissionNeverStarted) else { throw WorkflowError.invalidValue }
            if command.evidence == evidence { return }
            guard command.revision == expectedRevision else { throw WorkflowError.conflict }
            guard command.revision < UInt64(Int64.max) - 1 else { throw WorkflowError.invalidValue }
            command.evidence = evidence; command.revision += 1
            try transaction {
                try write("UPDATE commands SET payload=? WHERE id=?", [.blob(try encode(command)), .text(id.uuidString)])
                try fault(.afterRecordWrite)
                try append(workflowID: command.workflowID, kind: .commandRecoveryObserved,
                           key: "command:\(id):recovery:\(command.revision)", commandID: id)
            }
        }
    }
    public func events(workflowID: UUID) throws -> [WorkflowEvent] {
        try access { try rows("SELECT payload FROM events WHERE workflow_id=? ORDER BY sequence", [.text(workflowID.uuidString)]) }
    }
    /// Capture the watermark and its business projection under the same store lock.
    /// Bounded deltas use the global sequence, including events belonging to other projects.
    func workspaceFeed(after cursor: UInt64?) throws -> WorkflowWorkspaceFeed {
        try access {
            let latest = try scalar("SELECT COALESCE((SELECT seq FROM sqlite_sequence WHERE name='events'),0)")
            guard latest >= 0 else { throw WorkflowStoreError.corrupt }
            let sequence = UInt64(latest)
            let full = cursor == nil || cursor! > sequence || sequence - cursor! > 256
            let start = full ? (sequence > 256 ? sequence - 256 : 0) : cursor!
            let events: [WorkflowEvent] = try rows("SELECT payload FROM events WHERE sequence>? ORDER BY sequence LIMIT 256", [.integer(Int64(start))])
            guard events.count == Int(sequence - start), events.enumerated().allSatisfy({ $0.element.sequence == start + UInt64($0.offset) + 1 })
            else { throw WorkflowStoreError.corrupt }
            let ids = Set(events.map(\.workflowID))
            let records = try workflows().filter { full || ids.contains($0.id) }
            return .init(after: cursor, sequence: sequence, replacesAll: full, workflows: records,
                commands: try records.flatMap { try commands(workflowID: $0.id) }, events: events,
                archivedWorkflowIDs: Set(try archives().map(\.workflowID)))
        }
    }
    /// Initial immutable projection only; routing/transitions are introduced with the request router.
    public func saveRequest(_ request: WorkflowRequest) throws {
        try access {
            try request.validate(); _ = try loadWorkflow(request.workflowID)
            let prior: [WorkflowRequest] = try rows("SELECT payload FROM requests WHERE id=?", [.text(request.id.uuidString)])
            if let prior = prior.first { guard prior == request else { throw WorkflowStoreError.conflict }; return }
            guard request.revision == 0 else { throw WorkflowError.conflict }
            try transaction {
                try write("INSERT INTO requests VALUES(?,?,?)", [.text(request.id.uuidString), .text(request.workflowID.uuidString), .blob(try encode(request))])
                try fault(.afterRecordWrite)
                let kind: WorkflowEventKind
                switch request.state {
                case .pending: kind = .requestCreated
                case .resolved: kind = .requestResolved
                case .expired: kind = .requestExpired
                case .sending, .unknown: kind = .requestUnknown
                }
                try append(workflowID: request.workflowID, kind: kind, key: "request:\(request.id)")
            }
        }
    }
    /// Runtime-owned provider metadata only. Body, answer and delivery receipts stay in runtime.
    func projectProviderRequest(_ request: WorkflowRequest) throws -> WorkflowRequest {
        try access {
            try request.validate()
            let workflow = try loadWorkflow(request.workflowID)
            guard [.providerApproval, .question].contains(request.kind), let runtime = request.runtime,
                  request.approvalID == request.id, let sourceRevision = request.runtimeRevision,
                  workflow.attempts.contains(where: { $0.runtime == runtime }) else { throw WorkflowError.invalidReference }
            let prior: [WorkflowRequest] = try rows("SELECT payload FROM requests WHERE id=?", [.text(request.id.uuidString)])
            guard let old = prior.first else { try saveRequest(request); return request }
            guard old.workflowID == request.workflowID, old.kind == request.kind, old.targetDigest == request.targetDigest,
                  old.deadline == request.deadline, old.runtime == request.runtime, old.approvalID == request.approvalID
            else { throw WorkflowStoreError.conflict }
            if let priorRevision = old.runtimeRevision {
                if sourceRevision < priorRevision { return old }
                if sourceRevision == priorRevision {
                    // The same journal revision can only expire a pending request as time/business state changes.
                    guard old.state == .pending && request.state == .expired else { return old }
                }
            }
            guard old.revision < UInt64(Int64.max) - 1 else { throw WorkflowError.invalidValue }
            let next = WorkflowRequest(id: old.id, workflowID: old.workflowID, kind: old.kind, targetDigest: old.targetDigest,
                revision: old.revision + 1, deadline: old.deadline, runtime: old.runtime, approvalID: old.approvalID, state: request.state, runtimeRevision: sourceRevision)
            try transaction {
                try write("UPDATE requests SET payload=? WHERE id=?", [.blob(try encode(next)), .text(next.id.uuidString)])
                try fault(.afterRecordWrite)
                guard old.state != next.state else { return }
                let kind: WorkflowEventKind
                switch next.state {
                case .pending: kind = .requestCreated
                case .resolved: kind = .requestResolved
                case .expired: kind = .requestExpired
                case .sending, .unknown: kind = .requestUnknown
                }
                try append(workflowID: next.workflowID, kind: kind, key: "request:\(next.id):\(next.revision)")
            }
            return next
        }
    }

    /// Serialize business invalidation with runtime's durable claim, without an await or a second DB transaction.
    /// Runtime errors propagate unchanged and do not quarantine a healthy workflow store.
    func withProviderRequestAdmission<T>(_ dispatch: WorkflowDispatch, _ body: () throws -> T) throws -> T {
        mutex.lock(); defer { mutex.unlock() }
        _ = try loadWorkflow(dispatch.workflowID)
        do { _ = try WorkflowArtifactBridge.current(dispatch, store: self) }
        catch { throw RuntimeAdmissionDenied.accessChanged }
        return try body()
    }

    func withReviewDecisionAdmission<T>(_ dispatch: WorkflowDispatch, _ body: () throws -> T) throws -> T {
        mutex.lock(); defer { mutex.unlock() }
        _ = try WorkflowArtifactBridge.current(dispatch, store: self)
        guard dispatch.attempt.role == .review else { throw WorkflowArtifactError.invalidBinding }
        return try body()
    }

    public func requests(workflowID: UUID) throws -> [WorkflowRequest] {
        try access { try rows("SELECT payload FROM requests WHERE workflow_id=? ORDER BY rowid", [.text(workflowID.uuidString)]) }
    }
    public func saveStudy(_ study: WorkflowStudy) throws {
        try access {
            guard study.metricVersion == 1, WorkflowDigest.isValid(study.protocolDigest) else { throw WorkflowError.invalidValue }
            let prior: [WorkflowStudy] = try rows("SELECT payload FROM studies WHERE id=?", [.text(study.id.uuidString)])
            if let prior = prior.first { guard prior == study else { throw WorkflowStoreError.conflict }; return }
            try transaction {
                try write("INSERT INTO studies VALUES(?,?)", [.text(study.id.uuidString), .blob(try encode(study))])
                try markMigrationBoundary(id: study.id, kind: "study")
            }
        }
    }
    public func saveTrial(_ trial: WorkflowTrial) throws {
        try access {
            try trial.validate(); _ = try loadWorkflow(trial.workflowID)
            let _: WorkflowStudy = try one("SELECT payload FROM studies WHERE id=?", [.text(trial.studyID.uuidString)])
            let prior: [WorkflowTrial] = try rows("SELECT payload FROM trials WHERE id=?", [.text(trial.id.uuidString)])
            if let prior = prior.first { guard prior == trial else { throw WorkflowStoreError.conflict }; return }
            try transaction {
                try write("INSERT INTO trials VALUES(?,?,?,?)", [.text(trial.id.uuidString), .text(trial.studyID.uuidString), .text(trial.workflowID.uuidString), .blob(try encode(trial))])
                try fault(.afterRecordWrite)
                try markMigrationBoundary(id: trial.id, kind: "trial")
                try append(workflowID: trial.workflowID, kind: .evaluationRecorded, key: "trial:\(trial.id)",
                           studyID: trial.studyID, trialID: trial.id, coverage: trial.coverage, source: trial.source)
            }
        }
    }
    public func trials(studyID: UUID) throws -> [WorkflowTrial] {
        try access { try rows("SELECT payload FROM trials WHERE study_id=? ORDER BY rowid", [.text(studyID.uuidString)]) }
    }
    public func migrationBoundary() throws -> WorkflowMigrationBoundary? {
        try access {
            let values: [WorkflowMigrationBoundary] = try rows("SELECT payload FROM metadata WHERE key='migrationBoundary'")
            return values.first
        }
    }
    public func improvementHistory(_ projectID: UUID) throws -> WorkflowImprovementHistory {
        try access {
            _ = try loadProject(projectID)
            return try WorkflowImprovementHistory(projectID: projectID,
                entries: improvementEntries().filter { $0.command.projectID == projectID })
        }
    }
    private func improvementEntries() throws -> [WorkflowImprovementEntry] {
        let values: [WorkflowImprovementEntry] = try rows("SELECT payload FROM metadata WHERE key LIKE 'improvement:%'")
        let events: [WorkflowEvent] = try rows("SELECT payload FROM events WHERE source_event_id LIKE 'improvement:%'")
        guard values.count == events.count, Set(values.map(\.id)).count == values.count else { throw WorkflowStoreError.corrupt }
        let sorted = values.sorted { $0.command.expectedRevision < $1.command.expectedRevision }
        let records = values.isEmpty ? [] : try retrospectives()
        for projectID in Set(values.map { $0.command.projectID }) {
            guard try loadProject(projectID).isSynthetic else { throw WorkflowStoreError.corrupt }
            let history: WorkflowImprovementHistory
            do { history = try .init(projectID: projectID, entries: sorted.filter { $0.command.projectID == projectID }) }
            catch { throw WorkflowStoreError.corrupt }
            for proposal in history.proposals {
                guard let record = records.first(where: { $0.id == proposal.recordID }) else { throw WorkflowStoreError.corrupt }
                do { try proposal.validate(record: record) } catch { throw WorkflowStoreError.corrupt }
            }
            for entry in history.entries {
                let proposal: WorkflowImprovementProposal
                switch entry.command.action {
                case .propose(let value): proposal = value
                case .decide(let id, _):
                    guard let value = history.proposals.first(where: { $0.id == id }) else { throw WorkflowStoreError.corrupt }
                    proposal = value
                }
                let matches: [WorkflowImprovementEntry] = try rows("SELECT payload FROM metadata WHERE key=?", [.text("improvement:\(entry.id)")])
                let digest = try WorkflowDigest.hash(WorkflowDigest.encode(entry))
                guard matches == [entry], events.contains(where: { $0.workflowID == proposal.workflowID &&
                    $0.kind == .improvementRecorded && $0.source == .synthetic && $0.sourceEventID == "improvement:\(entry.id):\(digest)" })
                else { throw WorkflowStoreError.corrupt }
            }
        }
        return sorted
    }
    public func recordImprovement(_ command: WorkflowImprovementCommand) throws -> WorkflowImprovementEntry {
        try access {
            guard try loadProject(command.projectID).isSynthetic else { throw WorkflowError.invalidReference }
            let all = try improvementEntries()
            if let saved = all.first(where: { $0.id == command.id }) {
                guard saved.command == command else { throw WorkflowError.conflict }; return saved
            }
            var history = try WorkflowImprovementHistory(projectID: command.projectID, entries: all.filter { $0.command.projectID == command.projectID })
            let entry = WorkflowImprovementEntry(command: command)
            try history.append(entry)
            let proposal: WorkflowImprovementProposal
            switch command.action {
            case .propose(let value):
                guard let record = try retrospectives().first(where: { $0.id == value.recordID }) else { throw WorkflowError.invalidReference }
                try value.validate(record: record); proposal = value
            case .decide(let id, _):
                guard let value = history.proposals.first(where: { $0.id == id }) else { throw WorkflowError.invalidReference }
                proposal = value
            }
            let payload = try encode(entry), digest = WorkflowDigest.hash(payload)
            try transaction {
                try write("INSERT INTO metadata VALUES(?,?)", [.text("improvement:\(entry.id)"), .blob(payload)])
                try fault(.afterRecordWrite)
                try append(workflowID: proposal.workflowID, kind: .improvementRecorded,
                    key: "improvement:\(entry.id):\(digest)", coverage: .partial, source: .synthetic)
            }
            return entry
        }
    }
    public func archives() throws -> [WorkflowArchiveRecord] {
        try access {
            let values: [WorkflowArchiveRecord] = try rows("SELECT payload FROM metadata WHERE key LIKE 'archive:%' ORDER BY key")
            let events: [WorkflowEvent] = try rows("SELECT payload FROM events WHERE source_event_id LIKE 'archive:%' ORDER BY sequence")
            guard values.count == events.count, Set(values.map(\.id)).count == values.count,
                  Set(values.map(\.workflowID)).count == values.count else { throw WorkflowStoreError.corrupt }
            if values.isEmpty { return [] }
            let records = try retrospectives(), calls = try retrospectiveCalls()
            for value in values {
                let preview = value.preview
                guard let record = records.first(where: { $0.id == preview.recordID }),
                      let call = calls.first(where: { $0.id == preview.callID }),
                      value.archivedAt.timeIntervalSince1970.isFinite,
                      try loadWorkflow(value.workflowID) == preview.workflow,
                      try loadProject(preview.workflow.projectID).isSynthetic else { throw WorkflowStoreError.corrupt }
                do { try preview.validate(record: record, call: call) } catch { throw WorkflowStoreError.corrupt }
                let matches: [WorkflowArchiveRecord] = try rows("SELECT payload FROM metadata WHERE key=?", [.text("archive:\(value.workflowID)")])
                let digest = try value.digest
                guard matches == [value], events.contains(where: { $0.workflowID == value.workflowID && $0.kind == .workflowArchived &&
                    $0.source == .synthetic && $0.sourceEventID == "archive:\(value.id):\(digest)" }) else { throw WorkflowStoreError.corrupt }
            }
            return values
        }
    }
    func saveArchive(_ value: WorkflowArchiveRecord) throws -> WorkflowArchiveRecord {
        try access {
            let values = try archives(), preview = value.preview
            if let saved = values.first(where: { $0.workflowID == value.workflowID || $0.id == value.id }) {
                guard saved.preview == preview else { throw WorkflowError.conflict }; return saved
            }
            guard value.archivedAt.timeIntervalSince1970.isFinite,
                  try retrospectiveSource(value.workflowID).digest == preview.sourceDigest,
                  let record = try retrospectives().first(where: { $0.id == preview.recordID }),
                  let call = try retrospectiveCalls().first(where: { $0.id == preview.callID }),
                  try retrospectiveCalls().filter({ $0.workflowID == value.workflowID }).allSatisfy({ $0.resolution != nil })
            else { throw WorkflowError.conflict }
            try preview.validate(record: record, call: call)
            let payload = try encode(value), digest = try value.digest
            try transaction {
                try write("INSERT INTO metadata VALUES(?,?)", [.text("archive:\(value.workflowID)"), .blob(payload)])
                try fault(.afterRecordWrite)
                try append(workflowID: value.workflowID, kind: .workflowArchived,
                    key: "archive:\(value.id):\(digest)", coverage: .partial, source: .synthetic)
            }
            return value
        }
    }
    func retrospectiveSource(_ id: UUID) throws -> WorkflowRetrospectiveSource {
        try access {
            let workflow = try loadWorkflow(id), human = try humanMeasurements()
            return .init(project: try loadProject(workflow.projectID), workflow: workflow,
                commands: try commands(workflowID: id).sorted { $0.id.uuidString < $1.id.uuidString },
                requests: try requests(workflowID: id).sorted { $0.id.uuidString < $1.id.uuidString },
                events: try events(workflowID: id).filter { $0.kind != .retrospectiveCaptured },
                humanRevision: human.revision, humanEntries: human.entries.filter { $0.command.workflowID == id })
        }
    }
    public func retrospectives() throws -> [WorkflowRetrospectiveRecord] {
        try access {
            let saved: [WorkflowRetrospectiveStoredRecord] = try rows("SELECT payload FROM metadata WHERE key LIKE 'retrospective:%' ORDER BY key")
            let events: [WorkflowEvent] = try rows("SELECT payload FROM events WHERE source_event_id LIKE 'retrospective:%' ORDER BY sequence")
            guard saved.count == events.count, Set(saved.map(\.record.id)).count == saved.count else { throw WorkflowStoreError.corrupt }
            for item in saved {
                do { try item.validate() } catch { throw WorkflowStoreError.corrupt }
                let record = item.record, source = item.source
                let matches: [WorkflowRetrospectiveStoredRecord] = try rows("SELECT payload FROM metadata WHERE key=?", [.text("retrospective:\(record.id)")])
                let digest = try record.digest
                guard try loadWorkflow(source.workflow.id).projectID == source.project.id,
                      matches == [item],
                      events.contains(where: { $0.workflowID == record.capture.workflowID && $0.kind == .retrospectiveCaptured &&
                          $0.source == .synthetic && $0.sourceEventID == "retrospective:\(record.id):\(digest)" })
                else { throw WorkflowStoreError.corrupt }
            }
            return saved.map(\.record).sorted {
                $0.capturedAt == $1.capturedAt ? $0.id.uuidString < $1.id.uuidString : $0.capturedAt > $1.capturedAt
            }
        }
    }
    func saveRetrospective(_ record: WorkflowRetrospectiveRecord, source: WorkflowRetrospectiveSource) throws -> WorkflowRetrospectiveRecord {
        try access {
            let item = WorkflowRetrospectiveStoredRecord(source: source, record: record)
            try item.validate()
            if let saved = try retrospectives().first(where: { $0.id == record.id }) {
                guard saved == record else { throw WorkflowError.conflict }; return saved
            }
            guard try retrospectiveSource(record.capture.workflowID) == source else { throw WorkflowError.conflict }
            let payload = try encode(item), digest = try record.digest
            try transaction {
                try write("INSERT INTO metadata VALUES(?,?)", [.text("retrospective:\(record.id)"), .blob(payload)])
                try fault(.afterRecordWrite)
                try append(workflowID: record.capture.workflowID, kind: .retrospectiveCaptured,
                    key: "retrospective:\(record.id):\(digest)", coverage: .partial, source: .synthetic)
            }
            return record
        }
    }
    public func retrospectiveCalls() throws -> [WorkflowRetrospectiveCall] {
        try access {
            let values: [WorkflowRetrospectiveCall] = try rows("SELECT payload FROM metadata WHERE key LIKE 'retrospectiveCall:%' ORDER BY key")
            let events: [WorkflowEvent] = try rows("SELECT payload FROM events WHERE source_event_id LIKE 'retrospectiveCall:%' ORDER BY sequence")
            let records = try retrospectives()
            guard Set(values.map(\.id)).count == values.count,
                  events.count == values.reduce(0, { $0 + ($1.resolution == nil ? 1 : 2) }) else { throw WorkflowStoreError.corrupt }
            for call in values {
                guard let record = records.first(where: { $0.id == call.request.recordID }),
                      try loadProject(call.projectID).isSynthetic,
                      try loadWorkflow(call.workflowID).projectID == call.projectID else { throw WorkflowStoreError.corrupt }
                do { try call.validate(record: record) } catch { throw WorkflowStoreError.corrupt }
                let saved: [WorkflowRetrospectiveCall] = try rows("SELECT payload FROM metadata WHERE key=?", [.text("retrospectiveCall:\(call.id)")])
                var pending = call; pending.resolution = nil
                let startDigest = try WorkflowDigest.hash(WorkflowDigest.encode(pending))
                guard saved == [call], events.contains(where: { $0.workflowID == call.workflowID && $0.source == .synthetic &&
                    $0.kind == .retrospectiveCallStarted && $0.sourceEventID == "retrospectiveCall:\(call.id):started:\(startDigest)" }) else { throw WorkflowStoreError.corrupt }
                if let resolution = call.resolution {
                    let digest = try WorkflowDigest.hash(WorkflowDigest.encode(resolution))
                    guard events.contains(where: { $0.workflowID == call.workflowID && $0.source == .synthetic &&
                        $0.kind == .retrospectiveCallResolved && $0.sourceEventID == "retrospectiveCall:\(call.id):resolved:\(digest)" }) else { throw WorkflowStoreError.corrupt }
                }
                if let retry = call.request.retryOf {
                    guard let previous = values.first(where: { $0.id == retry }), previous.request.recordID == call.request.recordID,
                          previous.request.recordDigest == call.request.recordDigest, previous.resolution?.outcome == .failed,
                          previous.startedAt <= call.startedAt else { throw WorkflowStoreError.corrupt }
                }
            }
            guard Set(values.compactMap { $0.request.retryOf }).count == values.compactMap({ $0.request.retryOf }).count,
                  Set(values.filter { $0.request.retryOf == nil }.map { $0.request.recordID }).count == values.filter({ $0.request.retryOf == nil }).count,
                  values.filter({ $0.resolution == nil }).count <= 1 else { throw WorkflowStoreError.corrupt }
            return values.sorted { $0.startedAt == $1.startedAt ? $0.id.uuidString < $1.id.uuidString : $0.startedAt < $1.startedAt }
        }
    }
    func reserveRetrospectiveCall(_ call: WorkflowRetrospectiveCall) throws -> WorkflowRetrospectiveCall {
        try access {
            let values = try retrospectiveCalls()
            if let existing = values.first(where: { $0.id == call.id }) {
                var original = existing; original.resolution = nil
                guard original == call else { throw WorkflowError.conflict }; return existing
            }
            guard try !archives().contains(where: { $0.workflowID == call.workflowID }) else { throw WorkflowError.invalidTransition }
            guard call.resolution == nil, values.allSatisfy({ $0.resolution != nil }),
                  try schedulingSnapshots().allSatisfy({ $0.workflow.planning?.activeCallID == nil && $0.commands.allSatisfy { !$0.holdsProviderSlot } }),
                  let record = try retrospectives().first(where: { $0.id == call.request.recordID }),
                  try loadProject(call.projectID).isSynthetic else { throw WorkflowError.conflict }
            try call.validate(record: record)
            // Manual completion retrospectives are explicit calls with the original fixed
            // 600-second contract. Do not silently shorten it or run beyond the assigned block.
            for study in try measurementStudies() where study.isManual(call.workflowID) {
                guard let assignment = study.manifest.assignments.first(where: { $0.workflowID == call.workflowID })
                else { throw WorkflowError.invalidReference }
                let (_, _, deadline) = try manualAssignment(studyID: study.id, trialID: assignment.id, now: call.startedAt)
                guard call.deadline <= deadline else { throw WorkflowError.invalidTransition }
            }
            let same = values.filter { $0.request.recordID == call.request.recordID }
            if let previous = call.request.retryOf {
                guard let prior = same.first(where: { $0.id == previous }), prior.resolution?.outcome == .failed,
                      prior.startedAt <= call.startedAt, !values.contains(where: { $0.request.retryOf == previous }) else { throw WorkflowError.conflict }
            } else if !same.isEmpty { throw WorkflowError.conflict }
            let payload = try encode(call), digest = WorkflowDigest.hash(payload)
            try transaction {
                try write("INSERT INTO metadata VALUES(?,?)", [.text("retrospectiveCall:\(call.id)"), .blob(payload)])
                try fault(.afterRecordWrite)
                try append(workflowID: call.workflowID, kind: .retrospectiveCallStarted,
                    key: "retrospectiveCall:\(call.id):started:\(digest)", coverage: .partial, source: .synthetic)
            }
            return call
        }
    }
    func resolveRetrospectiveCall(_ original: WorkflowRetrospectiveCall, resolution: WorkflowRetrospectiveResolution) throws -> WorkflowRetrospectiveCall {
        try access {
            guard let saved = try retrospectiveCalls().first(where: { $0.id == original.id }),
                  let record = try retrospectives().first(where: { $0.id == original.request.recordID }) else { throw WorkflowError.invalidReference }
            var next = original; next.resolution = resolution
            try next.validate(record: record)
            if saved == next { return saved }
            guard saved == original, saved.resolution == nil else { throw WorkflowError.conflict }
            let payload = try encode(next), digest = try WorkflowDigest.hash(WorkflowDigest.encode(resolution))
            try transaction {
                try write("UPDATE metadata SET payload=? WHERE key=?", [.blob(payload), .text("retrospectiveCall:\(original.id)")])
                try fault(.afterRecordWrite)
                try append(workflowID: original.workflowID, kind: .retrospectiveCallResolved,
                    key: "retrospectiveCall:\(original.id):resolved:\(digest)", coverage: .partial, source: .synthetic)
            }
            return next
        }
    }
    public func humanMeasurements() throws -> WorkflowHumanLedger {
        try access {
            let entries: [WorkflowHumanEntry] = try rows("SELECT payload FROM metadata WHERE key LIKE 'humanMeasurement:%' ORDER BY key")
            let ledger = WorkflowHumanLedger(entries: entries)
            do { _ = try ledger.projection() } catch { throw WorkflowStoreError.corrupt }
            let events: [WorkflowEvent] = try rows("SELECT payload FROM events WHERE source_event_id LIKE 'humanMeasurement:%' ORDER BY sequence")
            guard events.count == entries.count else { throw WorkflowStoreError.corrupt }
            for (index, entry) in entries.enumerated() {
                _ = try loadWorkflow(entry.command.workflowID)
                let key = String(format: "humanMeasurement:%08d", index)
                let saved: WorkflowHumanEntry = try one("SELECT payload FROM metadata WHERE key=?", [.text(key)])
                guard saved == entry, events[index].workflowID == entry.command.workflowID,
                      events[index].kind == .humanMeasurementRecorded, events[index].source == .manual,
                      events[index].sourceEventID == (try humanMeasurementKey(entry))
                else { throw WorkflowStoreError.corrupt }
            }
            do { try validateHumanCommonBlocks(ledger) } catch { throw WorkflowStoreError.corrupt }
            return ledger
        }
    }
    public func humanMeasurement(_ workflowID: UUID) throws -> WorkflowHumanSnapshot {
        try access {
            _ = try loadWorkflow(workflowID)
            let ledger = try humanMeasurements()
            let study = try measurementStudies().first { $0.manifest.assignments.contains { $0.workflowID == workflowID } }
            let assignment = study?.manifest.assignments.first { $0.workflowID == workflowID }
            let block = assignment.flatMap { assignment in
                study.flatMap { $0.startedAt(blockID: assignment.blockID) == nil ? nil :
                    WorkflowHumanCommonBlock(studyID: $0.id, blockID: assignment.blockID) }
            }
            return .init(workflowID: workflowID, ledger: ledger, sampledAt: humanMeasurementClock(), commonBlock: block)
        }
    }
    public func recordHumanMeasurement(_ command: WorkflowHumanCommand) throws -> WorkflowHumanLedger {
        try access {
            guard try workflows().contains(where: { $0.id == command.workflowID }) else { throw WorkflowError.invalidReference }
            let prior = try humanMeasurements()
            let next = try prior.appending(command, at: humanMeasurementClock())
            guard next != prior, let entry = next.entries.last else { return prior }
            try validateHumanCommonBlocks(next)
            guard next.revision <= 100_000 else { throw WorkflowError.invalidValue }
            try transaction {
                try write("INSERT INTO metadata VALUES(?,?)", [.text(String(format: "humanMeasurement:%08d", prior.revision)), .blob(try encode(entry))])
                try fault(.afterRecordWrite)
                try append(workflowID: command.workflowID, kind: .humanMeasurementRecorded,
                           key: try humanMeasurementKey(entry), coverage: .partial, source: .manual)
                if try !loadProject(loadWorkflow(command.workflowID).projectID).isSynthetic {
                    try markMigrationBoundary(id: command.id, kind: "humanMeasurement")
                }
            }
            return next
        }
    }
    private func humanMeasurementKey(_ entry: WorkflowHumanEntry) throws -> String {
        let key = "humanMeasurement:\(entry.command.id)"
        // Preserve every legacy event key. New common starts bind scope to the original event,
        // so a removed optional field cannot silently reclassify the interval as P7 work.
        guard entry.command.commonBlock != nil else { return key }
        return key + ":" + (try WorkflowDigest.hash(WorkflowDigest.encode(entry)))
    }
    private func validateHumanCommonBlocks(_ ledger: WorkflowHumanLedger) throws {
        guard ledger.entries.contains(where: { $0.command.commonBlock != nil }) else { return }
        let studies = try measurementStudies()
        for interval in try ledger.projection().intervals {
            guard let block = interval.commonBlock else { continue }
            guard let study = studies.first(where: { $0.id == block.studyID }),
                  study.manifest.assignments.contains(where: { $0.blockID == block.blockID && $0.workflowID == interval.workflowID }),
                  let started = study.startedAt(blockID: block.blockID), interval.start.utc >= started,
                  interval.effectiveStart >= started,
                  interval.corrections.allSatisfy({ entry in
                      if case .correct(_, let start, _, _) = entry.command.action { return start >= started }; return false
                  }) else { throw WorkflowError.invalidReference }
            // Cleanup after the result deadline remains a cost. Never truncate it or change acceptance.
        }
    }
    public func measurementStudies() throws -> [WorkflowMeasurementStudy] {
        try access {
            let records: [WorkflowMeasurementStudy] = try rows("SELECT payload FROM metadata WHERE key LIKE 'measurementStudy:%' ORDER BY key")
            let events: [WorkflowEvent] = try rows("SELECT payload FROM events WHERE source_event_id LIKE 'measurementStudy:%' ORDER BY sequence")
            guard events.count == records.reduce(0, { $0 + $1.revision + 1 }),
                  Set(records.flatMap { $0.manifest.assignments.map(\.workflowID) }).count == records.reduce(0, { $0 + $1.manifest.assignments.count })
            else { throw WorkflowStoreError.corrupt }
            for record in records {
                do { try record.validate() } catch { throw WorkflowStoreError.corrupt }
                let saved: WorkflowMeasurementStudy = try one("SELECT payload FROM metadata WHERE key=?", [.text("measurementStudy:\(record.id)")])
                guard saved == record else { throw WorkflowStoreError.corrupt }
                var prefix = record; prefix.entries = []
                for index in 0...record.revision {
                    if index > 0 { prefix.entries.append(record.entries[index - 1]) }
                    let digest = try WorkflowDigest.hash(WorkflowDigest.encode(prefix))
                    guard events.contains(where: { $0.workflowID == record.manifest.assignments[0].workflowID &&
                        $0.kind == .studyRecorded && $0.source == .synthetic &&
                        $0.sourceEventID == "measurementStudy:\(record.id):\(index):\(digest)" }) else { throw WorkflowStoreError.corrupt }
                }
                for assignment in record.manifest.assignments {
                    guard try loadWorkflow(assignment.workflowID).projectID == assignment.projectID,
                          try loadProject(assignment.projectID).isSynthetic else { throw WorkflowStoreError.corrupt }
                }
            }
            return records
        }
    }
    public func registerMeasurementStudy(_ manifest: WorkflowStudyManifest) throws -> WorkflowMeasurementStudy {
        try access {
            try manifest.validate()
            let saved = try measurementStudies()
            if let existing = saved.first(where: { $0.id == manifest.id }) {
                guard existing.manifest == manifest else { throw WorkflowError.conflict }; return existing
            }
            let assigned = Set(saved.flatMap { $0.manifest.assignments.map(\.workflowID) })
            guard assigned.isDisjoint(with: manifest.assignments.map(\.workflowID)) else { throw WorkflowError.conflict }
            let workflows = try manifest.assignments.map { assignment -> WorkflowRecord in
                let workflow = try loadWorkflow(assignment.workflowID)
                guard workflow.projectID == assignment.projectID, try loadProject(workflow.projectID).isSynthetic
                else { throw WorkflowError.invalidReference }
                try validateStudyPristine(workflow)
                return workflow
            }
            let record = WorkflowMeasurementStudy(manifest: manifest, registeredAt: Date(), initialWorkflows: workflows, entries: [])
            try record.validate(); try persistMeasurementStudy(record, inserting: true)
            return record
        }
    }
    public func startMeasurementBlock(studyID: UUID, blockID: UUID, requestID: UUID,
                                      expectedRevision: Int) throws -> WorkflowMeasurementStudy {
        try access {
            guard var record = try measurementStudies().first(where: { $0.id == studyID }) else { throw WorkflowError.invalidReference }
            let action = WorkflowStudyAction.start(blockID)
            if let entry = record.entries.first(where: { $0.requestID == requestID }) {
                guard entry.expectedRevision == expectedRevision, entry.action == action else { throw WorkflowError.conflict }; return record
            }
            guard record.revision == expectedRevision else { throw WorkflowError.conflict }
            guard record.manifest.blocks.contains(where: { $0.id == blockID }) else { throw WorkflowError.invalidReference }
            for assignment in record.manifest.assignments where assignment.blockID == blockID {
                let current = try loadWorkflow(assignment.workflowID)
                try validateStudyPristine(current)
                guard current == record.initialWorkflows.first(where: { $0.id == current.id }) else { throw WorkflowError.conflict }
            }
            record.entries.append(.init(requestID: requestID, expectedRevision: expectedRevision, recordedAt: Date(), action: action))
            try record.validate(); try persistMeasurementStudy(record, inserting: false)
            return record
        }
    }
    func recordMeasurementStudyAction(studyID: UUID, requestID: UUID, expectedRevision: Int,
                                      action: WorkflowStudyAction, source: WorkflowRecord) throws -> WorkflowMeasurementStudy {
        try access {
            guard var record = try measurementStudies().first(where: { $0.id == studyID }) else { throw WorkflowError.invalidReference }
            if let entry = record.entries.first(where: { $0.requestID == requestID }) {
                guard entry.expectedRevision == expectedRevision, entry.action == action else { throw WorkflowError.conflict }; return record
            }
            guard record.revision == expectedRevision, try loadWorkflow(source.id) == source,
                  record.manifest.assignments.contains(where: { $0.workflowID == source.id }) else { throw WorkflowError.conflict }
            switch action {
            case .start: throw WorkflowError.invalidTransition
            case .evaluate(let value): for proof in value.validations { try proof.validate() }
            case .assess: break
            case .settle(let value):
                guard try measurementStudySource(source.id) == value.source else { throw WorkflowError.conflict }
            case .manualUsage(let value):
                guard value.sourceDigest == (try WorkflowDigest.hash(WorkflowDigest.encode(measurementStudySource(source.id))))
                else { throw WorkflowError.conflict }
            }
            record.entries.append(.init(requestID: requestID, expectedRevision: expectedRevision, recordedAt: Date(), action: action))
            try record.validate(); try persistMeasurementStudy(record, inserting: false)
            return record
        }
    }
    func measurementStudySource(_ workflowID: UUID) throws -> WorkflowStudySource {
        try access {
            try .init(workflow: loadWorkflow(workflowID), commands: commands(workflowID: workflowID),
                retrospectiveCalls: retrospectiveCalls().filter { $0.workflowID == workflowID }, human: humanMeasurements(),
                archive: archives().first { $0.workflowID == workflowID })
        }
    }
    private func validateStudyPristine(_ workflow: WorkflowRecord) throws {
        guard WorkflowMeasurementStudy.pristine(workflow), try commands(workflowID: workflow.id).isEmpty,
              try events(workflowID: workflow.id).allSatisfy({ [.workflowCreated, .studyRecorded, .humanMeasurementRecorded].contains($0.kind) }),
              try humanMeasurements().entries.filter({ $0.command.workflowID == workflow.id }).isEmpty,
              try retrospectiveCalls().allSatisfy({ $0.workflowID != workflow.id }) else { throw WorkflowError.invalidTransition }
    }
    private func persistMeasurementStudy(_ record: WorkflowMeasurementStudy, inserting: Bool) throws {
        let payload = try encode(record), digest = WorkflowDigest.hash(payload)
        try transaction {
            if inserting {
                try write("INSERT INTO metadata VALUES(?,?)", [.text("measurementStudy:\(record.id)"), .blob(payload)])
            } else {
                try write("UPDATE metadata SET payload=? WHERE key=?", [.blob(payload), .text("measurementStudy:\(record.id)")])
            }
            try fault(.afterRecordWrite)
            try append(workflowID: record.manifest.assignments[0].workflowID, kind: .studyRecorded,
                key: "measurementStudy:\(record.id):\(record.revision):\(digest)", coverage: .partial, source: .synthetic)
        }
    }
    private func humanMeasurementClock() -> WorkflowClockSample {
        .init(utc: Date(), epoch: epoch, monotonicSeconds: ProcessInfo.processInfo.systemUptime)
    }
    private func markMigrationBoundary(id: UUID, kind: String) throws {
        if try migrationBoundary() == nil {
            try write("INSERT INTO metadata VALUES('migrationBoundary',?)", [.blob(try encode(WorkflowMigrationBoundary(entityID: id, kind: kind, timestamp: Date())))])
        }
    }
    private func loadProject(_ id: UUID) throws -> WorkflowProject {
        let project: WorkflowProject = try one("SELECT payload FROM projects WHERE id=?", [.text(id.uuidString)])
        guard project.id == id else { throw WorkflowStoreError.corrupt }
        return project
    }

    private func recoverRequests() throws {
        let requests: [WorkflowRequest] = try rows("SELECT payload FROM requests")
        for request in requests where request.state == .sending {
            let recovered = try request.restoringUncertainDelivery()
            try transaction {
                try write("UPDATE requests SET payload=? WHERE id=?", [.blob(try encode(recovered)), .text(request.id.uuidString)])
                try fault(.afterRecordWrite)
                try append(workflowID: request.workflowID, kind: .requestUnknown, key: "request:\(request.id):\(recovered.revision)")
            }
        }
    }

    private func validateCommand(_ command: WorkflowCommandIntent) throws {
        _ = try loadWorkflow(command.workflowID)
        guard !command.payload.isEmpty, command.payload.count <= 524_288, command.revision < UInt64(Int64.max),
              !(command.submissionStarted && command.evidence?.submissionNeverStarted == true),
              try text("SELECT payload_hash FROM commands WHERE id=? AND workflow_id=?", [.text(command.id.uuidString), .text(command.workflowID.uuidString)]) == command.payloadHash
        else { throw WorkflowStoreError.corrupt }
    }

    private func append(workflowID: UUID, kind: WorkflowEventKind, key: String, commandID: UUID? = nil,
                        studyID: UUID? = nil, trialID: UUID? = nil, coverage: WorkflowCoverage = .unknown,
                        source: WorkflowEvidenceSource? = nil) throws {
        let previous = try scalar("SELECT COALESCE((SELECT seq FROM sqlite_sequence WHERE name='events'),0)")
        // Match the read bound before committing a record that a future open could not restore.
        guard previous >= 0, previous < 100_000 else { throw WorkflowStoreError.storageBlocked }
        let workflow = try loadWorkflow(workflowID), project = try loadProject(workflow.projectID)
        let event = WorkflowEvent(workflowID: workflowID, studyID: studyID, trialID: trialID, commandID: commandID,
            sequence: UInt64(previous + 1), timestamp: .init(utc: Date(), epoch: epoch, monotonicSeconds: ProcessInfo.processInfo.systemUptime),
            source: source ?? (project.isSynthetic ? .synthetic : .runtime), sourceEventID: key, coverage: coverage, kind: kind)
        try write("INSERT INTO events VALUES(?,?,?,?,?,?)", [.integer(previous + 1), .text(event.id.uuidString), .text(workflowID.uuidString),
            .text(event.source.rawValue), .text(key), .blob(try encode(event))])
    }

    private func validateStoredRecords() throws {
        let projects: [WorkflowProject] = try rows("SELECT payload FROM projects")
        for project in projects { try project.validate(); _ = try loadProject(project.id) }
        let workflows: [WorkflowRecord] = try rows("SELECT payload FROM workflows")
        var failureKeys = Set<String>(), failureRuns = Set<UUID>(), restartSources = Set<UUID>()
        for workflow in workflows {
            _ = try loadWorkflow(workflow.id)
            guard try text("SELECT project_id FROM workflows WHERE id=?", [.text(workflow.id.uuidString)]) == workflow.projectID.uuidString
            else { throw WorkflowStoreError.corrupt }
            if let origin = workflow.failureOrigin {
                guard try loadWorkflow(origin.sourceWorkflowID).projectID == workflow.projectID,
                      try failureKeys.insert(origin.deduplicationKey).inserted, failureRuns.insert(origin.e2eID).inserted
                else { throw WorkflowStoreError.corrupt }
            }
            if let origin = workflow.restartOrigin {
                guard restartSources.insert(origin.sourceWorkflowID).inserted,
                      try loadWorkflow(origin.sourceWorkflowID).projectID == workflow.projectID
                else { throw WorkflowStoreError.corrupt }
            }
        }
        let requests: [WorkflowRequest] = try rows("SELECT payload FROM requests")
        for request in requests {
            try request.validate(); _ = try loadWorkflow(request.workflowID)
            guard try text("SELECT workflow_id FROM requests WHERE id=?", [.text(request.id.uuidString)]) == request.workflowID.uuidString
            else { throw WorkflowStoreError.corrupt }
        }
        let studies: [WorkflowStudy] = try rows("SELECT payload FROM studies")
        for study in studies {
            guard study.metricVersion == 1, WorkflowDigest.isValid(study.protocolDigest),
                  try text("SELECT id FROM studies WHERE id=?", [.text(study.id.uuidString)]) == study.id.uuidString
            else { throw WorkflowStoreError.corrupt }
        }
        let trials: [WorkflowTrial] = try rows("SELECT payload FROM trials")
        for trial in trials {
            try trial.validate(); _ = try loadWorkflow(trial.workflowID)
            guard studies.contains(where: { $0.id == trial.studyID }),
                  try text("SELECT workflow_id FROM trials WHERE id=? AND study_id=?", [.text(trial.id.uuidString), .text(trial.studyID.uuidString)]) == trial.workflowID.uuidString
            else { throw WorkflowStoreError.corrupt }
        }
        let commands: [WorkflowCommandIntent] = try rows("SELECT payload FROM commands")
        for command in commands { try validateCommand(command) }
        let events: [WorkflowEvent] = try rows("SELECT payload FROM events ORDER BY sequence")
        for (index, event) in events.enumerated() {
            guard event.schemaVersion == 1, event.metricVersion == 1, event.sequence == UInt64(index + 1),
                  event.timestamp.utc.timeIntervalSince1970.isFinite, event.timestamp.monotonicSeconds.isFinite,
                  event.timestamp.monotonicSeconds >= 0,
                  try text("SELECT source_event_id FROM events WHERE id=? AND workflow_id=? AND sequence=? AND source=?",
                           [.text(event.id.uuidString), .text(event.workflowID.uuidString), .integer(Int64(event.sequence)), .text(event.source.rawValue)]) == event.sourceEventID
            else { throw WorkflowStoreError.corrupt }
        }
        guard try scalar("SELECT COALESCE((SELECT seq FROM sqlite_sequence WHERE name='events'),0)") == events.count else { throw WorkflowStoreError.corrupt }
        let statement = try prepare("PRAGMA foreign_key_check"); defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_DONE else { throw WorkflowStoreError.corrupt }
        _ = try humanMeasurements()
        _ = try retrospectives()
        _ = try retrospectiveCalls()
        _ = try archives()
        _ = try improvementEntries()
        _ = try measurementStudies()
    }

    private func access<T>(_ body: () throws -> T) throws -> T {
        mutex.lock(); defer { mutex.unlock() }
        guard !closed, !blocked else { throw WorkflowStoreError.storageBlocked }
        do { try protectFiles(); return try body() }
        catch {
            if let failure = error as? WorkflowStoreError, [.storageBlocked, .corrupt, .unsupportedVersion].contains(failure) { blocked = true }
            else if !(error is WorkflowError) && !(error is WorkflowStoreError) { blocked = true; throw WorkflowStoreError.storageBlocked }
            throw error
        }
    }
    private func transaction<T>(_ body: () throws -> T) throws -> T {
        try sql("BEGIN IMMEDIATE")
        var committed = false
        do {
            let value = try body()
            try protectFiles(); try fault(.beforeCommit); try sql("COMMIT"); committed = true
            try fault(.afterCommit)
            return value
        } catch {
            if !committed, sqlite3_get_autocommit(database) == 0 {
                if sqlite3_exec(database, "ROLLBACK", nil, nil, nil) != SQLITE_OK { blocked = true }
            }
            // The caller cannot infer which durable checkpoint was reached after an I/O error.
            blocked = true
            throw error
        }
    }
    private func capture(_ url: URL, directory: Bool) throws -> FileIdentity {
        var info = stat()
        guard url.path == RuntimePath.canonical(url), lstat(url.path, &info) == 0, info.st_uid == getuid(),
              info.st_mode & S_IFMT == (directory ? S_IFDIR : S_IFREG), info.st_mode & 0o077 == 0,
              directory || info.st_nlink == 1 else { throw WorkflowStoreError.storageBlocked }
        return .init(device: info.st_dev, inode: info.st_ino, directory: directory)
    }
    private func track(_ url: URL, directory: Bool) throws { identities[url.path] = try capture(url, directory: directory) }
    private func validateIdentities() throws {
        for (path, identity) in identities {
            guard try capture(URL(fileURLWithPath: path, isDirectory: identity.directory), directory: identity.directory) == identity
            else { throw WorkflowStoreError.storageBlocked }
        }
    }
    private func protectFiles() throws {
        try validateIdentities()
        for name in ["", "artifacts", "owner.json", "workflow.sqlite", "workflow.sqlite-wal", "workflow.sqlite-shm"] {
            let isDirectory = name.isEmpty || name == "artifacts"
            var url = name.isEmpty ? directory : directory.appendingPathComponent(name, isDirectory: isDirectory)
            if try !RuntimeStoragePolicy.exists(url) { continue }
            _ = try capture(url, directory: isDirectory)
            url.removeCachedResourceValue(forKey: .isExcludedFromBackupKey)
            if try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup != true {
                var values = URLResourceValues(); values.isExcludedFromBackup = true
                try url.setResourceValues(values)
                url.removeCachedResourceValue(forKey: .isExcludedFromBackupKey)
                guard try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true else { throw WorkflowStoreError.storageBlocked }
            }
        }
    }
    private func sql(_ sql: String) throws {
        try validateIdentities()
        guard database != nil, sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else { throw WorkflowStoreError.storageBlocked }
    }
    private func prepare(_ sql: String) throws -> OpaquePointer {
        try validateIdentities()
        var statement: OpaquePointer?
        guard database != nil, sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            sqlite3_finalize(statement); throw WorkflowStoreError.storageBlocked
        }
        return statement
    }
    private func bind(_ values: [Value], _ statement: OpaquePointer) throws {
        for (index, value) in values.enumerated() {
            let code: Int32, position = Int32(index + 1)
            switch value {
            case .text(let text): code = text.withCString { sqlite3_bind_text(statement, position, $0, Int32(text.utf8.count), workflowTransient) }
            case .blob(let data): code = data.withUnsafeBytes { sqlite3_bind_blob(statement, position, $0.baseAddress, Int32(data.count), workflowTransient) }
            case .integer(let integer): code = sqlite3_bind_int64(statement, position, integer)
            }
            guard code == SQLITE_OK else { throw WorkflowStoreError.storageBlocked }
        }
    }
    private func write(_ sql: String, _ values: [Value]) throws {
        let statement = try prepare(sql); defer { sqlite3_finalize(statement) }; try bind(values, statement)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw WorkflowStoreError.storageBlocked }
    }
    private func scalar(_ sql: String) throws -> Int64 {
        let statement = try prepare(sql); defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { throw WorkflowStoreError.storageBlocked }
        return sqlite3_column_int64(statement, 0)
    }
    private func text(_ sql: String, _ values: [Value] = []) throws -> String {
        let statement = try prepare(sql); defer { sqlite3_finalize(statement) }
        try bind(values, statement)
        guard sqlite3_step(statement) == SQLITE_ROW, let text = sqlite3_column_text(statement, 0) else { throw WorkflowStoreError.storageBlocked }
        return String(cString: text)
    }
    private func rows<T: Decodable>(_ sql: String, _ values: [Value] = []) throws -> [T] {
        let statement = try prepare(sql); defer { sqlite3_finalize(statement) }; try bind(values, statement)
        var result: [T] = []
        while true {
            let code = sqlite3_step(statement)
            if code == SQLITE_DONE { return result }
            guard code == SQLITE_ROW, result.count < 100_000 else { throw WorkflowStoreError.storageBlocked }
            let count = Int(sqlite3_column_bytes(statement, 0))
            guard count > 0, count <= 1_048_576, let bytes = sqlite3_column_blob(statement, 0) else { throw WorkflowStoreError.corrupt }
            do { result.append(try JSONDecoder().decode(T.self, from: Data(bytes: bytes, count: count))) }
            catch { throw WorkflowStoreError.corrupt }
        }
    }
    private func one<T: Decodable>(_ sql: String, _ values: [Value] = []) throws -> T {
        let records: [T] = try rows(sql, values)
        guard records.count == 1, let record = records.first else { throw WorkflowStoreError.missing }
        return record
    }
    private func encode<T: Encodable>(_ value: T) throws -> Data {
        let data = try WorkflowDigest.encode(value)
        guard data.count <= 1_048_576 else { throw WorkflowError.invalidValue }
        return data
    }
}
