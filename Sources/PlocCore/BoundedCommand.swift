import Darwin
import Foundation

public struct CommandResult: Sendable {
    public let stdout: String
    public let stderr: String
    public let exitCode: Int32
    public let truncated: Bool
}

private final class CommandCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    func cancel() { lock.lock(); cancelled = true; lock.unlock() }
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
}

/// Short read-only commands only. All arguments are passed directly, without a shell.
public enum BoundedCommand {
    public static func run(executable: URL, arguments: [String], directory: URL,
                           environment: [String: String]? = nil, timeout: TimeInterval = 15,
                           limit: Int = 2 * 1_024 * 1_024) async throws -> CommandResult {
        // Check before Task.detached, which does not inherit task-local fixture grants.
        try CommandExecutionPolicy.validate(executable: executable, arguments: arguments, allowsSystemUtility: true)
        let cancellation = CommandCancellation()
        return try await withTaskCancellationHandler {
            try await Task.detached(priority: .userInitiated) {
                let process = Process()
                let stdout = Pipe(), stderr = Pipe()
                process.executableURL = executable
                process.arguments = arguments
                process.currentDirectoryURL = directory
                process.environment = environment ?? CLIConfiguration.environment(directory: directory.path)
                process.standardInput = FileHandle.nullDevice
                process.standardOutput = stdout
                process.standardError = stderr
                try process.run()
                defer {
                    try? stdout.fileHandleForReading.close()
                    try? stderr.fileHandleForReading.close()
                }
                let outFD = stdout.fileHandleForReading.fileDescriptor
                let errFD = stderr.fileHandleForReading.fileDescriptor
                _ = fcntl(outFD, F_SETFL, O_NONBLOCK)
                _ = fcntl(errFD, F_SETFL, O_NONBLOCK)
                var out = Data(), err = Data(), truncated = false
                let deadline = Date().addingTimeInterval(timeout)
                var failure: Error?
                func drain(_ fd: Int32, into value: inout Data) {
                    var bytes = [UInt8](repeating: 0, count: 16_384)
                    while true {
                        let count = read(fd, &bytes, bytes.count)
                        guard count > 0 else { break }
                        let remaining = max(0, limit - value.count)
                        value.append(contentsOf: bytes.prefix(min(count, remaining)))
                        if count > remaining { truncated = true }
                    }
                }
                while true {
                    drain(outFD, into: &out)
                    drain(errFD, into: &err)
                    if !process.isRunning { break }
                    if cancellation.isCancelled || Date() >= deadline {
                        failure = cancellation.isCancelled ? CancellationError()
                            : AgentRuntimeError.message("명령 응답 시간이 초과되었습니다. 자동 재시도하지 않았습니다.")
                        // Only signal this Process while it still owns its live child PID.
                        if process.isRunning { process.terminate() }
                        let grace = Date().addingTimeInterval(0.3)
                        while process.isRunning && Date() < grace { try await Task.sleep(for: .milliseconds(10)) }
                        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                        process.waitUntilExit()
                        break
                    }
                    try await Task.sleep(for: .milliseconds(10))
                }
                drain(outFD, into: &out)
                drain(errFD, into: &err)
                if let failure { throw failure }
                return CommandResult(stdout: String(decoding: out, as: UTF8.self), stderr: String(decoding: err, as: UTF8.self),
                                     exitCode: process.terminationStatus, truncated: truncated)
            }.value
        } onCancel: { cancellation.cancel() }
    }
}
