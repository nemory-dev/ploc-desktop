import Foundation
import Observation
import PlocRuntimeWire

public enum RuntimeClientConnection: String, Sendable { case disconnected, connecting, reconciling, connected }

public struct RuntimeApprovalDraft: Equatable, Sendable {
    public let approvalID: UUID
    public let scope: RuntimeApprovalScope
    public var answers: [String: String]
    public init(approvalID: UUID, scope: RuntimeApprovalScope, answers: [String: String] = [:]) {
        self.approvalID = approvalID; self.scope = scope; self.answers = answers
    }
}

@Observable @MainActor
public final class RuntimeClientModel {
    public private(set) var connection: RuntimeClientConnection = .disconnected
    public private(set) var handshake: RuntimeHandshake?
    public private(set) var snapshot: RuntimeSnapshot?
    public private(set) var approvals: [RuntimeApproval] = []
    public private(set) var selectedRunID: UUID?
    public private(set) var approvalDraft: RuntimeApprovalDraft?
    public private(set) var output: [UUID: String] = [:]
    public private(set) var lastReceipt: RuntimeReceipt?
    public private(set) var lastCommandID: UUID?
    public private(set) var statusMessage = "합성 연결 전"
    public private(set) var errorMessage: String?
    public private(set) var isSending = false
    @ObservationIgnored private let transport: any RuntimeClientTransport
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var connectionToken = UUID()
    @ObservationIgnored private var eventSequence: UInt64 = 0
    @ObservationIgnored private var outputBytes: [UUID: Data] = [:]
    @ObservationIgnored private var attemptedApprovals: [UUID: RuntimeApprovalScope] = [:]
    @ObservationIgnored private var lastCommandScope: (storageID: UUID, workspaceID: UUID)?
    public static let outputByteLimit = 65_536

    public init(transport: any RuntimeClientTransport, now: @escaping @Sendable () -> Date = { Date() }) {
        self.transport = transport; self.now = now
    }

    public func connect() async {
        guard !isSending else { return }
        let token = UUID()
        connectionToken = token
        connection = .connecting
        selectedRunID = nil; approvalDraft = nil; errorMessage = nil
        do {
            let receivedHandshake = try await transport.connect()
            guard token == connectionToken else { return }
            guard receivedHandshake.protocolMajor == RuntimeLimits.protocolMajor,
                  let schema = receivedHandshake.schemaMajor, (1...6).contains(schema),
                  receivedHandshake.maxPayload > 0,
                  receivedHandshake.capabilities.contains(.snapshots),
                  receivedHandshake.capabilities.contains(.events) else { throw RuntimeFailure.versionMismatch }
            connection = .reconciling
            // Reconnection is a read. Never execute a queued mutation before this snapshot.
            let receivedSnapshot = try await transport.snapshot()
            guard token == connectionToken else { return }
            try validate(receivedSnapshot)
            let receivedApprovals = try await transport.approvals()
            guard token == connectionToken else { return }
            if let scope = lastCommandScope,
               scope.storageID != receivedSnapshot.storageID || scope.workspaceID != receivedSnapshot.workspaceID {
                lastCommandID = nil; lastReceipt = nil; lastCommandScope = nil
            }
            handshake = receivedHandshake; snapshot = receivedSnapshot
            approvals = receivedSnapshot.approvals ?? receivedApprovals
            eventSequence = receivedSnapshot.eventSequence
            output = [:]; outputBytes = [:]
            try await readEvents(token: token)
            guard token == connectionToken else { return }
            connection = .connected
            statusMessage = "합성 snapshot 확인 · 이전 출력은 snapshot에 포함되지 않을 수 있습니다."
        } catch {
            guard token == connectionToken else { return }
            failConnection(error)
        }
    }

    public func disconnect() async {
        connectionToken = UUID()
        connection = .disconnected
        selectedRunID = nil; approvalDraft = nil
        statusMessage = "연결 끊김 · 마지막 실행 상태를 표시합니다. 재접속 후 snapshot부터 확인합니다."
        await transport.disconnect()
    }

