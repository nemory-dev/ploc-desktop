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
            let result = withStrings([]) { args in
                withStrings(["PATH=/usr/bin:/bin", "PLOC_TEST_MODE=1", "PLOC_TEST_ROOT=\(f.project.path)", "PLOC_TEST_EXECUTABLE=\(executable.path)"]) { environment in
                    ploc_spawn_registered(f.runtime.launcher.path, executable.path, f.project.path, 500, &manifest, args, environment, &process)
                }
            }
            #expect(result == 0)
            guard result == 0 else { return }
            defer {
                for fd in [process.input_fd, process.output_fd, process.error_fd, process.ready_fd, process.gate_fd] where fd >= 0 { Darwin.close(fd) }
            }
            var ready = pollfd(fd: process.ready_fd, events: Int16(POLLIN), revents: 0)
            let readable = poll(&ready, 1, 1000)
            var byte: UInt8 = 0
            #expect(readable > 0)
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
            let timedOut = try OwnedProcess.prepareRegistered(launcher: f.runtime.launcher, executable: executable,
                directory: f.project, registration: registration, gateTimeoutMilliseconds: 50)
            #expect(try await timedOut.collect(timeout: 2).exitCode == 124)
            let abandoned = try OwnedProcess.prepareRegistered(launcher: f.runtime.launcher, executable: executable,
                directory: f.project, registration: registration)
            abandoned.abandonGate()
            #expect(try await abandoned.collect(timeout: 2).exitCode == 125)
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
