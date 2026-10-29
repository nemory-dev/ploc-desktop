import Foundation
import CryptoKit
import PlocRuntimeWire

/// No sockets, provider process, credentials, disk queue, or raw PTY input.
public actor SyntheticRuntimeTransport: RuntimeClientTransport {
    public enum DecisionOutcome: Sendable { case localOnly, unknown }
    public private(set) var executionCount = 0
    private let fixture: SyntheticClientFixture
    private let decisionOutcome: DecisionOutcome
    private let now: @Sendable () -> Date
    private var connected = false
    private var runs: [RuntimeRunSnapshot]
    private var pendingApprovals: [RuntimeApproval]
    private var revision: UInt64
    private var snapshotSequence: UInt64
    private var eventLog: [RuntimeEvent] = []
    private var receipts: [UUID: RuntimeReceipt] = [:]
    public init(fixture: SyntheticClientFixture, decisionOutcome: DecisionOutcome = .localOnly,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.fixture = fixture; self.decisionOutcome = decisionOutcome; self.now = now
        runs = fixture.snapshot.runs; pendingApprovals = fixture.snapshot.approvals ?? fixture.approvals
        revision = fixture.snapshot.revision ?? 0; snapshotSequence = fixture.snapshot.eventSequence
        if let run = runs.first, snapshotSequence < UInt64.max {
            var event = RuntimeEvent(kind: .output, runID: run.id, stream: .stdout,
                                     bytes: Data("SYNTHETIC · 로컬 fixture 출력입니다. 실제 CLI는 실행하지 않았습니다.\n".utf8))
            event.sequence = snapshotSequence + 1
            eventLog.append(event)
        }
    }
    public func connect() async throws -> RuntimeHandshake {
        connected = true
        return RuntimeHandshake(serviceEpoch: fixture.handshake.serviceEpoch, schemaMajor: fixture.handshake.schemaMajor,
                                capabilities: fixture.handshake.capabilities)
    }
    public func snapshot() async throws -> RuntimeSnapshot {
        try requireConnection()
        guard let storageID = fixture.snapshot.storageID, let workspaceID = fixture.snapshot.workspaceID else {
            throw RuntimeFailure.invalidScope
        }
        return RuntimeSnapshot(eventSequence: snapshotSequence, storageID: storageID, workspaceID: workspaceID,
                               revision: revision, runs: runs, approvals: pendingApprovals)
    }
    public func approvals() async throws -> [RuntimeApproval] { try requireConnection(); return pendingApprovals }
    public func events(afterSequence: UInt64) async throws -> RuntimeEventPage {
        try requireConnection()
        guard afterSequence <= latestSequence else { throw RuntimeFailure.staleRevision }
        let remaining = eventLog.filter { $0.sequence > afterSequence }
        let page = Array(remaining.prefix(128))
        return RuntimeEventPage(nextSequence: page.last?.sequence ?? afterSequence,
                                events: page, hasMore: remaining.count > page.count)
    }
    public func execute(_ command: RuntimeCommand) async throws -> RuntimeReceipt {
        try requireConnection()
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let payload = try encoder.encode(command)
        guard payload.count <= RuntimeLimits.maxPayload else { throw RuntimeFailure.payloadTooLarge }
        let hash = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        if let receipt = receipts[command.commandID] {
            guard receipt.payloadHash == hash else { throw RuntimeFailure.conflict }
            return receipt
        }
        guard command.storageID == fixture.snapshot.storageID,
              command.workspaceID == fixture.snapshot.workspaceID else { throw RuntimeFailure.invalidScope }
        guard command.serviceEpoch == fixture.handshake.serviceEpoch else { throw RuntimeFailure.staleEpoch }
        guard command.expectedRevision == revision else { throw RuntimeFailure.staleRevision }
        guard receipts.count < 128, eventLog.count < 1_020,
              revision < UInt64.max, latestSequence < UInt64.max - 3 else { throw RuntimeFailure.quotaExceeded }
        let runID: UUID
        switch command.kind {
        case .answerApproval:
            guard let answer = command.approvalAnswer,
                  let index = pendingApprovals.firstIndex(where: { $0.id == answer.approvalID }) else { throw RuntimeFailure.notFound }
            let approval = pendingApprovals[index]
            let scope = approval.scope
            guard answer.scope == scope, command.runID == scope.runID,
                  scope.storageID == command.storageID, scope.workspaceID == command.workspaceID,
                  scope.serviceEpoch == command.serviceEpoch,
                  runs.contains(where: { $0.id == scope.runID && $0.generation == scope.runGeneration && $0.state == .running }),
                  approval.expiresAt > now() else { throw RuntimeFailure.invalidScope }
            guard approval.state == .pending else { throw RuntimeFailure.conflict }
            if answer.allow {
                guard approval.canAllow, !approval.questions.contains(where: \.secret),
                      Set(answer.answers.keys) == Set(approval.questions.map(\.id)),
                      approval.questions.allSatisfy({ question in
                          guard let value = answer.answers[question.id] else { return false }
                          return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                            (question.options.isEmpty || question.options.contains(value))
                      }) else { throw RuntimeFailure.malformed }
            } else if !answer.answers.isEmpty { throw RuntimeFailure.malformed }
            pendingApprovals[index].state = .decided
            runID = scope.runID
            append(RuntimeEvent(kind: .approvalChanged, runID: runID, approvalID: approval.id))
        case .interruptRun:
            guard let requestedID = command.runID,
                  let index = runs.firstIndex(where: { $0.id == requestedID && $0.state.isActive }) else { throw RuntimeFailure.invalidScope }
            runID = requestedID
            runs[index].state = .interrupted
            for index in pendingApprovals.indices where pendingApprovals[index].scope.runID == runID {
                pendingApprovals[index].state = .invalidated
            }
            append(RuntimeEvent(kind: .runChanged, runID: runID, state: .interrupted))
        case .startTask:
            guard let goal = command.startTask?.goal.trimmingCharacters(in: .whitespacesAndNewlines),
                  !goal.isEmpty, goal.utf8.count <= 4_096, !goal.utf8.contains(0) else { throw RuntimeFailure.malformed }
            guard !runs.contains(where: { $0.state.isActive }) else { throw RuntimeFailure.workspaceBusy }
            guard runs.count < 256 else { throw RuntimeFailure.quotaExceeded }
            var run = RuntimeRunSnapshot(commandID: command.commandID, goal: goal)
            run.state = .running
            runs.append(run); runID = run.id
            append(RuntimeEvent(kind: .runChanged, runID: runID, state: .running))
            append(RuntimeEvent(kind: .output, runID: runID, stream: .stdout,
                                bytes: Data("SYNTHETIC · 입력한 목표를 메모리에 기록했습니다. CLI·모델 호출은 없습니다.\n".utf8)))
        default:
            throw RuntimeFailure.unsupported
        }
        revision += 1; snapshotSequence = latestSequence; executionCount += 1
        let receipt = RuntimeReceipt(commandID: command.commandID, payloadHash: hash, acceptedRevision: revision,
                                     runID: runID, delivery: decisionOutcome == .unknown ? .unknown : .notDispatched,
                                     eventSequence: latestSequence, approvalID: command.approvalAnswer?.approvalID)
        receipts[command.commandID] = receipt
        return receipt
    }
    public func queryReceipt(_ commandID: UUID) async throws -> RuntimeReceipt {
        try requireConnection()
        guard let receipt = receipts[commandID] else { throw RuntimeFailure.notFound }
        return receipt
    }
    public func disconnect() async { connected = false }

    private var latestSequence: UInt64 { eventLog.last?.sequence ?? snapshotSequence }
    private func append(_ event: RuntimeEvent) {
        var event = event; event.sequence = latestSequence + 1; eventLog.append(event)
    }
    private func requireConnection() throws { if !connected { throw RuntimeFailure.connectionLost } }
}