    public func refresh() async {
        guard connection == .connected, !isSending else { return }
        let token = connectionToken
        connection = .reconciling
        do {
            let next = try await transport.snapshot()
            guard token == connectionToken else { return }
            try validate(next)
            let nextApprovals = try await transport.approvals()
            guard token == connectionToken else { return }
            let scopeChanged = snapshot?.storageID != next.storageID || snapshot?.workspaceID != next.workspaceID
            if scopeChanged {
                selectedRunID = nil; approvalDraft = nil; output = [:]; outputBytes = [:]
                lastCommandID = nil; lastReceipt = nil; lastCommandScope = nil
                eventSequence = next.eventSequence
            } else if let selection = selectedRunID,
                      snapshot?.runs.first(where: { $0.id == selection })?.generation !=
                        next.runs.first(where: { $0.id == selection })?.generation {
                selectedRunID = nil; approvalDraft = nil
            }
            snapshot = next; approvals = next.approvals ?? nextApprovals
            for run in next.runs where run.outputStatus?.coverage == .purged {
                output.removeValue(forKey: run.id); outputBytes.removeValue(forKey: run.id)
            }
            if let draft = approvalDraft,
               !approvals.contains(where: { $0.id == draft.approvalID && $0.scope == draft.scope &&
                   $0.state == .pending && $0.expiresAt > now() }) {
                approvalDraft = nil
            }
            try await readEvents(token: token)
            guard token == connectionToken else { return }
            connection = .connected
        } catch {
            guard token == connectionToken else { return }
            failConnection(error)
        }
    }

    public func selectRun(_ runID: UUID) {
        guard connection == .connected, snapshot?.runs.contains(where: { $0.id == runID }) == true else { return }
        selectedRunID = runID
        approvalDraft = nil
    }

    public func beginApproval(_ approvalID: UUID) {
        approvalDraft = nil
        guard let approval = approvals.first(where: { $0.id == approvalID }) else { return }
        if let reason = approvalBlockReason(approval, allow: false) { errorMessage = reason; return }
        selectedRunID = approval.scope.runID
        approvalDraft = RuntimeApprovalDraft(approvalID: approval.id, scope: approval.scope)
        errorMessage = nil
    }

    public func setAnswer(questionID: String, value: String) {
        guard connection == .connected, !isSending, let draft = approvalDraft,
              let approval = approvals.first(where: { $0.id == draft.approvalID && $0.scope == draft.scope }),
              let question = approval.questions.first(where: { $0.id == questionID }), !question.secret,
              value.utf8.count <= 8_192 else { return }
        approvalDraft?.answers[questionID] = value
    }

    public func submitApproval(allow: Bool) async {
        guard let draft = approvalDraft,
              let approval = approvals.first(where: { $0.id == draft.approvalID && $0.scope == draft.scope }) else { return }
        if let reason = approvalBlockReason(approval, allow: allow) { errorMessage = reason; approvalDraft = nil; return }
        var answers: [String: String] = [:]
        if allow {
            for question in approval.questions {
                guard !question.secret, let value = draft.answers[question.id],
                      !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      question.options.isEmpty || question.options.contains(value) else {
                    errorMessage = "모든 질문에 현재 선택지로 답해야 합니다. 비밀 입력은 Mac에서 확인하세요."
                    return
                }
                answers[question.id] = value
            }
        }
        guard var command = scopedCommand(kind: .answerApproval) else { return }
        command.runID = approval.scope.runID
        command.approvalAnswer = RuntimeApprovalAnswer(approvalID: approval.id, scope: approval.scope,
                                                       allow: allow, answers: answers)
        attemptedApprovals[approval.id] = approval.scope
        approvalDraft = nil
        await send(command)
    }

    public func startTask(goal: String) async {
        let trimmed = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.utf8.count <= 4_096, !trimmed.utf8.contains(0) else {
            errorMessage = "작업 목표는 NUL 없이 1~4,096바이트로 입력하세요."; return
        }
        guard var command = scopedCommand(kind: .startTask) else { return }
        command.startTask = RuntimeStartTask(goal: trimmed)
        await send(command)
    }

    public func interruptSelectedRun() async {
        guard let selectedRunID,
              snapshot?.runs.first(where: { $0.id == selectedRunID })?.state.isActive == true,
              var command = scopedCommand(kind: .interruptRun) else { return }
        command.runID = selectedRunID
        approvalDraft = nil
        await send(command)
    }

