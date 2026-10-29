import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol

/// Owns PTY reads/writes and its single input lease, without a terminal emulator or UI.
/// Raw keys carry no semantic approval guarantee; this adapter registers no approvals.
actor ClaudePTYAdapter: RuntimeTerminalController {
    let process: OwnedProcess
    let context: RuntimeExecutionContext
    let cursor: ClaudeResponseCursor?
    private var lease: UUID?
    private var nextSequence: UInt64 = 1
    private var stopped = false
    private var interrupted = false
    private var retainedBytes = 0
    private var queryTail = Data()
    private var clientRequired = false
    init(process: OwnedProcess, context: RuntimeExecutionContext, cursor: ClaudeResponseCursor?) {
        self.process = process; self.context = context; self.cursor = cursor
    }
    func attach() throws -> RuntimeTerminalLease {
        guard !stopped else { throw RuntimeFailure.notReady }
        guard lease == nil else { throw RuntimeFailure.workspaceBusy }
        let id = UUID(); lease = id; nextSequence = 1
        return .init(leaseID: id)
    }
    func release(_ id: UUID) throws {
        guard lease == id else { throw RuntimeFailure.invalidScope }
        lease = nil
    }
    func validate(_ input: RuntimeTerminalInput) throws {
        guard !stopped else { throw RuntimeFailure.notReady }
        guard lease == input.leaseID else { throw RuntimeFailure.invalidScope }
        guard input.sequence == nextSequence, input.sequence < UInt64.max else { throw RuntimeFailure.conflict }
        if let bytes = input.bytes {
            guard input.size == nil, !bytes.isEmpty, bytes.count <= 65_536 else { throw RuntimeFailure.malformed }
        } else {
            guard let size = input.size, size.isValid else { throw RuntimeFailure.malformed }
        }
    }
    func deliver(_ input: RuntimeTerminalInput) -> RuntimeReceipt.Delivery {
        do { try validate(input) } catch { return .notDispatched }
        nextSequence += 1
        // No actor hop between the last lease/sequence check and nonblocking write/ioctl.
        do {
            if let size = input.size { try process.resizeTerminal(size); return .written }
            let bytes = input.bytes ?? Data()
            let count = try process.writeProviderInput(bytes)
            if count == bytes.count { return .written }
        } catch {}
        // EAGAIN/partial delivery must never queue keys for a later prompt or lease.
        stopped = true; lease = nil; _ = process.close()
        return .unknown
    }
    func run() async throws -> RuntimeExecutionResult {
        defer { stopped = true; lease = nil; _ = process.close() }
        try await context.publishTerminal(nil, .init(columns: 80, rows: 24), false)
        while true {
            try Task.checkCancellation()
            let bytes = try process.readProviderOutput()
            if !bytes.isEmpty {
                retainedBytes += bytes.count
                guard retainedBytes <= 8 * 1024 * 1024 else { throw RuntimeFailure.quotaExceeded }
                queryTail.append(bytes)
                let text = String(decoding: queryTail, as: UTF8.self)
                let query = text.range(of: "\u{1b}\\[[?>]?[0-9;]*(n|c)", options: .regularExpression) != nil
                queryTail = Data(queryTail.suffix(128))
                let required = query && lease == nil && !clientRequired
                if required { clientRequired = true }
                try await context.publishTerminal(bytes, nil, required)
            }
            if let code = try process.terminalExitCode() {
                // Drain the final bytes before reporting exit, including alternate-screen reset.
                let final = try process.readProviderOutput()
                if !final.isEmpty { try await context.publishTerminal(final, nil, false) }
                var response: String?
                var notice: String?
                if let cursor {
                    do { response = try ClaudeResponseReader.read(cursor) }
                    catch { notice = error.localizedDescription }
                } else { notice = "구조화된 Claude 응답을 확인하지 못했습니다. PTY 원문만 보존합니다." }
                return .init(stdout: Data(), stderr: Data(), exitCode: code, truncated: false,
                    interrupted: interrupted, assistantResponse: response, responseNotice: notice)
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
    func interrupt() async {
        interrupted = true; lease = nil
        for (signal, rounds) in [(SIGINT, 10), (SIGTERM, 15), (SIGKILL, 10)] {
            if !process.signalOwned(signal) { return }
            for _ in 0..<rounds {
                if stopped { return }
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
        _ = process.close()
    }
}
