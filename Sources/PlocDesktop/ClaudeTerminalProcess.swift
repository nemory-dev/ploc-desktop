import Darwin
import Foundation
import PlocCore
@preconcurrency import SwiftTerm

/// PTY state is used on MainActor. The resource holder also cleans up when the last
/// owner disappears, and closes the FD only after every dispatch source is cancelled.
private final class TerminalProcessResources: @unchecked Sendable {
    let pid: pid_t
    let fd: Int32
    let cancellations = DispatchGroup()
    var reader: DispatchSourceRead?
    var writer: DispatchSourceWrite?
    var monitor: DispatchSourceProcess?
    var reaped = false
    private(set) var ioClosed = false

    init(pid: pid_t, fd: Int32) { self.pid = pid; self.fd = fd }

    func track(_ source: any DispatchSourceProtocol) {
        cancellations.enter()
        source.setCancelHandler { [cancellations] in cancellations.leave() }
    }

    func cancelWriter() { writer?.cancel(); writer = nil }

    func closeIO() {
        guard !ioClosed else { return }
        ioClosed = true
        reader?.cancel(); reader = nil
        cancelWriter()
        cancellations.notify(queue: .main) { [fd] in close(fd) }
    }

    deinit {
        closeIO()
        monitor?.cancel()
        if !reaped {
            // Never signal the caller's group during the forkpty/setsid race.
            if getpgid(pid) == pid { kill(-pid, SIGKILL) }
            kill(pid, SIGKILL)
            DispatchQueue.global(qos: .userInitiated).async { [pid] in
                var status: Int32 = 0
                while waitpid(pid, &status, 0) < 0 && errno == EINTR {}
            }
        }
    }
}

/// Keeps SwiftTerm's forkpty and terminal emulator, but owns readiness and actual
/// nonblocking I/O. No DispatchIO/default-worker hop can hold back interactive output.
@MainActor
final class ClaudeTerminalProcess {
    private var resources: TerminalProcessResources?
    private var pendingInput = Data()
    private var inputOffset = 0
    private var exited = false
    private var notifiedExit = false
    private var failedIO = false
    private let chunkSize = 32 * 1024
    private let inputLimit = 4 * 1024 * 1024
    var onOutput: ((ArraySlice<UInt8>) -> Void)?
    var onExit: ((Int32?) -> Void)?
    var onIOFailure: (() -> Void)?
    var processID: pid_t? { resources?.pid }

