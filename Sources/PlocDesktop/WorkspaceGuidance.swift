import PlocCore

enum WorkspaceStorageIssue { case read, write }

struct WorkspaceGuidance {
    enum Kind { case running, terminal, approval, preparing, stopping, interrupted, review, failed, unknown }
    let kind: Kind
    let title: String
    let nextStep: String
    var usesTerminalInput: Bool { kind == .terminal }
    var canInspectChanges: Bool { [.interrupted, .review, .failed, .unknown].contains(kind) }
    var symbol: String {
        switch kind {
        case .approval: "hand.raised"
        case .terminal: "terminal"
        case .unknown, .failed: "exclamationmark.triangle"
        case .review, .interrupted: "doc.text.magnifyingglass"
        default: "arrow.triangle.2.circlepath"
        }
    }

    init(run: AgentRun, connected: Bool, executionAllowed: Bool = true) {
        let resumeStep: String
        if run.sessionID == nil {
            resumeStep = "제공자 세션 ID가 없어 같은 세션으로 재개할 수 없습니다. 저장된 변경과 실행 안내를 확인하세요."
        } else if !executionAllowed {
            resumeStep = "저장된 변경과 실행 안내를 확인하세요. 추가 실행이 제한된 이유를 먼저 해결하세요."
        } else {
            resumeStep = "현재 변경을 확인한 뒤 같은 세션에서 이어갈 수 있습니다."
        }
        switch run.state {
        case .preparing:
            kind = .preparing; title = "실행 준비 중"
            nextStep = "구독 로그인과 작업 공간을 확인하고 있습니다."
        case .stopping:
            kind = .stopping; title = "종료 확인 중"
            nextStep = "프로세스 종료와 기록 저장을 확인한 뒤 다음 단계로 이동합니다."
        case .running, .awaitingApproval:
            if run.provider == .claude && connected {
                kind = .terminal; title = "Claude 터미널 연결 중"
                nextStep = "승인·추가 입력은 아래 터미널에서 처리하세요. 앱은 승인 대기나 응답 완료를 확정하지 않습니다."
            } else if run.provider == .codex && run.state == .awaitingApproval && connected {
            kind = .approval; title = "승인·입력 필요"
            nextStep = "아래 요청의 대상과 범위를 확인하고 허용·거절하거나 답변하세요."
            } else {
                kind = .running; title = connected ? "작업 실행 중" : "실행 상태 확인 필요"
                nextStep = connected ? "출력에서 진행 상황을 확인하세요. 작업을 멈추려면 현재 실행만 중단할 수 있습니다." : "현재 실행과 연결 상태를 확인하세요."
            }
        case .interrupted:
            kind = .interrupted; title = "중단됨 · 변경 유지"
            nextStep = resumeStep
        case .needsReview:
            kind = .review; title = "응답 종료 · 변경 검토 필요"
            nextStep = "변경과 검증 근거를 확인하세요. 실행 종료가 목표 완료나 테스트 통과를 뜻하지 않습니다."
        case .failed:
            kind = .failed; title = "실행 오류 · 확인 필요"
            nextStep = "오류 안내와 현재 변경을 확인하세요. 로그인·권한 문제는 원본 CLI에서 해결하며 자동 재실행하지 않습니다."
        case .unknown:
            kind = .unknown; title = "실행 결과 미확인"
            nextStep = connected ? "CLI 종료를 확인하지 못했습니다. 현재 변경을 확인하고 중단을 재시도하세요." : "현재 변경과 이전 프로세스를 먼저 확인하세요. " + resumeStep + " 이전 요청을 자동 재전송하지 않습니다."
        }
    }
}
