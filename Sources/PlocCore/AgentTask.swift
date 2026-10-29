import Foundation

public enum AgentProvider: String, Codable, CaseIterable, Sendable {
    case codex, claude
    public var title: String { self == .codex ? "Codex" : "Claude Code" }
}

public enum AgentRunState: String, Codable, Sendable {
    case preparing, running, awaitingApproval, stopping, interrupted, needsReview, failed, unknown
    public var isActive: Bool { [.preparing, .running, .awaitingApproval, .stopping].contains(self) }
    public var title: String {
        switch self {
        case .preparing: "연결 준비"
        case .running: "CLI 연결 중"
        case .awaitingApproval: "승인·입력 대기"
        case .stopping: "중단 확인 중"
        case .interrupted: "중단됨 · 변경 검토 필요"
        case .needsReview: "응답 종료 · 결과 검토 필요"
        case .failed: "실패 · 변경 검토 필요"
        case .unknown: "실행 결과 미확인"
        }
    }
}

public enum AgentTurnOutcome: Sendable { case completed, interrupted, failed }

public struct AgentRun: Identifiable, Codable, Sendable {
    public let id: UUID
    public let provider: AgentProvider
    public var sessionID: String?
    public var processID: Int32?
    public var processIdentity: ProcessIdentity?
    public var hasUnresolvedProcess: Bool {
        guard let processID else { return false }
        return ProcessIdentity.blocksExecution(expected: processIdentity, observation: ProcessIdentity.observe(processID))
    }
    public var state: AgentRunState = .preparing
    public var startedAt: Date = Date()
    public var output = ""
    public var notice = ""
    public var before: WorkspaceReview?
    public var after: WorkspaceReview?
    public var purpose: AgentRunPurpose?
    public var context: ContextRecord?
    public var independentReviewContext: IndependentReviewContext?
    public var userConfirmedReview: Bool?
    public var experienceContext: ExperiencePacket?
    public var initialPrompt: String?
    public var assistantResponse: String?
    public var claudeResponseCursor: ClaudeResponseCursor?
    public var experienceNotice: String?
    public var outputContentUnavailable: Bool?
    public var effectivePurpose: AgentRunPurpose { purpose ?? .implementation }

    public init(provider: AgentProvider) {
        id = UUID()
        self.provider = provider
        if provider == .claude { sessionID = UUID().uuidString.lowercased() }
    }

    public mutating func requestStop() { if state.isActive { state = .stopping } }

    public mutating func finish(_ outcome: AgentTurnOutcome) {
        guard state.isActive else { return }
        switch outcome {
        case .completed: state = .needsReview
        case .interrupted: state = .interrupted
        case .failed: state = .failed
        }
    }

    public mutating func appendOutput(_ text: String) {
        output += text
        if output.utf8.count > 1_048_576 {
            output = "[앞부분 생략 · 제공자 세션에서 전체 기록 확인]\n" + String(output.suffix(200_000))
        }
    }

    public mutating func appendAssistantResponse(_ text: String) {
        assistantResponse = (assistantResponse ?? "") + text
        if let value = assistantResponse, value.utf8.count > 1_048_576 {
            assistantResponse = "[앞부분 생략]\n" + String(value.suffix(200_000))
        }
    }
}

public struct AgentTask: Identifiable, Codable, Sendable {
    public let id: UUID
    public let workspace: String
    public let goal: String
    public var createdAt = Date()
    public var runs: [AgentRun]
    public var experiences: [ExperienceDraft]?

    public init(workspace: String, goal: String, provider: AgentProvider) {
        id = UUID()
        self.workspace = workspace
        self.goal = goal
        runs = [AgentRun(provider: provider)]
    }
}

public enum AgentRuntimeError: LocalizedError, Sendable {
    case message(String)
    public var errorDescription: String? { if case let .message(text) = self { text } else { nil } }
}

public struct JSONLineFramer: Sendable {
    private var buffer = Data()
    private let limit: Int
    public init(limit: Int = 8 * 1_024 * 1_024) { self.limit = limit }

    public mutating func append(_ data: Data) throws -> [Data] {
        buffer.append(data)
        var frames: [Data] = []
        while let index = buffer.firstIndex(of: 10) {
            guard buffer.distance(from: buffer.startIndex, to: index) <= limit else {
                throw AgentRuntimeError.message("CLI 응답 한 줄이 허용 크기를 초과했습니다.")
            }
            let line = Data(buffer[..<index])
            buffer.removeSubrange(...index)
            if !line.isEmpty { frames.append(line) }
        }
        guard buffer.count <= limit else { throw AgentRuntimeError.message("CLI 응답 프레임이 너무 큽니다.") }
        return frames
    }
}
