import PlocCore
import SwiftUI

struct RunOutputView: View {
    let run: AgentRun
    @State private var showLog = false
    @State private var showFullLog = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                Text(verbatim: RunOutputPresentation.response(run) ?? (run.state.isActive
                    ? "응답을 기다리고 있습니다. 명령·테스트 진행 상황은 상세 실행 기록에서 확인할 수 있습니다."
                    : "구분된 응답이 없습니다. 저장된 상세 실행 기록을 확인하세요."))
                    .font(.system(.body, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(14)
            }
            Divider()
            DisclosureGroup("상세 실행 기록 · 명령·테스트 출력", isExpanded: $showLog) {
                if showLog {
                    let preview = RunOutputPresentation.log(run.output)
                    if preview.truncated {
                        Toggle("저장된 전체 기록 보기", isOn: $showFullLog).font(.caption)
                    }
                    ScrollView {
                        Text(verbatim: run.output.isEmpty ? "저장된 실행 기록이 없습니다." : showFullLog ? run.output : preview.text)
                            .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxHeight: 230)
                }
            }.padding(12)
        }.onChange(of: run.id) { _, _ in showLog = false; showFullLog = false }
    }
}
