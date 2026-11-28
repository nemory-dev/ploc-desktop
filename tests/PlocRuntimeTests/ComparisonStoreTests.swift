import Darwin
import Foundation
import Testing
import PlocCore
import PlocRuntimeProtocol
@testable import PlocRuntime

struct ComparisonStoreTests {
    @Test func fixturePreparationCannotBlockAnXPCReplyOnItsCallerExecutor() async throws {
        let gate = ComparisonFixturePreparationGate()
        defer { gate.release() }
        let host = ComparisonFixturePreparationHost()
        let listener = RuntimeXPCListener(host: host, policy: .init(expectedUID: getuid(), signatureCheck: { _ in true }))
        defer { listener.invalidate() }
        let client = RuntimeXPCClient(endpoint: listener.endpoint)
        defer { client.invalidate() }
        let preparing = Task {
            defer { gate.preparationFinished() }
            try await host.prepare(gate)
        }
        let entered = await gate.waitUntilEntered()
        if !entered { try await preparing.value }
        try #require(entered)
        let result: Result<RuntimeHandshake, Error>
        do { result = .success(try await client.handshake(protocolMajor: RuntimeLimits.protocolMajor)) }
        catch { result = .failure(error) }
        #expect(!gate.returned)
        gate.release()
        try await preparing.value
        #expect(try result.get().serviceEpoch == host.epoch)
    }
    @Test func newComparisonsCannotReuseACommandIDAndCancellationKeepsItsReservedReceipts() async throws {
        let f = try await ComparisonStoreFixture(); defer { f.remove() }
        let prepared = try await f.prepare(), store = try ComparisonStore.open(directory: f.directory)
        defer { store.close() }
        var record = ComparisonRecord(plan: .init(input: prepared.input))
        let id = UUID(), hash = ComparisonDigest.hash(Data("start once".utf8))
        record.receipts = [.init(commandID: id, payloadHash: hash, acceptedRevision: 0, comparisonID: record.id, kind: .start, accepted: true)]
        _ = try store.create(record: record, prepared: prepared)
        var duplicate = ComparisonRecord(plan: .init(input: prepared.input))
        duplicate.receipts = [.init(commandID: id, payloadHash: hash, acceptedRevision: 0, comparisonID: duplicate.id, kind: .start, accepted: true)]
        #expect(throws: ComparisonStoreError.conflict) { try store.create(record: duplicate, prepared: prepared) }
        #expect(try store.comparisonIDs() == [record.id])
        record.revision = 1
        record.receipts += (0..<95).map { _ in .init(commandID: UUID(), payloadHash: hash, acceptedRevision: 1,
            comparisonID: record.id, kind: .decide, accepted: false) }
        record.receipts += (0..<32).map { _ in .init(commandID: UUID(), payloadHash: hash, acceptedRevision: 1,
            comparisonID: record.id, kind: .cancel, accepted: true) }
        try store.commit(record: record, expectedRevision: 0)
        #expect(try store.load(record.id).record.receipts.count == 128)
        record.revision = 2
        record.receipts.append(.init(commandID: UUID(), payloadHash: hash, acceptedRevision: 2,
            comparisonID: record.id, kind: .cancel, accepted: false))
        #expect(throws: ComparisonStoreError.quota) { try store.commit(record: record, expectedRevision: 1) }
        #expect(try store.load(record.id).record.receipts.count == 128)
    }

