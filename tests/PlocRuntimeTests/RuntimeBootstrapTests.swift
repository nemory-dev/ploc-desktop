import Darwin
import Foundation
import Testing
import PlocCore
import PlocRuntimeProtocol
@testable import PlocRuntime

@Suite(.serialized)
struct RuntimeBootstrapTests {
    @Test func handshakeAndUnsupportedOperations() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let host = try RuntimeCoordinator(directory: fixture.root)
        let handshake = try await host.handshake(protocolMajor: 1)
        #expect(handshake.protocolMajor == 1)
        #expect(handshake.capabilities == [.health])
        #expect(handshake.maxPayload == 1_048_576)
        #expect(await host.health().state == .bootstrapOnly)
        await #expect(throws: RuntimeFailure.notReady) { try await host.execute(.init(kind: .startTask)) }
        await #expect(throws: RuntimeFailure.unsupported) { try await host.queryReceipt(UUID()) }
        await #expect(throws: RuntimeFailure.notReady) { try await host.snapshot() }
        await #expect(throws: RuntimeFailure.unsupported) { try await host.events(after: 0) }
        await #expect(throws: RuntimeFailure.unsupported) { try await host.attachTerminal(runID: UUID()) }
        await #expect(throws: RuntimeFailure.unsupported) { try await host.releaseTerminal(leaseID: UUID()) }
        await #expect(throws: RuntimeFailure.versionMismatch) { try await host.handshake(protocolMajor: 2) }
    }

    @Test func wireRejectsOversizeMalformedVersionAndPreHandshake() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let session = RuntimeWireSession(host: try RuntimeCoordinator(directory: fixture.root))
        let large = await session.respond(Data(repeating: 32, count: RuntimeLimits.maxPayload + 1))
        #expect(try JSONDecoder().decode(RuntimeReply.self, from: large).failure == .payloadTooLarge)
        #expect(try await session.call(Data("broken".utf8)).failure == .malformed)
        #expect(try await session.call(.init(operation: .health)).failure == .handshakeRequired)
        #expect(try await session.call(.init(protocolMajor: 2, operation: .handshake)).failure == .versionMismatch)
        #expect(try await session.call(.init(operation: .handshake)).handshake?.protocolMajor == 1)
        #expect(try await session.call(.init(operation: .health)).health?.state == .bootstrapOnly)
        #expect(try await session.call(.init(operation: .execute, command: .init(kind: .startTask))).failure == .notReady)
        #expect(try await session.call(.init(operation: .execute)).failure == .malformed)
        #expect(try await session.call(Data(repeating: 32, count: RuntimeLimits.maxPayload)).failure == .malformed)
    }

    @Test func secondWriterIsBlockedUntilFirstOwnerReleases() throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        var owner: RuntimeCoordinator? = try RuntimeCoordinator(directory: fixture.root)
        #expect(owner != nil)
        #expect(throws: (any Error).self) { _ = try RuntimeCoordinator(directory: fixture.root) }
        owner = nil
        _ = try RuntimeCoordinator(directory: fixture.root)
    }

    @Test func injectedUIDAndSignatureRejectionsNeverAdmitPeer() {
        let policy = RuntimePeerPolicy(expectedUID: getuid(), signatureCheck: { $0 == 123 })
        #expect(!policy.accepts(uid: getuid() + 1, pid: 123))
        #expect(!policy.accepts(uid: getuid(), pid: 456))
        #expect(policy.accepts(uid: getuid(), pid: 123))
    }

    @Test func anonymousXPCControlRequestsKeepInteractivePriority() async throws {
        let host = InteractivePriorityHost()
        let listener = RuntimeXPCListener(host: host, policy: .init(expectedUID: getuid(), signatureCheck: { _ in true }))
        defer { listener.invalidate() }
        let client = RuntimeXPCClient(endpoint: listener.endpoint)
        defer { client.invalidate() }
        try await Task.detached(priority: .background) { () async throws -> Void in
            #expect(try await client.handshake(protocolMajor: 1).serviceEpoch == host.epoch)
            #expect(try await client.health().serviceEpoch == host.epoch)
            await #expect(throws: RuntimeFailure.unsupported) { try await client.snapshot() }
            await #expect(throws: RuntimeFailure.unsupported) {
                try await client.execute(.init(kind: .answerApproval, runID: UUID()))
            }
            await #expect(throws: RuntimeFailure.unsupported) { try await client.queryReceipt(UUID()) }
        }.value
        let priorities = await host.priorities
        #expect(priorities.count == 5)
        #expect(priorities.allSatisfy { $0 >= .userInitiated })
    }

    @Test func anonymousXPCEchoAndRejectedConnections() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let host = try RuntimeCoordinator(directory: fixture.root)
        let listener = RuntimeXPCListener(host: host, policy: .init(expectedUID: getuid(), signatureCheck: { $0 == getpid() }))
        defer { listener.invalidate() }
        let client = RuntimeXPCClient(endpoint: listener.endpoint)
        defer { client.invalidate() }
        let first = try await client.handshake(protocolMajor: 1)
        #expect(first.serviceEpoch == host.serviceEpoch)
        #expect(try await client.health().state == .bootstrapOnly)
        await #expect(throws: RuntimeFailure.notReady) { try await client.execute(.init(kind: .startTask)) }
        await #expect(throws: RuntimeFailure.unsupported) { try await client.queryReceipt(UUID()) }
        await #expect(throws: RuntimeFailure.notReady) { try await client.snapshot() }
        await #expect(throws: RuntimeFailure.unsupported) { try await client.events(after: 0) }
        await #expect(throws: RuntimeFailure.unsupported) { try await client.attachTerminal(runID: UUID()) }
        await #expect(throws: RuntimeFailure.unsupported) { try await client.releaseTerminal(leaseID: UUID()) }
        await #expect(throws: RuntimeFailure.versionMismatch) { try await client.handshake(protocolMajor: 2) }
        await #expect(throws: RuntimeFailure.handshakeRequired) { try await client.health() }
        for policy in [RuntimePeerPolicy(expectedUID: getuid() + 1, signatureCheck: { _ in true }),
                       RuntimePeerPolicy(expectedUID: getuid(), signatureCheck: { _ in false })] {
            let rejected = RuntimeXPCListener(host: host, policy: policy)
            let denied = RuntimeXPCClient(endpoint: rejected.endpoint)
            await #expect(throws: (any Error).self) { try await denied.handshake(protocolMajor: 1) }
            denied.invalidate()
            rejected.invalidate()
            #expect(rejected.acceptedConnectionCount == 0)
        }
    }

    @Test(arguments: [OwnedProcess.Mode.stdio, .pty])
    func gateHasNoEffectsBeforeGOAndCollectsDescriptors(mode: OwnedProcess.Mode) async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let executable = try fixture.script("echo synthetic > marker\nprintf 'ready-output\\n'\n")
        try await fixture.grant([executable]) {
            let child = try OwnedProcess.prepareSynthetic(launcher: fixture.launcher, executable: executable,
                directory: fixture.root, mode: mode)
            defer { child.close() }
            let identity = child.identity
            #expect(identity.pid == identity.pgid)
            #expect(identity.pgid != getpgrp())
            #expect(identity.start == ProcessIdentity.capture(identity.pid))
            #expect(identity.uid == getuid())
            #expect(!identity.bootID.isEmpty)
            #expect(!fixture.markerExists)
            try await Task.sleep(for: .milliseconds(60))
            #expect(!fixture.markerExists)
            try child.sendGO()
            let result = try await child.collect(timeout: 3)
            #expect(result.exitCode == 0)
            #expect(String(decoding: result.stdout, as: UTF8.self).contains("ready-output"))
            #expect(fixture.markerExists)
            #expect(child.openDescriptorCount == 0)
            #expect(kill(identity.pid, 0) == -1 && errno == ESRCH)
        }
    }

    @Test func stdioTrueControlAndPTYInputEcho() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let control = URL(fileURLWithPath: "/usr/bin/true")
        let echo = try fixture.script("read value\nprintf 'received:%s\\n' \"$value\"\n")
        try await fixture.grant([control, echo]) {
            let child = try OwnedProcess.prepareSynthetic(launcher: fixture.launcher, executable: control, directory: fixture.root, mode: .stdio)
            defer { child.close() }
            try child.sendGO()
            #expect(try await child.collect(timeout: 3).exitCode == 0)
            let terminal = try OwnedProcess.prepareSynthetic(launcher: fixture.launcher, executable: echo, directory: fixture.root, mode: .pty)
            defer { terminal.close() }
            try terminal.sendGO()
            try terminal.writeInput(Data("hello-g0\n".utf8))
            let result = try await terminal.collect(timeout: 3)
            #expect(result.exitCode == 0)
            #expect(String(decoding: result.stdout, as: UTF8.self).contains("received:hello-g0"))
            #expect(terminal.openDescriptorCount == 0)
        }
    }

    @Test func explicitToolPathReachesChildWithoutCredentials() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let rg = fixture.root.appendingPathComponent("rg")
        try Data("synthetic discovery fixture; never executed".utf8).write(to: rg)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: rg.path)
        let script = try fixture.script("printf '%s\\n' \"$PATH\" \"${OPENAI_API_KEY-unset}\" \"${SSH_AUTH_SOCK-unset}\"\n")
        try await fixture.grant([script]) {
            let child = try OwnedProcess.prepareSynthetic(launcher: fixture.launcher, executable: script,
                directory: fixture.root, mode: .stdio,
                environmentSource: ["PATH": "/ambient", "OPENAI_API_KEY": "synthetic", "SSH_AUTH_SOCK": "/synthetic"],
                toolPaths: ["rg": rg.path])
            defer { child.close() }
            try child.sendGO()
            let result = try await child.collect(timeout: 3)
            #expect(result.exitCode == 0)
            #expect(String(decoding: result.stdout, as: UTF8.self)
                == fixture.root.path + ":" + RuntimeLaunchEnvironment.searchPath + "\nunset\nunset\n")
            #expect(child.openDescriptorCount == 0)
        }
    }

    @Test(arguments: [false, true])
    func gateEOFOrTimeoutNeverExecutes(timeout: Bool) async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let executable = try fixture.script("echo forbidden > marker\n")
        try await fixture.grant([executable]) {
            let child = try OwnedProcess.prepareSynthetic(launcher: fixture.launcher, executable: executable,
                directory: fixture.root, mode: .stdio, gateTimeoutMilliseconds: 150)
            defer { child.close() }
            if !timeout { child.abandonGate() }
            let result = try await child.collect(timeout: 3)
            #expect(result.exitCode == (timeout ? 124 : 125))
            #expect(!fixture.markerExists)
            #expect(child.openDescriptorCount == 0)
            #expect(kill(child.identity.pid, 0) == -1 && errno == ESRCH)
        }
    }

    @Test(arguments: ["stdio", "pty"])
    func crashedParentBeforeGONeverExecutes(mode: String) async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        _ = try fixture.script("echo forbidden > marker\n")
        let helper = fixture.binary("PlocRuntimeParentFixture")
        try await fixture.grant([helper]) {
            let result = try await BoundedCommand.run(executable: helper, arguments: [fixture.root.path, fixture.launcher.path, mode],
                directory: fixture.root, environment: ["PLOC_TEST_MODE": "1"], timeout: 5)
            #expect(result.exitCode != 0)
            let pidText = try String(contentsOf: fixture.root.appendingPathComponent("child-pid"), encoding: .utf8)
            let pid = try #require(Int32(pidText))
            for _ in 0..<100 {
                if kill(pid, 0) == -1 && errno == ESRCH { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(kill(pid, 0) == -1 && errno == ESRCH)
            #expect(!fixture.markerExists)
        }
    }

    @Test func ungrantedExecutableAndEscapingFixtureAreBlocked() throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let executable = try fixture.script("echo forbidden > marker\n")
        #expect(throws: (any Error).self) {
            _ = try OwnedProcess.prepareSynthetic(launcher: fixture.launcher, executable: executable, directory: fixture.root, mode: .stdio)
        }
        CommandExecutionPolicy.$allowedTestExecutables.withValue(Set([fixture.launcher.path, "/bin/sh"])) {
            #expect(throws: (any Error).self) {
                _ = try OwnedProcess.prepareSynthetic(launcher: fixture.launcher, executable: URL(fileURLWithPath: "/bin/sh"),
                    directory: fixture.root, mode: .stdio)
            }
        }
        #expect(!fixture.markerExists)
    }

    @Test func serviceDiagnosticHealthHasNoExecutionCapabilities() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let service = fixture.binary("PlocRuntimeService")
        try await fixture.grant([service]) {
            let result = try await BoundedCommand.run(executable: service, arguments: ["--synthetic-root", fixture.root.path, "--health"],
                directory: fixture.root, environment: ["PLOC_TEST_MODE": "1"], timeout: 5)
            #expect(result.exitCode == 0)
            let health = try JSONDecoder().decode(RuntimeHealth.self, from: Data(result.stdout.utf8))
            #expect(health.state == .bootstrapOnly)
            let handshake = try await BoundedCommand.run(executable: service, arguments: ["--synthetic-root", fixture.root.path, "--handshake"],
                directory: fixture.root, environment: ["PLOC_TEST_MODE": "1"], timeout: 5)
            #expect(handshake.exitCode == 0)
            #expect(try JSONDecoder().decode(RuntimeHandshake.self, from: Data(handshake.stdout.utf8)).capabilities == [.health])
            let owner = try RuntimeCoordinator(directory: fixture.root)
            let denied = try await BoundedCommand.run(executable: service, arguments: ["--synthetic-root", fixture.root.path, "--health"],
                directory: fixture.root, environment: ["PLOC_TEST_MODE": "1"], timeout: 5)
            #expect(denied.exitCode == 78)
            #expect(denied.stdout.isEmpty)
            #expect(await owner.health().state == .bootstrapOnly)
        }
    }

    @Test func unrelatedDescriptorDoesNotReachExecAndInputCannotBypassGO() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let original = open(fixture.root.appendingPathComponent("inheritable").path, O_CREAT | O_RDWR, 0o600)
        #expect(original >= 0)
        let sentinel = fcntl(original, F_DUPFD, 100)
        close(original)
        #expect(sentinel >= 100)
        defer { close(sentinel) }
        let executable = try fixture.script("if /bin/test -e /dev/fd/\(sentinel); then exit 91; fi\nprintf 'clean-fds\\n'\n")
        try await fixture.grant([executable]) {
            let child = try OwnedProcess.prepareSynthetic(launcher: fixture.launcher, executable: executable,
                directory: fixture.root, mode: .stdio)
            defer { child.close() }
            #expect(throws: (any Error).self) { try child.writeInput(Data("not-ready\n".utf8)) }
            try child.sendGO()
            #expect(throws: (any Error).self) { try child.sendGO() }
            #expect(try await child.collect(timeout: 3).exitCode == 0)
            #expect(child.openDescriptorCount == 0)
        }
    }

    @Test func collectionTimeoutCleansLiveChildAndDescriptors() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let executable = try fixture.script("exec /bin/sleep 30\n")
        try await fixture.grant([executable]) {
            let child = try OwnedProcess.prepareSynthetic(launcher: fixture.launcher, executable: executable, directory: fixture.root, mode: .stdio)
            defer { child.close() }
            try child.sendGO()
            await #expect(throws: (any Error).self) { try await child.collect(timeout: 0.05) }
            #expect(child.openDescriptorCount == 0)
            #expect(kill(child.identity.pid, 0) == -1 && errno == ESRCH)
        }
    }

    @Test func failedExecReportsFailureAndClosesDescriptors() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let executable = try fixture.script("echo forbidden > marker\n")
        try await fixture.grant([executable]) {
            let child = try OwnedProcess.prepareSynthetic(launcher: fixture.launcher, executable: executable, directory: fixture.root, mode: .stdio)
            defer { child.close() }
            try FileManager.default.removeItem(at: executable)
            try child.sendGO()
            #expect(try await child.collect(timeout: 3).exitCode == 127)
            #expect(!fixture.markerExists)
            #expect(child.openDescriptorCount == 0)
        }
    }

    @Test func repeatedSpawnAndSpawnFailureDoNotLeakOSDescriptors() async throws {
        // Only the selected test may use the child runner's process-wide FD table.
        let childFlag = "PLOC_RUNTIME_FD_TEST_CHILD"
        if ProcessInfo.processInfo.environment[childFlag] != "1" {
            let runner = URL(fileURLWithPath: CommandLine.arguments[0])
            let bundle = try #require(Bundle(for: RuntimeBundleToken.self).executableURL)
            // SwiftPM supplies the test framework search paths to its runner.
            var environment = ProcessInfo.processInfo.environment.filter {
                ["DYLD_FRAMEWORK_PATH", "DYLD_LIBRARY_PATH"].contains($0.key)
            }
            environment[childFlag] = "1"
            try await CommandExecutionPolicy.$allowedTestExecutables.withValue([RuntimePath.canonical(runner)]) {
                let result = try await BoundedCommand.run(executable: runner,
                    arguments: ["--test-bundle-path", bundle.path, "--testing-library", "swift-testing",
                                "--filter", "repeatedSpawnAndSpawnFailureDoNotLeakOSDescriptors"],
                    directory: FileManager.default.temporaryDirectory, environment: environment, timeout: 15, limit: 65_536)
                let output = result.stdout + result.stderr
                try #require(result.exitCode == 0 && !result.truncated, "\(output)")
                #expect(output.contains("repeatedSpawnAndSpawnFailureDoNotLeakOSDescriptors"))
                #expect(output.contains("1 test passed"))
            }
            return
        }
        let fixture = try RuntimeFixture()
        defer { fixture.remove() }
        let control = URL(fileURLWithPath: "/usr/bin/true")
        let missing = fixture.root.appendingPathComponent("missing-launcher")
        func descriptorCount() -> Int { (0..<4096).filter { fcntl(Int32($0), F_GETFD) >= 0 }.count }
        try await fixture.grant([control, missing]) {
            let before = descriptorCount()
            for mode in [OwnedProcess.Mode.stdio, .pty, .stdio, .pty] {
                #expect(throws: (any Error).self) {
                    _ = try OwnedProcess.prepareSynthetic(launcher: missing, executable: control, directory: fixture.root, mode: mode)
                }
                #expect(descriptorCount() == before, "spawn failure in \(mode)")
                let child = try OwnedProcess.prepareSynthetic(launcher: fixture.launcher, executable: control, directory: fixture.root, mode: mode)
                defer { child.close() }
                try child.sendGO()
                #expect(try await child.collect(timeout: 3).exitCode == 0)
                #expect(child.openDescriptorCount == 0)
                #expect(descriptorCount() == before, "child collection in \(mode)")
            }
        }
    }
}

