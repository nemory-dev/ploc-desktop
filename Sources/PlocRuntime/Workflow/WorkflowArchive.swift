import Foundation
import PlocCore

/// A separate lifecycle receipt. Implementation state, results and manifests remain immutable.
public struct WorkflowArchivePreview: Codable, Equatable, Sendable {
    public let workflow: WorkflowRecord
    public let recordID: UUID
    public let recordDigest: String
    public let callID: UUID
    public let callDigest: String
    public let sourceDigest: String
    public let terminationDigest: String
    public let merge: WorkflowMergeIntent
    public let mergeJournalDigest: String
    public let e2e: WorkflowE2ESnapshot

    func validate(record: WorkflowRetrospectiveRecord, call: WorkflowRetrospectiveCall) throws {
        try record.validate(); try call.validate(record: record)
        guard workflow.id == record.capture.workflowID, workflow.projectID == record.projectID,
              workflow.revision == record.capture.expectedRevision, workflow.planning?.activeCallID == nil,
              record.id == recordID, try record.digest == recordDigest,
              call.id == callID, call.request.recordID == recordID, call.resolution?.outcome == .completed,
              call.resolution?.draft != nil, try WorkflowDigest.hash(WorkflowDigest.encode(call)) == callDigest,
              [sourceDigest, terminationDigest, mergeJournalDigest].allSatisfy(WorkflowDigest.isValid),
              merge.dispatch.workflowID == workflow.id, merge.dispatch.projectID == workflow.projectID,
              WorkflowDeliveryProgress(merge: .init(intent: merge, state: .applied, journalDigest: mergeJournalDigest, message: ""), e2e: e2e).state == .completed
        else { throw WorkflowError.invalidTransition }
        func match<T: Encodable>(_ id: String, _ value: T) throws {
            guard let item = record.evidence.first(where: { $0.id == id }),
                  item.body == String(decoding: try WorkflowDigest.encode(value), as: UTF8.self)
            else { throw WorkflowError.conflict }
        }
        try match("workflow:\(workflow.id)", workflow)
        try match("e2e:\(merge.id)", e2e)
        guard let item = record.evidence.first(where: { $0.id == "merge:\(merge.id)" }) else { throw WorkflowError.invalidReference }
        let saved = try JSONDecoder().decode(MergeEvidence.self, from: Data(item.body.utf8))
        guard saved.intent == merge, saved.state == .applied, saved.journalDigest == mergeJournalDigest else { throw WorkflowError.conflict }
    }
}

public struct WorkflowArchiveRecord: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let preview: WorkflowArchivePreview
    public let archivedAt: Date
    public var workflowID: UUID { preview.workflow.id }
    public var digest: String { get throws { try WorkflowDigest.hash(WorkflowDigest.encode(self)) } }
    init(id: UUID, preview: WorkflowArchivePreview, archivedAt: Date = Date()) {
        self.id = id; self.preview = preview; self.archivedAt = archivedAt
    }
}

