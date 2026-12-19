import Foundation
import PlocCore
import PlocRuntimeProtocol

/// A consistent local source population. Runtime observations have their own sample time.
struct WorkflowRetrospectiveSource: Codable, Equatable, Sendable {
    let project: WorkflowProject
    let workflow: WorkflowRecord
    let commands: [WorkflowCommandIntent]
    let requests: [WorkflowRequest]
    let events: [WorkflowEvent]
    let humanRevision: Int
    let humanEntries: [WorkflowHumanEntry]
    var digest: String { get throws { try WorkflowDigest.hash(WorkflowDigest.encode(self)) } }
}

struct WorkflowRetrospectiveStoredRecord: Codable, Equatable, Sendable {
    let source: WorkflowRetrospectiveSource
    let record: WorkflowRetrospectiveRecord
    func validate() throws {
        try record.validate(); try source.project.validate(); try source.workflow.validate(project: source.project)
        guard source.project.isSynthetic, record.projectID == source.project.id,
              record.capture.workflowID == source.workflow.id, record.capture.expectedRevision == source.workflow.revision,
              record.goal == source.workflow.goal, record.workflowState == source.workflow.state,
              record.sourceDigest == (try source.digest),
              source.commands.allSatisfy({ $0.workflowID == source.workflow.id }),
              source.events.allSatisfy({ $0.workflowID == source.workflow.id && $0.kind != .retrospectiveCaptured }),
              source.requests.allSatisfy({ $0.workflowID == source.workflow.id }),
              source.humanEntries.allSatisfy({ $0.command.workflowID == source.workflow.id })
        else { throw WorkflowError.invalidReference }
    }
}

