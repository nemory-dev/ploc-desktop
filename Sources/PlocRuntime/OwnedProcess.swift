import Darwin
import Foundation
import PlocCore
import PlocProcessSupport
import PlocRuntimeProtocol

public struct OwnedProcessIdentity: Sendable {
    public let pid: pid_t
    public let pgid: pid_t
    public let uid: uid_t
    public let start: ProcessIdentity
    public let bootID: String
}

public struct OwnedProcessOutput: Sendable {
    public let stdout: Data
    public let stderr: Data
    public let exitCode: Int32
    public let truncated: Bool
}

/// All descriptors and waitpid ownership are protected by one mutex.
/// Synthetic and local registered preparation both stop at READY; the host persists dispatch intent before GO.
public final class OwnedProcess: @unchecked Sendable {
    public enum Mode: Sendable { case stdio, pty }
    public let identity: OwnedProcessIdentity
    private let lock = NSLock()
    private var process: ploc_process
    private var sentGO = false
    private var collecting = false
    private var reaped = false
    private var providerExitStatus: Int32?
    private var closed = false
    private init(process: ploc_process, identity: OwnedProcessIdentity) {
        self.process = process; self.identity = identity
    }

    public static func validateSyntheticRoot(_ directory: URL) throws -> URL {
        let root = URL(fileURLWithPath: RuntimePath.canonical(directory))
        let temporary = RuntimePath.canonical(FileManager.default.temporaryDirectory)
        guard root.path.hasPrefix(temporary + "/") || root.path.hasPrefix("/private/tmp/") else {
            throw AgentRuntimeError.message("G0 실행에는 임시 합성 저장소가 필요합니다.")
        }
        var info = stat()
        guard lstat(root.path, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR,
              info.st_uid == getuid(), info.st_mode & 0o077 == 0 else {
            throw AgentRuntimeError.message("합성 저장소 소유권/권한을 확인할 수 없습니다.")
        }
        return root
    }

    public static func prepareSynthetic(launcher: URL, executable: URL, arguments: [String] = [],
                                        directory: URL, mode: Mode, gateTimeoutMilliseconds: Int32 = 5000,
                                        environmentSource: [String: String]? = nil,
                                        toolPaths: [String: String] = [:]) throws -> OwnedProcess {
        try CommandExecutionPolicy.validateCLI(launcher)
        try CommandExecutionPolicy.validate(executable: executable, arguments: arguments)
        let root = try validateSyntheticRoot(directory)
        let target = RuntimePath.canonical(executable)
        let wrappedTarget: String?
        if target == "/usr/bin/sandbox-exec", arguments.count >= 3, arguments[0] == "-p" {
            let wrapped = RuntimePath.canonical(URL(fileURLWithPath: arguments[2]))
            guard wrapped.hasPrefix(root.path + "/"), arguments[2] == wrapped else { throw RuntimeFailure.invalidScope }
            wrappedTarget = wrapped
        } else { wrappedTarget = nil }
        guard (target == "/usr/bin/true" || target.hasPrefix(root.path + "/") || wrappedTarget != nil),
              gateTimeoutMilliseconds > 0, gateTimeoutMilliseconds <= 5000,
              !arguments.contains(where: { $0.utf8.contains(0) }) else {
            throw AgentRuntimeError.message("G0 합성 실행 허용 범위를 벗어났습니다.")
        }
        let bootID = try currentBootID()
        // Never forward ambient credentials, model settings, shell rc, or XCTest accidents.
        var environment: [String]
        if let environmentSource {
            environment = try RuntimeLaunchEnvironment.synthetic(source: environmentSource, root: root.path,
                                                                  executable: target, toolPaths: toolPaths)
                .sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
        } else {
            environment = ["PATH=/usr/bin:/bin:/usr/sbin:/sbin", "LANG=en_US.UTF-8", "TERM=xterm-256color",
                           "PLOC_TEST_MODE=1", "PLOC_TEST_ROOT=\(root.path)", "PLOC_TEST_EXECUTABLE=\(target)"]
        }
        if let wrappedTarget { environment.append("PLOC_TEST_WRAPPED_EXECUTABLE=\(wrappedTarget)") }
        var process = ploc_process()
        let code = withCStrings(arguments) { argv in
            withCStrings(environment) { env in
                ploc_spawn(launcher.path, target, root.path, mode == .pty ? 1 : 0, gateTimeoutMilliseconds, argv, env, &process)
            }
        }
        guard code == 0 else { throw AgentRuntimeError.message("launcher 생성 실패 (\(code)).") }
        return try finishPreparation(process, bootID: bootID)
    }

    private static func currentBootID() throws -> String {
        var boot = [CChar](repeating: 0, count: 128)
        var bootSize = boot.count
        guard sysctlbyname("kern.bootsessionuuid", &boot, &bootSize, nil, 0) == 0 else {
            throw AgentRuntimeError.message("부팅 식별자를 확인하지 못했습니다.")
        }
        return String(decoding: boot.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
    private static func finishPreparation(_ original: ploc_process, bootID: String) throws -> OwnedProcess {
        var process = original
        var ready = pollfd(fd: process.ready_fd, events: Int16(POLLIN), revents: 0)
        var byte: UInt8 = 0
        let prepared = poll(&ready, 1, 3000) > 0 && read(process.ready_fd, &byte, 1) == 1 && byte == 82
        guard prepared, getpgid(process.pid) == process.pid, let start = ProcessIdentity.capture(process.pid) else {
            // Unreaped direct child PID cannot be reused. No user process ID is accepted here.
            if getpgid(process.pid) == process.pid { kill(-process.pid, SIGKILL) }
            kill(process.pid, SIGKILL)
            var status: Int32 = 0
            while waitpid(process.pid, &status, 0) < 0 && errno == EINTR {}
            for fd in [process.input_fd, process.output_fd, process.error_fd, process.ready_fd, process.gate_fd] where fd >= 0 { Darwin.close(fd) }
            throw AgentRuntimeError.message("launcher readiness/프로세스 정체성을 확인하지 못했습니다.")
        }
        Darwin.close(process.ready_fd); process.ready_fd = -1
        let owned = OwnedProcess(process: process, identity: .init(pid: process.pid, pgid: process.pid,
            uid: getuid(), start: start, bootID: bootID))
        for fd in [process.input_fd, process.output_fd, process.error_fd] where fd >= 0 {
            guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else {
                owned.close()
                throw AgentRuntimeError.message("합성 transport descriptor 설정 실패.")
            }
        }
        return owned
    }

    static func prepareRegistered(launcher: URL, executable: URL, arguments: [String] = [], directory: URL,
                                  registration: RuntimeLocalRegistration, gateTimeoutMilliseconds: Int32 = 5000,
                                  environmentSource: [String: String] = ProcessInfo.processInfo.environment) throws -> OwnedProcess {
        try prepareLocal(launcher: launcher, executable: executable, arguments: arguments, directory: directory,
            registration: registration, gateTimeoutMilliseconds: gateTimeoutMilliseconds,
            environmentSource: environmentSource, workflowGit: false)
    }

    /// Fixed Git argv is constructed by the integration journal, never supplied by provider output.
    static func prepareWorkflowGit(launcher: URL, executable identity: RuntimeFileIdentity, arguments: [String], directory: URL) throws -> OwnedProcess {
        _ = try validateSyntheticRoot(directory)
        try identity.validate(directory: false)
        let executable = URL(fileURLWithPath: identity.path)
        let registration = try RuntimeLocalRegistration(repository: .capture(directory, directory: true, privateDirectory: true),
            executable: .capture(executable, directory: false), launcher: .capture(launcher, directory: false), toolPaths: [:])
        return try prepareLocal(launcher: launcher, executable: executable, arguments: WorkflowGit.options + arguments,
            directory: directory, registration: registration, gateTimeoutMilliseconds: 5000,
            environmentSource: [:], workflowGit: true)
    }

    private static func prepareLocal(launcher: URL, executable: URL, arguments: [String], directory: URL,
                                     registration: RuntimeLocalRegistration, gateTimeoutMilliseconds: Int32,
                                     environmentSource: [String: String], workflowGit: Bool) throws -> OwnedProcess {
        try CommandExecutionPolicy.validateCLI(launcher)
        if workflowGit {
            try CommandExecutionPolicy.validate(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: arguments, allowsSystemUtility: true)
        } else { try CommandExecutionPolicy.validate(executable: executable, arguments: arguments) }
        guard launcher.path == registration.launcher.path, executable.path == registration.executable.path,
              directory.path == registration.repository.path, gateTimeoutMilliseconds > 0, gateTimeoutMilliseconds <= 5000,
              !arguments.contains(where: { $0.utf8.contains(0) }) else { throw RuntimeFailure.invalidScope }
        try registration.validate()
        let bootID = try currentBootID()
        var manifest = ploc_registration_manifest()
        manifest.version = UInt32(PLOC_REGISTRATION_VERSION)
        manifest.length = UInt32(MemoryLayout<ploc_registration_manifest>.size)
        manifest.uid = getuid()
        manifest.directory_device = registration.repository.device; manifest.directory_inode = registration.repository.inode
        manifest.executable_device = registration.executable.device; manifest.executable_inode = registration.executable.inode
        manifest.launcher_device = registration.launcher.device; manifest.launcher_inode = registration.launcher.inode
        func string<T>(_ text: String, into field: inout T) throws {
            guard text.utf8.count < MemoryLayout<T>.size, !text.utf8.contains(0) else { throw RuntimeFailure.invalidScope }
            withUnsafeMutableBytes(of: &field) { $0.copyBytes(from: text.utf8) }
        }
        try string(directory.path, into: &manifest.directory)
        try string(executable.path, into: &manifest.executable)
        try string(launcher.path, into: &manifest.launcher)
        try string("--stdio-registered", into: &manifest.mode)
        let values = workflowGit ? WorkflowGit.environment : try RuntimeLaunchEnvironment.registered(
            source: environmentSource, directory: directory.path, toolPaths: registration.toolPaths)
        let environment = values.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
        var process = ploc_process()
        let code = withCStrings(arguments) { argv in
            withCStrings(environment) { env in
                ploc_spawn_registered(launcher.path, executable.path, directory.path, gateTimeoutMilliseconds, &manifest, argv, env, &process)
            }
        }
        guard code == 0 else { throw AgentRuntimeError.message("등록 launcher 생성 실패 (\(code)).") }
        return try finishPreparation(process, bootID: bootID)
    }

    public var openDescriptorCount: Int {
        lock.lock(); defer { lock.unlock() }
        return descriptors.filter { $0 >= 0 }.count
    }
    private var descriptors: [Int32] { [process.input_fd, process.output_fd, process.error_fd, process.ready_fd, process.gate_fd] }

    public func sendGO() throws {
        lock.lock(); defer { lock.unlock() }
        guard !closed, !sentGO, process.gate_fd >= 0, ProcessIdentity.capture(identity.pid) == identity.start,
              getpgid(identity.pid) == identity.pgid else {
            throw AgentRuntimeError.message("현재 launcher에 GO를 보낼 수 없습니다.")
        }
        var go: UInt8 = 71
        let count = Darwin.write(process.gate_fd, &go, 1)
        Darwin.close(process.gate_fd); process.gate_fd = -1
        guard count == 1 else { throw AgentRuntimeError.message("GO 전달 결과를 확인할 수 없습니다. 자동 재시도하지 않습니다.") }
        sentGO = true
    }

    public func abandonGate() {
        lock.lock(); defer { lock.unlock() }
        if process.gate_fd >= 0 { Darwin.close(process.gate_fd); process.gate_fd = -1 }
    }

    public func writeInput(_ bytes: Data) throws {
        lock.lock(); defer { lock.unlock() }
        guard !closed, sentGO, process.input_fd >= 0, bytes.count <= 65_536 else {
            throw AgentRuntimeError.message("입력 transport가 준비되지 않았거나 크기를 초과했습니다.")
        }
        let count = bytes.withUnsafeBytes { Darwin.write(process.input_fd, $0.baseAddress, $0.count) }
        guard count == bytes.count else { throw AgentRuntimeError.message("입력 일부가 전달됐을 수 있습니다. 재전송하지 않습니다.") }
    }

    /// Incremental stdio access for an exclusive headless provider owner. Never use
    /// together with collect(); each call bounds work so control/cancel can run.
    func readProviderOutput() throws -> Data {
        try lock.withLock {
            guard !closed, sentGO, !collecting else { throw RuntimeFailure.connectionLost }
            var stdout = Data(), stderr = Data(), truncated = false
            try drain(process.output_fd, into: &stdout, truncated: &truncated)
            try drain(process.error_fd, into: &stderr, truncated: &truncated)
            // Native stderr may include account information; it is intentionally discarded.
            return stdout
        }
    }

    func writeProviderInput(_ bytes: Data) throws -> Int {
        try lock.withLock {
            guard !closed, sentGO, !collecting, process.input_fd >= 0 else { throw RuntimeFailure.connectionLost }
            let count = bytes.withUnsafeBytes { Darwin.write(process.input_fd, $0.baseAddress, $0.count) }
            if count < 0, [EAGAIN, EWOULDBLOCK, EINTR].contains(errno) { return 0 }
            guard count >= 0 else { throw RuntimeFailure.connectionLost }
            return count
        }
    }

    /// EOF after one bounded print request. This does not close output or relinquish child ownership.
    func finishProviderInput() throws {
        try lock.withLock {
            guard !closed, sentGO, !collecting, process.input_fd >= 0 else { throw RuntimeFailure.connectionLost }
            Darwin.close(process.input_fd); process.input_fd = -1
        }
    }

    func providerExited() throws -> Bool {
        try lock.withLock {
            guard !closed, !collecting else { throw RuntimeFailure.connectionLost }
            if reaped { return true }
            var status: Int32 = 0
            let result = waitpid(identity.pid, &status, WNOHANG)
            if result == 0 || (result < 0 && errno == EINTR) { return false }
            guard result == identity.pid else { throw RuntimeFailure.connectionLost }
            // waitpid reaped the leader. Remaining children cannot be signalled using
            // an unverified retired PGID; the provider must keep that run UNKNOWN.
            reaped = true
            return true
        }
    }

    func resizeTerminal(_ size: RuntimeTerminalSize) throws {
        try lock.withLock {
            guard !closed, !collecting, process.input_fd >= 0, size.isValid else { throw RuntimeFailure.notReady }
            var value = winsize(ws_row: UInt16(size.rows), ws_col: UInt16(size.columns), ws_xpixel: 0, ws_ypixel: 0)
            guard ioctl(process.input_fd, TIOCSWINSZ, &value) == 0 else { throw RuntimeFailure.connectionLost }
        }
    }

    func signalOwned(_ signal: Int32) -> Bool {
        lock.withLock {
            guard !closed, !reaped, ProcessIdentity.capture(identity.pid) == identity.start,
                  getpgid(identity.pid) == identity.pgid else { return false }
            return kill(-identity.pgid, signal) == 0
        }
    }

    func terminalExitCode() throws -> Int32? {
        try lock.withLock {
            guard !closed, !collecting else { throw RuntimeFailure.connectionLost }
            if let providerExitStatus { return providerExitStatus }
            var status: Int32 = 0
            let result = waitpid(identity.pid, &status, WNOHANG)
            if result == 0 || (result < 0 && errno == EINTR) { return nil }
            guard result == identity.pid else { throw RuntimeFailure.connectionLost }
            reaped = true
            guard kill(-identity.pgid, 0) == -1, errno == ESRCH else { throw RuntimeFailure.connectionLost }
            providerExitStatus = ploc_exit_code(status)
            return providerExitStatus
        }
    }

    public func collect(timeout: TimeInterval) async throws -> OwnedProcessOutput {
        try beginCollection()
        defer { close() }
        let deadline = ContinuousClock.now.advanced(by: .seconds(timeout))
        var stdout = Data(), stderr = Data(), truncated = false
        while true {
            try Task.checkCancellation()
            let exitCode = try collectStep(stdout: &stdout, stderr: &stderr, truncated: &truncated)
            if let exitCode { return .init(stdout: stdout, stderr: stderr, exitCode: exitCode, truncated: truncated) }
            guard ContinuousClock.now < deadline else { throw AgentRuntimeError.message("합성 자식 종료 대기 시간이 초과됐습니다.") }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func beginCollection() throws {
        lock.lock(); defer { lock.unlock() }
        guard !collecting, !closed else { throw AgentRuntimeError.message("이미 수거 중이거나 닫힌 프로세스입니다.") }
        collecting = true
    }

    private func collectStep(stdout: inout Data, stderr: inout Data, truncated: inout Bool, limit: Int = 1_048_576) throws -> Int32? {
        lock.lock(); defer { lock.unlock() }
        guard !closed else { throw AgentRuntimeError.message("프로세스 소유권이 닫혔습니다.") }
        try drain(process.output_fd, into: &stdout, truncated: &truncated, limit: limit)
        try drain(process.error_fd, into: &stderr, truncated: &truncated, limit: limit)
        var status: Int32 = 0
        let result = waitpid(identity.pid, &status, WNOHANG)
        if result == 0 || (result < 0 && errno == EINTR) { return nil }
        guard result == identity.pid else { throw AgentRuntimeError.message("자식 종료 상태를 수거하지 못했습니다.") }
        reaped = true
        providerExitStatus = ploc_exit_code(status)
        try drain(process.output_fd, into: &stdout, truncated: &truncated, limit: limit)
        try drain(process.error_fd, into: &stderr, truncated: &truncated, limit: limit)
        guard kill(-identity.pgid, 0) != 0 && errno == ESRCH else {
            throw AgentRuntimeError.message("그룹에 남은 프로세스가 있습니다. 완료로 간주하지 않습니다.")
        }
        return ploc_exit_code(status)
    }

    private func drain(_ fd: Int32, into output: inout Data, truncated: inout Bool, limit: Int = 1_048_576) throws {
        guard fd >= 0 else { return }
        var bytes = [UInt8](repeating: 0, count: 16_384)
        // Bound each iteration as well as retained bytes, so a producer cannot starve timeout/cancel.
        for _ in 0..<16 {
            let count = read(fd, &bytes, bytes.count)
            if count == 0 || (count < 0 && [EAGAIN, EWOULDBLOCK, EIO].contains(errno)) { return }
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { throw AgentRuntimeError.message("합성 출력 읽기에 실패했습니다.") }
            let retained = min(count, max(0, limit - output.count))
            output.append(contentsOf: bytes.prefix(retained))
            if retained != count { truncated = true }
        }
    }

    /// Validation retains partial output on cancellation/timeout. Cleanup runs in an
    /// uncancelled task and never signals a restored PID or a reaped process group.
    func collectValidation(deadline: ContinuousClock.Instant, cancellation: WorkflowValidationCancellation,
                           validateCurrent: (@Sendable () throws -> Void)? = nil) async -> WorkflowValidationCapture {
        await Task.detached {
            var result = WorkflowValidationCapture()
            defer { self.close() }
            do {
                try self.beginCollection()
                var stopDeadline: ContinuousClock.Instant?
                var nextCurrentCheck = ContinuousClock.now
                while true {
                    if stopDeadline == nil, let validateCurrent, ContinuousClock.now >= nextCurrentCheck {
                        do { try validateCurrent() }
                        catch {
                            result.failure = "검증 대상 단계가 더 이상 현재 실행이 아니거나 현재성을 확인할 수 없습니다."
                            _ = self.signalOwned(SIGKILL)
                            stopDeadline = ContinuousClock.now.advanced(by: .milliseconds(500))
                        }
                        nextCurrentCheck = ContinuousClock.now.advanced(by: .milliseconds(100))
                    }
                    if stopDeadline == nil, cancellation.cancelled || ContinuousClock.now >= deadline {
                        result.cancelled = cancellation.cancelled
                        result.timedOut = !result.cancelled
                        _ = self.signalOwned(SIGKILL)
                        stopDeadline = ContinuousClock.now.advanced(by: .milliseconds(500))
                    }
                    if let exit = try self.collectStep(stdout: &result.stdout, stderr: &result.stderr,
                                                      truncated: &result.truncated, limit: 16_384) {
                        result.exitCode = exit; result.terminationConfirmed = true
                        return result
                    }
                    if let stopDeadline, ContinuousClock.now >= stopDeadline {
                        result.failure = "소유 프로세스 그룹의 종료를 확인하지 못했습니다."
                        return result
                    }
                    try await Task.sleep(for: .milliseconds(10))
                }
            } catch {
                result.exitCode = self.lock.withLock { self.providerExitStatus }
                result.failure = "출력 수집 또는 소유 프로세스 그룹 종료 확인에 실패했습니다."
                return result
            }
        }.value
    }

    /// Only this instance's unreaped, identity-matching child group may be signalled.
    @discardableResult public func close() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if closed { return reaped }
        for fd in descriptors where fd >= 0 { Darwin.close(fd) }
        process.input_fd = -1; process.output_fd = -1; process.error_fd = -1; process.ready_fd = -1; process.gate_fd = -1
        if !reaped {
            if ProcessIdentity.capture(identity.pid) == identity.start, getpgid(identity.pid) == identity.pgid {
                kill(-identity.pgid, SIGKILL)
            }
            var status: Int32 = 0
            // Never block indefinitely if identity or signal permission was lost.
            for _ in 0..<100 {
                let result = waitpid(identity.pid, &status, WNOHANG)
                if result == identity.pid { reaped = true; break }
                if result < 0 && errno != EINTR { break }
                usleep(5_000)
            }
        }
        closed = true
        return reaped
    }
    deinit { close() }
}

private func withCStrings<T>(_ strings: [String], body: (UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> T) -> T {
    var pointers = strings.map { strdup($0) } + [nil]
    defer { for pointer in pointers { free(pointer) } }
    return pointers.withUnsafeMutableBufferPointer { body($0.baseAddress!) }
}