    public func queryLastReceipt() async {
        guard connection == .connected, !isSending, let commandID = lastCommandID,
              handshake?.capabilities.contains(.receipts) == true else { return }
        let token = connectionToken
        do {
            let receipt = try await transport.queryReceipt(commandID)
            guard token == connectionToken else { return }
            guard receipt.commandID == commandID else { throw RuntimeFailure.malformed }
            lastReceipt = receipt
            statusMessage = receiptMessage(receipt, approval: false)
            errorMessage = nil
        } catch {
            guard token == connectionToken else { return }
            errorMessage = "접수 기록 조회 실패: \(failureText(error)) · 명령을 재전송하지 않았습니다."
        }
    }

    public func approvalBlockReason(_ approval: RuntimeApproval, allow: Bool = true) -> String? {
        guard connection == .connected, !isSending else { return "연결을 확인한 뒤 승인하세요." }
        guard let handshake, let snapshot else { return "현재 snapshot이 없습니다." }
        let scope = approval.scope
        guard scope.storageID == snapshot.storageID, scope.workspaceID == snapshot.workspaceID,
              scope.serviceEpoch == handshake.serviceEpoch,
              let run = snapshot.runs.first(where: { $0.id == scope.runID }),
              run.generation == scope.runGeneration, run.state == .running,
              !scope.providerSessionID.isEmpty, !scope.turnID.isEmpty, scope.approvalRevision > 0,
              scope.targetHash.count == 64, scope.targetHash.allSatisfy({ $0.isHexDigit }),
              ["item/commandExecution/requestApproval", "item/fileChange/requestApproval", "item/tool/requestUserInput"].contains(scope.method)
        else { return "승인 범위가 현재 실행과 다릅니다. Mac에서 새 승인을 확인하세요." }
        guard approval.state == .pending, approval.expiresAt > now() else { return "만료되었거나 이미 처리된 승인입니다." }
        guard attemptedApprovals[approval.id] != scope else { return "이미 결정한 승인입니다. 접수 기록을 조회하세요." }
        guard Set(approval.questions.map(\.id)).count == approval.questions.count,
              approval.questions.allSatisfy({ !$0.id.isEmpty }) else { return "잘못된 질문 형식입니다." }
        if allow && !approval.canAllow { return "이 요청은 허용할 수 없습니다." }
        if allow && approval.questions.contains(where: \.secret) { return "비밀 입력은 Mac에서 확인하세요. 모바일에 저장하지 않습니다." }
        return nil
    }

    private func scopedCommand(kind: RuntimeCommand.Kind) -> RuntimeCommand? {
        if kind != .interruptRun, snapshot?.runs.contains(where: { $0.outputStatus?.coverage == .partial || $0.outputStatus?.coverage == .unknown }) == true { return nil }
        guard connection == .connected, !isSending, let handshake, let snapshot,
              let storageID = snapshot.storageID, let workspaceID = snapshot.workspaceID,
              let revision = snapshot.revision, handshake.capabilities.contains(.syntheticExecution) else { return nil }
        return RuntimeCommand(kind: kind, storageID: storageID, serviceEpoch: handshake.serviceEpoch,
                              workspaceID: workspaceID, expectedRevision: revision)
    }

    private func send(_ command: RuntimeCommand) async {
        let token = connectionToken
        isSending = true; errorMessage = nil
        lastCommandID = command.commandID; lastReceipt = nil
        if let storageID = command.storageID, let workspaceID = command.workspaceID {
            lastCommandScope = (storageID, workspaceID)
        }
        defer { isSending = false }
        do {
            let receipt = try await transport.execute(command)
            guard token == connectionToken else { return }
            guard receipt.commandID == command.commandID,
                  command.runID == nil || receipt.runID == command.runID else { throw RuntimeFailure.malformed }
            lastReceipt = receipt
            statusMessage = receiptMessage(receipt, approval: command.kind == .answerApproval)
            if command.kind == .answerApproval, let id = command.approvalAnswer?.approvalID,
               let index = approvals.firstIndex(where: { $0.id == id }) { approvals[index].state = .decided }
        } catch {
            guard token == connectionToken else { return }
            approvalDraft = nil
            statusMessage = "결과 미확인 · 접수 기록을 조회하세요. 자동 재전송하지 않습니다."
            errorMessage = failureText(error)
            if (error as? RuntimeFailure) == .connectionLost {
                connection = .disconnected; selectedRunID = nil
            }
        }
    }

