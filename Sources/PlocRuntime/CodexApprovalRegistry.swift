import Foundation
import PlocRuntimeProtocol

/// Value state isolated by the owning provider actor. Validation and syscall never
/// cross an actor boundary. Also reused by the approval-only synthetic writer.
struct CodexApprovalRegistry {
    struct Installed {
        let approval: RuntimeApproval
        let params: Data
        let deadline: UInt64
    }
    let now: @Sendable () -> UInt64
    var installed: [UUID: Installed] = [:]
    var consumed: Set<UUID> = []
    var invalidGenerations: Set<UUID> = []
    private var context: RuntimeApprovalScope?
    init(now: @escaping @Sendable () -> UInt64) { self.now = now }

    mutating func register(_ approval: RuntimeApproval, canonicalParams: Data) throws {
        guard !invalidGenerations.contains(approval.scope.runGeneration), approval.state == .pending,
              approval.expiresAt > Date() else { throw RuntimeFailure.notReady }
        guard installed.count < 32, consumed.count < 256 else { throw RuntimeFailure.quotaExceeded }
        let methods = ["item/commandExecution/requestApproval", "item/fileChange/requestApproval",
                       "item/permissions/requestApproval", "item/tool/requestUserInput"]
        guard methods.contains(approval.scope.method), canonicalParams.count <= 65_536,
              approval.scope.targetHash == (try RuntimeApprovalHash.target(method: approval.scope.method, canonicalParams: canonicalParams)),
              let params = try JSONSerialization.jsonObject(with: canonicalParams) as? [String: Any],
              params["threadId"] as? String == approval.scope.providerSessionID,
              params["turnId"] as? String == approval.scope.turnID else { throw RuntimeFailure.invalidScope }
        if let context {
            let scope = approval.scope
            guard context.storageID == scope.storageID, context.serviceEpoch == scope.serviceEpoch,
                  context.workspaceID == scope.workspaceID, context.taskID == scope.taskID,
                  context.runID == scope.runID, context.runGeneration == scope.runGeneration,
                  context.providerConnectionGeneration == scope.providerConnectionGeneration,
                  context.providerSessionID == scope.providerSessionID, context.turnID == scope.turnID else { throw RuntimeFailure.invalidScope }
        }
        if approval.scope.method == "item/tool/requestUserInput" {
            guard let source = params["questions"] as? [[String: Any]], !source.isEmpty, source.count <= 64 else { throw RuntimeFailure.invalidScope }
            let questions = source.compactMap { value -> RuntimeInputQuestion? in
                guard let id = value["id"] as? String, let text = value["question"] as? String else { return nil }
                return .init(id: id, text: text, options: (value["options"] as? [[String: Any]] ?? []).compactMap { $0["label"] as? String }, secret: value["isSecret"] as? Bool == true)
            }
            guard questions.count == source.count, questions == approval.questions else { throw RuntimeFailure.invalidScope }
        } else if !approval.questions.isEmpty { throw RuntimeFailure.invalidScope }
        guard installed[approval.id] == nil, !consumed.contains(approval.id),
              !installed.values.contains(where: { $0.approval.scope.providerConnectionGeneration == approval.scope.providerConnectionGeneration && $0.approval.scope.wireID == approval.scope.wireID }) else {
            throw RuntimeFailure.conflict
        }
        let interval = min(600, approval.expiresAt.timeIntervalSinceNow)
        guard interval > 0 else { throw RuntimeFailure.notReady }
        let deadline = now().addingReportingOverflow(UInt64(interval * 1_000_000_000))
        guard !deadline.overflow else { throw RuntimeFailure.notReady }
        context = approval.scope
        installed[approval.id] = Installed(approval: approval, params: canonicalParams, deadline: deadline.partialValue)
    }

    func current(_ approval: RuntimeApproval) -> Bool {
        guard let value = installed[approval.id] else { return false }
        return value.approval == approval && value.deadline > now() && !invalidGenerations.contains(approval.scope.runGeneration)
    }
    mutating func invalidate(runID: UUID, generation: UUID) {
        invalidGenerations.insert(generation)
        installed = installed.filter { $0.value.approval.scope.runID != runID || $0.value.approval.scope.runGeneration != generation }
    }
    func response(_ answer: RuntimeApprovalAnswer, installed: Installed) throws -> Data {
        let params = try JSONSerialization.jsonObject(with: installed.params) as? [String: Any] ?? [:]
        var value: [String: Any] = [:]
        switch answer.scope.wireID {
        case .integer(let id): value["id"] = id
        case .string(let id): value["id"] = id
        }
        switch answer.scope.method {
        case "item/permissions/requestApproval":
            value["result"] = ["permissions": answer.allow ? (params["permissions"] as? [String: Any] ?? [:]) : [:], "scope": "turn"]
        case "item/tool/requestUserInput":
            if answer.allow {
                let questions = installed.approval.questions
                guard !questions.isEmpty, Set(answer.answers.keys) == Set(questions.map(\.id)),
                      questions.allSatisfy({ !(answer.answers[$0.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { throw RuntimeFailure.malformed }
                value["result"] = ["answers": answer.answers.mapValues { ["answers": [$0]] }]
            } else { value["error"] = ["code": -32000, "message": "User declined input"] }
        default:
            guard answer.answers.isEmpty else { throw RuntimeFailure.malformed }
            if answer.allow, let decisions = params["availableDecisions"] as? [String], !decisions.contains("accept") { throw RuntimeFailure.malformed }
            value["result"] = ["decision": answer.allow ? "accept" : "decline"]
        }
        var bytes = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
        bytes.append(10)
        return bytes
    }
}