struct WorkflowRetrospectiveService {
    static func collect(_ capture: WorkflowRetrospectiveCapture, source: WorkflowRetrospectiveSource,
                        detail: WorkflowWorkspaceDetail, contexts: [UUID: WorkflowContextManifest] = [:],
                        contextIssues: [WorkflowRetrospectiveIssue] = []) throws -> WorkflowRetrospectiveRecord {
        guard source.project.isSynthetic else { throw WorkflowAdapterError.actualGateClosed }
        let workflow = source.workflow
        guard capture.workflowID == workflow.id, capture.expectedRevision == workflow.revision, detail.workflow == workflow
        else { throw WorkflowError.conflict }
        var evidence: [WorkflowRetrospectiveEvidence] = [], issues = detail.issues.map {
            WorkflowRetrospectiveIssue(sourceID: $0.attemptID?.uuidString ?? $0.workflowID.uuidString, message: "\($0.operation): \($0.message)")
        }
        issues += contextIssues
        func add<T: Encodable>(_ id: String, _ kind: WorkflowRetrospectiveEvidenceKind, _ title: String,
                               _ value: T, sources: [String]? = nil) throws {
            evidence.append(try .init(id: id, kind: kind, sourceIDs: sources ?? [id], title: title, value: value))
        }
        try add("workflow:\(workflow.id)", .result, "수집 당시 작업·계획·결과 · \(workflow.state.rawValue)", workflow)
        try add("project:\(source.project.id)", .context, "프로젝트 설정", source.project)
        for result in workflow.execution?.results ?? [] {
            try add("result:\(result.attemptID)", .result, "단계 결과·산출물 참조", result)
            for validation in result.validations {
                try add("validation:\(result.attemptID):\(validation.validationID)", .validation,
                    "검증 \(validation.validationID) · \(validation.passed ? "통과" : "실패")", validation,
                    sources: ["attempt:\(result.attemptID)", "artifact:\(validation.targetDigest)"])
            }
        }
        for command in source.commands {
            try add("command:\(command.id)", .execution, "실행·종료 관측", command)
        }
        guard Set(contexts.keys).isSubset(of: Set(workflow.attempts.map(\.id))) else { throw WorkflowError.invalidReference }
        for attempt in workflow.attempts {
            if let manifest = contexts[attempt.id] {
                guard manifest.workflowID == workflow.id, manifest.projectID == workflow.projectID,
                      manifest.attemptID == attempt.id, manifest.role == attempt.role,
                      manifest.planDigest == workflow.plans.first(where: { $0.id == attempt.planID })?.digest
                else { throw WorkflowError.invalidReference }
                try add("context:\(attempt.id)", .context, "원래 전달한 지침·근거 manifest", manifest)
            }
        }
        for event in source.events {
            try add("event:\(event.id)", .history, "\(event.sequence) · \(event.kind.rawValue)", event)
        }
        for request in source.requests {
            try add("request:\(request.id)", .intervention, "사람 확인 요청 · \(request.state.rawValue)", request)
        }
        for request in detail.requests {
            guard request.dispatch.workflowID == workflow.id, request.projection.workflowID == workflow.id
            else { throw WorkflowError.invalidReference }
            try add("request-receipt:\(request.id)", .intervention, "제공자 요청의 원래 접수 참조", RequestEvidence(request))
        }
        for entry in source.humanEntries {
            try add("human:\(entry.command.id)", .intervention, "사람 시간·설문·보정 원기록", entry)
        }
        for call in workflow.planning?.calls ?? [] {
            try add("planning-context:\(call.id)", .context, "계획·검토 호출의 고정 입력 manifest", try call.context().manifest)
        }
        if let recovery = detail.planningRecovery {
            try add("planning-recovery:\(recovery.callID)", .execution, "계획 호출 복구 관측", recovery)
        }
        for recovery in detail.recoveries {
            switch recovery {
            case .code(let snapshot, let abandonment, let released):
                try add("recovery:\(snapshot.attemptID)", .validation, "코드 검증 종료 관측", snapshot)
                if let abandonment { try add("abandonment:\(snapshot.attemptID)", .intervention, "검증 포기·사람 종료 확인", abandonment) }
                try add("releases:\(snapshot.attemptID)", .intervention, "해제된 검증 ID", released.sorted { $0.uuidString < $1.uuidString })
            case .candidate(let snapshot, let abandonment, let released):
                try add("recovery:\(snapshot.attemptID)", .validation, "후보 검증 종료 관측", snapshot)
                if let abandonment { try add("abandonment:\(snapshot.attemptID)", .intervention, "후보 검증 포기·사람 종료 확인", abandonment) }
                try add("releases:\(snapshot.attemptID)", .intervention, "해제된 검증 ID", released.sorted { $0.uuidString < $1.uuidString })
            }
        }
        for review in detail.reviews {
            guard review.dispatch.workflowID == workflow.id else { throw WorkflowError.invalidReference }
            if let recovery = review.recovery {
                try add("review-decision:\(recovery.decision.id)", .intervention, "변경 검토의 사람 결정 원기록", recovery.decision)
                try add("review-observation:\(recovery.decision.id)", .execution, "결정의 저장·반영 관측",
                    ["recorded": recovery.recorded, "applied": recovery.applied])
            }
            if let request = review.request {
                try add("review:\(review.dispatch.attempt.id)", .validation, "변경 검토 결과", request.review.result)
            }
        }
        if let delivery = detail.delivery {
            try add("delivery:\(workflow.id)", .result, "반영·E2E 판정 · \(delivery.state)", String(describing: delivery.state))
            if let merge = delivery.merge {
                try add("merge:\(merge.intent.id)", .intervention, "반영 승인·대조 근거", MergeEvidence(merge))
            }
            if let e2e = delivery.e2e {
                try add("e2e:\(e2e.mergeID)", .validation, "E2E · \(e2e.state.rawValue)", e2e)
            }
            if let id = delivery.followUpID { try add("follow-up:\(id)", .intervention, "실패 후속 초안", id) }
        } else { issues.append(.init(sourceID: "delivery", message: "반영·E2E 판정을 조회하지 못했습니다.")) }
        if let usage = detail.usage {
            guard usage.workflowID == workflow.id, usage.projectID == workflow.projectID,
                  usage.workflowRevision == workflow.revision,
                  Set(usage.attempts.map(\.attempt.id)) == Set(workflow.attempts.map(\.id)),
                  Set(usage.planningCalls.map(\.invocation.id)) == Set((workflow.planning?.calls ?? []).map(\.id))
            else { throw WorkflowError.invalidReference }
            let calls = usage.attempts.map { UsageCall(id: $0.attempt.id, provider: $0.attempt.provider, role: $0.attempt.role,
                active: $0.holdsProviderSlot, report: $0.report, error: $0.error) } + usage.planningCalls.map {
                UsageCall(id: $0.invocation.id, provider: $0.invocation.role == .review ? .claude : .codex,
                    role: $0.invocation.role, active: $0.isActive, report: $0.report, error: $0.error)
            }
            let retrospectiveCalls = usage.retrospectiveCalls.map {
                UsageCall(id: $0.call.id, provider: .codex, role: .retrospective, active: $0.call.resolution == nil, report: $0.report, error: $0.error)
            }
            try add("usage:\(workflow.id)", .usage, "작업의 모든 계획·검토·실행·회고 사용량", UsageEvidence(summary: usage))
            for call in calls + retrospectiveCalls {
                try add("usage-call:\(call.id)", .usage, "\(call.provider.rawValue) · \(call.role.rawValue) · \(call.coverage.rawValue)", call)
                if let error = call.error { issues.append(.init(sourceID: "usage-call:\(call.id)", message: error)) }
                else if call.coverage != .complete { issues.append(.init(sourceID: "usage-call:\(call.id)", message: "사용량 누락 또는 부분 관측입니다. 0으로 계산하지 않습니다.")) }
            }
        } else {
            try add("usage:\(workflow.id)", .usage, "사용량 조회 미확인", ["coverage": "unknown"])
            issues.append(.init(sourceID: "usage", message: "사용량을 조회하지 못했습니다. 0으로 계산하지 않습니다."))
        }
        let record = WorkflowRetrospectiveRecord(capture: capture, projectID: workflow.projectID, goal: workflow.goal,
            workflowState: workflow.state, capturedAt: detail.sampledAt, sourceDigest: try source.digest, evidence: evidence, issues: issues)
        try WorkflowRetrospectiveStoredRecord(source: source, record: record).validate()
        return record
    }
}