enum WorkflowArchiveEvidence {
    static func mergeHistory(_ current: WorkflowMergeIntent, store: WorkflowStore) throws -> String {
        var intent = current, seen = Set<UUID>(), digests: [String] = []
        while true {
            guard seen.insert(intent.id).inserted else { throw WorkflowError.invalidReference }
            if intent.id == current.id { try intent.validate(store: store) }
            else {
                guard intent.dispatch == current.dispatch, intent.candidate == current.candidate,
                      intent.target == current.target, intent.decision == current.decision,
                      try WorkflowMergeCancellation.read(intent, store: store) != nil else { throw WorkflowError.invalidReference }
            }
            let journal = try WorkflowMergeJournal.read(intent, store: store)
            guard try journal.commands.allSatisfy({ try $0.stopped || $0.terminationReleased(intent, store: store) }) else { throw WorkflowArtifactError.incomplete }
            digests.append(try journal.digest)
            if let id = intent.supersedesIntentID {
                let previous = try RuntimeStoragePolicy.read(WorkflowMergeIntent.self,
                    at: store.directory.appendingPathComponent("artifacts/merge-intent-history-\(id).json"))
                guard previous.id == id, previous.dispatch == current.dispatch,
                      try WorkflowMergeCancellation.read(previous, store: store) != nil else { throw WorkflowError.invalidReference }
                intent = previous
            } else { break }
        }
        return try WorkflowDigest.hash(WorkflowDigest.encode(digests))
    }
    static func read(source: WorkflowRetrospectiveSource, bridge: WorkflowArtifactBridge,
                     runtime: WorkflowRuntimeBinding) async throws -> String {
        let workflow = source.workflow
        guard source.commands.count == workflow.attempts.count,
              source.commands.allSatisfy({ !$0.holdsProviderSlot }) else { throw WorkflowArtifactError.incomplete }
        var digests: [String] = []
        for command in source.commands {
            let dispatch = try JSONDecoder().decode(WorkflowDispatch.self, from: command.payload)
            guard dispatch.workflowID == workflow.id, dispatch.projectID == workflow.projectID,
                  workflow.attempts.contains(where: { $0.id == dispatch.attempt.id && $0.commandID == command.id }),
                  workflow.execution?.reservations.contains(dispatch.reservation) == true else { throw WorkflowError.invalidReference }
            if command.submissionStarted {
                let observed = try await runtime.observe(dispatch)
                guard !observed.holdsProviderSlot else { throw WorkflowArtifactError.incomplete }
                digests.append(try WorkflowDigest.hash(WorkflowDigest.encode(observed)))
            } else { try await runtime.validateNeverSubmitted(dispatch) }
            let id = dispatch.attempt.id, directory = bridge.store.directory.appendingPathComponent("artifacts")
            func saved<T: Codable>(_ type: T.Type, _ name: String) throws -> T? {
                let file = directory.appendingPathComponent("\(name)-\(id).json")
                guard try RuntimeStoragePolicy.exists(file) else { return nil }
                let value = try RuntimeStoragePolicy.read(type, at: file)
                digests.append(name + ":" + (try WorkflowDigest.hash(WorkflowDigest.encode(value))))
                return value
            }
            if let selection = try saved(WorkflowFinalizationRecord.self, "finalization-selection") {
                guard selection.dispatch == dispatch else { throw WorkflowError.conflict }
                for run in selection.validations {
                    let observed = try await bridge.runner.recovery(id: run.id, artifact: selection.artifact, validationID: run.validationID)
                    if !observed.resolved, try await bridge.runner.terminationRelease(id: run.id) == nil { throw WorkflowValidationError.incomplete }
                    digests.append(try WorkflowDigest.hash(WorkflowDigest.encode(observed)))
                }
            }
            if let completion = try saved(WorkflowArtifactCompletionRecord.self, "completion") {
                guard completion.dispatch == dispatch else { throw WorkflowError.conflict }
                for run in completion.validationRuns {
                    guard let result = try await bridge.runner.result(id: run.id),
                          try WorkflowDigest.hash(WorkflowDigest.encode(result)) == run.digest else { throw WorkflowValidationError.incomplete }
                }
            }
            if let selection = try saved(WorkflowCandidateValidationSelection.self, "candidate-selection") {
                guard selection.dispatch == dispatch else { throw WorkflowError.conflict }
                for run in selection.validations {
                    let observed = try await bridge.runner.recovery(id: run.id, candidate: selection.target, validationID: run.validationID)
                    if !observed.resolved, try await bridge.runner.candidateTerminationRelease(id: run.id) == nil { throw WorkflowValidationError.incomplete }
                    digests.append(try WorkflowDigest.hash(WorkflowDigest.encode(observed)))
                }
            }
        }
        // Includes retired validations and every E2E execution, including replaced runs.
        digests.append(try await bridge.runner.archiveEvidenceDigest())
        return try WorkflowDigest.hash(WorkflowDigest.encode(digests))
    }
}
