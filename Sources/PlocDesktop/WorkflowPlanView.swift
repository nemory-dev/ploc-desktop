import PlocCore
import PlocRuntime
import SwiftUI

struct WorkflowPlanView: View {
    @ObservedObject var model: WorkflowAppModel
    let record: WorkflowRecord
    @State private var dependencies: [UUID: String] = [:]
    @State private var decisions: [String: String] = [:]
    @State private var reasons: [String: String] = [:]
    @State private var executionConfirmed = false
    @State private var editError: String?
    @State private var recoveryReason = ""
    @State private var resumeConfirmed = false
    @State private var planningStopped = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let origin = record.restartOrigin {
                Text("기한 경과 작업에서 이어진 새 구현 초안").font(.headline)
                Text("원래 기한: \(origin.originalDeadline.formatted()) · 원래 시도 \(origin.attemptIDs.count)회 / 예약 \(origin.reservationCount)회").font(.caption)
                if let deadline = origin.originalReviewDeadline { Text("원래 검토 기한: \(deadline.formatted())").font(.caption) }
                DisclosureGroup("원래 작업 출처") {
                    Text("계획: \(origin.sourcePlanID.uuidString)")
                    Text("작업 digest: \(origin.sourceDigest)")
                    Text("실행 근거 digest: \(origin.evidenceDigest)")
                    ForEach(origin.artifactIDs, id: \.self) { Text("원래 산출물: \($0.uuidString)") }
                }.font(.caption).textSelection(.enabled)
                Button("원래 작업·근거 열기") { model.select(origin.sourceWorkflowID); Task { await model.inspect() } }
                    .disabled(model.isBusy || model.isInspecting)
                Text("새 계획·검토·승인이 필요합니다. 이전 산출물을 새 실행의 입력으로 자동 사용하지 않습니다.").font(.callout)
            }
            if let origin = record.failureOrigin {
                Text("E2E 실패 후속 작업").font(.headline)
                LabeledContent("원래 후보", value: origin.candidateOID)
                LabeledContent("실패 지문", value: origin.fingerprint)
                DisclosureGroup("후속 작업 근거") {
                    LabeledContent("E2E 기록", value: origin.e2eID.uuidString)
                    LabeledContent("근거 digest", value: origin.evidenceDigest)
                    ForEach(origin.artifactIDs, id: \.self) { Text("원래 산출물 · \($0.uuidString)") }
                }
                Button("원래 작업·E2E 근거 열기") {
                    model.select(origin.sourceWorkflowID)
                    Task { await model.inspect() }
                }.disabled(model.isBusy || model.isInspecting)
                Text("초안 생성은 계획·실행 승인이 아닙니다. 아래에서 새 계획을 만들고 검토할 수 있습니다.").font(.callout)
            }
            if let state = record.planning {
                Text("계획·검토").font(.title3.bold())
                Text("로컬 합성 Codex / Claude · 자동 보완 \(state.corrections)/2회 · 호출 \(state.calls.count)회")
                    .font(.callout).foregroundStyle(.secondary)
                if let error = state.error { Label("계획 호출 오류: \(error)", systemImage: "exclamationmark.triangle").textSelection(.enabled) }
                if state.activeCallID != nil {
                    Text(model.isBusy ? "읽기 전용 계획·검토 실행 중" : "이전 호출의 결과가 미확인입니다. 같은 호출을 자동 재전송하지 않습니다.")
                    Button("원래 호출 결과·미접수 확인") { Task { await model.inspect() } }
                        .disabled(model.isBusy || model.isInspecting)
                }
                if let pending = model.pendingPlanningRecovery, pending.request.workflowID == record.id {
                    Text("복구 반영 확인 대기: \(pending.reason)")
                    Button("원래 복구 선택 재확인") { Task { await model.resolvePlanning(pending.request, reason: pending.reason, stopped: pending.stopped) } }
                        .disabled(model.isBusy || model.isInspecting)
                } else if model.detailIsCurrent, let recovery = model.detail?.planningRecovery {
                    Text(recovery.message).textSelection(.enabled)
                    if recovery.canResolve {
                        TextField("복구 확인 근거", text: $recoveryReason, axis: .vertical).lineLimit(2...4)
                        Button(recovery.status == .completed ? "원래 완료 결과 반영" : "실패·미접수 확인 기록") {
                            Task { await model.resolvePlanning(recovery, reason: recoveryReason) }
                        }.disabled(model.isBusy || model.isInspecting || model.hasPendingChoice || recoveryReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || recoveryReason.utf8.count > 4096)
                        Text("이 선택은 계획·구현을 새로 실행하거나 승인하지 않습니다.").font(.caption)
                    } else if recovery.canConfirmTermination {
                        Toggle("원래 호출의 프로세스 종료를 확인했고 미확인 결과를 포기합니다", isOn: $planningStopped).toggleStyle(.checkbox)
                        TextField("종료 확인 근거와 포기 이유", text: $recoveryReason, axis: .vertical)
                        Button("종료 확인 기록 후 호출 해제") {
                            Task { await model.resolvePlanning(recovery, reason: recoveryReason, stopped: planningStopped) }
                        }.disabled(!planningStopped || model.isBusy || model.isInspecting || model.hasPendingChoice || recoveryReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || recoveryReason.utf8.count > 4096)
                    }
                }
                if let resolutions = state.resolutions, !resolutions.isEmpty {
                    DisclosureGroup("계획 호출 복구 이력") {
                        ForEach(resolutions, id: \.callID) { value in
                            Text("\(value.callID.uuidString.prefix(8)) · \(value.outcome.rawValue) · \(value.reason)").font(.caption).textSelection(.enabled)
                        }
                    }
                }
                if state.approval != nil && record.attempts.allSatisfy({ $0.runtime == nil }) {
                    Button("승인 후 최초 제출 상태 확인") { Task { await model.inspect() } }
                        .disabled(model.isBusy || model.isInspecting)
                    if model.detailIsCurrent, let recovery = model.detail?.planStartRecovery {
                        Text("계획 승인은 저장됐으며 구현 제출은 시작되지 않았습니다. 원래 승인·기한·준비물을 다시 대조합니다.")
                        Toggle("저장된 승인으로 미제출 구현 준비·시작을 재개합니다", isOn: $resumeConfirmed).toggleStyle(.checkbox)
                        Button("미제출 구현 시작 재개") { Task { await model.resumePlanStart(recovery); resumeConfirmed = false } }
                            .disabled(!resumeConfirmed || model.isBusy || model.isInspecting || model.hasPendingChoice)
                    }
                }
                if let plan = record.plans.last {
                    Text("계획 v\(plan.version) · \(plan.steps.count)단계").font(.headline)
                    ForEach(Array(plan.steps.enumerated()), id: \.element.id) { index, step in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(index + 1). 구현 · \(step.allowedPaths.joined(separator: ", "))")
                            Text("검증: \(step.validationIDs.joined(separator: ", "))").font(.caption)
                            TextField("선행 단계 번호 · 쉼표로 구분, 없으면 비워 두세요", text: Binding(
                                get: { dependencies[step.id] ?? step.dependencies.compactMap { id in plan.steps.firstIndex { $0.id == id }.map { String($0 + 1) } }.joined(separator: ", ") },
                                set: { dependencies[step.id] = $0 }))
                                .textFieldStyle(.roundedBorder).accessibilityLabel("\(index + 1)단계 선행 번호")
                                .disabled(record.execution != nil || state.activeCallID != nil || model.hasPendingChoice || model.isBusy)
                        }
                    }
                    Text("의존 관계 미리보기").font(.headline)
                    ForEach(Array(plan.steps.enumerated()), id: \.element.id) { index, step in
                        Text(step.dependencies.isEmpty ? "시작 → \(index + 1)" : step.dependencies.compactMap { id in plan.steps.firstIndex { $0.id == id }.map { "\($0 + 1) → \(index + 1)" } }.joined(separator: "    "))
                            .font(.system(.callout, design: .monospaced)).accessibilityLabel("단계 의존 관계")
                    }
                    if record.execution == nil {
                        Button("선행 관계 저장 · 새 버전으로 검토") { save(plan) }
                            .disabled(dependencies.isEmpty || model.isBusy || model.hasPendingChoice || state.activeCallID != nil)
                    }
                    if let error = editError { Text(error).foregroundStyle(.red) }
                    if let review = state.reviews.last {
                        Divider()
                        Text("Claude 형식의 합성 검토 · \(review.planID == plan.id ? "현재 계획" : "이전 계획")").font(.headline)
                        Text("판정: \(review.result.verdict == .accept ? "수용" : "보완 요청") · 입력 범위: \(review.result.coverage.complete && review.result.coverage.omissions.isEmpty ? "완전" : "누락 있음")")
                        ForEach(review.result.findings, id: \.id) { finding in
                            VStack(alignment: .leading, spacing: 5) {
                                Text("\(finding.severity.rawValue) · \(finding.location)").font(.headline)
                                Text(finding.evidence); Text("영향: \(finding.impact)"); Text("제안: \(finding.suggestion)")
                                Picker("사람 판단", selection: Binding(get: { decisions[finding.id] ?? "pending" }, set: { decisions[finding.id] = $0 })) {
                                    Text("미결").tag("pending")
                                    Text("보류").tag("deferred")
                                    Text("이견 · 반영하지 않음").tag("rejected")
                                }
                                TextField("판단 근거", text: Binding(get: { reasons[finding.id] ?? "" }, set: { reasons[finding.id] = $0 })).textFieldStyle(.roundedBorder)
                            }.disabled(model.isBusy || model.hasPendingChoice || record.execution != nil)
                        }
                        if !review.result.coverage.omissions.isEmpty { Text("누락: " + review.result.coverage.omissions.joined(separator: ", ")) }
                        if record.execution == nil && state.activeCallID == nil {
                            Button("현재 계획·검토 원본 확인") {
                                Task {
                                    do {
                                        let digest = try review.result.digest
                                        let dispositions = review.result.findings.compactMap { finding -> WorkflowReviewDisposition? in
                                            guard let action = WorkflowReviewDisposition.Action(rawValue: decisions[finding.id] ?? "") else { return nil }
                                            return .init(findingID: finding.id, reviewDigest: digest, action: action, decidedBy: .human, reason: reasons[finding.id] ?? "")
                                        }
                                        await model.preparePlanApproval(dispositions: dispositions)
                                    } catch { editError = "검토 내용을 확인하지 못했습니다. \(error)" }
                                }
                            }.disabled(model.isBusy || model.hasPendingChoice || review.planID != plan.id)
                        }
                    }
                }
                if record.execution == nil && state.activeCallID == nil {
                    Button(record.plans.isEmpty ? "계획 작성·검토" : "현재 계획 검토·범위 내 보완") { Task { await model.generatePlan() } }
                        .disabled(model.isBusy || model.hasPendingChoice)
                }
                if let request = model.pendingPlanApproval, request.workflowID == record.id {
                    Divider()
                    Text("실행 승인 범위").font(.headline)
                    Text("허용 경로: \(state.scope.allowedPaths.joined(separator: ", "))\n검증: \(state.scope.validationIDs.joined(separator: ", "))\n임시 실행 worktree·중간 산출물 커밋 허용 · Codex 최대 \(record.policy.codexLimit)개 · 재시도 최대 \(record.policy.maxRetries)회 · 단계 \(record.policy.attemptTimeoutSeconds)초")
                    Text("기준 commit: \(request.binding.baseOID)\n계획 hash: \(request.binding.planHash)").font(.caption).textSelection(.enabled)
                    Toggle("이 현재 계획과 범위로 합성 구현 단계를 시작합니다.", isOn: $executionConfirmed).toggleStyle(.checkbox)
                    Button(model.planSubmissionUncertain ? "원래 승인 결과 다시 확인" : "승인하고 합성 단계 시작") { Task { await model.startPlan() } }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.isBusy || (!executionConfirmed && !model.planSubmissionUncertain) || (!model.planSubmissionUncertain && request.workflowRevision != record.revision))
                }
                if model.isBusy { HStack { ProgressView().controlSize(.small); Text("계획·실행 요청 처리 중") } }
            }
        }
    }
    private func save(_ plan: WorkflowPlanVersion) {
        do {
            let steps = try plan.steps.map { step -> WorkflowStep in
                guard let text = dependencies[step.id] else { return step }
                let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [] : text.split(separator: ",", omittingEmptySubsequences: false)
                let ids = try parts.map { part -> UUID in
                    guard let number = Int(part.trimmingCharacters(in: .whitespacesAndNewlines)), (1...plan.steps.count).contains(number) else { throw WorkflowError.invalidReference }
                    return plan.steps[number - 1].id
                }
                return .init(id: step.id, role: step.role, dependencies: ids, allowedPaths: step.allowedPaths, validationIDs: step.validationIDs)
            }
            try WorkflowPlanVersion(workflowID: record.id, version: plan.version + 1, steps: steps).validate()
            editError = nil
            Task { await model.replaceSteps(steps); dependencies = [:]; executionConfirmed = false }
        } catch { editError = "선행 번호를 확인하세요. 자기 자신·중복·순환 의존 관계는 저장할 수 없습니다." }
    }
}
