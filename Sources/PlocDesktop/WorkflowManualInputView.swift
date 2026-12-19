import PlocCore
import PlocRuntime
import SwiftUI

struct WorkflowManualInputView: View {
    @ObservedObject var model: WorkflowManualExecutionModel
    @State private var prompt = ""
    @State private var reviewPurpose: WorkflowManualReviewPurpose?
    private var isReview: Bool { model.selected?.attempt.role == .review }
    private var selectedPurpose: WorkflowManualReviewPurpose? { model.inputPreparation?.reviewPurpose ?? reviewPurpose }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("지시문 작성·실행 입력 준비").font(.headline)
            Text("이 호출에서 수행할 내용을 직접 작성하세요. 준비 후에는 지시문과 검토 종류를 바꿀 수 없으며 제출은 별도로 확인합니다.")
                .font(.callout).foregroundStyle(.secondary)
            if isReview {
                Picker("검토할 대상", selection: Binding(get: { selectedPurpose }, set: { reviewPurpose = $0 })) {
                    Text("직접 선택하세요").tag(WorkflowManualReviewPurpose?.none)
                    Text("앞쪽 계획·계획 문서").tag(WorkflowManualReviewPurpose?.some(.plan))
                    Text("완성된 전체 후보").tag(WorkflowManualReviewPurpose?.some(.candidate))
                }.disabled(!model.canPrepareInput || model.inputPreparation != nil)
                if selectedPurpose == .candidate {
                    Text("모든 생산 단계의 완료 근거와 전체 후보를 전달합니다. 입력 준비 시 등록된 후보 검증을 실행하며, Claude 제출과 승인·반영은 별도입니다.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if selectedPurpose == .plan {
                    Text("사람이 지정한 계획과 선택한 계획 문서만 검토합니다. 후보 검증·승인이나 다음 단계 진행은 수행하지 않습니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("예약할 때 선택한 의존 산출물만 전달합니다.").font(.caption).foregroundStyle(.secondary)
            }
            if model.resources?.ready != true { Text("먼저 위에서 실행 자원을 준비하세요.").font(.caption) }
            TextEditor(text: Binding(get: { model.inputPreparation?.prompt ?? prompt }, set: { prompt = $0 }))
                .font(.body).frame(minHeight: 110).border(.secondary.opacity(0.3))
                .disabled(!model.canPrepareInput || model.inputPreparation != nil)
                .accessibilityLabel("이 호출에 전달할 사람 지시문")
            if let input = model.inputPreparation?.input {
                Text("입력 준비됨 · 아직 제출을 뜻하지 않습니다.").font(.callout)
                DisclosureGroup("전달할 지시·계획·의존 근거 전체 확인") {
                    Text((try? input.context.validatedPrompt()) ?? "입력 읽기 실패")
                        .font(.caption.monospaced()).textSelection(.enabled)
                }
                Button("확인한 작성 입력으로 이 호출 한 번 제출") { Task { await model.submit(input) } }
                    .disabled(!model.canSubmit(input))
                if isReview {
                    Text(selectedPurpose == .candidate
                        ? "검토 결과의 승인·보완은 작업 상세에서 직접 결정하세요."
                        : "제출 후 아래 ‘작업 상세에서 질문·승인·복구·보완·회고 확인’을 여세요. ‘원본 대조하여 조회’로 원래 입력·응답을 확인한 뒤 승인 또는 변경 요청을 결정합니다. 승인한 근거는 수동 실행 화면에서 후속 호출의 의존 입력으로 직접 선택하세요.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if model.selectedResult != nil {
                    Text("이 호출의 산출물·검증 기록이 있습니다. 통과 여부는 작업 상세에서 확인하세요.").font(.callout)
                } else {
                    Button("이 호출의 산출물 검증·확정") { Task { await model.finalizeInput() } }
                        .disabled(!model.canFinalizeInput)
                    Text("호출 종료를 조회한 뒤 등록한 검증을 명시 실행합니다. 다음 단계는 자동으로 시작하지 않습니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Button(model.inputPreparation == nil
                    ? (selectedPurpose == .candidate && isReview ? "후보 검증 실행·검토 입력 준비" : "지시문과 선택한 근거로 입력 준비")
                    : "저장한 지시문으로 입력 준비 계속") {
                    let text = model.inputPreparation?.prompt ?? prompt
                    let purpose = selectedPurpose
                    Task {
                        if isReview, let purpose { await model.prepareReviewInput(prompt: text, purpose: purpose) }
                        else { await model.prepareInput(prompt: text) }
                    }
                }.disabled(!model.canPrepareInput || !validPrompt || (isReview && selectedPurpose == nil))
                Text("전체 전달 입력은 32KiB 이하여야 합니다. 계획·필수 문서 형식·의존 근거도 이 한도에 포함됩니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    private var validPrompt: Bool {
        let text = model.inputPreparation?.prompt ?? prompt
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !text.contains("\0") && text.utf8.count <= 32_768
    }
}
