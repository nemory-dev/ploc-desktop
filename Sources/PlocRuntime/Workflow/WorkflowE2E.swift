import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol

public enum WorkflowE2EState: String, Codable, Sendable {
    case notConfigured, notRun, incomplete, passed, failed, timedOut, cancelled
}
enum WorkflowE2ECheckpoint: Sendable {
    case intentSaved, commandSaved, childPrepared, beforeGO, afterGO, resultSaved, worktreeReady, beforeResult, finished
}
public struct WorkflowE2ECommand: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case worktree, validation }
    public let kind: Kind
    public let executable: URL
    public let arguments: [String]
    public let directory: URL
    public let environment: [String: String]
    public let timeout: TimeInterval
    public var process: WorkflowValidationProcess?
    public var goRequested = false
    public var terminationConfirmed = false
    public var exitCode: Int32?
    public var stdout = Data(), stderr = Data()
    public var truncated = false, timedOut = false, cancelled = false
    public var failure: String?
    var succeeded: Bool { goRequested && process != nil && terminationConfirmed && exitCode == 0 && !truncated && !timedOut && !cancelled && failure == nil }
    mutating func capture(_ capture: WorkflowValidationCapture) {
        terminationConfirmed = capture.terminationConfirmed; exitCode = capture.exitCode
        stdout = capture.stdout; stderr = capture.stderr; truncated = capture.truncated
        timedOut = capture.timedOut; cancelled = capture.cancelled; failure = capture.failure
    }
}
public struct WorkflowE2ESnapshot: Codable, Equatable, Sendable {
    public let mergeID: UUID
    public let candidateOID: String
    public let state: WorkflowE2EState
    public let targetPreserved: Bool?
    public let command: WorkflowValidationCommand?
    public let commands: [WorkflowE2ECommand]
    public let failure: String?
    public let worktree: URL?
    public var terminationRelease: WorkflowDeliveryTerminationRelease? = nil
    public var previousExecutionID: UUID? = nil
    public var continuation: WorkflowDeliveryContinuation? = nil
}
struct WorkflowE2EAuthority: Codable, Equatable, Sendable {
    let projectID: UUID
    let planID: UUID
    let registrationDigest: String
    let root: RuntimeFileIdentity
    let command: WorkflowValidationRunner.RegisteredCommand
    let launcher: RuntimeFileIdentity
    let launcherDigest: String
}
struct WorkflowE2ECheckout: Codable, Equatable, Sendable {
    let indexDigest: String
    let modes: [String: UInt16]
}
struct WorkflowE2ESpace: Codable, Equatable, Sendable {
    let directory: RuntimeFileIdentity
    let administrative: RuntimeFileIdentity
    let cwd: RuntimeFileIdentity
    let markerDigest: String
}
struct WorkflowE2EIntent: Codable, Equatable, Sendable {
    let id: UUID
    let merge: WorkflowMergeIntent
    let mergeJournalDigest: String
    let authority: WorkflowE2EAuthority
    let checkout: WorkflowE2ECheckout
    let startedAt: Date
    var supersedesIntentID: UUID? = nil
    var continuation: WorkflowDeliveryContinuation? = nil
    var worktree: URL { URL(fileURLWithPath: authority.root.path).appendingPathComponent("e2e-\(id)", isDirectory: true) }
    var cwd: URL { authority.command.command.workingDirectory == "." ? worktree : worktree.appendingPathComponent(authority.command.command.workingDirectory, isDirectory: true) }
    var specifications: [WorkflowE2ECommand] {
        get throws {
            let command = authority.command.command
            return [
                .init(kind: .worktree, executable: URL(fileURLWithPath: merge.gitExecutable.path),
                    arguments: WorkflowGit.options + ["worktree", "add", "--detach", worktree.path, merge.candidate.commitOID],
                    directory: URL(fileURLWithPath: merge.target.checkout), environment: WorkflowGit.environment, timeout: 30),
                .init(kind: .validation, executable: command.executable, arguments: command.arguments, directory: cwd,
                    environment: try RuntimeLaunchEnvironment.registered(source: command.environment, directory: cwd.path), timeout: command.timeout)
            ]
        }
    }
    static func file(_ merge: WorkflowMergeIntent, root: URL) -> URL { root.appendingPathComponent("e2e-intent-\(merge.id).json") }
    var journalFile: URL { URL(fileURLWithPath: authority.root.path).appendingPathComponent("e2e-journal-\(id).json") }
}
struct WorkflowE2EJournal: Codable, Equatable, Sendable {
    let intentID: UUID
    var commands: [WorkflowE2ECommand] = []
    var worktreeDirectory: RuntimeFileIdentity?
    var space: WorkflowE2ESpace?
    var targetPreserved: Bool?
    var failure: String?
    var finishedAt: Date?
    var cancelled = false
    func save(_ intent: WorkflowE2EIntent) throws {
        try intent.authority.root.validate(directory: true, privateDirectory: true)
        try RuntimeStoragePolicy.write(self, at: intent.journalFile)
    }
    static func read(_ intent: WorkflowE2EIntent) throws -> Self {
        let journal = try RuntimeStoragePolicy.read(Self.self, at: intent.journalFile)
        let specifications = try intent.specifications
        guard journal.intentID == intent.id, journal.commands.count <= specifications.count else { throw WorkflowValidationError.invalidBinding }
        for (index, command) in journal.commands.enumerated() {
            let expected = specifications[index]
            guard command.kind == expected.kind, command.executable == expected.executable,
                  command.arguments == expected.arguments, command.directory == expected.directory,
                  command.environment == expected.environment, command.timeout == expected.timeout,
                  command.stdout.count <= 16_384, command.stderr.count <= 16_384,
                  !command.goRequested || command.process != nil,
                  index == 0 || (journal.commands[0].succeeded && journal.space != nil)
            else { throw WorkflowValidationError.invalidBinding }
        }
        guard journal.commands.isEmpty || journal.worktreeDirectory?.path == intent.worktree.path else { throw WorkflowValidationError.invalidBinding }
        if let space = journal.space {
            guard space.directory == journal.worktreeDirectory, space.directory.path == intent.worktree.path, space.cwd.path == intent.cwd.path,
                  space.administrative.path.hasPrefix(intent.merge.target.common.path + "/worktrees/"),
                  journal.commands.first?.succeeded == true else { throw WorkflowValidationError.invalidBinding }
        }
        guard journal.finishedAt == nil || (journal.finishedAt!.timeIntervalSince1970.isFinite && journal.targetPreserved != nil),
              journal.targetPreserved == nil || journal.finishedAt != nil else { throw WorkflowValidationError.invalidBinding }
        return journal
    }
    func validateEmptyDirectory(_ intent: WorkflowE2EIntent) throws {
        guard let worktreeDirectory, worktreeDirectory.path == intent.worktree.path else { throw WorkflowValidationError.invalidBinding }
        try worktreeDirectory.validate(directory: true, privateDirectory: true)
        guard try FileManager.default.contentsOfDirectory(atPath: intent.worktree.path).isEmpty else { throw WorkflowValidationError.changedInput }
    }
    func snapshot(_ intent: WorkflowE2EIntent) -> WorkflowE2ESnapshot {
        let state: WorkflowE2EState
        if finishedAt == nil || commands.contains(where: { !$0.terminationConfirmed }) { state = .incomplete }
        else if cancelled || commands.contains(where: \.cancelled) { state = .cancelled }
        else if commands.contains(where: \.timedOut) { state = .timedOut }
        else if failure == nil && targetPreserved == true && commands.count == 2 && commands.allSatisfy(\.succeeded) { state = .passed }
        else { state = .failed }
        return .init(mergeID: intent.merge.id, candidateOID: intent.merge.candidate.commitOID, state: state,
            targetPreserved: targetPreserved, command: intent.authority.command.command, commands: commands,
            failure: failure, worktree: intent.worktree, previousExecutionID: intent.supersedesIntentID, continuation: intent.continuation)
    }
}