    private func receiptMessage(_ receipt: RuntimeReceipt, approval: Bool) -> String {
        if receipt.delivery == .unknown || receipt.delivery == .dispatching {
            return "전달 미확인 UNKNOWN · 접수 기록을 조회하세요. 자동 재전송하지 않습니다."
        }
        if approval { return "합성 결정만 로컬에서 관찰 · 실제 승인 미전달 · 도구 성공을 뜻하지 않습니다." }
        return "합성 접수 기록: \(receipt.delivery.rawValue) · 실제 CLI 실행·목표 완료를 뜻하지 않습니다."
    }

    private func validate(_ snapshot: RuntimeSnapshot) throws {
        guard snapshot.storageID != nil, snapshot.workspaceID != nil, snapshot.revision != nil,
              snapshot.runs.count <= 256, Set(snapshot.runs.map(\.id)).count == snapshot.runs.count else {
            throw RuntimeFailure.invalidScope
        }
    }

    private func readEvents(token: UUID) async throws {
        for _ in 0..<8 {
            let page = try await transport.events(afterSequence: eventSequence)
            guard token == connectionToken else { return }
            guard page.events.count <= 256 else { throw RuntimeFailure.payloadTooLarge }
            var cursor = eventSequence
            for event in page.events {
                guard cursor < UInt64.max, event.sequence == cursor + 1,
                      snapshot?.runs.contains(where: { $0.id == event.runID }) == true else { throw RuntimeFailure.staleRevision }
                cursor = event.sequence
                if event.kind == .approvalChanged, let approvalID = event.approvalID {
                    if approvalDraft?.approvalID == approvalID { approvalDraft = nil }
                    if let index = approvals.firstIndex(where: { $0.id == approvalID && $0.state == .pending }) {
                        approvals[index].state = .invalidated
                    }
                }
                if event.kind == .runChanged, let state = event.state, let current = snapshot,
                   let storageID = current.storageID, let workspaceID = current.workspaceID, let revision = current.revision {
                    var runs = current.runs
                    if let index = runs.firstIndex(where: { $0.id == event.runID }) { runs[index].state = state }
                    snapshot = RuntimeSnapshot(eventSequence: current.eventSequence, storageID: storageID,
                                               workspaceID: workspaceID, revision: revision, runs: runs,
                                               approvals: current.approvals)
                    if state != .running, approvalDraft?.scope.runID == event.runID { approvalDraft = nil }
                }
                if event.kind == .output, let bytes = event.bytes {
                    guard bytes.count <= RuntimeLimits.maxPayload else { throw RuntimeFailure.payloadTooLarge }
                    var tail = outputBytes[event.runID] ?? Data()
                    tail.append(bytes)
                    tail = Data(tail.suffix(Self.outputByteLimit))
                    if tail.count == Self.outputByteLimit {
                        while let first = tail.first, first & 0xC0 == 0x80 { tail.removeFirst() }
                    }
                    outputBytes[event.runID] = tail
                    var text = String(decoding: tail, as: UTF8.self)
                    // A cut in a UTF-8 scalar can add replacement bytes; keep the displayed budget exact.
                    while text.utf8.count > Self.outputByteLimit { text.removeFirst() }
                    output[event.runID] = text
                }
                if event.outputCoverage == .purged {
                    output.removeValue(forKey: event.runID); outputBytes.removeValue(forKey: event.runID)
                    statusMessage = "터미널 원문 삭제됨 · 출처 내용 확인 불가"
                }
            }
            guard page.nextSequence == cursor, !page.hasMore || cursor > eventSequence else { throw RuntimeFailure.malformed }
            eventSequence = cursor
            if !page.hasMore { return }
        }
        throw RuntimeFailure.quotaExceeded
    }

    private func failConnection(_ error: any Error) {
        connection = .disconnected; selectedRunID = nil; approvalDraft = nil
        errorMessage = failureText(error)
        statusMessage = "연결 확인 실패 · 마지막 실행 상태를 보존했습니다."
    }

    private func failureText(_ error: any Error) -> String {
        (error as? RuntimeFailure)?.rawValue ?? "합성 데이터 처리 오류"
    }
}
