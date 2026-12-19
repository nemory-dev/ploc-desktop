import PlocCore
import PlocRuntime
import SwiftUI

struct WorkflowManualResourcesView: View {
    @ObservedObject var model: WorkflowManualExecutionModel
    @State private var form: WorkflowManualResourceForm
    @State private var error: String?

    init(model: WorkflowManualExecutionModel, plan: WorkflowPlanVersion) {
        self.model = model
        _form = State(initialValue: .init(plan: plan))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("실행 자원 준비").font(.headline)
            Text("이 계획의 합성 저장소·검증 명령·지침 등록을 사용합니다. 자원 준비는 호출 예약·입력 전달·실행 성공을 뜻하지 않습니다.")
                .font(.caption).foregroundStyle(.secondary)
            if let resources = model.resources {
                Text(resources.ready ? "자원 준비 기록 있음" : "준비 미완료 · 원래 조건으로 계속할 수 있습니다.")
                Text("계획 \(resources.planID) · base \(resources.scope.baseOID.prefix(12))").font(.caption).textSelection(.enabled)
                Text("등록 경로: \(resources.scope.allowedPaths.joined(separator: ", ")) · 검증: \(resources.scope.validationIDs.joined(separator: ", "))")
                    .font(.caption).textSelection(.enabled)
                ForEach(Array(resources.documentContracts.enumerated()), id: \.offset) { _, contract in
                    Text("\(WorkflowText.role(contract.role)) · \(contract.id) v\(contract.version) · 필수 섹션: \(contract.requiredSections.joined(separator: ", "))")
                        .font(.caption).textSelection(.enabled)
                }
                if !resources.ready {
                    Button("원래 조건으로 자원 준비 계속") {
                        Task { await model.prepareResources(documentContracts: resources.documentContracts) }
                    }.disabled(!model.canPrepareResources)
                }
            } else {
                ForEach($form.rows) { $row in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(WorkflowText.role(row.role)) · \(row.validationID) · 필수 섹션 ID").font(.caption.bold())
                        TextField("한 줄에 섹션 ID 하나씩 입력", text: $row.sections, axis: .vertical)
                            .lineLimit(2...5).textFieldStyle(.roundedBorder)
                    }
                }
                if !form.rows.isEmpty {
                    Text("같은 역할·검증 ID는 같은 필수 섹션 계약을 사용합니다. 저장 후 변경할 수 없습니다.").font(.caption).foregroundStyle(.secondary)
                }
                Button("입력한 조건으로 실행 자원 준비") {
                    do {
                        let contracts = try form.contracts(); error = nil
                        Task { await model.prepareResources(documentContracts: contracts) }
                    } catch { self.error = "필수 섹션 확인 실패: \(error)" }
                }.disabled(!model.canPrepareResources || (try? form.contracts()) == nil)
                if let error { Text(error).foregroundStyle(.red) }
            }
        }.disabled(model.busy || model.pending || !model.loaded)
    }
}
