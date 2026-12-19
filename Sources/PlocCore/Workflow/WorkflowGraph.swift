import Foundation

/// P2 evidence references. P3 must bind these references to immutable, retained Git/document artifacts.
public struct WorkflowArtifactReference: Codable, Equatable, Sendable {
    public let id: UUID
    public let attemptID: UUID
    public let digest: String
    public let parentArtifactIDs: [UUID]
    public let source: WorkflowEvidenceSource
    public init(id: UUID = UUID(), attemptID: UUID, digest: String, parentArtifactIDs: [UUID], source: WorkflowEvidenceSource) {
        self.id = id; self.attemptID = attemptID; self.digest = digest
        self.parentArtifactIDs = parentArtifactIDs; self.source = source
    }
}

public struct WorkflowStepResult: Codable, Equatable, Sendable {
    public let attemptID: UUID
    public let artifact: WorkflowArtifactReference?
    public let validations: [WorkflowValidationEvidence]
    /// Human approval of a plan is structural evidence, never an executed code check.
    public var planReview: WorkflowPlanReviewEvidence?
    public init(attemptID: UUID, artifact: WorkflowArtifactReference?, validations: [WorkflowValidationEvidence],
                planReview: WorkflowPlanReviewEvidence? = nil) {
        self.attemptID = attemptID; self.artifact = artifact; self.validations = validations; self.planReview = planReview
    }
    public func satisfies(_ step: WorkflowStep, reservation: WorkflowReservation) -> Bool {
        guard let artifact, artifact.attemptID == attemptID, reservation.attemptID == attemptID,
              WorkflowDigest.isValid(artifact.digest), artifact.parentArtifactIDs == reservation.inputArtifactIDs
        else { return false }
        if let planReview {
            return step.role == .review && validations.isEmpty && artifact.source == .synthetic &&
                planReview.artifactDigest == artifact.digest && planReview.binding.candidateOID == nil &&
                planReview.binding.targetExpectedOID == nil && WorkflowDigest.isValid(planReview.reviewDigest) &&
                (try? planReview.binding.validate()) != nil
        }
        guard Set(validations.map(\.validationID)) == Set(step.validationIDs), validations.count == step.validationIDs.count else { return false }
        return validations.allSatisfy {
            $0.attemptID == attemptID && $0.targetDigest == artifact.digest && $0.source == artifact.source && $0.passed
        }
    }
}

public struct WorkflowPlanReviewEvidence: Codable, Equatable, Sendable {
    public let binding: WorkflowReviewBinding
    public let reviewDigest: String
    public let artifactDigest: String
    public init(binding: WorkflowReviewBinding, reviewDigest: String, artifactDigest: String) {
        self.binding = binding; self.reviewDigest = reviewDigest; self.artifactDigest = artifactDigest
    }
}

public struct WorkflowReservation: Codable, Equatable, Sendable {
    public let attemptID: UUID
    public let inputArtifactIDs: [UUID]
    public let scheduledAt: Date
    public let deadline: Date
    public let ordinal: UInt64
    public var refinement: WorkflowArtifactRefinement?
    public init(attemptID: UUID, inputArtifactIDs: [UUID], scheduledAt: Date, deadline: Date, ordinal: UInt64,
                refinement: WorkflowArtifactRefinement? = nil) {
        self.attemptID = attemptID; self.inputArtifactIDs = inputArtifactIDs
        self.scheduledAt = scheduledAt; self.deadline = deadline; self.ordinal = ordinal; self.refinement = refinement
    }
    public var dependencyArtifactIDs: [UUID] { refinement?.dependencyArtifactIDs ?? inputArtifactIDs }
}

/// Explicit selection of an immutable predecessor, separate from retrying the original input.
public struct WorkflowArtifactRefinement: Codable, Equatable, Sendable {
    public let artifact: WorkflowArtifactReference
    public let dependencyArtifactIDs: [UUID]
    public let reviewAttemptID: UUID
    public let reviewDigest: String
    public let instruction: String
    public init(artifact: WorkflowArtifactReference, dependencyArtifactIDs: [UUID], reviewAttemptID: UUID,
                reviewDigest: String, instruction: String) {
        self.artifact = artifact; self.dependencyArtifactIDs = dependencyArtifactIDs
        self.reviewAttemptID = reviewAttemptID; self.reviewDigest = reviewDigest; self.instruction = instruction
    }
}

