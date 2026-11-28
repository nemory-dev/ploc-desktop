import AppKit
import Foundation
import PlocCore
import Testing
@testable import PlocDesktop

private final class TerminalTestBundle: NSObject {}

@MainActor
func isolatedTerminalTest(_ name: String) async throws -> Bool {
    let childFlag = "PLOC_TERMINAL_TEST_CHILD"
    if ProcessInfo.processInfo.environment[childFlag] == name { return true }
    let runner = URL(fileURLWithPath: CommandLine.arguments[0])
    let bundle = try #require(Bundle(for: TerminalTestBundle.self).executableURL)
    var environment = ProcessInfo.processInfo.environment
    environment[childFlag] = name
    environment.removeValue(forKey: "PLOC_M1_LIVE")
    environment.removeValue(forKey: "PLOC_RUN_INTEGRATION")
    try await withFixtureExecutables([runner]) {
        let result = try await BoundedCommand.run(executable: runner,
            arguments: ["--test-bundle-path", bundle.path, "--testing-library", "swift-testing", "--filter", name],
            directory: FileManager.default.temporaryDirectory, environment: environment, timeout: 15, limit: 65_536)
        try #require(result.exitCode == 0, "\(result.stdout)\n\(result.stderr)")
        #expect(!result.truncated)
        #expect((result.stdout + result.stderr).contains(name))
        #expect((result.stdout + result.stderr).contains("1 test passed"))
    }
    return false
}

private final class DefaultWorkerGate: @unchecked Sendable {
    private let lock = NSLock()
    private let semaphore = DispatchSemaphore(value: 0)
    private var entered = 0
    private var released = false
    private var sentinel = false
    let count = ProcessInfo.processInfo.activeProcessorCount

    var state: (entered: Int, released: Bool, sentinel: Bool) {
        lock.withLock { (entered, released, sentinel) }
    }
    func block() {
        lock.withLock { entered += 1 }
        semaphore.wait()
    }
    func markSentinel() { lock.withLock { sentinel = true } }
    func release() {
        let shouldRelease = lock.withLock {
            if released { return false }
            released = true
            return true
        }
        if shouldRelease { for _ in 0..<count { semaphore.signal() } }
    }
}

@Test @MainActor func terminalOutputProgressesWhileDefaultWorkersAreOccupied() async throws {
    // Saturating the cooperative pool must not interfere with other tests in this process.
    // Reuse SwiftPM's current runner and bundle, selecting only this test in the child.
    guard try await isolatedTerminalTest("terminalOutputProgressesWhileDefaultWorkersAreOccupied") else { return }
    _ = NSApplication.shared
    try await Task(priority: .userInitiated) { @MainActor in
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let go = root.appendingPathComponent("go")
        let printed = root.appendingPathComponent("printed")
        let python = URL(fileURLWithPath: "/usr/bin/python3")
        try await withFixtureExecutables([python]) {
            let session = ClaudeTerminalSession()
            let code = """
            import pathlib,sys,time
            while not pathlib.Path(sys.argv[1]).exists(): time.sleep(.005)
            print('INTERACTIVE_OUTPUT',flush=True)
            pathlib.Path(sys.argv[2]).touch()
            time.sleep(30)
            """
            try await session.start(executable: python, arguments: ["-c", code, go.path, printed.path],
                directory: root, environment: ["TERM": "xterm-256color"])
            let gate = DefaultWorkerGate()
            let workers = (0..<gate.count).map { _ in Task.detached(priority: .medium) { gate.block() } }
            defer { gate.release() }
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 3) { gate.release() }
            do {
                let ready = Date().addingTimeInterval(1)
                while gate.state.entered < gate.count, Date() < ready {
                    try await Task.sleep(for: .milliseconds(10))
                }
                try #require(gate.state.entered == gate.count)
                DispatchQueue.global(qos: .default).async(execute: DispatchWorkItem(qos: .default, flags: .enforceQoS) { @Sendable in
                    gate.markSentinel()
                })
                try Data().write(to: go)
                let end = Date().addingTimeInterval(1.5)
                while !session.transcript.contains("INTERACTIVE_OUTPUT"), Date() < end, !gate.state.released {
                    try await Task.sleep(for: .milliseconds(10))
                }
                #expect(FileManager.default.fileExists(atPath: printed.path))
                #expect(!gate.state.released)
                #expect(!gate.state.sentinel)
                #expect(session.transcript.contains("INTERACTIVE_OUTPUT"))
            } catch {
                gate.release()
                _ = await session.stop()
                for worker in workers { await worker.value }
                throw error
            }
            gate.release()
            #expect(await session.stop())
            for worker in workers { await worker.value }
        }
    }.value
}
