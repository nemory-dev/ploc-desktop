import Darwin
import Foundation
import PlocCore

/// Shell-free, bounded Git commands with isolated global/system configuration.
/// Callers hold the common-directory lease and validate the local configuration before mutation.
enum WorkflowGit {
    static let options = ["--no-optional-locks", "--no-pager", "--literal-pathspecs",
        "-c", "core.hooksPath=/dev/null", "-c", "core.fsmonitor=false", "-c", "core.attributesFile=/dev/null",
        "-c", "core.autocrlf=false", "-c", "core.safecrlf=false", "-c", "core.splitIndex=false",
        "-c", "submodule.recurse=false", "-c", "gc.auto=0", "-c", "maintenance.auto=false",
        "-c", "commit.gpgSign=false", "-c", "diff.algorithm=myers", "-c", "merge.renames=false"]
    static let environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C", "GIT_CONFIG_NOSYSTEM": "1",
        "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_TERMINAL_PROMPT": "0", "GIT_NO_REPLACE_OBJECTS": "1"]
    /// macOS /usr/bin/git is a hard-linked xcrun shim. Pin the selected Git binary
    /// instead of weakening the registered launcher's single-link executable rule.
    static func mutationExecutable() async throws -> RuntimeFileIdentity {
        let path = try await text(["--exec-path"], at: URL(fileURLWithPath: "/private/tmp"))
        guard path.hasPrefix("/"), !path.contains("\n") else { throw WorkflowArtifactError.invalidBinding }
        let executable = URL(fileURLWithPath: path).appendingPathComponent("git").resolvingSymlinksInPath()
        return try .capture(executable, directory: false)
    }
    static func run(_ args: [String], at directory: URL, environment: [String: String] = [:]) async throws -> WorkflowGitResult {
        try Task.checkCancellation()
        let executable = URL(fileURLWithPath: "/usr/bin/git")
        try CommandExecutionPolicy.validate(executable: executable, arguments: options + args, allowsSystemUtility: true)
        var env = Self.environment
        env.merge(environment) { _, new in new }
        return try await WorkflowGitProcess.run(arguments: options + args, directory: directory, environment: env, limit: 2_097_152)
    }
    static func checked(_ args: [String], at directory: URL, environment: [String: String] = [:]) async throws {
        let result = try await run(args, at: directory, environment: environment)
        guard result.exitCode == 0 else { throw WorkflowArtifactError.incomplete }
    }
    static func text(_ args: [String], at directory: URL, environment: [String: String] = [:], trim: Bool = true) async throws -> String {
        let result = try await run(args, at: directory, environment: environment)
        guard result.exitCode == 0 else { throw WorkflowArtifactError.incomplete }
        let value = try result.text()
        return trim ? value.trimmingCharacters(in: .newlines) : value
    }
    static func oid(_ args: [String], at directory: URL, environment: [String: String] = [:]) async throws -> String {
        let value = try await text(args, at: directory, environment: environment)
        guard validOID(value) else { throw WorkflowArtifactError.incomplete }; return value
    }
    static func validOID(_ value: String) -> Bool {
        [40, 64].contains(value.utf8.count) && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}

struct WorkflowGitResult: Sendable {
    let stdout: Data
    let stderr: Data
    let exitCode: Int32
    var errorText: String { String(decoding: stderr.prefix(4_096), as: UTF8.self) }
    func text() throws -> String {
        guard let value = String(data: stdout, encoding: .utf8) else { throw AgentRuntimeError.message("UTF-8로 표현할 수 없는 Git 경로·출력은 지원하지 않습니다. 원문은 변경하지 않았습니다.") }
        return value
    }
}

private final class WorkflowGitCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func cancel() { lock.lock(); value = true; lock.unlock() }
    var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return value }
}

enum WorkflowGitProcess {
    static func run(arguments: [String], directory: URL, environment: [String: String], limit: Int) async throws -> WorkflowGitResult {
        let cancellation = WorkflowGitCancellation()
        return try await withTaskCancellationHandler {
            try await Task.detached(priority: .userInitiated) {
                let process = Process(), output = Pipe(), errors = Pipe()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
                process.arguments = arguments; process.currentDirectoryURL = directory; process.environment = environment
                process.standardInput = FileHandle.nullDevice; process.standardOutput = output; process.standardError = errors
                guard !cancellation.cancelled else { throw CancellationError() }
                try process.run()
                let outFD = output.fileHandleForReading.fileDescriptor, errFD = errors.fileHandleForReading.fileDescriptor
                defer { try? output.fileHandleForReading.close(); try? errors.fileHandleForReading.close() }
                _ = fcntl(outFD, F_SETFL, O_NONBLOCK); _ = fcntl(errFD, F_SETFL, O_NONBLOCK)
                var out = Data(), err = Data(), truncated = false
                func drain(_ fd: Int32, into data: inout Data) {
                    var bytes = [UInt8](repeating: 0, count: 16_384)
                    while true {
                        let count = read(fd, &bytes, bytes.count)
                        guard count > 0 else { break }
                        let remaining = max(0, limit - data.count)
                        data.append(contentsOf: bytes.prefix(min(count, remaining)))
                        if count > remaining { truncated = true }
                    }
                }
                let deadline = Date().addingTimeInterval(30)
                var failure: Error?
                while true {
                    drain(outFD, into: &out); drain(errFD, into: &err)
                    if !process.isRunning { break }
                    if cancellation.cancelled || Date() >= deadline || truncated {
                        failure = cancellation.cancelled ? CancellationError() : AgentRuntimeError.message(truncated ? "Git 출력 수집 한도를 초과했습니다. 부분 패치를 사용하지 않았습니다." : "Git 작업 시간이 초과되었습니다. 기존 경로를 보존했습니다.")
                        if process.isRunning { process.terminate() }
                        let grace = Date().addingTimeInterval(0.3)
                        while process.isRunning && Date() < grace { try await Task.sleep(for: .milliseconds(10)) }
                        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                        process.waitUntilExit(); break
                    }
                    try await Task.sleep(for: .milliseconds(10))
                }
                drain(outFD, into: &out); drain(errFD, into: &err)
                if let failure { throw failure }
                guard !truncated else { throw AgentRuntimeError.message("Git 출력 수집 한도를 초과했습니다. 부분 패치를 사용하지 않았습니다.") }
                return WorkflowGitResult(stdout: out, stderr: err, exitCode: process.terminationStatus)
            }.value
        } onCancel: { cancellation.cancel() }
    }
}