public enum WorkflowRunControl: String, Codable, Sendable { case running, paused, stopping, stopped, deadlineExceeded }

public struct WorkflowExecutionState: Codable, Equatable, Sendable {
    public let planID: UUID
    public let startedAt: Date
    public let deadline: Date
    public var control: WorkflowRunControl = .running
    public var reservations: [WorkflowReservation] = []
    public var results: [WorkflowStepResult] = []
    public var invalidatedAttemptIDs: Set<UUID> = []
    public var retryAuthorizedAttemptIDs: Set<UUID> = []
    public var timedOutAttemptIDs: Set<UUID> = []
    public var refinements: [WorkflowArtifactRefinement]?
    // Sets have no stable iteration order. Keep the exact legacy array order after decoding;
    // otherwise source/receipt hashes could change merely by reopening the same state.
    private var preservedSetOrder: [String: [UUID]] = [:]
    private enum CodingKeys: String, CodingKey {
        case planID, startedAt, deadline, control, reservations, results
        case invalidatedAttemptIDs, retryAuthorizedAttemptIDs, timedOutAttemptIDs, refinements
    }
    public init(planID: UUID, startedAt: Date, policy: WorkflowPolicy) {
        self.planID = planID; self.startedAt = startedAt
        deadline = startedAt.addingTimeInterval(TimeInterval(policy.workflowTimeoutSeconds))
    }
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        planID = try values.decode(UUID.self, forKey: .planID)
        startedAt = try values.decode(Date.self, forKey: .startedAt)
        deadline = try values.decode(Date.self, forKey: .deadline)
        control = try values.decode(WorkflowRunControl.self, forKey: .control)
        reservations = try values.decode([WorkflowReservation].self, forKey: .reservations)
        results = try values.decode([WorkflowStepResult].self, forKey: .results)
        refinements = try values.decodeIfPresent([WorkflowArtifactRefinement].self, forKey: .refinements)
        for key in [CodingKeys.invalidatedAttemptIDs, .retryAuthorizedAttemptIDs, .timedOutAttemptIDs] {
            let ids = try values.decode([UUID].self, forKey: key)
            guard Set(ids).count == ids.count else {
                throw DecodingError.dataCorruptedError(forKey: key, in: values, debugDescription: "Duplicate attempt identity")
            }
            preservedSetOrder[key.rawValue] = ids
        }
        invalidatedAttemptIDs = Set(preservedSetOrder[CodingKeys.invalidatedAttemptIDs.rawValue]!)
        retryAuthorizedAttemptIDs = Set(preservedSetOrder[CodingKeys.retryAuthorizedAttemptIDs.rawValue]!)
        timedOutAttemptIDs = Set(preservedSetOrder[CodingKeys.timedOutAttemptIDs.rawValue]!)
    }
    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(planID, forKey: .planID); try values.encode(startedAt, forKey: .startedAt)
        try values.encode(deadline, forKey: .deadline); try values.encode(control, forKey: .control)
        try values.encode(reservations, forKey: .reservations); try values.encode(results, forKey: .results)
        try values.encodeIfPresent(refinements, forKey: .refinements)
        for (key, ids) in [(CodingKeys.invalidatedAttemptIDs, invalidatedAttemptIDs),
                           (.retryAuthorizedAttemptIDs, retryAuthorizedAttemptIDs), (.timedOutAttemptIDs, timedOutAttemptIDs)] {
            let original = preservedSetOrder[key.rawValue]
            let ordered = original.flatMap { Set($0) == ids ? $0 : nil } ?? ids.sorted { $0.uuidString < $1.uuidString }
            try values.encode(ordered, forKey: key)
        }
    }
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.planID == rhs.planID && lhs.startedAt == rhs.startedAt && lhs.deadline == rhs.deadline && lhs.control == rhs.control &&
            lhs.reservations == rhs.reservations && lhs.results == rhs.results && lhs.refinements == rhs.refinements &&
            lhs.invalidatedAttemptIDs == rhs.invalidatedAttemptIDs && lhs.retryAuthorizedAttemptIDs == rhs.retryAuthorizedAttemptIDs &&
            lhs.timedOutAttemptIDs == rhs.timedOutAttemptIDs
    }
    public func validate(in record: WorkflowRecord) throws {
        guard record.acceptedPlanID == planID, record.plans.contains(where: { $0.id == planID }),
              startedAt.timeIntervalSince1970.isFinite, deadline.timeIntervalSince1970.isFinite,
              deadline == startedAt.addingTimeInterval(TimeInterval(record.policy.workflowTimeoutSeconds)),
              Set(reservations.map(\.attemptID)).count == reservations.count,
              Set(reservations.map(\.ordinal)).count == reservations.count,
              Set(results.map(\.attemptID)).count == results.count,
              Set(results.compactMap { $0.artifact?.id }).count == results.compactMap(\.artifact).count
        else { throw WorkflowError.invalidValue }
        let ids = Set(record.attempts.map(\.id))
        guard Set(reservations.map(\.attemptID)) == ids, invalidatedAttemptIDs.isSubset(of: ids),
              retryAuthorizedAttemptIDs.isSubset(of: ids), timedOutAttemptIDs.isSubset(of: ids)
        else { throw WorkflowError.invalidReference }
        let selections = refinements ?? []
        guard Set(selections.map { $0.artifact.attemptID }).count == selections.count else { throw WorkflowError.invalidReference }
        for selection in selections {
            guard WorkflowDigest.isValid(selection.reviewDigest), !selection.instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  selection.instruction.utf8.count <= 4096, !selection.instruction.contains("\0"),
                  let source = record.attempts.first(where: { $0.id == selection.artifact.attemptID }),
                  source.role == .implementation, source.outcome == .succeeded,
                  results.contains(where: { $0.artifact == selection.artifact }),
                  let original = reservations.first(where: { $0.attemptID == source.id }),
                  selection.dependencyArtifactIDs == original.dependencyArtifactIDs,
                  record.attempts.contains(where: { $0.id == selection.reviewAttemptID && $0.role == .review }),
                  retryAuthorizedAttemptIDs.contains(source.id), invalidatedAttemptIDs.contains(selection.reviewAttemptID)
            else { throw WorkflowError.invalidReference }
        }
        for reservation in reservations {
            guard let attempt = record.attempts.first(where: { $0.id == reservation.attemptID }),
                  attempt.planID == planID, attempt.provider == (attempt.role == .review ? .claude : .codex),
                  reservation.scheduledAt >= startedAt, reservation.scheduledAt < deadline,
                  reservation.deadline > reservation.scheduledAt, reservation.deadline <= deadline,
                  reservation.deadline <= reservation.scheduledAt.addingTimeInterval(TimeInterval(record.policy.timeoutSeconds(for: attempt.role))),
                  reservation.ordinal > 0, Set(reservation.inputArtifactIDs).count == reservation.inputArtifactIDs.count
            else { throw WorkflowError.invalidValue }
            guard let step = record.plans.first(where: { $0.id == planID })?.steps.first(where: { $0.id == attempt.stepID })
            else { throw WorkflowError.invalidReference }
            var parentSteps: Set<UUID> = []
            if let refinement = reservation.refinement {
                guard selections.contains(refinement), attempt.role == .implementation,
                      reservation.inputArtifactIDs == [refinement.artifact.id],
                      let source = record.attempts.first(where: { $0.id == refinement.artifact.attemptID }), source.stepID == step.id,
                      let original = reservations.first(where: { $0.attemptID == source.id }), original.ordinal < reservation.ordinal
                else { throw WorkflowError.invalidReference }
            }
            for artifactID in reservation.dependencyArtifactIDs {
                guard let parent = results.first(where: { $0.artifact?.id == artifactID }),
                      let parentAttempt = record.attempts.first(where: { $0.id == parent.attemptID }), parentAttempt.outcome == .succeeded,
                      let parentReservation = reservations.first(where: { $0.attemptID == parent.attemptID }),
                      parentReservation.ordinal < reservation.ordinal else { throw WorkflowError.invalidReference }
                parentSteps.insert(parentAttempt.stepID)
            }
            guard parentSteps == Set(step.dependencies), reservation.dependencyArtifactIDs.count == step.dependencies.count
            else { throw WorkflowError.invalidReference }
        }
        for result in results {
            guard let attempt = record.attempts.first(where: { $0.id == result.attemptID }),
                  [.succeeded, .failed, .cancelled].contains(attempt.outcome),
                  let reservation = reservations.first(where: { $0.attemptID == attempt.id }),
                  let step = record.plans.first(where: { $0.id == planID })?.steps.first(where: { $0.id == attempt.stepID })
            else { throw WorkflowError.invalidReference }
            if let review = result.planReview {
                guard review.binding.planHash == record.plans.first(where: { $0.id == planID })?.digest,
                      attempt.role == .review, reservation.refinement == nil else { throw WorkflowError.invalidValue }
            }
            if attempt.outcome == .succeeded && !result.satisfies(step, reservation: reservation) { throw WorkflowError.invalidValue }
        }
        for attempt in record.attempts where attempt.outcome == .succeeded {
            guard results.contains(where: { $0.attemptID == attempt.id }) else { throw WorkflowError.invalidReference }
        }
    }
}

