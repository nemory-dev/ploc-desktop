import PlocCore
import PlocRuntime
import SwiftUI

private struct WorkflowDeliveryContinuationView: View {
    @ObservedObject var model: WorkflowAppModel
    @State private var reason = ""
    @State private var confirmed = false
    @State private var duration = 900
    @State private var approves = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("원래 실행 기한 경과 · 별도 승인 필요").font(.headline)
            Text("종료 확인과 미반영 승인 취소를 먼저 마친 뒤 진행할 수 있습니다. 원래 기한·결과·시도 횟수는 보존됩니다.").font(.callout)
            Button("계속 진행할 근거 확인") { confirmed = false; Task { await model.inspectDeliveryContinuation() } }
                .disabled(model.isBusy || model.isInspecting || model.isLoadingChanges || !model.detailIsCurrent)
            if let shown = model.deliveryContinuation {
                Text(WorkflowDeliveryContinuationText.action(shown.action)).font(.headline)
                LabeledContent("원래 전체 기한", value: shown.originalDeadline.formatted())
                LabeledContent("원래 검토 기한", value: shown.originalAttemptDeadline.formatted())
                LabeledContent("원래 반영 승인", value: shown.merge.intent.id.uuidString)
                LabeledContent("후보 commit", value: shown.merge.intent.candidate.commitOID)
                LabeledContent("대상", value: shown.merge.intent.target.checkout)
                Text("검토 승인 이유 · \(shown.merge.intent.decision.reason)").textSelection(.enabled)
                DisclosureGroup("이번 승인에 포함된 후보 diff") {
                    Text(shown.diff.isEmpty ? "변경 없음" : shown.diff).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                }
                Picker("새 실행 기한", selection: $duration) {
                    Text("승인 후 5분").tag(300)
                    Text("승인 후 15분").tag(900)
                    Text("승인 후 1시간").tag(3600)
                }
                TextField("계속 진행하는 이유와 재확인한 근거", text: $reason, axis: .vertical).lineLimit(2...6)
                Toggle("후보·검토·대상과 위 작업 하나의 실행 범위를 확인했습니다", isOn: $confirmed)
                Text("기한 안에서도 각 명령 직전 현재성을 다시 확인합니다. 구현 재시도나 다음 E2E까지 일괄 승인하지 않습니다.").font(.callout).foregroundStyle(.secondary)
                Button("이 작업의 새 실행 승인…") { approves = true }
                    .disabled(!confirmed || reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isBusy || model.isInspecting || model.isLoadingChanges)
                    .confirmationDialog("\(WorkflowDeliveryContinuationText.action(shown.action)) · 새 실행 기한 \(duration / 60)분", isPresented: $approves) {
                        Button("범위를 확인하고 새 실행") {
                            Task { await model.continueDelivery(confirmed: confirmed, reason: reason, durationSeconds: duration) }
                        }
                    }
            }
        }
    }
}

enum WorkflowDeliveryContinuationText {
    static func action(_ action: WorkflowDeliveryContinuationAction) -> String {
        switch action {
        case .apply: "취소한 반영 승인 이후 같은 후보 새 반영"
        case .completeFiles: "브랜치에 반영된 후보의 원래 파일 갱신"
        case .e2e: "반영된 commit의 새 E2E 실행"
        }
    }
}

private struct WorkflowDeliveryContinuationReceipt: View {
    let approval: WorkflowDeliveryContinuation
    var body: some View {
        DisclosureGroup("기한 경과 후 새 실행 승인 · \(WorkflowDeliveryContinuationText.action(approval.action))") {
            LabeledContent("승인 ID", value: approval.id.uuidString)
            LabeledContent("새 실행 ID", value: approval.executionID.uuidString)
            LabeledContent("승인 시각", value: approval.approvedAt.formatted())
            LabeledContent("새 실행 기한", value: approval.expiresAt.formatted())
            Text(approval.reason).textSelection(.enabled)
        }
    }
}