    @Test func initialControlFailureCanOnlyPublishTheOriginalReceiptAndOutputBoundsDoNotTruncate() async throws {
        let f = try await ComparisonStoreFixture(); defer { f.remove() }
        let prepared = try await f.prepare(), fault = ComparisonStoreFault()
        let store = try ComparisonStore.open(directory: f.directory, fault: fault.hit); defer { store.close() }
        var record = ComparisonRecord(plan: .init(input: prepared.input))
        let id = UUID(), hash = ComparisonDigest.hash(Data("initial".utf8))
        record.receipts = [.init(commandID: id, payloadHash: hash, acceptedRevision: 0, comparisonID: record.id, kind: .start, accepted: true)]
        fault.arm(.beforeControlRename)
        #expect(throws: (any Error).self) { try store.create(record: record, prepared: prepared) }
        #expect(store.storageBlocked)
        #expect(!FileManager.default.fileExists(atPath: f.control(record.id).path))
        try store.retryStorageOnly()
        #expect(try store.queryReceipt(id)?.payloadHash == hash)
        #expect(try store.comparisonIDs() == [record.id])
        #expect(throws: ComparisonStoreError.quota) {
            try store.appendOutput(comparisonID: record.id, slot: .codex, attemptID: record.codex.id,
                generation: record.codex.generation, sequence: 1, bytes: Data(repeating: 65, count: 32 * 1_024 + 1))
        }
        #expect(try store.output(comparisonID: record.id, slot: .codex).chunks.isEmpty)
        #expect(throws: ComparisonStoreError.quota) {
            try store.finalizeArtifact(comparisonID: record.id, slot: .codex, attemptID: record.codex.id,
                generation: record.codex.generation, response: Data(repeating: 65, count: 1_024 * 1_024 + 1))
        }
        #expect(try store.output(comparisonID: record.id, slot: .codex).response == nil)
    }

    @Test func exhaustedControlSpaceStaysBlockedAndRetryCannotBypassQuota() async throws {
        let f = try await ComparisonStoreFixture(); defer { f.remove() }
        let prepared = try await f.prepare()
        let store = try ComparisonStore.open(directory: f.directory,
            limits: .init(totalBytes: 40_000, controlReserveBytes: 1_024, newComparisonBytes: 1_024))
        defer { store.close() }
        var record = ComparisonRecord(plan: .init(input: prepared.input))
        _ = try store.create(record: record, prepared: prepared)
        record.revision = 1
        record.decisions = (0..<32).map { _ in .init(revision: 1, choice: .deferDecision, reason: String(repeating: "x", count: 4_096),
            drift: .unavailable, driftObservedAt: Date(), historicalSnapshotAcknowledged: false) }
        #expect(throws: ComparisonStoreError.quota) { try store.commit(record: record, expectedRevision: 0) }
        #expect(store.storageBlocked)
        #expect(throws: ComparisonStoreError.quota) { try store.retryStorageOnly() }
        #expect(store.storageBlocked)
        #expect(try store.load(record.id).record.revision == 0)
    }

    @Test func afterRenameFailureCannotOverwriteAnotherControlWithTheSameRevision() async throws {
        let f = try await ComparisonStoreFixture(); defer { f.remove() }
        let prepared = try await f.prepare(), fault = ComparisonStoreFault()
        let store = try ComparisonStore.open(directory: f.directory, fault: fault.hit); defer { store.close() }
        var record = ComparisonRecord(plan: .init(input: prepared.input))
        _ = try store.create(record: record, prepared: prepared)
        record.revision = 1
        record.drift = .changed
        fault.arm(.beforeControlRename)
        #expect(throws: (any Error).self) { try store.commit(record: record, expectedRevision: 0) }
        var old = try store.load(record.id)
        old.record.drift = .unavailable
        let bytes = try JSONEncoder().encode(old)
        try bytes.write(to: f.control(record.id))
        #expect(throws: ComparisonStoreError.conflict) { try store.retryStorageOnly() }
        #expect(store.storageBlocked)
        #expect(try Data(contentsOf: f.control(record.id)) == bytes)
    }

    @Test func atomicRenameCannotFollowAReplacedParentIntoAnotherDirectory() async throws {
        let f = try await ComparisonStoreFixture(); defer { f.remove() }
        let prepared = try await f.prepare(), sabotage = ComparisonDirectorySwap(root: f.root, directory: f.directory)
        let store = try ComparisonStore.open(directory: f.directory, fault: sabotage.hit); defer { store.close() }
        var record = ComparisonRecord(plan: .init(input: prepared.input))
        _ = try store.create(record: record, prepared: prepared)
        sabotage.arm()
        record.revision = 1; record.drift = .changed
        #expect(throws: (any Error).self) { try store.commit(record: record, expectedRevision: 0) }
        let copied = f.root.appendingPathComponent("outside-runs/" + record.id.uuidString.lowercased() + "/control.json")
        let control = try JSONDecoder().decode(ComparisonStoredControl.self, from: Data(contentsOf: copied))
        #expect(control.record.revision == 0)
        #expect(store.storageBlocked)
    }

    @Test func controlAtomicallyBindsRevisionReceiptAndDecisionAndRejectsStaleWriters() async throws {
        let f = try await ComparisonStoreFixture(); defer { f.remove() }
        let prepared = try await f.prepare()
        let sentinel = f.root.appendingPathComponent("runtime.sqlite")
        try Data("UNRELATED_PRIVATE_SENTINEL".utf8).write(to: sentinel)
        let store = try ComparisonStore.open(directory: f.directory); defer { store.close() }
        var record = ComparisonRecord(plan: .init(input: prepared.input))
        _ = try store.create(record: record, prepared: prepared)
        record.revision = 1
        let receipt = ComparisonReceipt(commandID: UUID(), payloadHash: ComparisonDigest.hash(Data("command".utf8)),
            acceptedRevision: 1, comparisonID: record.id, kind: .cancel, accepted: true)
        record.receipts = [receipt]
        record.decisions = [.init(revision: 1, choice: .deferDecision, reason: "합성 판단", drift: .unavailable,
            driftObservedAt: Date(), historicalSnapshotAcknowledged: false)]
        try store.commit(record: record, expectedRevision: 0)
        let loaded = try store.load(record.id)
        #expect(loaded.record.revision == 1)
        #expect(loaded.record.decisions.count == 1)
        #expect(try store.queryReceipt(receipt.commandID, payloadHash: receipt.payloadHash)?.acceptedRevision == 1)
        #expect(throws: ComparisonStoreError.conflict) { try store.queryReceipt(receipt.commandID, payloadHash: String(repeating: "a", count: 64)) }
        #expect(throws: ComparisonStoreError.conflict) { try store.commit(record: record, expectedRevision: 0) }
        #expect(!store.storageBlocked)
        #expect(try Data(contentsOf: sentinel) == Data("UNRELATED_PRIVATE_SENTINEL".utf8))
        #expect(try store.preparedInput(record.id).prompt == prepared.prompt)
    }

    @Test func frameSequenceFinalHashAndOrphanTailArePreserved() async throws {
        let f = try await ComparisonStoreFixture(); defer { f.remove() }
        let prepared = try await f.prepare(), store = try ComparisonStore.open(directory: f.directory)
        defer { store.close() }
        let record = ComparisonRecord(plan: .init(input: prepared.input))
        _ = try store.create(record: record, prepared: prepared)
        let first = Data("첫 줄\r\n".utf8), second = Data("second".utf8)
        _ = try store.appendOutput(comparisonID: record.id, slot: .codex, attemptID: record.codex.id,
            generation: record.codex.generation, sequence: 1, bytes: first)
        #expect(throws: ComparisonStoreError.conflict) {
            try store.appendOutput(comparisonID: record.id, slot: .codex, attemptID: record.codex.id,
                generation: UUID(), sequence: 2, bytes: second)
        }
        _ = try store.appendOutput(comparisonID: record.id, slot: .codex, attemptID: record.codex.id,
            generation: record.codex.generation, sequence: 2, bytes: second)
        _ = try store.finalizeArtifact(comparisonID: record.id, slot: .codex, attemptID: record.codex.id,
            generation: record.codex.generation, response: first + second)
        let output = try store.output(comparisonID: record.id, slot: .codex)
        #expect(output.chunks == first + second)
        #expect(output.response == first + second)
        #expect(!output.hasOrphanTail)
        let frameURL = f.candidate(record.id, .codex).appendingPathComponent("assistant.chunks")
        let handle = try FileHandle(forWritingTo: frameURL)
        try handle.seekToEnd(); try handle.write(contentsOf: Data("INCOMPLETE_TAIL".utf8)); try handle.close()
        #expect(try store.output(comparisonID: record.id, slot: .codex).hasOrphanTail)
        #expect(try store.output(comparisonID: record.id, slot: .codex).chunks == first + second)
        #expect(try Data(contentsOf: frameURL).suffix(15) == Data("INCOMPLETE_TAIL".utf8).suffix(15))
    }

    @Test func failuresBeforeAndAfterRenameRemainStickyAndRetryOnlyTheSameControl() async throws {
        for point in [ComparisonStoreFaultPoint.beforeControlRename, .afterControlRename, .beforeDirectorySync, .readback] {
            let f = try await ComparisonStoreFixture(); defer { f.remove() }
            let prepared = try await f.prepare(), fault = ComparisonStoreFault()
            let store = try ComparisonStore.open(directory: f.directory, fault: fault.hit); defer { store.close() }
            var record = ComparisonRecord(plan: .init(input: prepared.input))
            _ = try store.create(record: record, prepared: prepared)
            record.revision = 1
            let receipt = ComparisonReceipt(commandID: UUID(), payloadHash: ComparisonDigest.hash(Data("once".utf8)),
                acceptedRevision: 1, comparisonID: record.id, kind: .start, accepted: true)
            record.receipts = [receipt]
            fault.arm(point)
            #expect(throws: (any Error).self) { try store.commit(record: record, expectedRevision: 0) }
            #expect(store.storageBlocked)
            #expect(throws: ComparisonStoreError.storageBlocked) { try store.commit(record: record, expectedRevision: 0) }
            try store.retryStorageOnly()
            #expect(!store.storageBlocked)
            #expect(try store.queryReceipt(receipt.commandID)?.payloadHash == receipt.payloadHash)
            #expect(try store.load(record.id).record.receipts.count == 1)
        }
    }

    @Test func syncedArtifactFailureCanBeRetriedWithoutAppendingTheBytesAgain() async throws {
        let f = try await ComparisonStoreFixture(); defer { f.remove() }
        let prepared = try await f.prepare(), fault = ComparisonStoreFault()
        let store = try ComparisonStore.open(directory: f.directory, fault: fault.hit); defer { store.close() }
        let record = ComparisonRecord(plan: .init(input: prepared.input))
        _ = try store.create(record: record, prepared: prepared)
        fault.arm(.afterArtifactSync)
        #expect(throws: (any Error).self) {
            try store.appendOutput(comparisonID: record.id, slot: .claude, attemptID: record.claude.id,
                generation: record.claude.generation, sequence: 1, bytes: Data("SAVED_ONCE".utf8))
        }
        #expect(store.storageBlocked)
        #expect(try store.output(comparisonID: record.id, slot: .claude).hasOrphanTail)
        try store.retryStorageOnly()
        #expect(try store.output(comparisonID: record.id, slot: .claude).chunks == Data("SAVED_ONCE".utf8))
        #expect(try store.load(record.id).claude.sequence == 1)
    }

    @Test func writerLeaseReadOnlyAndFutureVersionsNeverResetExistingData() async throws {
        let f = try await ComparisonStoreFixture(); defer { f.remove() }
        let prepared = try await f.prepare(), store = try ComparisonStore.open(directory: f.directory)
        let record = ComparisonRecord(plan: .init(input: prepared.input))
        _ = try store.create(record: record, prepared: prepared)
        #expect(throws: (any Error).self) { try ComparisonStore.open(directory: f.directory) }
        let reader = try ComparisonStore.open(directory: f.directory, readOnly: true); defer { reader.close() }
        #expect(try reader.load(record.id).record.id == record.id)
        #expect(throws: ComparisonStoreError.readOnly) { try reader.commit(record: record, expectedRevision: 0) }
        store.close()
        let controlURL = f.control(record.id)
        var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: controlURL)) as? [String: Any])
        json["version"] = 999
        let future = try JSONSerialization.data(withJSONObject: json)
        try future.write(to: controlURL)
        let reopened = try ComparisonStore.open(directory: f.directory); defer { reopened.close() }
        #expect(throws: ComparisonStoreError.unsupportedVersion) { try reopened.load(record.id) }
        #expect(reopened.storageBlocked)
        #expect(try Data(contentsOf: controlURL) == future)
    }

    @Test func corruptRawHashBlocksAllNewJudgmentsAndCannotBeClearedByReadback() async throws {
        let f = try await ComparisonStoreFixture(); defer { f.remove() }
        let prepared = try await f.prepare(), store = try ComparisonStore.open(directory: f.directory)
        defer { store.close() }
        let record = ComparisonRecord(plan: .init(input: prepared.input))
        _ = try store.create(record: record, prepared: prepared)
        _ = try store.finalizeArtifact(comparisonID: record.id, slot: .codex, attemptID: record.codex.id,
            generation: record.codex.generation, response: Data("original".utf8))
        try Data("modified".utf8).write(to: f.candidate(record.id, .codex).appendingPathComponent("response.utf8"))
        #expect(throws: ComparisonStoreError.corrupt) { try store.load(record.id) }
        #expect(store.storageBlocked)
        #expect(throws: (any Error).self) { try store.retryStorageOnly() }
        #expect(store.storageBlocked)
    }

    @Test func rejectsSymlinkHardlinkDirectoryReplacementAndRelaxedPermissions() async throws {
        for mode in ["symlink", "hardlink", "permissions", "directory"] {
            let f = try await ComparisonStoreFixture(); defer { f.remove() }
            let prepared = try await f.prepare(), store = try ComparisonStore.open(directory: f.directory)
            defer { store.close() }
            let record = ComparisonRecord(plan: .init(input: prepared.input))
            _ = try store.create(record: record, prepared: prepared)
            let url = f.control(record.id), bytes = try Data(contentsOf: url)
            if mode == "permissions" { try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path) }
            else if mode == "directory" {
                let saved = f.root.appendingPathComponent("saved-runs")
                try FileManager.default.moveItem(at: f.directory.appendingPathComponent("runs"), to: saved)
                try FileManager.default.createSymbolicLink(at: f.directory.appendingPathComponent("runs"), withDestinationURL: saved)
            } else {
                let other = f.root.appendingPathComponent("other")
                try bytes.write(to: other)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: other.path)
                try FileManager.default.removeItem(at: url)
                if mode == "symlink" { try FileManager.default.createSymbolicLink(at: url, withDestinationURL: other) }
                else { #expect(link(other.path, url.path) == 0) }
            }
            #expect(throws: (any Error).self) { try store.load(record.id) }
            #expect(store.storageBlocked)
        }
    }

    @Test func quotaReceiptReserveAndENOSPCAreExplicitAndPreserveOldControl() async throws {
        let f = try await ComparisonStoreFixture(); defer { f.remove() }
        let prepared = try await f.prepare(), fault = ComparisonStoreFault()
        let store = try ComparisonStore.open(directory: f.directory, limits: .init(maxComparisons: 1), fault: fault.hit)
        defer { store.close() }
        var record = ComparisonRecord(plan: .init(input: prepared.input))
        _ = try store.create(record: record, prepared: prepared)
        #expect(throws: ComparisonStoreError.quota) { try store.create(record: .init(plan: .init(input: prepared.input)), prepared: prepared) }
        record.revision = 1
        record.receipts = (0..<97).map { _ in .init(commandID: UUID(), payloadHash: String(repeating: "a", count: 64),
            acceptedRevision: 1, comparisonID: record.id, kind: .decide, accepted: false) }
        #expect(throws: ComparisonStoreError.quota) { try store.commit(record: record, expectedRevision: 0) }
        record.receipts = []
        fault.arm(.beforeControlRename, code: .ENOSPC)
        #expect(throws: (any Error).self) { try store.commit(record: record, expectedRevision: 0) }
        #expect(store.storageBlocked)
        #expect(try store.load(record.id).record.revision == 0)
        try store.retryStorageOnly()
        #expect(try store.load(record.id).record.revision == 1)
    }
}