public struct WorkflowGraph: Sendable {
    public let plan: WorkflowPlanVersion
    public let orderedSteps: [WorkflowStep]
    public init(plan: WorkflowPlanVersion) throws {
        try plan.validate(); self.plan = plan; orderedSteps = try Self.order(plan.steps)
    }
    static func order(_ steps: [WorkflowStep]) throws -> [WorkflowStep] {
        var remaining = steps, ordered: [WorkflowStep] = [], visited: Set<UUID> = []
        while !remaining.isEmpty {
            guard let next = remaining.filter({ Set($0.dependencies).isSubset(of: visited) })
                .min(by: { $0.id.uuidString < $1.id.uuidString }) else { throw WorkflowError.invalidReference }
            ordered.append(next); visited.insert(next.id); remaining.removeAll { $0.id == next.id }
        }
        return ordered
    }
    public func descendants(of stepID: UUID) -> Set<UUID> {
        var descendants: Set<UUID> = [stepID]
        for step in orderedSteps where !Set(step.dependencies).isDisjoint(with: descendants) { descendants.insert(step.id) }
        descendants.remove(stepID); return descendants
    }
    public func latestAttempt(for stepID: UUID, in record: WorkflowRecord) -> WorkflowAttempt? {
        record.attempts.last { $0.planID == plan.id && $0.stepID == stepID }
    }
    /// Topological evaluation also invalidates descendants when an input is no longer the current artifact.
    public func satisfiedArtifacts(in record: WorkflowRecord) -> [UUID: WorkflowArtifactReference] {
        guard let execution = record.execution, execution.planID == plan.id else { return [:] }
        var artifacts: [UUID: WorkflowArtifactReference] = [:]
        for step in orderedSteps {
            guard let attempt = latestAttempt(for: step.id, in: record), attempt.outcome == .succeeded,
                  !execution.invalidatedAttemptIDs.contains(attempt.id), !execution.retryAuthorizedAttemptIDs.contains(attempt.id),
                  let reservation = execution.reservations.first(where: { $0.attemptID == attempt.id }),
                  let result = execution.results.first(where: { $0.attemptID == attempt.id }),
                  result.satisfies(step, reservation: reservation),
                  result.planReview.map({ $0.binding.planHash == plan.digest }) != false else { continue }
            let inputs = step.dependencies.compactMap { artifacts[$0]?.id }.sorted { $0.uuidString < $1.uuidString }
            if inputs.count == step.dependencies.count && inputs == reservation.dependencyArtifactIDs { artifacts[step.id] = result.artifact }
        }
        return artifacts
    }
    public func readySteps(in record: WorkflowRecord, commands: [WorkflowCommandIntent]) -> [WorkflowStep] {
        guard let execution = record.execution, execution.planID == plan.id, execution.control == .running,
              record.state == .running else { return [] }
        let artifacts = satisfiedArtifacts(in: record)
        return orderedSteps.filter { step in
            guard step.dependencies.allSatisfy({ artifacts[$0] != nil }) else { return false }
            let attempts = record.attempts.filter { $0.planID == plan.id && $0.stepID == step.id }
            guard attempts.count < 1 + record.policy.maxRetries else { return false }
            // Every unresolved historical attempt keeps its slot, even after a late or out-of-order result.
            guard attempts.allSatisfy({ attempt in commands.first { $0.id == attempt.commandID }?.holdsProviderSlot == false }) else { return false }
            guard let latest = attempts.last else { return true }
            if execution.retryAuthorizedAttemptIDs.contains(latest.id) { return true }
            // A rejected candidate needs a selected correction or an explicit retry.
            // Repeating the same review automatically would consume the bounded attempts.
            return step.role != .review && latest.outcome == .failed && !execution.invalidatedAttemptIDs.contains(latest.id)
        }
    }
}