struct WorkflowChangesView: View {
    @ObservedObject var model: WorkflowAppModel
    let item: WorkflowWorkspaceReview
    @State private var confirmsApplication = false
    @State private var confirmsRecovery = false
    @State private var confirmsCancellation = false
    @State private var confirmsE2E = false
    @State private var confirmsE2ERestart = false
    @State private var recoveryReason = ""
    @State private var refinementArtifactID: UUID?
    @State private var refinementInstruction = ""
    @State private var confirmsRefinement = false
    @State private var initialConfirmed = false
    @State private var initialReason = ""
    @State private var initialDuration = 900
    @State private var confirmsInitial = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button(model.needsInitialDelivery(item) ? "기한 경과 후보·최초 반영 근거 열기" : "후보 diff·검증 근거 열기") {
                    initialConfirmed = false
                    Task {
                        if model.needsInitialDelivery(item) { await model.inspectInitialDelivery(item) }
                        else { await model.inspectChanges(item) }
                    }
                }
                    .disabled(model.isBusy || model.isInspecting || model.isLoadingChanges || !model.detailIsCurrent)
                if model.isLoadingChanges && model.changesAttemptID == item.dispatch.attempt.id {
                    ProgressView().controlSize(.small)
                }
                if model.isBusy && model.changesAttemptID == item.dispatch.attempt.id {
                    ProgressView("요청 처리 중").controlSize(.small)
                }
            }
            if let error = model.deliveryContinuationError { Text(error).foregroundStyle(.red) }
            if model.changesAttemptID == item.dispatch.attempt.id, let error = model.changesError {
                Label(error, systemImage: "exclamationmark.triangle").textSelection(.enabled)
            }
            if model.changesAttemptID == item.dispatch.attempt.id, let error = model.deliveryRecoveryError {
                Label(error, systemImage: "exclamationmark.triangle").textSelection(.enabled)
            }
            if let merge = model.merge, merge.intent.dispatch == item.dispatch {
                Text(merge.message).font(.headline)
                LabeledContent("승인한 후보", value: merge.intent.candidate.commitOID)
                LabeledContent("대상 checkout", value: merge.intent.target.checkout)
                LabeledContent("대상 브랜치", value: merge.intent.target.targetRef)
                LabeledContent("반영 전 commit", value: merge.intent.target.expectedOID)
                ForEach(merge.terminationReleases, id: \.recovery.id) { release in
                    Text("자식 종료 사람 확인 · \(release.confirmedAt.formatted()) · \(release.confirmation.note)").font(.callout)
                }
                if let previous = merge.intent.supersedesIntentID {
                    LabeledContent("이전 취소 승인", value: previous.uuidString)
                }
                if let cancellation = merge.cancellation {
                    Text("취소 이유 · \(cancellation.reason)")
                    Text("원래 승인과 실행 기록은 보존했습니다. 후보 근거를 다시 열고 별도로 반영을 승인하세요. 기한이 지났거나 대상이 바뀌면 새 승인은 차단됩니다.")
                        .font(.callout).foregroundStyle(.secondary)
                } else if merge.state == .notApplied {
                    TextField("미반영 승인 취소 이유", text: $recoveryReason)
                    Button("이 미반영 승인 취소…") { confirmsCancellation = true }
                        .disabled(model.isBusy || model.isLoadingChanges || !model.detailIsCurrent ||
                            recoveryReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || recoveryReason.utf8.count > 4096)
                        .confirmationDialog("원래 checkout·파일과 자식 종료를 다시 확인하고 이 반영 승인만 취소합니다. 새 실행은 시작하지 않습니다.", isPresented: $confirmsCancellation) {
                            Button("미반영 승인 취소") { Task { await model.cancelMerge(reason: recoveryReason) } }
                        }
                }
                if merge.state == .branchOnly && !model.needsDeliveryContinuation {
                    TextField("원래 파일·자식 종료 확인과 갱신 승인 이유", text: $recoveryReason)
                    Button("파일 갱신 완료 승인…") { confirmsRecovery = true }
                        .disabled(model.isBusy || model.isLoadingChanges || !model.detailIsCurrent || recoveryReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .confirmationDialog("원래 index·파일과 자식 종료를 다시 확인하고 같은 후보의 파일 갱신만 실행합니다.", isPresented: $confirmsRecovery) {
                            Button("이 후보의 파일 갱신 승인") { Task { await model.completeMergeFiles(reason: recoveryReason) } }
                        }
                }
                Text("반영 결과와 E2E 결과는 별도로 보존합니다.").font(.callout)
                if model.needsDeliveryContinuation {
                    WorkflowDeliveryContinuationView(model: model)
                }
                if let approval = merge.intent.initialApproval {
                    DisclosureGroup("기한 경과 후 최초 반영 승인") {
                        LabeledContent("승인 ID", value: approval.id.uuidString)
                        LabeledContent("새 실행 ID", value: approval.executionID.uuidString)
                        LabeledContent("원래 전체 기한", value: approval.originalDeadline.formatted())
                        LabeledContent("원래 검토 기한", value: approval.originalAttemptDeadline.formatted())
                        LabeledContent("새 반영 기한", value: approval.expiresAt.formatted())
                        Text(approval.reason)
                    }
                }
                ForEach(merge.continuations, id: \.id) { approval in
                    WorkflowDeliveryContinuationReceipt(approval: approval)
                }
                ForEach(model.deliveryRecoveries.filter { $0.mergeID == merge.intent.id }) { recovery in
                    WorkflowDeliveryRecoveryView(model: model, recovery: recovery).id(recovery.id)
                }
                if let error = model.e2eError { Text(error).foregroundStyle(.red) }
                if let e2e = model.e2e, e2e.mergeID == merge.intent.id {
                    if let approval = e2e.continuation { WorkflowDeliveryContinuationReceipt(approval: approval) }
                    Text("반영 후 E2E · \(WorkflowChangesText.e2e(e2e.state))").font(.headline)
                    if let previous = e2e.previousExecutionID {
                        LabeledContent("종료 확인한 이전 E2E", value: previous.uuidString)
                        Text("이전 실행의 미확인 결과와 종료 확인 기록은 보존했습니다.").font(.callout).foregroundStyle(.secondary)
                    }
                    if let command = e2e.command {
                        Text("등록 명령 · \(command.id) · 제한 \(command.timeout.formatted())초")
                        code(([command.executable.path] + command.arguments).joined(separator: "\n"))
                    }
                    if e2e.state == .notRun && merge.state == .applied && !model.needsDeliveryContinuation {
                        Button("이 commit의 E2E 실행…") { confirmsE2E = true }
                            .disabled(model.isBusy || model.isLoadingChanges || !model.detailIsCurrent)
                            .confirmationDialog("표시된 반영 commit의 전용 합성 worktree를 만들고 등록 E2E 명령을 한 번 실행합니다.", isPresented: $confirmsE2E) {
                                Button("전용 worktree에서 E2E 실행") { Task { await model.runE2E() } }
                            }
                    }
                    if let release = e2e.terminationRelease {
                        Text("사람이 종료 확인 · 원래 E2E 결과는 미확인으로 보존됩니다.").font(.callout)
                        Text(release.confirmation.note).textSelection(.enabled)
                        if merge.state == .applied && !model.needsDeliveryContinuation {
                            Button("새 E2E 실행 승인…") { confirmsE2ERestart = true }
                                .disabled(model.isBusy || model.isInspecting || model.isLoadingChanges || !model.detailIsCurrent)
                                .confirmationDialog("원래 실행 기록을 보존하고 새 전용 worktree에서 같은 등록 명령을 실행합니다. 기존 기한·현재성 검사를 다시 통과해야 합니다.", isPresented: $confirmsE2ERestart) {
                                    Button("새 E2E 실행") { Task { await model.restartE2E() } }
                                }
                        }
                    }
                    if let preserved = e2e.targetPreserved {
                        Text(preserved ? "등록 checkout 전후 동일 확인" : "등록 checkout 변경 또는 확인 실패 · 수동 확인 필요").foregroundStyle(preserved ? Color.secondary : Color.red)
                    }
                    if let path = e2e.worktree { LabeledContent("E2E 전용 worktree", value: path.path) }
                    if let failure = e2e.failure { Text(failure).foregroundStyle(.red) }
                    if e2e.canCreateFailureFollowUp {
                        let existing = model.snapshot?.workflows.first {
                            $0.failureOrigin?.sourceWorkflowID == item.dispatch.workflowID && $0.failureOrigin?.mergeID == merge.intent.id
                        }
                        Button(existing == nil ? "이 실패로 후속 초안 만들기" : "이 실패의 후속 작업 열기") {
                            Task { await model.createFailureFollowUp() }
                        }.disabled(model.isBusy || model.isInspecting || model.isLoadingChanges || !model.detailIsCurrent || model.hasPendingChoice)
                        Text("원래 후보·실패 근거를 저장합니다. 같은 실패는 기존 초안을 열며, 계획 생성은 초안에서 시작합니다.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(Array(e2e.commands.enumerated()), id: \.offset) { _, command in
                        DisclosureGroup(command.kind == .worktree ? "전용 worktree 준비 기록" : "E2E 실행 기록") {
                            Text("exit \(command.exitCode.map(String.init) ?? "미확인") · 종료 \(command.terminationConfirmed ? "확인" : "미확인") · 출력 생략 \(command.truncated ? "있음" : "없음")")
                            LabeledContent("실행 위치", value: command.directory.path)
                            if let failure = command.failure { Text(failure) }
                            Text("표준 출력").font(.caption.bold()); code(String(decoding: command.stdout, as: UTF8.self))
                            Text("오류 출력").font(.caption.bold()); code(String(decoding: command.stderr, as: UTF8.self))
                        }
                    }
                }
            }
            if let preview = model.changes, preview.dispatch == item.dispatch {
                Text(preview.reviewApproved ? "검토 승인됨 · 로컬 반영 전" : "후보 검토 근거 · 로컬 반영 전").font(.headline)
                LabeledContent("확인한 시각", value: preview.sampledAt.formatted(date: .omitted, time: .standard))
                LabeledContent("대상 checkout", value: preview.target.checkout)
                LabeledContent("대상 브랜치", value: preview.target.targetRef)
                LabeledContent("기준 commit", value: preview.target.expectedOID)
                LabeledContent("후보 commit", value: preview.candidate.commitOID)
                LabeledContent("후보 tree", value: preview.candidate.treeOID)
                LabeledContent("Claude 결과 digest", value: preview.review.rawDigest)
                if let decision = preview.decision {
                    Text("원래 사람 결정: \(decision.action == .approve ? "검토 승인" : "변경 요청") · \(decision.reason)")
                }
                Text("조회는 브랜치 반영 승인이 아닙니다. 아래 검증은 반영 전 후보 검사이며, 반영 후 E2E는 아직 실행되지 않았습니다.")
                    .font(.callout).foregroundStyle(.secondary)
                if let shown = model.initialDelivery, shown.candidate.dispatch == item.dispatch {
                    Text("원래 실행 기한 경과 · 승인된 후보의 최초 반영만 승인").font(.headline)
                    LabeledContent("원래 전체 기한", value: shown.originalDeadline.formatted())
                    LabeledContent("원래 검토 기한", value: item.dispatch.reservation.deadline.formatted())
                    Text("원래 구현 결과와 횟수는 보존합니다. 추가 구현은 새 작업·계획에서 시작하고, 반영 후 E2E도 별도로 승인합니다.").font(.callout)
                    TextField("후보·대상을 다시 확인한 이유", text: $initialReason, axis: .vertical).lineLimit(2...4)
                    Picker("최초 반영 실행 기한", selection: $initialDuration) {
                        Text("5분").tag(300); Text("15분").tag(900); Text("1시간").tag(3600)
                    }
                    Toggle("표시된 diff·검토·검증·대상을 확인했습니다", isOn: $initialConfirmed)
                    Button("이 후보의 최초 반영 승인…") { confirmsInitial = true }
                        .disabled(!initialConfirmed || initialReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                            initialReason.utf8.count > 4096 || model.isBusy || !model.detailIsCurrent)
                        .confirmationDialog("표시된 후보만 새 \(initialDuration / 60)분 기한으로 합성 checkout에 반영합니다.", isPresented: $confirmsInitial) {
                            Button("최초 반영 실행 승인") {
                                Task { await model.applyInitialDelivery(confirmed: initialConfirmed, reason: initialReason, durationSeconds: initialDuration) }
                            }
                        }
                } else if preview.reviewApproved {
                    Button("이 후보를 합성 checkout에 반영…") { confirmsApplication = true }
                        .disabled(model.isBusy || model.isLoadingChanges || !model.detailIsCurrent)
                        .confirmationDialog("표시된 후보 commit을 표시된 checkout과 브랜치에 반영합니다.", isPresented: $confirmsApplication) {
                            Button("정확한 후보 반영 승인") { Task { await model.applyChanges() } }
                        }
                }
                if model.initialDelivery == nil {
                    DisclosureGroup("선택한 산출물 보완") {
                        Picker("보완할 직전 산출물", selection: $refinementArtifactID) {
                            Text("산출물을 선택하세요").tag(nil as UUID?)
                            ForEach(preview.candidate.artifactIDs, id: \.self) { id in
                                if let artifact = model.detail?.workflow.execution?.results.compactMap(\.artifact).first(where: { $0.id == id }),
                                   let attempt = model.detail?.workflow.attempts.first(where: { $0.id == artifact.attemptID }),
                                   attempt.role == .implementation {
                                    Text("구현 산출물 · \(id.uuidString)").tag(Optional(id))
                                }
                            }
                        }
                        TextField("검토 근거와 보완할 내용", text: $refinementInstruction, axis: .vertical).lineLimit(3...8)
                        Text("입력을 확정하면 기존 후보와 후속 단계는 이전 결과가 됩니다. 진행 상황의 ‘새 단계 재개’에서 선택한 산출물로 새 시도를 시작하고 다시 검증·검토합니다.")
                            .font(.callout).foregroundStyle(.secondary)
                        Button("이 산출물로 보완 입력 확정…") { confirmsRefinement = true }
                            .disabled(model.isBusy || model.isLoadingChanges || !model.detailIsCurrent || refinementArtifactID == nil ||
                                refinementInstruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || refinementInstruction.utf8.count > 4096)
                            .confirmationDialog("선택한 산출물과 보완 지시를 저장하고 기존 후보·후속 단계를 무효화합니다.", isPresented: $confirmsRefinement) {
                                Button("보완 입력 확정 후 일시정지") {
                                    if let id = refinementArtifactID { Task { await model.refineChanges(artifactID: id, instruction: refinementInstruction) } }
                                }
                            }
                    }
                }
                DisclosureGroup("전체 diff · \(preview.changes.files.count)개 파일") {
                    code(preview.changes.diff.isEmpty ? "코드 변경 없음" : preview.changes.diff)
                }
                ForEach(preview.changes.files, id: \.path) { file in
                    DisclosureGroup(file.path) {
                        Text("변경 전").font(.caption.bold())
                        code(file.before ?? "파일 없음")
                        Text("변경 후").font(.caption.bold())
                        code(file.after ?? "파일 없음")
                    }
                }
                if preview.validations.isEmpty {
                    Text("보존된 후보 검증 없음 · 통과로 판단할 수 없습니다.")
                }
                ForEach(preview.validations, id: \.id) { validation in
                    DisclosureGroup("\(validation.validationID) · \(WorkflowChangesText.outcome(validation.outcome))") {
                        Text("검증 ID: \(validation.id) · exit \(validation.exitCode.map(String.init) ?? "미확인") · 종료 \(validation.terminationConfirmed ? "확인" : "미확인")")
                        Text("제한 \(validation.timeout.formatted())초 · 출력 생략 \(validation.truncated ? "있음" : "없음")")
                        if let failure = validation.failure { Text(failure) }
                        Text("등록 명령").font(.caption.bold())
                        code(([validation.executable.path] + validation.arguments).joined(separator: "\n"))
                        Text("표준 출력").font(.caption.bold())
                        code(String(decoding: validation.stdout, as: UTF8.self))
                        Text("오류 출력").font(.caption.bold())
                        code(String(decoding: validation.stderr, as: UTF8.self))
                    }
                }
            }
        }.textSelection(.enabled)
    }

    private func code(_ value: String) -> some View {
        ScrollView(.horizontal) {
            Text(value.isEmpty ? "출력 없음" : value).font(.system(.caption, design: .monospaced))
                .fixedSize(horizontal: true, vertical: false).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct WorkflowDeliveryRecoveryView: View {
    @ObservedObject var model: WorkflowAppModel
    let recovery: WorkflowDeliveryRecovery
    @State private var processesStopped = false
    @State private var note = ""
    @State private var confirms = false
    var body: some View {
        DisclosureGroup(recovery.kind == .merge ? "반영 자식 종료 확인 필요" : "E2E 자식 종료 확인 필요") {
            VStack(alignment: .leading, spacing: 8) {
                Text("프로세스가 종료되었는지 별도로 확인한 뒤 기록하세요. 종료 확인은 반영·검증 성공이나 새 실행 승인이 아닙니다.")
                Text("실행 ID · \(recovery.id)").font(.caption).textSelection(.enabled)
                ForEach(Array(recovery.children.enumerated()), id: \.offset) { _, child in
                    if let process = child.process {
                        Text("PID \(process.pid) · 그룹 \(process.pgid) · 관측 \(WorkflowChangesText.child(child.observation)) · 그룹 생존 \(child.liveGroupObserved ? "확인" : "관측 안 됨")")
                            .font(.caption).textSelection(.enabled)
                        Text("시작 \(process.startSeconds).\(process.startMicroseconds) · 부팅 \(process.bootID)").font(.caption).textSelection(.enabled)
                    } else { Text("자식 identity 미기록 · 실행되지 않았다고 단정할 수 없습니다.").font(.caption) }
                }
                if !recovery.canConfirm { Text("살아 있는 프로세스 또는 그룹이 관측되어 확인을 저장할 수 없습니다.").foregroundStyle(.red) }
                Toggle("해당 자식과 프로세스 그룹이 모두 종료되었음을 확인했습니다", isOn: $processesStopped)
                TextField("확인 방법과 이유", text: $note, axis: .vertical).lineLimit(2...4)
                Button("종료 확인 기록…") { confirms = true }
                    .disabled(!processesStopped || !recovery.canConfirm || note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                        note.utf8.count > 2048 || model.isBusy || model.isInspecting || model.isLoadingChanges || !model.detailIsCurrent)
                    .confirmationDialog("원래 기록과 자식 생존을 다시 대조하고 사람의 확인을 별도로 보존합니다. 새로운 실행은 시작하지 않습니다.", isPresented: $confirms) {
                        Button("확인 기록 저장") { Task { await model.confirmDeliveryTermination(recovery, processesStopped: processesStopped, note: note) } }
                    }
            }
        }
    }
}

enum WorkflowChangesText {
    static func child(_ value: WorkflowRecoveryEvidence.Child) -> String {
        switch value {
        case .unknown: "미확인"
        case .alive: "실행 중"
        case .exited: "종료 관측"
        case .neverCreated: "미생성 확인"
        }
    }
    static func e2e(_ value: WorkflowE2EState) -> String {
        switch value {
        case .notConfigured: "미설정 · 별도 E2E 명령이 필요합니다"
        case .notRun: "미실행"
        case .incomplete: "실행 중 또는 결과·종료 미확인 · 자동 재실행하지 않습니다"
        case .passed: "통과"
        case .failed: "실패 · 기존 반영 유지"
        case .timedOut: "시간 초과 · 기존 반영 유지"
        case .cancelled: "취소 · 기존 반영 유지"
        }
    }
    static func outcome(_ value: WorkflowValidationOutcome) -> String {
        switch value { case .passed: "통과"; case .failed: "실패"; case .timedOut: "시간 초과"; case .cancelled: "취소" }
    }
}