private final class ComparisonDirectorySwap: @unchecked Sendable {
    let root: URL
    let directory: URL
    private let lock = NSLock()
    private var armed = false
    init(root: URL, directory: URL) { self.root = root; self.directory = directory }
    func arm() { lock.lock(); defer { lock.unlock() }; armed = true }
    func hit(_ point: ComparisonStoreFaultPoint) throws {
        lock.lock(); defer { lock.unlock() }
        guard armed, point == .beforeControlRename else { return }
        armed = false
        let runs = directory.appendingPathComponent("runs"), outside = root.appendingPathComponent("outside-runs")
        try FileManager.default.copyItem(at: runs, to: outside)
        try FileManager.default.moveItem(at: runs, to: root.appendingPathComponent("original-runs"))
        try FileManager.default.createSymbolicLink(at: runs, withDestinationURL: outside)
    }
}

final class ComparisonStoreFault: @unchecked Sendable {
    private let lock = NSLock()
    private var point: ComparisonStoreFaultPoint?
    private var code = POSIXErrorCode.EIO
    func arm(_ point: ComparisonStoreFaultPoint, code: POSIXErrorCode = .EIO) {
        lock.lock(); defer { lock.unlock() }; self.point = point; self.code = code
    }
    func hit(_ point: ComparisonStoreFaultPoint) throws {
        lock.lock(); defer { lock.unlock() }
        if self.point == point { self.point = nil; throw POSIXError(code) }
    }
}

