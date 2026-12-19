import Darwin
import Foundation
import PlocCore
import PlocProcessSupport
import PlocRuntimeProtocol
import Testing
@testable import PlocRuntime

@Suite(.serialized) struct RegisteredManifestTests {
    @Test(arguments: ["version", "length", "uid", "reserved", "directoryInode", "executableInode", "launcherInode", "mode", "utf8", "tail"])
    func malformedManifestNeverReachesREADYOrExecutable(_ field: String) async throws {
        let f = try ConnectedWorkspaceFixture(); defer { f.remove() }
        let executable = try f.runtime.script("printf x > marker\n")
        var manifest = try registrationManifest(f, executable)
        switch field {
        case "version": manifest.version += 1
        case "length": manifest.length -= 1
        case "uid": manifest.uid += 1
        case "reserved": manifest.reserved = 1
        case "directoryInode": manifest.directory_inode += 1
        case "executableInode": manifest.executable_inode += 1
        case "launcherInode": manifest.launcher_inode += 1
        case "mode": put("--stdio", into: &manifest.mode)
        case "utf8": withUnsafeMutableBytes(of: &manifest.directory) { $0[0] = 0xff }
        default: withUnsafeMutableBytes(of: &manifest.mode) { $0[$0.count - 1] = 1 }
        }
        await f.runtime.grant([executable]) {
            var process = ploc_process()
            let spawnStarted = ContinuousClock.now
            let result = withStrings([]) { args in
                withStrings(["PATH=/usr/bin:/bin", "PLOC_TEST_MODE=1", "PLOC_TEST_ROOT=\(f.project.path)", "PLOC_TEST_EXECUTABLE=\(executable.path)"]) { environment in
                    ploc_spawn_registered(f.runtime.launcher.path, executable.path, f.project.path, 500, &manifest, args, environment, &process)
                }
            }
            let spawnFinished = ContinuousClock.now
            #expect(result == 0)
            guard result == 0 else { return }
            defer {
                for fd in [process.input_fd, process.output_fd, process.error_fd, process.ready_fd, process.gate_fd] where fd >= 0 { Darwin.close(fd) }
            }
            var ready = pollfd(fd: process.ready_fd, events: Int16(POLLIN), revents: 0)
            let pollStarted = ContinuousClock.now
            let readable = poll(&ready, 1, 1000)
            let pollError = readable < 0 ? errno : 0
            let pollFinished = ContinuousClock.now
            var byte: UInt8 = 0
            if readable <= 0 {
                // Observe before the test's cleanup SIGKILL masks the original state.
                // WNOWAIT keeps waitpid ownership and the existing timeout unchanged.
                var exit = siginfo_t()
                let probe = waitid(P_PID, id_t(process.pid), &exit, WEXITED | WNOHANG | WNOWAIT)
                let probeError = probe < 0 ? errno : 0
                Issue.record("Manifest \(field): spawn=\(spawnStarted.duration(to: spawnFinished)), beforePoll=\(spawnFinished.duration(to: pollStarted)), poll=\(pollStarted.duration(to: pollFinished)), result=\(readable), errno=\(pollError), revents=\(ready.revents), waitid=\(probe), waitErrno=\(probeError), childPID=\(exit.si_pid), childCode=\(exit.si_code), childStatus=\(exit.si_status)")
            }
            if readable > 0 { #expect(Darwin.read(process.ready_fd, &byte, 1) == 0) }
            else { _ = kill(process.pid, SIGKILL) }
            var status: Int32 = 0
            while waitpid(process.pid, &status, 0) < 0 && errno == EINTR {}
            #expect(ploc_exit_code(status) == 77)
            #expect(!FileManager.default.fileExists(atPath: f.project.appendingPathComponent("marker").path))
        }
    }
    @Test func registeredGateTimeoutAndClosedGateHaveNoEffect() async throws {
        let f = try ConnectedWorkspaceFixture(); defer { f.remove() }
        let executable = try f.runtime.script("printf x > marker\n")
        let registration = RuntimeLocalRegistration(repository: try .capture(f.project, directory: true),
            executable: try .capture(executable, directory: false), launcher: try .capture(f.runtime.launcher, directory: false), toolPaths: [:])
        try await f.runtime.grant([executable]) {
            try await expectExpiredRegisteredLauncher(f, executable)
            let abandoned = try OwnedProcess.prepareRegistered(launcher: f.runtime.launcher, executable: executable,
                directory: f.project, registration: registration)
            defer { abandoned.close() }
            abandoned.abandonGate()
            #expect(try await abandoned.collect(timeout: 2).exitCode == 125)
            #expect(abandoned.openDescriptorCount == 0)
            #expect(!FileManager.default.fileExists(atPath: f.project.appendingPathComponent("marker").path))
        }
    }
    @Test func environmentFlagsWithoutFD5CannotEnableRegisteredMode() async throws {
        let f = try ConnectedWorkspaceFixture(); defer { f.remove() }
        let executable = try f.runtime.script("printf x > marker\n")
        try await f.runtime.grant([executable]) {
            let result = try await BoundedCommand.run(executable: f.runtime.launcher,
                arguments: ["--stdio-registered", String(getpid()), "500", f.project.path, executable.path], directory: f.project,
                environment: ["PLOC_TEST_MODE": "1", "PLOC_TEST_ROOT": f.project.path, "PLOC_TEST_EXECUTABLE": executable.path])
            #expect(result.exitCode == 77)
            #expect(!FileManager.default.fileExists(atPath: f.project.appendingPathComponent("marker").path))
        }
    }
    private func registrationManifest(_ f: ConnectedWorkspaceFixture, _ executable: URL) throws -> ploc_registration_manifest {
        let directory = try RuntimeFileIdentity.capture(f.project, directory: true)
        let target = try RuntimeFileIdentity.capture(executable, directory: false)
        let launcher = try RuntimeFileIdentity.capture(f.runtime.launcher, directory: false)
        var manifest = ploc_registration_manifest()
        manifest.version = UInt32(PLOC_REGISTRATION_VERSION); manifest.length = UInt32(MemoryLayout.size(ofValue: manifest)); manifest.uid = getuid()
        manifest.directory_device = directory.device; manifest.directory_inode = directory.inode
        manifest.executable_device = target.device; manifest.executable_inode = target.inode
        manifest.launcher_device = launcher.device; manifest.launcher_inode = launcher.inode
        put(directory.path, into: &manifest.directory); put(target.path, into: &manifest.executable)
        put(launcher.path, into: &manifest.launcher); put("--stdio-registered", into: &manifest.mode)
        return manifest
    }

    private func expectExpiredRegisteredLauncher(_ f: ConnectedWorkspaceFixture, _ executable: URL) async throws {
        var manifest = try registrationManifest(f, executable)
        var process = ploc_process()
        let spawned = withStrings([]) { args in
            withStrings(["PATH=/usr/bin:/bin"]) { environment in
                ploc_spawn_registered(f.runtime.launcher.path, executable.path, f.project.path, 50, &manifest, args, environment, &process)
            }
        }
        try #require(spawned == 0)
        var reaped = false
        defer {
            // Only this unreaped direct child can be killed; its PID cannot be reused.
            if !reaped {
                if getpgid(process.pid) == process.pid { kill(-process.pid, SIGKILL) }
                kill(process.pid, SIGKILL)
                var status: Int32 = 0
                while waitpid(process.pid, &status, 0) < 0 && errno == EINTR {}
            }
            for fd in [process.input_fd, process.output_fd, process.error_fd, process.ready_fd, process.gate_fd] where fd >= 0 { Darwin.close(fd) }
        }
        // READY can remain buffered after the 50 ms gate expires. Observe that
        // ordering without reaping or assuming the parent runs within 50 ms.
        // OwnedProcess correctly requires a live identity before it permits GO.
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        var exit = siginfo_t()
        while true {
            let result = waitid(P_PID, id_t(process.pid), &exit, WEXITED | WNOHANG | WNOWAIT)
            try #require(result == 0 || errno == EINTR)
            if result == 0 && exit.si_pid == process.pid { break }
            try #require(ContinuousClock.now < deadline, "등록 launcher 종료 대기 초과")
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(exit.si_code == CLD_EXITED)
        #expect(exit.si_status == 124)
        var ready = pollfd(fd: process.ready_fd, events: Int16(POLLIN), revents: 0)
        try #require(poll(&ready, 1, 3000) > 0)
        var byte: UInt8 = 0
        #expect(Darwin.read(process.ready_fd, &byte, 1) == 1)
        #expect(byte == 82)
        #expect(getpgid(process.pid) == -1 && errno == ESRCH)
        #expect(ProcessIdentity.capture(process.pid) == nil)
        var go: UInt8 = 71
        #expect(Darwin.write(process.gate_fd, &go, 1) == -1 && errno == EPIPE)
        var status: Int32 = 0
        var waited: pid_t
        repeat { waited = waitpid(process.pid, &status, WNOHANG) } while waited < 0 && errno == EINTR
        reaped = waited == process.pid
        try #require(reaped)
        #expect(ploc_exit_code(status) == 124)
        #expect(waitpid(process.pid, &status, WNOHANG) == -1 && errno == ECHILD)
        #expect(!FileManager.default.fileExists(atPath: f.project.appendingPathComponent("marker").path))
    }

    private func put<T>(_ text: String, into field: inout T) {
        withUnsafeMutableBytes(of: &field) { buffer in
            buffer.initializeMemory(as: UInt8.self, repeating: 0)
            buffer.copyBytes(from: text.utf8)
        }
    }
    private func withStrings<T>(_ values: [String], body: (UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> T) -> T {
        var pointers = values.map { strdup($0) } + [nil]
        defer { for pointer in pointers { free(pointer) } }
        return pointers.withUnsafeMutableBufferPointer { body($0.baseAddress!) }
    }
}
