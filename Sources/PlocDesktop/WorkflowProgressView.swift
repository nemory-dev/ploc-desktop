import PlocCore
import PlocRuntime
import SwiftUI

struct WorkflowProgressView: View {
    @ObservedObject var model: WorkflowAppModel
    let record: WorkflowRecord
    @State private var confirmsE2E = false
    @State private var showsDeliveryEvidence = false
    var body: some View {
        let current = model.hasCurrentObservation(for: record.id)
        let blocked = !current || model.isBusy || model.hasPendingChoice || model.isInspecting || model.isLoadingChanges
        VStack(alignment: .leading, spacing: 12) {
            if model.offersRestartDraft { WorkflowRestartDraftView(model: model).disabled(!current) }
            HStack {
                Text(record.state == .cancelled ? "추가 실행 중단됨" : WorkflowProgressText.delivery(model.deliveryState)).font(.headline)
                Spacer()
                Button("전체 진행 확인") { Task { await model.inspect() } }
                    .disabled(model.isBusy || model.hasPendingChoice || model.isInspecting || model.isLoadingChanges)
            }
            VStack(alignment: .leading, spacing: 8) {
                if record.state == .cancelled {
                    Text("중단 전에 확정한 결과는 유지합니다. 자식 프로세스가 종료돼도 단계 결과는 미확정일 수 있습니다.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Text(WorkflowProgressText.next(model.deliveryState)).font(.callout).foregroundStyle(.secondary)
                }
                if model.isBusy || model.isInspecting || model.isLoadingChanges {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("요청 처리 중 · 마지막 확인 결과를 표시합니다.").font(.callout)
                    }
                }
                if let merge = model.merge, model.detailIsCurrent {
                    Text("반영 후보 · \(merge.intent.candidate.commitOID)").font(.caption).textSelection(.enabled)
                    if let e2e = model.e2e {
                        Text("E2E 기록 · \(WorkflowChangesText.e2e(e2e.state))").font(.callout)
                    }
                    if model.needsDeliveryContinuation {
                        Text("원래 실행 기한이 지났습니다. 아래 후보·반영·E2E 근거를 열고, 계속 진행할 작업 하나의 새 실행을 승인하세요.").font(.callout)
                        Button("기한 경과 후 승인 근거 열기") { showsDeliveryEvidence = true }
                    }
                    if model.deliveryState == .e2eNotRun && !model.needsDeliveryContinuation {
                        Button("이 commit의 E2E 실행…") { confirmsE2E = true }
                            .confirmationDialog("표시된 반영 commit의 전용 합성 worktree에서 등록 E2E 명령을 한 번 실행합니다.", isPresented: $confirmsE2E) {
                                Button("전용 worktree에서 E2E 실행") { Task { await model.runE2E() } }
                            }
                    }
                    if model.e2e?.canCreateFailureFollowUp == true {
                        let existing = model.detail?.delivery?.followUpID != nil || model.workflows.contains {
                            $0.failureOrigin?.sourceWorkflowID == record.id && $0.failureOrigin?.mergeID == merge.intent.id
                        }
                        Button(existing ? "이 실패의 후속 작업 열기" : "이 실패로 후속 초안 만들기") {
                            Task { await model.createFailureFollowUp() }
                        }
                        Text("후속 작업에서 계획 작성·검토를 명시적으로 시작합니다. 원래 실패 결과는 유지됩니다.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let item = model.detail?.reviews.last(where: { $0.purpose == .candidate && (model.merge == nil || $0.dispatch == model.merge?.intent.dispatch) }), model.detailIsCurrent {
                    DisclosureGroup("후보·반영·E2E 근거와 다음 동작", isExpanded: $showsDeliveryEvidence) {
                        WorkflowChangesView(model: model, item: item).id(item.dispatch.attempt.id)
                    }
                }
                if let checked = model.detail?.sampledAt, model.detailIsCurrent {
                    Text("마지막 대조 \(checked.formatted(date: .omitted, time: .standard)) · 외부 변경은 전체 진행 확인으로 다시 대조합니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.disabled(blocked)
            HStack {
                Label("계획·구현 기록: \(WorkflowText.state(record.state))", systemImage: "circle.dotted")
                Text("상태 버전 \(record.revision)").foregroundStyle(.secondary)
                Spacer()
                if record.execution?.control == .running && model.canControlImplementation {
                    Button("새 단계 일시정지") { Task { await model.pause() } }
                }
                if record.execution?.control == .paused && record.planning?.approval != nil && model.canControlImplementation {
                    Button("새 단계 재개") { Task { await model.resume() } }
                }
                if let control = record.execution?.control, [.running, .paused].contains(control), model.canControlImplementation {
                    Button("중단 요청") { Task { await model.stop() } }
                }
            }.disabled(blocked)
            if let execution = record.execution {
                Text("구현 제어 기록: \(WorkflowProgressText.control(execution.control)) · 원래 기한 \(execution.deadline.formatted())")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("복원된 실행은 자동으로 재제출하지 않습니다. 중단 요청 뒤에도 종료 근거가 없으면 미확인 상태를 유지합니다.")
                .font(.callout).foregroundStyle(.secondary)
            if let selections = record.execution?.refinements, !selections.isEmpty {
                DisclosureGroup("보완 입력 이력 · \(selections.count)건") {
                    ForEach(selections, id: \.artifact.id) { selection in
                        Text("입력 산출물 · \(selection.artifact.id.uuidString)").font(.caption)
                        Text(selection.instruction).textSelection(.enabled)
                    }
                }
            }
            if let plan = record.plans.first(where: { $0.id == record.acceptedPlanID }) ?? record.plans.last {
                Text("계획 \(plan.version) · \(plan.steps.count)단계").font(.headline)
                ForEach(Array(plan.steps.enumerated()), id: \.element.id) { index, step in
                    let attempt = record.attempts.last { $0.stepID == step.id && $0.planID == plan.id }
                    let command = model.snapshot?.commands.first { $0.workflowID == record.id && $0.id == attempt?.commandID }
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("\(index + 1). \(WorkflowText.role(step.role))").font(.headline)
                            Spacer()
                            if let attempt, record.execution?.invalidatedAttemptIDs.contains(attempt.id) == true {
                                Text("이전 입력 · 다시 실행 필요")
                            } else if let attempt, record.execution?.retryAuthorizedAttemptIDs.contains(attempt.id) == true {
                                Text("새 시도 입력 확정 · 재개 대기")
                            } else if let attempt {
                                Text(WorkflowProgressText.outcome(attempt, command: command, control: record.execution?.control))
                            } else { Text("시작 전") }
                        }
                        Text("허용 경로: \(step.allowedPaths.joined(separator: ", ")) · 검증: \(step.validationIDs.joined(separator: ", "))")
                            .font(.caption).textSelection(.enabled)
                        if !step.dependencies.isEmpty {
                            Text("선행: " + step.dependencies.map { dependency in
                                plan.steps.firstIndex { $0.id == dependency }.map { String($0 + 1) } ?? "?"
                            }.joined(separator: ", ")).font(.caption)
                        }
                        if let attempt, let command {
                            Text("\(WorkflowProgressText.observation(command)) · 시도 \(attempt.id.uuidString.prefix(8)) · 명령 \(command.id.uuidString.prefix(8))")
                                .font(.caption).foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }.padding(.vertical, 5)
                }
            }
            if let sequence = model.snapshot?.eventSequence {
                Text("관측 순서 \(sequence) · 최근 상태 이력").font(.headline)
                ForEach((model.snapshot?.events ?? []).filter { $0.workflowID == record.id }.suffix(20), id: \.id) { event in
                    Text("#\(event.sequence) · \(event.timestamp.utc.formatted(date: .omitted, time: .standard)) · \(WorkflowProgressText.event(event.kind))")
                        .font(.caption).textSelection(.enabled)
                }
            }
        }
    }
}

struct WorkflowGoalView: View {
    let record: WorkflowRecord
    var body: some View {
        if record.failureOrigin != nil || record.restartOrigin != nil {
            Text(record.restartOrigin == nil ? "E2E 실패 후속 작업" : "기한 경과 작업의 새 구현 초안").font(.title2.bold())
            DisclosureGroup("작업 목표·실패 발췌") {
                Text(record.goal).font(.callout).textSelection(.enabled)
            }
        } else {
            Text(record.goal).font(.title2.bold()).textSelection(.enabled)
        }
    }
}

enum WorkflowProgressText {
    static func outcome(_ attempt: WorkflowAttempt, command: WorkflowCommandIntent?, control: WorkflowRunControl?) -> String {
        guard [.running, .unknown].contains(attempt.outcome) else { return WorkflowText.outcome(attempt.outcome) }
        // Older records can retain 'running' even after the command has exited.
        if command?.recovery == .terminationObserved { return "단계 결과 미확정" }
        if control == .stopping || control == .stopped || control == .deadlineExceeded {
            return command?.holdsProviderSlot == false ? "단계 결과 미확정" : "종료 미확인"
        }
        return WorkflowText.outcome(attempt.outcome)
    }
    static func observation(_ command: WorkflowCommandIntent) -> String {
        let state = command.recovery == .terminationObserved ? "자식 프로세스 종료 확인" : WorkflowText.recovery(command.recovery)
        return "\(state) · \(command.holdsProviderSlot ? "실행 슬롯 보존" : "슬롯 반환")"
    }

    static func control(_ control: WorkflowRunControl) -> String {
        switch control {
        case .running: "진행 허용"
        case .paused: "일시정지"
        case .stopping: "중단 요청 중"
        case .stopped: "중단됨"
        case .deadlineExceeded: "기한 경과"
        }
    }
    static func delivery(_ state: WorkflowDeliveryState?) -> String {
        guard let state else { return "전체 결과 · 확인 전" }
        switch state {
        case .beforeApplication: return "전체 진행 · 반영 전"
        case .notApplied: return "반영 미완료 · 원래 승인 확인 필요"
        case .applicationCancelled: return "반영 승인 취소됨 · 새 승인 대기"
        case .branchOnly: return "브랜치만 반영됨 · 파일 갱신 필요"
        case .needsAttention: return "반영 대상 변경 · 사람 확인 필요"
        case .unknown: return "전체 결과 · 미확인"
        case .e2eNotConfigured: return "반영됨 · E2E 미설정"
        case .e2eNotRun: return "반영됨 · E2E 실행 대기"
        case .e2eIncomplete: return "반영됨 · E2E 실행 중 또는 미확인"
        case .completed: return "반영·E2E 완료"
        case .e2eFailed: return "반영됨 · E2E 실패"
        case .e2eTimedOut: return "반영됨 · E2E 시간 초과"
        case .e2eCancelled: return "반영됨 · E2E 취소"
        }
    }
    static func next(_ state: WorkflowDeliveryState?) -> String {
        guard let state else { return "전체 진행 확인에서 반영·E2E·후속 작업의 원래 근거를 조회하세요. 구현 단계 성공만으로 전체 완료를 판단하지 않습니다." }
        switch state {
        case .beforeApplication: return "계획·구현 단계를 진행하고 후보를 검토하세요. 후보 검증과 반영 후 E2E는 별도입니다."
        case .notApplied: return "저장된 반영 승인은 자동 재사용하지 않습니다. 원래 반영 기록을 확인하세요."
        case .applicationCancelled: return "원래 근거는 보존했습니다. 후보 diff·검증 근거를 다시 열고 현재 기한·대상·검토가 유효할 때 새 반영을 승인하세요."
        case .branchOnly: return "반영 근거에서 원래 index·파일과 자식 종료를 대조한 뒤 파일 갱신 완료를 승인하세요."
        case .needsAttention, .unknown: return "원본 근거와 오류를 확인하세요. 기존 구현 재개·자동 재반영으로 복구하지 않습니다."
        case .e2eNotConfigured: return "최초 등록에 별도 E2E 명령이 없습니다. 후보 검증 통과로 전체 완료를 대신하지 않습니다."
        case .e2eNotRun: return "아래에서 이 반영 commit의 E2E를 명시적으로 시작할 수 있습니다."
        case .e2eIncomplete: return "기록과 자식 종료를 먼저 확인해야 합니다. 명령을 자동으로 다시 보내지 않습니다."
        case .completed: return "정확한 후보의 반영과 E2E 통과 근거가 확인됐습니다. 회고·보관은 별도 단계입니다."
        case .e2eFailed, .e2eTimedOut: return "반영 결과를 유지합니다. 종료와 checkout 보존이 확인된 실패만 후속 초안으로 이어집니다."
        case .e2eCancelled: return "반영 결과와 취소 기록을 유지합니다. E2E 성공이나 실패 후속으로 자동 전환하지 않습니다."
        }
    }
    static func event(_ kind: WorkflowEventKind) -> String {
        switch kind {
        case .workflowCreated: "작업 생성"
        case .workflowTransitioned: "작업 상태 갱신"
        case .commandAccepted: "실행 예약 저장"
        case .commandUnknown: "실행 접수 미확인"
        case .commandRecoveryObserved: "실행 근거 갱신"
        case .requestCreated: "확인 요청 생성"
        case .requestResolved: "응답 효과 관측"
        case .requestExpired: "요청 기한 경과·무효화"
        case .requestUnknown: "응답 결과 미확인"
        case .evaluationRecorded: "평가 기록"
        case .studyRecorded: "비교 측정 조건·근거 저장"
        case .humanMeasurementRecorded: "사람 시간·설문 기록"
        case .workflowArchived: "결과·회고와 종료 근거 확인 후 보관"
        case .improvementRecorded: "회고 개선안·판단 저장"
        case .retrospectiveCaptured: "회고 근거 저장"
        case .retrospectiveCallStarted: "회고 초안 호출"
        case .retrospectiveCallResolved: "회고 호출 결과 저장"
        }
    }
}