struct ComparisonStoreFixture: Sendable {
    // Process.waitUntilExit() blocks. Prepare repositories away from Swift's cooperative
    // executors, with one setup at a time; the tests and their engines remain concurrent.
    private static let preparationQueue = DispatchQueue(label: "dev.nemory.ploc.tests.comparison-repository")
    let root: URL
    var directory: URL { root.appendingPathComponent("Comparisons") }
    var repository: URL { root.appendingPathComponent("repo") }
    init(beforeGit: @escaping @Sendable () -> Void = {}) async throws {
        root = URL(fileURLWithPath: RuntimePath.canonical(FileManager.default.temporaryDirectory.appendingPathComponent("ploc-comparison-store-" + UUID().uuidString)))
        let fixture = self
        do {
            try Task.checkCancellation()
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                Self.preparationQueue.async {
                    continuation.resume(with: Result { try fixture.prepareRepository(beforeGit: beforeGit) })
                }
            }
            try Task.checkCancellation()
        } catch {
            remove()
            throw error
        }
    }
    private func prepareRepository(beforeGit: @Sendable () -> Void) throws {
        try FileManager.default.createDirectory(at: repository, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        beforeGit()
        try git(["init", "-q"]); try git(["config", "user.email", "synthetic@example.invalid"])
        try git(["config", "user.name", "Synthetic"]); try git(["config", "commit.gpgsign", "false"])
        try Data("send(request)\nretry(request)\n".utf8).write(to: repository.appendingPathComponent("Retry.swift"))
        try git(["add", "."]); try git(["commit", "-qm", "synthetic comparison"])
    }
    func prepare() async throws -> PreparedComparisonInput {
        try await ComparisonInputBuilder(bundleDirectory: root.appendingPathComponent("bundles"), lockDirectory: root.appendingPathComponent("locks"))
            .prepare(.init(repository: repository, paths: ["Retry.swift"], question: "중복 요청?", criteria: "인용과 실패 조건"))
    }
    func control(_ id: UUID) -> URL { directory.appendingPathComponent("runs/" + id.uuidString.lowercased() + "/control.json") }
    func candidate(_ id: UUID, _ slot: ComparisonSlot) -> URL { control(id).deletingLastPathComponent().appendingPathComponent("candidates/" + slot.rawValue) }
    func remove() { try? FileManager.default.removeItem(at: root) }
    private func git(_ args: [String]) throws {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/git"); p.arguments = args
        p.currentDirectoryURL = repository
        p.environment = ["PATH": "/usr/bin:/bin", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw AgentRuntimeError.message("합성 Git 준비 실패") }
    }
}

