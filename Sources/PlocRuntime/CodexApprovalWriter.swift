import CryptoKit
import Foundation
import PlocRuntimeProtocol

/// A synchronous, nonblocking sink owned exclusively by its provider writer.
/// Zero means would-block; positive counts are exact. Throws have uncertain delivery.
public protocol RuntimeApprovalSink: Sendable {
    func write(_ bytes: Data) throws -> Int
    func close()
}

public protocol RuntimeApprovalWriter: Sendable {
    func writeIfCurrent(_ answer: RuntimeApprovalAnswer, approval: RuntimeApproval, claimID: UUID) async -> RuntimeReceipt.Delivery
    func invalidate(runID: UUID, generation: UUID) async
}

public enum RuntimeApprovalHash {
    public static func target(method: String, canonicalParams: Data) throws -> String {
        let params = try JSONSerialization.jsonObject(with: canonicalParams)
        let bytes = try JSONSerialization.data(withJSONObject: ["method": method, "params": params], options: [.sortedKeys, .withoutEscapingSlashes])
        return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }
}

/// Headless Codex approval boundary. The same actor owns scope, queued bytes and final
/// nonblocking writes. A transport must call flush on writability, never resend a frame.
public actor CodexApprovalWriter: RuntimeApprovalWriter {
    private struct Pending {
        let approval: RuntimeApproval
        let deadline: UInt64
        let bytes: Data
        var offset: Int
        let continuation: CheckedContinuation<RuntimeReceipt.Delivery, Never>
    }
    private let sink: any RuntimeApprovalSink
    private let now: @Sendable () -> UInt64
    private var registry: CodexApprovalRegistry
    private var pending: [UUID: Pending] = [:]
    private var deadlines: [UUID: Task<Void, Never>] = [:]
    private var closed = false
    public var pendingCount: Int { pending.count }

    public init(sink: any RuntimeApprovalSink, now: @escaping @Sendable () -> UInt64 = { DispatchTime.now().uptimeNanoseconds }) {
        self.sink = sink; self.now = now; registry = CodexApprovalRegistry(now: now)
    }

    public func register(_ approval: RuntimeApproval, canonicalParams: Data) throws {
        guard !closed else { throw RuntimeFailure.notReady }
        try registry.register(approval, canonicalParams: canonicalParams)
    }

    public func writeIfCurrent(_ answer: RuntimeApprovalAnswer, approval: RuntimeApproval, claimID: UUID) async -> RuntimeReceipt.Delivery {
        guard !closed, answer.approvalID == approval.id, answer.scope == approval.scope,
              let value = registry.installed[approval.id], value.approval == approval, value.deadline > now(),
              !registry.invalidGenerations.contains(approval.scope.runGeneration), !registry.consumed.contains(approval.id),
              !answer.allow || approval.canAllow, pending.isEmpty else { return .notDispatched }
        do {
            let bytes = try registry.response(answer, installed: value)
            guard bytes.count <= 256 * 1024 else { return .notDispatched }
            registry.consumed.insert(approval.id)
            return await withCheckedContinuation { continuation in
                pending[claimID] = Pending(approval: approval, deadline: value.deadline,
                    bytes: bytes, offset: 0, continuation: continuation)
                let current = now()
                let wait = value.deadline > current ? value.deadline - current : 0
                deadlines[claimID] = Task { [weak self] in
                    do { try await Task.sleep(for: .nanoseconds(Int64(min(wait, UInt64(Int64.max))))) }
                    catch { return }
                    await self?.flush()
                }
                flush()
            }
        } catch { return .notDispatched }
    }

    public func flush() {
        for key in Array(pending.keys) {
            guard var frame = pending[key] else { continue }
            guard !closed, frame.deadline > now(), !registry.invalidGenerations.contains(frame.approval.scope.runGeneration),
                  registry.installed[frame.approval.id]?.approval == frame.approval else {
                finish(key, frame.offset == 0 ? .notDispatched : .unknown)
                if frame.offset > 0 { close() }
                continue
            }
            do {
                // No await from final scope check to syscall. Repeat the check after every would-block.
                let count = try sink.write(frame.bytes.subdata(in: frame.offset..<frame.bytes.count))
                guard count >= 0, count <= frame.bytes.count - frame.offset else { throw RuntimeFailure.connectionLost }
                frame.offset += count
                pending[key] = frame
                if frame.offset == frame.bytes.count { finish(key, .written) }
            } catch { finish(key, .unknown); close() }
        }
    }

    public func invalidate(runID: UUID, generation: UUID) {
        registry.invalidGenerations.insert(generation)
        for (id, value) in registry.installed where value.approval.scope.runID == runID && value.approval.scope.runGeneration == generation {
            registry.installed.removeValue(forKey: id)
        }
        flush()
    }

    public func close() {
        closed = true
        sink.close()
        for (id, value) in pending { finish(id, value.offset == 0 ? .notDispatched : .unknown) }
        registry.installed.removeAll()
    }

    private func finish(_ id: UUID, _ delivery: RuntimeReceipt.Delivery) {
        guard let value = pending.removeValue(forKey: id) else { return }
        deadlines.removeValue(forKey: id)?.cancel()
        registry.installed.removeValue(forKey: value.approval.id)
        value.continuation.resume(returning: delivery)
    }

}