private extension RuntimeWireSession {
    func call(_ data: Data) async throws -> RuntimeReply { try JSONDecoder().decode(RuntimeReply.self, from: await respond(data)) }
    func call(_ request: RuntimeRequest) async throws -> RuntimeReply { try await call(JSONEncoder().encode(request)) }
}

private final class RuntimeBundleToken: NSObject {}

struct RuntimeFixture {
    let root: URL
    init() throws {
        root = URL(fileURLWithPath: RuntimePath.canonical(FileManager.default.temporaryDirectory.appendingPathComponent("ploc-runtime-test-\(UUID())")))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    }
    var launcher: URL { binary("PlocPTYLauncher") }
    var markerExists: Bool { FileManager.default.fileExists(atPath: root.appendingPathComponent("marker").path) }
    func binary(_ name: String) -> URL {
        var directory = Bundle(for: RuntimeBundleToken.self).bundleURL.deletingLastPathComponent()
        for _ in 0..<7 {
            let candidate = directory.appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: candidate.path) { return URL(fileURLWithPath: RuntimePath.canonical(candidate)) }
            directory.deleteLastPathComponent()
        }
        return directory.appendingPathComponent(name)
    }
    func script(_ body: String) throws -> URL {
        let url = root.appendingPathComponent("child.sh")
        try Data(("#!/bin/sh\n" + body).utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }
    func grant<T>(_ executables: [URL], operation: () async throws -> T) async rethrows -> T {
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue(Set((executables + [launcher]).map { RuntimePath.canonical($0) }), operation: operation)
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}

private actor InteractivePriorityHost: RuntimeHost {
    nonisolated let epoch = UUID()
    private(set) var priorities: [TaskPriority] = []
    func handshake(protocolMajor: Int) -> RuntimeHandshake {
        priorities.append(Task.currentPriority)
        return .init(serviceEpoch: epoch)
    }
    func health() -> RuntimeHealth {
        priorities.append(Task.currentPriority)
        return .init(serviceEpoch: epoch)
    }
    func snapshot() throws -> RuntimeSnapshot {
        priorities.append(Task.currentPriority)
        throw RuntimeFailure.unsupported
    }
    func execute(_ command: RuntimeCommand) throws -> RuntimeReceipt {
        priorities.append(Task.currentPriority)
        throw RuntimeFailure.unsupported
    }
    func queryReceipt(_ commandID: UUID) throws -> RuntimeReceipt {
        priorities.append(Task.currentPriority)
        throw RuntimeFailure.unsupported
    }
    func events(after sequence: UInt64) throws -> RuntimeEventPage { throw RuntimeFailure.unsupported }
    func attachTerminal(runID: UUID) throws -> RuntimeTerminalLease { throw RuntimeFailure.unsupported }
    func releaseTerminal(leaseID: UUID) throws { throw RuntimeFailure.unsupported }
}