enum WorkflowE2ERun {
    static func observe(_ merge: WorkflowMergeIntent, authority: WorkflowE2EAuthority?, root: URL, store: WorkflowStore) throws -> WorkflowE2ESnapshot {
        try merge.validate(store: store)
        let file = WorkflowE2EIntent.file(merge, root: root)
        guard try RuntimeStoragePolicy.exists(file) else {
            return .init(mergeID: merge.id, candidateOID: merge.candidate.commitOID, state: authority == nil ? .notConfigured : .notRun,
                targetPreserved: nil, command: authority?.command.command, commands: [], failure: nil, worktree: nil)
        }
        let intent = try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: file)
        guard intent.merge == merge, intent.authority == authority, intent.startedAt.timeIntervalSince1970.isFinite,
              intent.mergeJournalDigest == (try WorkflowMergeJournal.read(merge, store: store).digest)
        else { throw WorkflowValidationError.invalidBinding }
        if let continuation = intent.continuation {
            try continuation.validate(merge, store: store, action: .e2e, executionID: intent.id, active: false)
        }
        guard try RuntimeStoragePolicy.exists(intent.journalFile) else {
            return WorkflowE2EJournal(intentID: intent.id).snapshot(intent)
        }
        if let previousID = intent.supersedesIntentID {
            let previous = try RuntimeStoragePolicy.read(WorkflowE2EIntent.self,
                at: root.appendingPathComponent("e2e-history-\(previousID).json"))
            guard previous.id == previousID, previous.id != intent.id, previous.merge == merge,
                  previous.authority == authority, try previous.terminationRelease() != nil
            else { throw WorkflowValidationError.invalidBinding }
        }
        var snapshot = try WorkflowE2EJournal.read(intent).snapshot(intent)
        if snapshot.state == .incomplete { snapshot.terminationRelease = try intent.terminationRelease() }
        return snapshot
    }

    static func execute(_ intent: WorkflowE2EIntent, store: WorkflowStore, cancellation: WorkflowValidationCancellation,
                        checkpoint: @Sendable (WorkflowE2ECheckpoint) async throws -> Void,
                        superseding: WorkflowE2EIntent? = nil,
                        validateAuthority: @Sendable () async throws -> Void,
                        validateTarget: @Sendable () async throws -> Void,
                        captureSpace: @Sendable (WorkflowE2EIntent) async throws -> WorkflowE2ESpace,
                        validateSpace: @Sendable (WorkflowE2EIntent, WorkflowE2ESpace) async throws -> Void) async throws -> WorkflowE2ESnapshot {
        let file = WorkflowE2EIntent.file(intent.merge, root: URL(fileURLWithPath: intent.authority.root.path))
        guard try !RuntimeStoragePolicy.exists(intent.worktree) else { throw WorkflowValidationError.incomplete }
        if let previous = superseding {
            guard intent.supersedesIntentID == previous.id, previous.merge == intent.merge, previous.authority == intent.authority,
                  try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: file) == previous,
                  try previous.terminationRelease() != nil else { throw WorkflowValidationError.invalidBinding }
            if try RuntimeStoragePolicy.exists(previous.historyFile) {
                guard try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: previous.historyFile) == previous else { throw WorkflowValidationError.invalidBinding }
            } else { try RuntimeStoragePolicy.write(previous, at: previous.historyFile) }
        } else {
            guard intent.supersedesIntentID == nil, try !RuntimeStoragePolicy.exists(file) else { throw WorkflowValidationError.incomplete }
        }
        try intent.merge.validateDelivery(store: store, continuation: intent.continuation, action: .e2e, executionID: intent.id)
        try await validateAuthority(); try await validateTarget()
        var journal = WorkflowE2EJournal(intentID: intent.id)
        try journal.save(intent)
        try RuntimeStoragePolicy.write(intent, at: file)
        try await checkpoint(.intentSaved)
        let specifications = try intent.specifications
        do {
            try RuntimeStoragePolicy.privateDirectory(intent.worktree)
            journal.worktreeDirectory = try .capture(intent.worktree, directory: true, privateDirectory: true)
            try journal.save(intent)
            for specification in specifications {
                if cancellation.cancelled { throw CancellationError() }
                try await validateAuthority(); try await validateTarget()
                try intent.merge.validateDelivery(store: store, continuation: intent.continuation, action: .e2e, executionID: intent.id)
                let ordinal = journal.commands.count
                journal.commands.append(specification)
                try journal.save(intent); try await checkpoint(.commandSaved)
                var child: OwnedProcess?
                do {
                    let owned: OwnedProcess
                    switch specification.kind {
                    case .worktree:
                        owned = try OwnedProcess.prepareWorkflowGit(launcher: URL(fileURLWithPath: intent.authority.launcher.path),
                            executable: intent.merge.gitExecutable, arguments: Array(specification.arguments.dropFirst(WorkflowGit.options.count)),
                            directory: specification.directory)
                    case .validation:
                        guard let space = journal.space else { throw WorkflowValidationError.incomplete }
                        try await validateSpace(intent, space)
                        owned = try OwnedProcess.prepareRegistered(launcher: URL(fileURLWithPath: intent.authority.launcher.path),
                            executable: specification.executable, arguments: specification.arguments, directory: specification.directory,
                            registration: .init(repository: space.cwd, executable: intent.authority.command.executable,
                                launcher: intent.authority.launcher, toolPaths: [:]), environmentSource: intent.authority.command.command.environment)
                    }
                    child = owned
                    journal.commands[ordinal].process = .init(owned.identity)
                    try journal.save(intent); try await checkpoint(.childPrepared)
                    try await validateAuthority(); try await validateTarget()
                    if specification.kind == .worktree { try journal.validateEmptyDirectory(intent) }
                    if let space = journal.space { try await validateSpace(intent, space) }
                    try intent.merge.validateDelivery(store: store, continuation: intent.continuation, action: .e2e, executionID: intent.id)
                    journal.commands[ordinal].goRequested = true
                    try journal.save(intent); try await checkpoint(.beforeGO)
                    try await validateAuthority(); try await validateTarget()
                    if specification.kind == .worktree { try journal.validateEmptyDirectory(intent) }
                    if let space = journal.space { try await validateSpace(intent, space) }
                    guard try RuntimeStoragePolicy.read(WorkflowE2EIntent.self, at: file) == intent,
                          try WorkflowE2EJournal.read(intent) == journal else { throw WorkflowValidationError.invalidBinding }
                    try intent.merge.validateExecutables(); try intent.merge.validateDelivery(store: store, continuation: intent.continuation, action: .e2e, executionID: intent.id)
                    if cancellation.cancelled { throw CancellationError() }
                    try owned.sendGO(); try owned.finishProviderInput(); try await checkpoint(.afterGO)
                    let capture = await owned.collectValidation(deadline: .now.advanced(by: .seconds(specification.timeout)), cancellation: cancellation,
                        validateCurrent: {
                            if let continuation = intent.continuation {
                                try continuation.validate(intent.merge, store: store, action: .e2e, executionID: intent.id)
                            } else { _ = try WorkflowArtifactBridge.current(intent.merge.dispatch, store: store) }
                        })
                    journal.commands[ordinal].capture(capture)
                    _ = owned.close(); child = nil
                } catch {
                    journal.commands[ordinal].terminationConfirmed = child?.close() ?? true
                    journal.commands[ordinal].cancelled = cancellation.cancelled || error is CancellationError
                    journal.commands[ordinal].failure = String(describing: error)
                }
                try journal.save(intent); try await checkpoint(.resultSaved)
                guard journal.commands[ordinal].succeeded else { break }
                if specification.kind == .worktree {
                    journal.space = try await captureSpace(intent)
                    guard journal.space?.directory == journal.worktreeDirectory else { throw WorkflowValidationError.changedInput }
                    try journal.save(intent); try await checkpoint(.worktreeReady)
                }
            }
        } catch { journal.failure = String(describing: error) }
        // This runs in the durable child task even when the UI caller cancels.
        do {
            try await validateTarget(); journal.targetPreserved = true
            try await validateAuthority(); try intent.merge.validateDelivery(store: store, continuation: intent.continuation, action: .e2e, executionID: intent.id)
            if let space = journal.space { try await validateSpace(intent, space) }
        } catch {
            if journal.targetPreserved == nil { journal.targetPreserved = false }
            journal.failure = "E2E 후 대상·전용 worktree·등록·승인 확인 실패: \(error)"
        }
        if cancellation.cancelled && !journal.commands.isEmpty { journal.commands[journal.commands.count - 1].cancelled = true }
        journal.cancelled = cancellation.cancelled
        journal.finishedAt = Date()
        try await checkpoint(.beforeResult); try journal.save(intent); try await checkpoint(.finished)
        return journal.snapshot(intent)
    }
}
