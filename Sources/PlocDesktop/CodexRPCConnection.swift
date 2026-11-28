import Foundation
import PlocCore

/// Bounds pending pipe data including an allowance for each queued Data object's overhead.
/// Pipe chunks wait here; stream notifications may coalesce without dropping their bytes.
/// The main actor releases the budget after parsing, including chunks already taken.
final class RPCOutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var used = 0
    private var chunks: [Data] = []
    private let limit = 12 * 1_024 * 1_024
    func append(_ data: Data) -> Bool {
        lock.lock(); defer { lock.unlock() }
        let cost = data.count + 256
        guard cost <= limit - used else { return false }
        used += cost
        chunks.append(data)
        return true
    }
    func take() -> [Data] {
        lock.lock(); defer { lock.unlock() }
        let batch = chunks
        chunks = []
        return batch
    }
    func release(_ count: Int) {
        lock.lock(); defer { lock.unlock() }
        used -= count + 256
    }
}

/// Main-actor JSON-RPC transport. Stream buffering, frame size and request wait are bounded.
@MainActor
final class CodexRPCConnection {
    private let process = Process()
    private let input = Pipe(), output = Pipe(), errorOutput = Pipe()
    private var reader: Task<Void, Never>?
    private var pending: [Int: CheckedContinuation<Data, Error>] = [:]
    private var timers: [Int: Task<Void, Never>] = [:]
    private var sequence = 0
    private var closed = false
    private var outgoing = Data()
    private var writeSource: DispatchSourceWrite?
    private var ownedGroup: Int32?
    private var launched = false
    var onMessage: (([String: Any]) -> Void)?
    var onFailure: ((String) -> Void)?
    var processID: Int32 { process.processIdentifier }

