import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol

public enum WorkflowValidationError: Error, Equatable { case invalidRegistration, invalidBinding, incomplete, busy, changedInput }
public enum WorkflowValidationOutcome: String, Codable, Sendable { case passed, failed, timedOut, cancelled }
public enum WorkflowValidationState: String, Codable, Sendable { case intent, prepared, running, finished }
enum WorkflowValidationCheckpoint: Sendable { case activeSaved, intentSaved, childPrepared, beforeGO, afterGO, beforeResult, resultSaved }

/// App-registered command; callers of run() cannot supply argv, environment, cwd or timeout.
public struct WorkflowValidationCommand: Codable, Equatable, Sendable {
    public let id: String
    public let executable: URL
    public let arguments: [String]
    public let workingDirectory: String
    public let environment: [String: String]
    public let timeout: TimeInterval
    public init(id: String, executable: URL, arguments: [String] = [], workingDirectory: String = ".",
                environment: [String: String] = [:], timeout: TimeInterval) {
        self.id = id; self.executable = executable; self.arguments = arguments; self.workingDirectory = workingDirectory
        self.environment = environment; self.timeout = timeout
    }
    func validate() throws {
        guard !id.isEmpty, id.utf8.count <= 128, !id.contains("\0"),
              workingDirectory == "." || Self.safePath(workingDirectory),
              arguments.count <= 64, arguments.reduce(0, { $0 + $1.utf8.count }) <= 8192,
              arguments.allSatisfy({ !$0.contains("\0") }),
              timeout.isFinite, timeout > 0, timeout <= 3600,
              environment.keys.allSatisfy({ ["LANG", "LC_ALL", "LC_CTYPE"].contains($0) }),
              environment.values.allSatisfy({ !$0.contains("\0") && $0.utf8.count <= 128 })
        else { throw WorkflowValidationError.invalidRegistration }
    }
    static func safePath(_ path: String) -> Bool {
        !path.isEmpty && !path.hasPrefix("/") && !path.contains("\0") && !path.contains("\\") &&
        path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { !$0.isEmpty && ![".", "..", ".git"].contains(String($0)) }
    }
}

public struct WorkflowValidationProcess: Codable, Equatable, Sendable {
    public let pid: Int32
    public let pgid: Int32
    public let uid: UInt32
    public let startSeconds: UInt64
    public let startMicroseconds: UInt64
    public let bootID: String
    init(_ identity: OwnedProcessIdentity) {
        pid = identity.pid; pgid = identity.pgid; uid = identity.uid
        startSeconds = identity.start.startSeconds; startMicroseconds = identity.start.startMicroseconds; bootID = identity.bootID
    }
}

public typealias WorkflowValidationResult = WorkflowValidationRunResult<WorkflowCodeArtifact>

public struct WorkflowValidationRunResult<Target: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
    public let id: UUID
    public let artifact: Target
    public let validationID: String
    public let commandDigest: String
    public let executable: URL
    public let arguments: [String]
    public let directory: URL
    public let environment: [String: String]
    public let timeout: TimeInterval
    public let startedAt: Date
    public let finishedAt: Date
    public let process: WorkflowValidationProcess?
    public let outcome: WorkflowValidationOutcome
    public let timedOut: Bool
    public let cancelled: Bool
    public let exitCode: Int32?
    public let terminationConfirmed: Bool
    public let stdout: Data
    public let stderr: Data
    public let truncated: Bool
    public let failure: String?
}

extension WorkflowValidationRunResult where Target == WorkflowCodeArtifact {
    /// Raw exit zero is retained above even when mutation/truncation/cancellation fails the gate.
    public var evidence: WorkflowValidationEvidence {
        .init(attemptID: artifact.attemptID, targetDigest: artifact.reference.digest, validationID: validationID,
              source: .synthetic, exitCode: outcome == .passed && terminationConfirmed && !timedOut && !cancelled && !truncated && failure == nil ? exitCode : nil,
              timedOut: timedOut)
    }
}

struct WorkflowValidationInput: Sendable {
    struct File: Sendable { let path: String; let bytes: Data; let executable: Bool }
    let artifact: WorkflowValidationTarget
    let files: [File]
    func materialize(at directory: URL) throws {
        try RuntimeStoragePolicy.privateDirectory(directory)
        for file in files {
            guard WorkflowValidationCommand.safePath(file.path) else { throw WorkflowValidationError.changedInput }
            let url = directory.appendingPathComponent(file.path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            guard !(try RuntimeStoragePolicy.exists(url)) else { throw WorkflowValidationError.changedInput }
            try file.bytes.write(to: url, options: .withoutOverwriting)
            try FileManager.default.setAttributes([.posixPermissions: file.executable ? 0o700 : 0o600], ofItemAtPath: url.path)
        }
        try validate(at: directory)
    }
    func validate(at directory: URL) throws {
        for file in files {
            let url = directory.appendingPathComponent(file.path)
            guard url.path == RuntimePath.canonical(url) else { throw WorkflowValidationError.changedInput }
            let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else { throw WorkflowValidationError.changedInput }
            defer { Darwin.close(fd) }
            var info = stat()
            guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(), info.st_nlink == 1,
                  info.st_size == file.bytes.count, info.st_mode & 0o077 == 0,
                  (info.st_mode & 0o100 != 0) == file.executable else { throw WorkflowValidationError.changedInput }
            let bytes = try FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: file.bytes.count + 1) ?? Data()
            guard bytes == file.bytes else { throw WorkflowValidationError.changedInput }
        }
    }
}