private final class ComparisonFixturePreparationGate: @unchecked Sendable {
    private let lock = NSLock()
    private let semaphore = DispatchSemaphore(value: 0)
    private let entry = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    private var finished = false
    var returned: Bool { lock.withLock { finished } }
    func waitUntilEntered() async -> Bool {
        var iterator = entry.stream.makeAsyncIterator()
        return await iterator.next() != nil
    }
    func preparationFinished() { entry.continuation.finish() }
    func wait() {
        entry.continuation.yield(())
        entry.continuation.finish()
        semaphore.wait()
        lock.withLock { finished = true }
    }
    func release() { semaphore.signal() }
}

private actor ComparisonFixturePreparationHost: RuntimeHost {
    nonisolated let epoch = UUID()
    func prepare(_ gate: ComparisonFixturePreparationGate) async throws {
        let fixture = try await ComparisonStoreFixture(beforeGit: { gate.wait() })
        fixture.remove()
    }
    func handshake(protocolMajor: Int) -> RuntimeHandshake { .init(serviceEpoch: epoch) }
    func health() -> RuntimeHealth { .init(serviceEpoch: epoch) }
    func execute(_ command: RuntimeCommand) throws -> RuntimeReceipt { throw RuntimeFailure.unsupported }
    func queryReceipt(_ commandID: UUID) throws -> RuntimeReceipt { throw RuntimeFailure.unsupported }
    func snapshot() throws -> RuntimeSnapshot { throw RuntimeFailure.unsupported }
    func events(after sequence: UInt64) throws -> RuntimeEventPage { throw RuntimeFailure.unsupported }
    func attachTerminal(runID: UUID) throws -> RuntimeTerminalLease { throw RuntimeFailure.unsupported }
    func releaseTerminal(leaseID: UUID) throws { throw RuntimeFailure.unsupported }
}
