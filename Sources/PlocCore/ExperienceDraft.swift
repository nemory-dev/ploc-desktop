import Foundation

public enum ExperienceState: String, Codable, Sendable { case draft, confirmed, dismissed }

public struct ExperienceEvidence: Codable, Sendable {
    public let runID: UUID
    public let outputHash: String
    public let responseHash: String?
    public let excerpt: String
    public let excerptTruncated: Bool
    public let state: AgentRunState
    public let purpose: AgentRunPurpose
    public let workspaceFingerprint: String?
    public let notice: String?
}

public struct ExperienceDraft: Identifiable, Codable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public private(set) var evidence: ExperienceEvidence
    public private(set) var judgment: String
    public private(set) var condition: String
    public private(set) var reason: String
    public private(set) var state: ExperienceState = .draft
    public private(set) var revision = 0
    public private(set) var confirmedAt: Date?

    init(run: AgentRun, goal: String) {
        id = UUID(); createdAt = Date()
        let excerpt = run.assistantResponse ?? run.output
        evidence = ExperienceEvidence(runID: run.id, outputHash: AgentHandoff.hash(run.output),
            responseHash: run.assistantResponse.map(AgentHandoff.hash),
            excerpt: String(decoding: Data(excerpt.utf8).suffix(8192), as: UTF8.self),
            excerptTruncated: excerpt.utf8.count > 8192, state: run.state, purpose: run.effectivePurpose,
            workspaceFingerprint: run.after?.fingerprint, notice: run.experienceNotice)
        let values = run.assistantResponse.flatMap(ExperienceLearning.extract)
        judgment = values?.0 ?? ""
        condition = values?.1 ?? String(goal.prefix(100))
        reason = values?.2 ?? ""
    }

    public mutating func confirm(judgment: String, condition: String, reason: String, source: AgentRun) throws {
        let judgment = judgment.trimmingCharacters(in: .whitespacesAndNewlines)
        let condition = condition.trimmingCharacters(in: .whitespacesAndNewlines)
        let reason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard source.outputContentUnavailable != true, source.id == evidence.runID, AgentHandoff.hash(source.output) == evidence.outputHash,
              source.assistantResponse.map(AgentHandoff.hash) == evidence.responseHash,
              !source.state.isActive, source.state != .unknown, source.state != .failed,
              !judgment.isEmpty, !condition.isEmpty,
              judgment.utf8.count <= 512, condition.utf8.count <= 512, reason.utf8.count <= 1024 else {
            throw AgentRuntimeError.message("판단과 적용 조건을 각각 512바이트 이내로 확인하세요. 이유는 1 KiB까지 선택 입력입니다. 출처가 달라지거나 결과 미확인인 실행은 확인할 수 없습니다.")
        }
        self.judgment = judgment; self.condition = condition; self.reason = reason
        revision += 1; state = .confirmed; confirmedAt = Date()
    }

    public mutating func dismiss() { state = .dismissed }
    mutating func removeEvidenceOutput() {
        evidence = .init(runID: evidence.runID, outputHash: evidence.outputHash, responseHash: evidence.responseHash,
            excerpt: "", excerptTruncated: true, state: evidence.state, purpose: evidence.purpose,
            workspaceFingerprint: evidence.workspaceFingerprint, notice: "출처 원문 삭제 · 내용 확인 불가")
        judgment = ""; condition = ""; reason = ""
    }
}

public enum ExperienceLearning {
    // A small addition to the existing response, never a second model call or mandatory output.
    public static let responseInstruction = """
    응답 마지막에 다음 작업에도 유용한 조건부 판단 하나가 있으면 짧은 경험 후보를 덧붙이세요. 없으면 생략하세요.
    별도 파일/도구 호출은 하지 말고, 테스트 성공이나 원인을 추측하지 마세요. 비밀값·로그 전문은 넣지 마세요.
    각 줄은 짧게: 첫 줄은 PLOC_LESSON: 뒤에 판단, 다음 줄은 PLOC_WHEN: 뒤에 적용 조건,
    다음 줄은 PLOC_WHY: 뒤에 관찰한 이유, 마지막 줄은 PLOC_END 만 쓰세요. 아직 사용자 미확인 초안입니다.
    """

    public static func prepare(task: inout AgentTask, runID: UUID) {
        guard task.experiences?.contains(where: { $0.evidence.runID == runID }) != true,
              let run = task.runs.first(where: { $0.id == runID }),
              run.state == .needsReview || run.state == .interrupted,
              !run.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if task.experiences == nil { task.experiences = [] }
        let draft = ExperienceDraft(run: run, goal: task.goal)
        task.experiences?.append(draft)
    }

    static func extract(_ output: String) -> (String, String, String)? {
        guard let startRegex = try? NSRegularExpression(pattern: #"(?m)^\h*PLOC_LESSON:"#),
              let start = startRegex.matches(in: output, range: NSRange(output.startIndex..., in: output)).last,
              let startRange = Range(start.range, in: output) else { return nil }
        let output = String(output[startRange.lowerBound...])
        let pattern = #"(?ms)^\h*PLOC_LESSON:\h*(.+?)^\h*PLOC_WHEN:\h*(.+?)^\h*PLOC_WHY:\h*(.*?)^\h*PLOC_END\s*\z"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.matches(in: output, range: NSRange(output.startIndex..., in: output)).last else { return nil }
        let fields = (1...3).map { index -> String in
            guard let range = Range(match.range(at: index), in: output) else { return "" }
            return output[range].split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        }
        guard !fields[0].isEmpty, !fields[1].isEmpty,
              fields[0].utf8.count <= 512, fields[1].utf8.count <= 512, fields[2].utf8.count <= 1024 else { return nil }
        return (fields[0], fields[1], fields[2])
    }
}