    func start(executable: URL, arguments: [String], directory: URL,
               environment: [String: String], size: winsize) throws {
        try CommandExecutionPolicy.validate(executable: executable, arguments: arguments)
        precondition(resources == nil)
        var size = size
        guard let child = PseudoTerminalHelpers.fork(andExec: executable.path,
            args: [executable.path] + arguments, env: environment.map { "\($0.key)=\($0.value)" },
            currentDirectory: directory.path, desiredWindowSize: &size) else {
            throw AgentRuntimeError.message("Claude CLI 터미널을 시작하지 못했습니다.")
        }
        let resources = TerminalProcessResources(pid: child.pid, fd: child.masterFd)
        self.resources = resources
        let monitor = DispatchSource.makeProcessSource(identifier: child.pid, eventMask: .exit, queue: .main)
        resources.monitor = monitor
        monitor.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.processExited() }
        }
        let flags = fcntl(child.masterFd, F_GETFL)
        let descriptorFlags = fcntl(child.masterFd, F_GETFD)
        guard flags >= 0, descriptorFlags >= 0,
              fcntl(child.masterFd, F_SETFL, flags | O_NONBLOCK) == 0,
              fcntl(child.masterFd, F_SETFD, descriptorFlags | FD_CLOEXEC) == 0 else {
            let error = POSIXError(.init(rawValue: errno) ?? .EIO)
            failedIO = true
            resources.closeIO()
            monitor.activate()
            throw error
        }
        let reader = DispatchSource.makeReadSource(fileDescriptor: child.masterFd, queue: .main)
        resources.reader = reader
        resources.track(reader)
        reader.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.readOutput() }
        }
        reader.activate()
        // A fast child's exit can be delivered at activation. Configure the FD
        // and reader first so its final drain can never perform a blocking read.
        monitor.activate()
    }

    private func readOutput() {
        guard let resources, !resources.ioClosed else { finishIfDrained(); return }
        // Feed synchronously, with bounded work per main-queue turn. There is no
        // unbounded user-space output backlog; a busy UI backpressures the PTY.
        let start = DispatchTime.now().uptimeNanoseconds
        var bytes = [UInt8](repeating: 0, count: chunkSize)
        var remaining = 128 * 1024
        while remaining > 0 {
            let count = read(resources.fd, &bytes, min(bytes.count, remaining))
            if count > 0 {
                remaining -= count
                onOutput?(bytes.prefix(count))
            } else if count == 0 || errno == EIO {
                resources.closeIO()
                finishIfDrained()
                return
            } else if errno == EAGAIN || errno == EWOULDBLOCK {
                if exited { resources.closeIO(); finishIfDrained() }
                return
            } else if errno != EINTR {
                failIO()
                return
            }
            if DispatchTime.now().uptimeNanoseconds - start >= 4_000_000 { break }
        }
        // An exit notification can precede the last read event. Drain in bounded
        // turns before publishing exit, even if NOTE_EXIT was the first callback.
        if exited {
            DispatchQueue.main.async { [weak self] in self?.readOutput() }
        }
    }

    func send(_ data: ArraySlice<UInt8>) {
        guard let resources, !resources.ioClosed, !exited, !data.isEmpty else { return }
        guard data.count <= inputLimit - (pendingInput.count - inputOffset) else { failIO(); return }
        if inputOffset > 0 {
            pendingInput = Data(pendingInput.dropFirst(inputOffset))
            inputOffset = 0
        }
        pendingInput.append(contentsOf: data)
        writeInput()
    }

    private func writeInput() {
        guard let resources, !resources.ioClosed, !exited else { return }
        var budget = 64 * 1024
        while inputOffset < pendingInput.count, budget > 0 {
            let count = pendingInput.withUnsafeBytes { bytes in
                write(resources.fd, bytes.baseAddress!.advanced(by: inputOffset), min(budget, bytes.count - inputOffset))
            }
            if count > 0 { inputOffset += count; budget -= count }
            else if count < 0 && errno == EINTR { continue }
            else if count < 0 && (errno == EAGAIN || errno == EWOULDBLOCK) { break }
            else { failIO(); return }
        }
        if inputOffset == pendingInput.count {
            pendingInput.removeAll(keepingCapacity: false); inputOffset = 0
            resources.cancelWriter()
        } else if resources.writer == nil {
            let writer = DispatchSource.makeWriteSource(fileDescriptor: resources.fd, queue: .main)
            resources.writer = writer
            resources.track(writer)
            writer.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.writeInput() }
            }
            writer.activate()
        }
    }

    func resize(_ size: winsize) {
        guard let resources, !resources.ioClosed, !exited else { return }
        var size = size
        if PseudoTerminalHelpers.setWinSize(masterPtyDescriptor: resources.fd, windowSize: &size) != 0 { failIO() }
    }

    private func failIO() {
        guard !failedIO else { return }
        failedIO = true
        resources?.closeIO()
        pendingInput.removeAll(); inputOffset = 0
        onIOFailure?()
        finishIfDrained()
    }

    private func processExited() {
        guard let resources, !exited else { return }
        resources.monitor?.cancel(); resources.monitor = nil
        exited = true
        pendingInput.removeAll(); inputOffset = 0
        resources.cancelWriter()
        readOutput()
    }

    private func finishIfDrained() {
        guard let resources, exited, resources.ioClosed, !notifiedExit else { return }
        // Keep the leader PID reserved while the last output is still draining.
        // stop() may run between drain turns; it must never signal a reused PID.
        var status: Int32 = 0
        var result: pid_t
        repeat { result = waitpid(resources.pid, &status, WNOHANG) } while result < 0 && errno == EINTR
        if result == 0 {
            DispatchQueue.main.async { [weak self] in self?.finishIfDrained() }
            return
        }
        resources.reaped = true
        notifiedExit = true
        onExit?(failedIO || result != resources.pid ? nil : status)
    }
}