final class WorkflowValidationCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func cancel() { lock.withLock { value = true } }
    var cancelled: Bool { lock.withLock { value } }
}
struct WorkflowValidationCapture: Sendable {
    var stdout = Data(), stderr = Data()
    var exitCode: Int32?
    var truncated = false, timedOut = false, cancelled = false, terminationConfirmed = false
    var failure: String?
}

/// Synthetic only. Results are durable evidence, never automatic workflow completion.
public actor WorkflowValidationRunner {
    struct RegisteredCommand: Codable, Equatable, Sendable {
        let command: WorkflowValidationCommand
        let executable: RuntimeFileIdentity
        let digest: String
    }
    /// Shared by runner registration and the read-only preregistration preview.
    static func registeredCommand(_ command: WorkflowValidationCommand) throws -> RegisteredCommand {
        try command.validate()
        _ = try OwnedProcess.validateSyntheticRoot(command.executable.deletingLastPathComponent())
        let identity = try RuntimeFileIdentity.capture(command.executable, directory: false)
        return try .init(command: command, executable: identity, digest: WorkflowRegistration.digest(identity))
    }
    private struct Registration: Codable, Equatable, Sendable {
        let project: WorkflowProject
        let plan: WorkflowPlanVersion
        let commands: [RegisteredCommand]
        var e2eCommand: RegisteredCommand? = nil
        let launcher: RuntimeFileIdentity
        let launcherDigest: String
        let root: RuntimeFileIdentity
        let locks: RuntimeFileIdentity
        var digest: String { get throws { try WorkflowDigest.hash(WorkflowDigest.encode(self)) } }
    }
    struct Record: Codable, Equatable, Sendable {
        let id: UUID
        let artifact: WorkflowValidationTarget
        let validationID: String
        let registrationDigest: String
        let startedAt: Date
        var state: WorkflowValidationState = .intent
        var process: WorkflowValidationProcess?
        var result: WorkflowValidationRunResult<WorkflowValidationTarget>?
        var resultDigest: String?
    }
    private struct ActiveRun: Codable { let id: UUID? }
    private let registration: Registration
    private var busy = false
    private var activeID: UUID?
    private var activeState: WorkflowValidationState?
    private var root: URL { URL(fileURLWithPath: registration.root.path) }
    private let checkpoint: @Sendable (WorkflowValidationCheckpoint) throws -> Void
    private init(_ registration: Registration, checkpoint: @escaping @Sendable (WorkflowValidationCheckpoint) throws -> Void) {
        self.registration = registration; self.checkpoint = checkpoint
    }

    public static func openSynthetic(project: WorkflowProject, plan: WorkflowPlanVersion, commands: [WorkflowValidationCommand],
                                     launcher: URL, directory: URL, lockDirectory: URL,
                                     e2eCommand: WorkflowValidationCommand? = nil) throws -> WorkflowValidationRunner {
        try openSynthetic(project: project, plan: plan, commands: commands, launcher: launcher,
                          directory: directory, lockDirectory: lockDirectory, e2eCommand: e2eCommand, checkpoint: { _ in })
    }
    static func openSynthetic(project: WorkflowProject, plan: WorkflowPlanVersion, commands: [WorkflowValidationCommand],
                              launcher: URL, directory: URL, lockDirectory: URL,
                              e2eCommand: WorkflowValidationCommand? = nil,
                              checkpoint: @escaping @Sendable (WorkflowValidationCheckpoint) throws -> Void) throws -> WorkflowValidationRunner {
        guard project.isSynthetic else { throw WorkflowAdapterError.actualGateClosed }
        try project.validate(); try plan.validate()
        let temporary = RuntimePath.canonical(FileManager.default.temporaryDirectory)
        let repository = project.repositoryIdentity
        func syntheticPath(_ url: URL) -> Bool {
            url.isFileURL && url.path == RuntimePath.canonical(url) &&
            (url.path.hasPrefix(temporary + "/") || url.path.hasPrefix("/private/tmp/"))
        }
        guard syntheticPath(directory), syntheticPath(lockDirectory),
              repository == RuntimePath.canonical(URL(fileURLWithPath: repository)),
              directory.path != repository, !directory.path.hasPrefix(repository + "/"), !repository.hasPrefix(directory.path + "/"),
              directory.path != lockDirectory.path, !lockDirectory.path.hasPrefix(directory.path + "/"),
              commands.count > 0, commands.count <= 32, Set(commands.map(\.id)).count == commands.count
        else { throw WorkflowValidationError.invalidRegistration }
        _ = try OwnedProcess.validateSyntheticRoot(URL(fileURLWithPath: repository))
        try RuntimeStoragePolicy.privateDirectory(directory); try RuntimeStoragePolicy.privateDirectory(lockDirectory)
        _ = try OwnedProcess.validateSyntheticRoot(directory)
        _ = try OwnedProcess.validateSyntheticRoot(lockDirectory)
        let lease = try WorkspaceLease(directory: directory, lockDirectory: lockDirectory); defer { lease.release() }
        let pinned = try commands.sorted { $0.id < $1.id }.map { command in
            try registeredCommand(command)
        }
        let launcherIdentity = try RuntimeFileIdentity.capture(launcher, directory: false)
        var registration = try Registration(project: project, plan: plan, commands: pinned, launcher: launcherIdentity,
            launcherDigest: WorkflowRegistration.digest(launcherIdentity), root: .capture(directory, directory: true, privateDirectory: true),
            locks: .capture(lockDirectory, directory: true, privateDirectory: true))
        if let command = e2eCommand {
            try command.validate()
            guard !commands.contains(where: { $0.id == command.id }) else { throw WorkflowValidationError.invalidRegistration }
            _ = try OwnedProcess.validateSyntheticRoot(command.executable.deletingLastPathComponent())
            let identity = try RuntimeFileIdentity.capture(command.executable, directory: false)
            registration.e2eCommand = try .init(command: command, executable: identity, digest: WorkflowRegistration.digest(identity))
        }
        let file = directory.appendingPathComponent("registration.json")
        if try RuntimeStoragePolicy.exists(file) {
            guard try RuntimeStoragePolicy.read(Registration.self, at: file) == registration else { throw WorkflowValidationError.invalidRegistration }
        } else {
            try RuntimeStoragePolicy.write(registration, at: file)
            try RuntimeStoragePolicy.write(ActiveRun(id: nil), at: directory.appendingPathComponent("active.json"))
        }
        return WorkflowValidationRunner(registration, checkpoint: checkpoint)
    }

    public func state(id: UUID) throws -> WorkflowValidationState? {
        if activeID == id { return activeState }
        let file = recordFile(id)
        guard try RuntimeStoragePolicy.exists(file) else { return nil }
        return try read(id).state
    }
    public func recovery(id: UUID, artifact: WorkflowCodeArtifact, validationID: String) throws -> WorkflowValidationRecoverySnapshot {
        try recover(id: id, target: .code(artifact), validationID: validationID).mapArtifact { try $0.code() }
    }
    public func recovery(id: UUID, candidate: WorkflowCandidateValidationTarget, validationID: String) throws -> WorkflowCandidateValidationRecovery {
        try recover(id: id, target: .candidate(candidate), validationID: validationID).mapArtifact { try $0.candidate() }
    }
    public func confirmTermination(_ snapshot: WorkflowValidationRecoverySnapshot,
                                   confirmation: WorkflowTerminationConfirmation) throws -> WorkflowValidationRelease {
        try confirm(snapshot.mapArtifact(WorkflowValidationTarget.code), confirmation: confirmation).mapArtifact { try $0.code() }
    }
    public func confirmTermination(_ snapshot: WorkflowCandidateValidationRecovery,
                                   confirmation: WorkflowTerminationConfirmation) throws -> WorkflowCandidateValidationRelease {
        try confirm(snapshot.mapArtifact(WorkflowValidationTarget.candidate), confirmation: confirmation).mapArtifact { try $0.candidate() }
    }
    public func terminationRelease(id: UUID) throws -> WorkflowValidationRelease? {
        try release(id: id)?.mapArtifact { try $0.code() }
    }
    public func candidateTerminationRelease(id: UUID) throws -> WorkflowCandidateValidationRelease? {
        try release(id: id)?.mapArtifact { try $0.candidate() }
    }
    private func recover(id: UUID, target: WorkflowValidationTarget, validationID: String) throws -> WorkflowValidationRecovery<WorkflowValidationTarget> {
        guard !busy else { throw WorkflowValidationError.busy }
        try validateRegistration()
        let lease = try WorkspaceLease(directory: root, lockDirectory: URL(fileURLWithPath: registration.locks.path))
        defer { lease.release() }
        return try recoverySnapshot(id: id, artifact: target, validationID: validationID)
    }
    /// Called only after an explicit local human confirmation. It neither signals a restored
    /// process nor converts missing/partial output into a successful validation result.
    private func confirm(_ snapshot: WorkflowValidationRecovery<WorkflowValidationTarget>,
                         confirmation: WorkflowTerminationConfirmation) throws -> WorkflowValidationTerminationRelease<WorkflowValidationTarget> {
        guard !busy else { throw WorkflowValidationError.busy }
        try confirmation.validate(); try validateRegistration()
        let lease = try WorkspaceLease(directory: root, lockDirectory: URL(fileURLWithPath: registration.locks.path))
        defer { lease.release() }
        let current = try recoverySnapshot(id: snapshot.id, artifact: snapshot.artifact, validationID: snapshot.validationID)
        guard current.matchesRecord(snapshot), current.observation != .alive, !current.liveGroupObserved
        else { throw WorkflowValidationError.invalidBinding }
        if let release = try readRelease(id: snapshot.id) {
            guard release.snapshot == snapshot, release.confirmation == confirmation else { throw WorkflowValidationError.invalidBinding }
            return release
        }
        guard !current.resolved else { throw WorkflowValidationError.invalidBinding }
        let release = WorkflowValidationTerminationRelease(snapshot: snapshot, confirmation: confirmation, confirmedAt: Date())
        try RuntimeStoragePolicy.write(release, at: releaseFile(snapshot.id))
        return release
    }
    private func release(id: UUID) throws -> WorkflowValidationTerminationRelease<WorkflowValidationTarget>? {
        guard !busy else { throw WorkflowValidationError.busy }
        try validateRegistration()
        let lease = try WorkspaceLease(directory: root, lockDirectory: URL(fileURLWithPath: registration.locks.path))
        defer { lease.release() }
        return try readRelease(id: id)
    }
    private func releaseFile(_ id: UUID) -> URL { root.appendingPathComponent("release-\(id).json") }
    private func recoverySnapshot(id: UUID, artifact: WorkflowValidationTarget, validationID: String) throws -> WorkflowValidationRecovery<WorkflowValidationTarget> {
        try artifact.validate(project: registration.project, plan: registration.plan, validationID: validationID)
        guard registration.commands.contains(where: { $0.command.id == validationID }) else { throw WorkflowValidationError.invalidBinding }
        // Even a missing active marker is not proof that no submission happened.
        _ = try RuntimeStoragePolicy.read(ActiveRun.self, at: root.appendingPathComponent("active.json"))
        let record = try RuntimeStoragePolicy.exists(recordFile(id)) ? read(id) : nil
        if let record {
            guard record.artifact == artifact, record.validationID == validationID else { throw WorkflowValidationError.invalidBinding }
        }
        let resolved = record?.state == .finished && record?.result?.terminationConfirmed == true
        let observation: WorkflowRecoveryEvidence.Child
        if resolved { observation = .exited }
        else if let process = record?.process {
            observation = WorkflowRuntimeProcessProbe.observe(.init(pid: process.pid, pgid: process.pgid, uid: process.uid,
                startSeconds: process.startSeconds, startMicroseconds: process.startMicroseconds, bootID: process.bootID))
        } else { observation = .unknown }
        return try .init(id: id, artifact: artifact, validationID: validationID, registrationDigest: registration.digest,
            recordDigest: record.map { WorkflowDigest.hash(try WorkflowDigest.encode($0)) }, process: record?.process,
            observation: observation, liveGroupObserved: record?.process.map { Self.liveGroupObserved($0) } ?? false, resolved: resolved)
    }
    static func liveGroupObserved(_ process: WorkflowValidationProcess) -> Bool {
        guard process.pid > 1, process.pgid == process.pid, process.uid == getuid() else { return false }
        var boot = [CChar](repeating: 0, count: 128), size = 128
        guard sysctlbyname("kern.bootsessionuuid", &boot, &size, nil, 0) == 0,
              String(decoding: boot.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self) == process.bootID
        else { return false }
        // Signal zero is observation only. A reused or inaccessible same-boot group is
        // conservatively blocking as well; this host has no right to kill it.
        return kill(-process.pgid, 0) == 0 || errno != ESRCH
    }
    private func readRelease(id: UUID) throws -> WorkflowValidationTerminationRelease<WorkflowValidationTarget>? {
        guard try RuntimeStoragePolicy.exists(releaseFile(id)) else { return nil }
        let release = try RuntimeStoragePolicy.read(WorkflowValidationTerminationRelease<WorkflowValidationTarget>.self, at: releaseFile(id))
        try release.confirmation.validate()
        let current = try recoverySnapshot(id: id, artifact: release.snapshot.artifact, validationID: release.snapshot.validationID)
        guard release.snapshot.id == id, !release.snapshot.resolved, release.confirmedAt.timeIntervalSince1970.isFinite,
              current.matchesRecord(release.snapshot), current.observation != .alive, !current.liveGroupObserved
        else { throw WorkflowValidationError.invalidBinding }
        return release
    }
    public func result(id: UUID) throws -> WorkflowValidationResult? {
        try storedResult(id: id)?.mapArtifact { try $0.code() }
    }
    public func candidateResult(id: UUID) throws -> WorkflowCandidateValidationResult? {
        try storedResult(id: id)?.mapArtifact { try $0.candidate() }
    }
    private func e2eAuthority() throws -> WorkflowE2EAuthority? {
        try validateRegistration()
        guard let command = registration.e2eCommand else { return nil }
        return try .init(projectID: registration.project.id, planID: registration.plan.id,
            registrationDigest: registration.digest, root: registration.root, command: command,
            launcher: registration.launcher, launcherDigest: registration.launcherDigest)
    }
    public func e2eStatus(_ merge: WorkflowMergeIntent, store: WorkflowStore) throws -> WorkflowE2ESnapshot {
        guard merge.dispatch.projectID == registration.project.id, merge.dispatch.attempt.planID == registration.plan.id
        else { throw WorkflowValidationError.invalidBinding }
        return try WorkflowE2ERun.observe(merge, authority: e2eAuthority(), root: root, store: store)
    }
    func e2eFailureEvidence(_ merge: WorkflowMergeIntent, expected: WorkflowE2ESnapshot, store: WorkflowStore) throws -> WorkflowE2EFailureEvidence {
        guard try e2eStatus(merge, store: store) == expected else { throw WorkflowError.conflict }
        return try WorkflowE2EFailureEvidence.read(merge, expected: expected, root: root)
    }
    public func runE2E(_ merge: WorkflowMergeSnapshot, artifacts: WorkflowArtifacts, store: WorkflowStore) async throws -> WorkflowE2ESnapshot {
        try await runE2E(merge, artifacts: artifacts, store: store, checkpoint: { _ in })
    }
    public func restartE2E(_ merge: WorkflowMergeSnapshot, previous: WorkflowE2ESnapshot,
                           artifacts: WorkflowArtifacts, store: WorkflowStore) async throws -> WorkflowE2ESnapshot {
        try await runE2E(merge, artifacts: artifacts, store: store, previous: previous, checkpoint: { _ in })
    }
    public func e2eRecovery(_ merge: WorkflowMergeIntent, store: WorkflowStore) throws -> WorkflowDeliveryRecovery? {
        let status = try e2eStatus(merge, store: store)
        guard status.state == .incomplete, status.terminationRelease == nil else { return nil }
        return try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: WorkflowE2EIntent.file(merge, root: root)).recovery()
    }
    public func confirmE2ETermination(_ merge: WorkflowMergeIntent, recovery: WorkflowDeliveryRecovery,
                                      confirmation: WorkflowTerminationConfirmation, store: WorkflowStore) throws {
        guard !busy else { throw WorkflowValidationError.busy }
        let lease = try WorkspaceLease(directory: root, lockDirectory: URL(fileURLWithPath: registration.locks.path))
        defer { lease.release() }
        guard try e2eStatus(merge, store: store).state == .incomplete else { throw WorkflowValidationError.invalidBinding }
        let intent = try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: WorkflowE2EIntent.file(merge, root: root))
        try WorkflowDeliveryTerminationRelease.confirm(recovery, current: intent.recovery(), confirmation: confirmation, root: root)
    }
    func runE2E(_ merge: WorkflowMergeSnapshot, artifacts: WorkflowArtifacts, store: WorkflowStore,
                previous: WorkflowE2ESnapshot? = nil, continuation: WorkflowDeliveryContinuation? = nil,
                checkpoint: @escaping @Sendable (WorkflowE2ECheckpoint) async throws -> Void) async throws -> WorkflowE2ESnapshot {
        guard !busy, let authority = try e2eAuthority(), merge.state == .applied,
              merge.intent.dispatch.projectID == registration.project.id, merge.intent.dispatch.attempt.planID == registration.plan.id
        else { throw WorkflowValidationError.incomplete }
        let lease = try WorkspaceLease(directory: root, lockDirectory: URL(fileURLWithPath: registration.locks.path))
        busy = true; defer { busy = false; lease.release() }
        let current = try e2eStatus(merge.intent, store: store)
        if let continuation {
            guard continuation.action == .e2e,
                  try WorkflowDeliveryContinuation.digest(current) == continuation.sourceE2EDigest else { throw WorkflowError.conflict }
        }
        let superseding: WorkflowE2EIntent?
        if let previous {
            guard current == previous, current.state == .incomplete, current.terminationRelease != nil else { throw WorkflowValidationError.incomplete }
            superseding = try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: WorkflowE2EIntent.file(merge.intent, root: root))
        } else {
            guard current.state == .notRun else { throw WorkflowValidationError.incomplete }
            superseding = nil
        }
        try requireResolvedE2ERuns()
        let active = try RuntimeStoragePolicy.read(ActiveRun.self, at: root.appendingPathComponent("active.json"))
        if let previousID = active.id, try readRelease(id: previousID) == nil {
            let previous = try read(previousID)
            guard previous.state == .finished, previous.result?.terminationConfirmed == true else { throw WorkflowValidationError.incomplete }
        }
        let cancellation = WorkflowValidationCancellation()
        try Task.checkCancellation()
        return try await withTaskCancellationHandler {
            try await Task {
                try await artifacts.executeE2E(merge, authority: authority, store: store, cancellation: cancellation,
                    superseding: superseding, continuation: continuation,
                    checkpoint: checkpoint, validateAuthority: { try await self.validateE2EAuthority(authority) })
            }.value
        } onCancel: { cancellation.cancel() }
    }
    private func requireResolvedE2ERuns() throws {
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("e2e-intent-") && $0.pathExtension == "json" }
        for file in files {
            let intent = try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: file)
            guard file.path == WorkflowE2EIntent.file(intent.merge, root: root).path,
                  intent.authority == (try e2eAuthority()) else { throw WorkflowValidationError.invalidBinding }
            // The immutable intent precedes every child. A missing or partial journal
            // holds this runner's slot for all validation kinds, even if HEAD moves back.
            guard try RuntimeStoragePolicy.exists(intent.journalFile) else { throw WorkflowValidationError.incomplete }
            if try WorkflowE2EJournal.read(intent).snapshot(intent).state == .incomplete {
                guard try intent.terminationRelease() != nil else { throw WorkflowValidationError.incomplete }
            }
        }
    }
    private func validateE2EAuthority(_ authority: WorkflowE2EAuthority) throws {
        guard try e2eAuthority() == authority else { throw WorkflowValidationError.invalidBinding }
    }
    /// Read-only barrier for a separate draft. Missing/unfinished records still hold the old slot.
    func archiveEvidenceDigest() throws -> String {
        var digests = [try restartEvidenceDigest()]
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("e2e-intent-") && $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for file in files {
            var intent = try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: file)
            var seen = Set<UUID>()
            while true {
                guard seen.insert(intent.id).inserted, intent.authority == (try e2eAuthority()) else { throw WorkflowValidationError.invalidBinding }
                let journal = try WorkflowE2EJournal.read(intent)
                if journal.snapshot(intent).state == .incomplete {
                    guard let release = try intent.terminationRelease() else { throw WorkflowValidationError.incomplete }
                    digests.append(try WorkflowDigest.hash(WorkflowDigest.encode(release)))
                }
                guard !journal.commands.contains(where: { $0.process.map(Self.liveGroupObserved) == true }) else { throw WorkflowValidationError.incomplete }
                digests.append(try WorkflowDigest.hash(WorkflowDigest.encode(intent)))
                digests.append(try WorkflowDigest.hash(WorkflowDigest.encode(journal)))
                guard let id = intent.supersedesIntentID else { break }
                let previous = try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: root.appendingPathComponent("e2e-history-\(id).json"))
                guard previous.id == id, previous.merge == intent.merge, try previous.terminationRelease() != nil else { throw WorkflowValidationError.invalidBinding }
                intent = previous
            }
        }
        return try WorkflowDigest.hash(WorkflowDigest.encode(digests))
    }
    func restartEvidenceDigest() throws -> String {
        guard !busy else { throw WorkflowValidationError.busy }
        try validateRegistration()
        let lease = try WorkspaceLease(directory: root, lockDirectory: URL(fileURLWithPath: registration.locks.path))
        defer { lease.release() }
        try requireResolvedE2ERuns()
        let active = try RuntimeStoragePolicy.read(ActiveRun.self, at: root.appendingPathComponent("active.json"))
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("validation-") && $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var digests: [String] = [try registration.digest, active.id?.uuidString ?? "none"]
        var ids = Set<UUID>()
        for file in files {
            guard let id = UUID(uuidString: String(file.deletingPathExtension().lastPathComponent.dropFirst("validation-".count))),
                  file == recordFile(id), ids.insert(id).inserted else { throw WorkflowValidationError.invalidBinding }
            let record = try read(id), release = try readRelease(id: id)
            guard (record.state == .finished && record.result?.terminationConfirmed == true) || release != nil
            else { throw WorkflowValidationError.incomplete }
            if let process = record.process, Self.liveGroupObserved(process) { throw WorkflowValidationError.incomplete }
            digests.append(try WorkflowDigest.hash(WorkflowDigest.encode(record)))
            if let release { digests.append(try WorkflowDigest.hash(WorkflowDigest.encode(release))) }
        }
        if let id = active.id, !ids.contains(id) {
            guard let release = try readRelease(id: id) else { throw WorkflowValidationError.incomplete }
            digests.append(try WorkflowDigest.hash(WorkflowDigest.encode(release)))
        }
        return try WorkflowDigest.hash(WorkflowDigest.encode(digests))
    }
    func integrationLauncher() throws -> RuntimeFileIdentity {
        try validateRegistration(); return registration.launcher
    }
    func registrationDigest() throws -> String {
        try validateRegistration()
        return try registration.digest
    }
    /// Pin the registered evaluator before a study starts, independently of worker-edited tests.
    public func measurementCheck(validationID: String, fixedFiles: [String: String] = [:]) throws -> WorkflowStudyCheck {
        try validateRegistration()
        guard let command = registration.commands.first(where: { $0.command.id == validationID }),
              fixedFiles.allSatisfy({ WorkflowValidationCommand.safePath($0.key) && WorkflowDigest.isValid($0.value) })
        else { throw WorkflowValidationError.invalidRegistration }
        return try .init(validationID: validationID, commandDigest: WorkflowDigest.hash(WorkflowDigest.encode(command)), fixedFiles: fixedFiles)
    }
    func candidateRecordSnapshot(_ result: WorkflowCandidateValidationResult) throws -> WorkflowValidationRecordSnapshot {
        try validateRegistration()
        let record = try read(result.id)
        guard try record.result?.mapArtifact({ try $0.candidate() }) == result else { throw WorkflowValidationError.invalidBinding }
        return try .init(directory: registration.root, id: result.id, digest: WorkflowDigest.hash(WorkflowDigest.encode(record)))
    }
    private func storedResult(id: UUID) throws -> WorkflowValidationRunResult<WorkflowValidationTarget>? {
        try validateRegistration()
        guard try RuntimeStoragePolicy.exists(recordFile(id)) else { return nil }
        let record = try read(id)
        guard record.state == .finished else { throw WorkflowValidationError.incomplete }
        return record.result
    }
    public func run(id: UUID, artifactID: UUID, validationID: String, artifacts: WorkflowArtifacts,
                    validateCurrent: (@Sendable () throws -> Void)? = nil) async throws -> WorkflowValidationResult {
        try await run(id: id, selection: .code(artifactID), validationID: validationID, artifacts: artifacts,
                      validateCurrent: validateCurrent).mapArtifact { try $0.code() }
    }
    public func runCandidate(id: UUID, target: WorkflowCandidateValidationTarget, validationID: String, artifacts: WorkflowArtifacts,
                             validateCurrent: (@Sendable () throws -> Void)? = nil) async throws -> WorkflowCandidateValidationResult {
        try await run(id: id, selection: .candidate(target), validationID: validationID, artifacts: artifacts,
                      validateCurrent: validateCurrent).mapArtifact { try $0.candidate() }
    }
    private enum Selection {
        case code(UUID), candidate(WorkflowCandidateValidationTarget)
        func matches(_ target: WorkflowValidationTarget) -> Bool {
            switch (self, target) {
            case (.code(let id), .code(let value)): return id == value.id
            case (.candidate(let expected), .candidate(let value)): return expected == value
            default: return false
            }
        }
    }
    private func run(id: UUID, selection: Selection, validationID: String, artifacts: WorkflowArtifacts,
                     validateCurrent: (@Sendable () throws -> Void)?) async throws -> WorkflowValidationRunResult<WorkflowValidationTarget> {
        guard !busy else { throw WorkflowValidationError.busy }
        try validateRegistration()
        guard let registered = registration.commands.first(where: { $0.command.id == validationID }) else { throw WorkflowValidationError.invalidBinding }
        try validateCurrent?()
        let lease = try WorkspaceLease(directory: root, lockDirectory: URL(fileURLWithPath: registration.locks.path))
        busy = true; activeID = id
        defer { busy = false; activeID = nil; activeState = nil; lease.release() }
        guard try readRelease(id: id) == nil else { throw WorkflowValidationError.incomplete }
        if try RuntimeStoragePolicy.exists(recordFile(id)) {
            let record = try read(id)
            guard selection.matches(record.artifact), record.validationID == validationID else { throw WorkflowValidationError.invalidBinding }
            guard let result = record.result, record.state == .finished else { throw WorkflowValidationError.incomplete }
            return result
        }
        try requireResolvedE2ERuns()
        // An interrupted/unknown predecessor holds this execution slot across reopen,
        // including requests with a different ID. Never infer exit from a retired PID.
        let active = try RuntimeStoragePolicy.read(ActiveRun.self, at: root.appendingPathComponent("active.json"))
        if let previousID = active.id, try readRelease(id: previousID) == nil {
            guard try RuntimeStoragePolicy.exists(recordFile(previousID)) else { throw WorkflowValidationError.incomplete }
            let previous = try read(previousID)
            guard previous.state == .finished, let result = previous.result,
                  previous.process == nil || result.terminationConfirmed else { throw WorkflowValidationError.incomplete }
        }
        let input: WorkflowValidationInput
        switch selection {
        case .code(let artifactID): input = try await artifacts.validationInput(id: artifactID, validationID: validationID)
        case .candidate(let target): input = try await artifacts.validationInput(candidate: target, validationID: validationID)
        }
        try input.artifact.validate(project: registration.project, plan: registration.plan, validationID: validationID)
        try Task.checkCancellation()
        let record = Record(id: id, artifact: input.artifact, validationID: validationID,
                            registrationDigest: try registration.digest, startedAt: Date())
        try RuntimeStoragePolicy.write(ActiveRun(id: id), at: root.appendingPathComponent("active.json"))
        try checkpoint(.activeSaved)
        try save(record)
        try checkpoint(.intentSaved)
        let cancellation = WorkflowValidationCancellation()
        return try await withTaskCancellationHandler {
            // The durable lifecycle and final evidence write must survive caller cancellation.
            try await Task { try await self.execute(record: record, input: input, registered: registered,
                                                    artifacts: artifacts, cancellation: cancellation, validateCurrent: validateCurrent) }.value
        } onCancel: { cancellation.cancel() }
    }

    private func execute(record initial: Record, input: WorkflowValidationInput, registered: RegisteredCommand,
                         artifacts: WorkflowArtifacts, cancellation: WorkflowValidationCancellation,
                         validateCurrent: (@Sendable () throws -> Void)?) async throws -> WorkflowValidationRunResult<WorkflowValidationTarget> {
        var record = initial, capture = WorkflowValidationCapture()
        let command = registered.command, snapshot = root.appendingPathComponent("run-\(record.id)")
        let cwd = command.workingDirectory == "." ? snapshot : snapshot.appendingPathComponent(command.workingDirectory)
        let environment = try RuntimeLaunchEnvironment.registered(source: command.environment, directory: cwd.path)
        let commandDigest = try WorkflowDigest.hash(WorkflowDigest.encode(registered))
        var process: OwnedProcess?
        do {
            guard !(try RuntimeStoragePolicy.exists(snapshot)) else { throw WorkflowValidationError.incomplete }
            try input.materialize(at: snapshot)
            let identity = try RuntimeFileIdentity.capture(cwd, directory: true, privateDirectory: true)
            try validateRegistration(); try input.validate(at: snapshot)
            try validateCurrent?()
            if cancellation.cancelled { capture.cancelled = true; capture.terminationConfirmed = true }
            else {
                let launch = RuntimeLocalRegistration(repository: identity, executable: registered.executable,
                                                       launcher: registration.launcher, toolPaths: [:])
                let owned = try OwnedProcess.prepareRegistered(launcher: URL(fileURLWithPath: registration.launcher.path),
                    executable: command.executable, arguments: command.arguments, directory: cwd, registration: launch,
                    environmentSource: command.environment)
                process = owned; record.process = .init(owned.identity); record.state = .prepared; try save(record)
                try checkpoint(.childPrepared)
                try validateRegistration(); try input.validate(at: snapshot)
                if cancellation.cancelled {
                    owned.abandonGate(); capture.cancelled = true
                    capture.terminationConfirmed = owned.close()
                } else {
                    record.state = .running; try save(record)
                    try checkpoint(.beforeGO)
                    let deadline = ContinuousClock.now.advanced(by: .seconds(command.timeout))
                    try validateCurrent?()
                    try owned.sendGO(); try owned.finishProviderInput()
                    try checkpoint(.afterGO)
                    capture = await owned.collectValidation(deadline: deadline, cancellation: cancellation, validateCurrent: validateCurrent)
                }
                try identity.validate(directory: true, privateDirectory: true)
            }
            try input.validate(at: snapshot); try validateRegistration()
            try await artifacts.validateValidationTarget(input.artifact)
        } catch {
            if let process { _ = process.close() }
            capture.failure = "등록 명령·대상 파일·artifact 확인 또는 실행/기록 실패: \(String(describing: error).prefix(512))"
        }
        if cancellation.cancelled { capture.cancelled = true }
        if capture.truncated { capture.failure = "검증 출력 보존 한도(각 16 KiB)를 초과했습니다." }
        let outcome: WorkflowValidationOutcome = capture.cancelled ? .cancelled : capture.timedOut ? .timedOut :
            capture.exitCode == 0 && capture.terminationConfirmed && capture.failure == nil && !capture.truncated ? .passed : .failed
        let result = WorkflowValidationRunResult(id: record.id, artifact: input.artifact, validationID: command.id,
            commandDigest: commandDigest, executable: command.executable, arguments: command.arguments, directory: cwd,
            environment: environment, timeout: command.timeout, startedAt: record.startedAt, finishedAt: Date(), process: record.process,
            outcome: outcome, timedOut: capture.timedOut, cancelled: capture.cancelled,
            exitCode: capture.exitCode, terminationConfirmed: capture.terminationConfirmed,
            stdout: capture.stdout, stderr: capture.stderr, truncated: capture.truncated, failure: capture.failure)
        record.state = .finished; record.result = result
        record.resultDigest = try WorkflowDigest.hash(WorkflowDigest.encode(result))
        try checkpoint(.beforeResult)
        try save(record)
        try checkpoint(.resultSaved)
        return result
    }
    private func recordFile(_ id: UUID) -> URL { root.appendingPathComponent("validation-\(id).json") }
    private func save(_ record: Record) throws {
        try registration.root.validate(directory: true, privateDirectory: true)
        try RuntimeStoragePolicy.write(record, at: recordFile(record.id)); activeState = record.state
    }
    private func read(_ id: UUID) throws -> Record {
        try registration.root.validate(directory: true, privateDirectory: true)
        let record = try RuntimeStoragePolicy.read(Record.self, at: recordFile(id))
        guard record.id == id, record.registrationDigest == (try registration.digest) else { throw WorkflowValidationError.invalidBinding }
        try record.artifact.validate(project: registration.project, plan: registration.plan, validationID: record.validationID)
        if let result = record.result {
            guard record.state == .finished, result.id == id, result.artifact == record.artifact, result.validationID == record.validationID,
                  record.resultDigest == (try WorkflowDigest.hash(WorkflowDigest.encode(result))),
                  result.process == record.process, result.startedAt == record.startedAt,
                  let command = registration.commands.first(where: { $0.command.id == result.validationID }),
                  result.commandDigest == (try WorkflowDigest.hash(WorkflowDigest.encode(command))), result.executable == command.command.executable,
                  result.arguments == command.command.arguments, result.timeout == command.command.timeout
            else { throw WorkflowValidationError.invalidBinding }
            let snapshot = root.appendingPathComponent("run-\(id)")
            let cwd = command.command.workingDirectory == "." ? snapshot : snapshot.appendingPathComponent(command.command.workingDirectory)
            guard result.directory.isFileURL, result.directory.path == cwd.path,
                  result.environment == (try RuntimeLaunchEnvironment.registered(source: command.command.environment, directory: cwd.path)),
                  result.stdout.count <= 16_384, result.stderr.count <= 16_384,
                  result.outcome != .timedOut || result.timedOut,
                  result.outcome != .cancelled || result.cancelled,
                  result.outcome != .passed || (result.exitCode == 0 && result.terminationConfirmed && !result.timedOut && !result.cancelled && !result.truncated && result.failure == nil && result.process != nil)
            else { throw WorkflowValidationError.invalidBinding }
        } else if record.state == .finished || record.resultDigest != nil { throw WorkflowValidationError.incomplete }
        return record
    }
    private func validateRegistration() throws {
        try registration.root.validate(directory: true, privateDirectory: true)
        try registration.locks.validate(directory: true, privateDirectory: true)
        try registration.launcher.validate(directory: false)
        guard try WorkflowRegistration.digest(registration.launcher) == registration.launcherDigest,
              try RuntimeStoragePolicy.read(Registration.self, at: root.appendingPathComponent("registration.json")) == registration
        else { throw WorkflowValidationError.invalidRegistration }
        for command in registration.commands + [registration.e2eCommand].compactMap({ $0 }) {
            try command.executable.validate(directory: false)
            guard try WorkflowRegistration.digest(command.executable) == command.digest else { throw WorkflowValidationError.invalidRegistration }
        }
    }
}