    func launch(executable: URL, arguments: [String], directory: URL, environment: [String: String]) throws {
        try CommandExecutionPolicy.validate(executable: executable, arguments: arguments)
        let buffer = RPCOutputBuffer()
        let stream = AsyncThrowingStream<Void, Error>(bufferingPolicy: .bufferingNewest(1)) { continuation in
            output.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty { continuation.finish(); return }
                guard buffer.append(data) else {
                    continuation.finish(throwing: AgentRuntimeError.message("CLI 출력 처리 한도를 초과했습니다."))
                    return
                }
                if case .terminated = continuation.yield(()) {
                    for chunk in buffer.take() { buffer.release(chunk.count) }
                }
            }
        }
        // Native stderr can contain account details. Drain it; surface typed protocol errors instead.
        errorOutput.fileHandleForReading.readabilityHandler = { handle in _ = handle.availableData }
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.environment = environment
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errorOutput
        do { try process.run(); launched = true }
        catch {
            output.fileHandleForReading.readabilityHandler = nil
            errorOutput.fileHandleForReading.readabilityHandler = nil
            throw error
        }
        let pid = process.processIdentifier
        guard pid > 0, getpgid(pid) == pid else {
            if process.isRunning { process.terminate() }
            throw AgentRuntimeError.message("Codex 전용 프로세스 그룹을 확인하지 못했습니다.")
        }
        ownedGroup = pid
        let fd = input.fileHandleForWriting.fileDescriptor
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        _ = fcntl(fd, F_SETNOSIGPIPE, 1)
        reader = Task { [weak self] in
            var framer = JSONLineFramer()
            var delivered = 0
            do {
                for try await _ in stream {
                    guard let self, !self.closed else { return }
                    let batch = buffer.take()
                    defer { for data in batch { buffer.release(data.count) } }
                    for data in batch {
                        for line in try framer.append(data) {
                            // Keep a busy output batch from monopolizing AppKit or other sessions.
                            if delivered == 32 { delivered = 0; await Task.yield() }
                            guard !self.closed else { return }
                            guard let value = try JSONSerialization.jsonObject(with: line) as? [String: Any] else {
                                throw AgentRuntimeError.message("CLI가 JSON 객체가 아닌 응답을 보냈습니다.")
                            }
                            self.receive(value)
                            delivered += 1
                        }
                    }
                }
                self?.fail("CLI 연결이 종료되었습니다. 실행 결과를 확인한 뒤 재개하세요.")
            } catch { self?.fail(error.localizedDescription) }
        }
    }

    func send(_ value: [String: Any]) throws {
        guard !closed, process.isRunning else { throw AgentRuntimeError.message("CLI 연결이 닫혔습니다.") }
        var bytes = try JSONSerialization.data(withJSONObject: value)
        bytes.append(10)
        // Only bounded control/prompt messages, never file bodies, are written to the child.
        guard bytes.count <= 256 * 1_024 else { throw AgentRuntimeError.message("CLI에 보낼 요청이 너무 큽니다.") }
        guard outgoing.count + bytes.count <= 256 * 1_024 else { throw AgentRuntimeError.message("CLI 송신 대기 한도를 초과했습니다.") }
        outgoing.append(bytes)
        try flushWrites()
        if !outgoing.isEmpty, writeSource == nil {
            let source = DispatchSource.makeWriteSource(fileDescriptor: input.fileHandleForWriting.fileDescriptor, queue: .main)
            source.setEventHandler { [weak self] in
                Task { @MainActor in
                    guard let self, !self.closed else { return }
                    do { try self.flushWrites() } catch { self.fail(error.localizedDescription) }
                }
            }
            writeSource = source
            source.resume()
        }
    }

    private func flushWrites() throws {
        while !outgoing.isEmpty {
            let count = outgoing.withUnsafeBytes { bytes in write(input.fileHandleForWriting.fileDescriptor, bytes.baseAddress, bytes.count) }
            if count > 0 { outgoing.removeFirst(count) }
            else if errno == EAGAIN || errno == EWOULDBLOCK { return }
            else if errno == EINTR { continue }
            else { throw AgentRuntimeError.message("CLI에 요청을 전송하지 못했습니다. 자동 재전송하지 않았습니다.") }
        }
        writeSource?.cancel()
        writeSource = nil
    }

    func request(_ method: String, params: [String: Any], timeout: TimeInterval = 20) async throws -> [String: Any] {
        guard !closed, process.isRunning else { throw AgentRuntimeError.message("CLI 연결이 닫혔습니다. 요청을 전송하지 않았습니다.") }
        sequence += 1
        let id = sequence
        let bytes: Data = try await withCheckedThrowingContinuation { continuation in
            pending[id] = continuation
            timers[id] = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(timeout)) } catch { return }
                self?.fail("\(method) 응답 시간이 초과되었습니다. 실행 여부를 추측해 재전송하지 않았습니다.")
            }
            do { try send(["id": id, "method": method, "params": params]) }
            catch { fail(error.localizedDescription) }
        }
        return try JSONSerialization.jsonObject(with: bytes) as? [String: Any] ?? [:]
    }

    private func receive(_ message: [String: Any]) {
        if message["method"] == nil, let id = message["id"] as? Int, let continuation = pending.removeValue(forKey: id) {
            timers.removeValue(forKey: id)?.cancel()
            if let error = message["error"] as? [String: Any] {
                continuation.resume(throwing: AgentRuntimeError.message(error["message"] as? String ?? "CLI 요청이 거절되었습니다."))
            } else {
                do { continuation.resume(returning: try JSONSerialization.data(withJSONObject: message["result"] as? [String: Any] ?? [:])) }
                catch { continuation.resume(throwing: error) }
            }
        } else { onMessage?(message) }
    }

    private func fail(_ message: String) {
        guard !closed else { return }
        closed = true
        writeSource?.cancel()
        writeSource = nil
        for timer in timers.values { timer.cancel() }
        timers.removeAll()
        let waits = pending.values
        pending.removeAll()
        for wait in waits { wait.resume(throwing: AgentRuntimeError.message(message)) }
        if process.isRunning { process.terminate() }
        onFailure?(message)
    }

    func close() async -> Bool {
        closed = true
        writeSource?.cancel()
        writeSource = nil
        reader?.cancel()
        reader = nil
        output.fileHandleForReading.readabilityHandler = nil
        errorOutput.fileHandleForReading.readabilityHandler = nil
        for timer in timers.values { timer.cancel() }
        timers.removeAll()
        let waits = pending.values
        pending.removeAll()
        for wait in waits { wait.resume(throwing: CancellationError()) }
        try? input.fileHandleForWriting.close()
        if let group = ownedGroup {
            for (signal, waits) in [(SIGTERM, 30), (SIGKILL, 40)] {
                // The parent can exit first while a tool keeps running. Check the group,
                // not just Process.isRunning, before allowing the workspace to be reused.
                if kill(-group, 0) == 0 { kill(-group, signal) }
                for _ in 0..<waits {
                    if !process.isRunning && kill(-group, 0) != 0 { break }
                    try? await Task.sleep(for: .milliseconds(20))
                }
            }
        } else if process.isRunning { process.terminate() }
        if !process.isRunning {
            try? output.fileHandleForReading.close()
            try? errorOutput.fileHandleForReading.close()
        }
        return !process.isRunning && (!launched || ownedGroup.map { kill(-$0, 0) != 0 } == true)
    }
}