private struct RequestEvidence: Codable {
    let requestID: UUID
    let commandID: UUID
    let bindingDigest: String
    let runtimeRevision: UInt64
    let projection: WorkflowRequest
    let receipt: RuntimeReceipt?
    init(_ request: WorkflowProviderRequest) {
        requestID = request.id; commandID = request.dispatch.attempt.commandID; bindingDigest = request.bindingDigest
        runtimeRevision = request.runtimeRevision; projection = request.projection; receipt = request.receipt
    }
}

struct MergeEvidence: Codable {
    let intent: WorkflowMergeIntent
    let state: WorkflowMergeState
    let journalDigest: String
    let message: String
    let cancellation: WorkflowMergeCancellation?
    let terminationReleases: [WorkflowDeliveryTerminationRelease]
    let continuations: [WorkflowDeliveryContinuation]
    init(_ value: WorkflowMergeSnapshot) {
        intent = value.intent; state = value.state; journalDigest = value.journalDigest; message = value.message
        cancellation = value.cancellation; terminationReleases = value.terminationReleases; continuations = value.continuations
    }
}
private struct UsageCall: Codable {
    let id: UUID
    let provider: WorkflowProvider
    let role: WorkflowRole
    let active: Bool
    let coverage: WorkflowCoverage
    let observedInputTokens: Int64?
    let record: WorkflowUsageRecord?
    let error: String?
    init(id: UUID, provider: WorkflowProvider, role: WorkflowRole, active: Bool, report: WorkflowUsageReport?, error: (any Error)?) {
        self.id = id; self.provider = provider; self.role = role; self.active = active
        coverage = report?.coverage ?? .unknown; observedInputTokens = report?.observedInputTokens
        record = report?.record; self.error = error.map { String(describing: $0) }
    }
}
private struct UsageEvidence: Codable {
    struct Provider: Codable {
        let provider: WorkflowProvider
        let callCount: Int
        let completeCallCount: Int
        let observedInputTokens: Int64?
        let inputTokens: Int64?
        let coverage: WorkflowCoverage
    }
    let sampledAt: Date
    let source: WorkflowEvidenceSource
    let isFinal: Bool
    let providers: [Provider]
    init(summary: WorkflowUsageSummary) {
        sampledAt = summary.sampledAt; source = summary.source; isFinal = summary.isFinal
        providers = summary.providers.map { .init(provider: $0.provider, callCount: $0.attemptCount,
            completeCallCount: $0.completeAttemptCount, observedInputTokens: $0.observedInputTokens,
            inputTokens: $0.inputTokens, coverage: $0.coverage) }
    }
}
