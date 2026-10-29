import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol

/// Trusted local registration only; never constructed from a remote command.
public struct RuntimeLocalWorkspace: Sendable {
    public let storageDirectory: URL
    public let repository: URL
    public let launcher: URL
    public let codex: URL
    public let lockDirectory: URL
    public let toolPaths: [String: String]
    enum InitializationStage: Sendable { case beforeJournal, beforeMetadata }
    @TaskLocal static var initializationCheckpoint: (@Sendable (InitializationStage) throws -> Void)?
    private struct Metadata: Codable, Equatable, Sendable {
        let version: Int
        let storage: RuntimeFileIdentity
        let runtime: RuntimeFileIdentity
        let registration: RuntimeLocalRegistration
        let storageID: UUID
        let workspaceID: UUID
    }
    public init(storageDirectory: URL, repository: URL, launcher: URL, codex: URL, lockDirectory: URL,
                toolPaths: [String: String] = [:]) {
        self.storageDirectory = storageDirectory; self.repository = repository
        self.launcher = launcher; self.codex = codex; self.lockDirectory = lockDirectory; self.toolPaths = toolPaths
    }
    public static func restore(storageDirectory: URL, lockDirectory: URL) throws -> Self {
        _ = try RuntimeFileIdentity.capture(storageDirectory, directory: true, privateDirectory: true)
        let metadata = try RuntimeStoragePolicy.read(Metadata.self, at: storageDirectory.appendingPathComponent("workspace.json"))
        guard metadata.version == 1, metadata.storage.path == storageDirectory.path else { throw RuntimeFailure.storageBlocked }
        try metadata.storage.validate(directory: true, privateDirectory: true)
        try metadata.runtime.validate(directory: true, privateDirectory: true)
        try metadata.registration.validate()
        return .init(storageDirectory: storageDirectory, repository: URL(fileURLWithPath: metadata.registration.repository.path),
            launcher: URL(fileURLWithPath: metadata.registration.launcher.path), codex: URL(fileURLWithPath: metadata.registration.executable.path),
            lockDirectory: lockDirectory, toolPaths: metadata.registration.toolPaths)
    }
    public func open() async throws -> RuntimeWorkspaceEngine {
        try await open(executionFactory: nil)
    }
    /// Local dependency injection only. No execution factory is exposed through the wire API.
    public func open(executionFactory: @escaping RuntimeWorkspaceExecutionFactory) async throws -> RuntimeWorkspaceEngine {
        try await open(executionFactory: Optional(executionFactory))
    }
    private func open(executionFactory: RuntimeWorkspaceExecutionFactory?) async throws -> RuntimeWorkspaceEngine {
        try RuntimeStoragePolicy.privateDirectory(storageDirectory)
        let registrationLock = storageDirectory.appendingPathComponent("registration-locks")
        try RuntimeStoragePolicy.privateDirectory(registrationLock)
        let lease = try WorkspaceLease(directory: storageDirectory, lockDirectory: registrationLock)
        defer { lease.release() }
        let runtime = storageDirectory.appendingPathComponent("runtime")
        let marker = storageDirectory.appendingPathComponent("workspace.json")
        let intent = storageDirectory.appendingPathComponent("workspace-initializing.json")
        let registration = RuntimeLocalRegistration(repository: try .capture(repository, directory: true),
            executable: try .capture(codex, directory: false), launcher: try .capture(launcher, directory: false), toolPaths: toolPaths)
        _ = try RuntimeLaunchEnvironment.registered(source: [:], directory: repository.path, toolPaths: toolPaths)
        let metadata: Metadata?
        if try RuntimeStoragePolicy.exists(marker) {
            let saved = try RuntimeStoragePolicy.read(Metadata.self, at: marker)
            guard saved.version == 1, saved.registration == registration, saved.storage.path == storageDirectory.path,
                  saved.runtime.path == runtime.path else { throw RuntimeFailure.storageBlocked }
            try saved.storage.validate(directory: true, privateDirectory: true)
            try saved.runtime.validate(directory: true, privateDirectory: true)
            if try RuntimeStoragePolicy.exists(intent) {
                guard try RuntimeStoragePolicy.read(RuntimeLocalRegistration.self, at: intent) == registration else { throw RuntimeFailure.storageBlocked }
            }
            metadata = saved
        } else {
            guard try !RuntimeStoragePolicy.exists(intent),
                  try !RuntimeStoragePolicy.exists(runtime) else { throw RuntimeFailure.storageBlocked }
            // Registration invokes only the system Git utility. It does not authenticate or launch a provider.
            let result = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"),
                arguments: ["rev-parse", "--show-toplevel"], directory: repository)
            guard result.exitCode == 0,
                  result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == repository.path else { throw RuntimeFailure.invalidScope }
            try registration.validate()
            try RuntimeStoragePolicy.write(registration, at: intent)
            try RuntimeStoragePolicy.privateDirectory(runtime)
            metadata = nil
        }
        let execution: RuntimeWorkspaceExecutionFactory = executionFactory ?? { _, run, resuming in
            guard run.provider == .codex, !resuming else { throw RuntimeFailure.unsupported }
            return CodexRuntimeExecution(launcher: launcher, executable: codex, directory: repository,
                registration: registration)
        }
        let storageIdentity = try RuntimeFileIdentity.capture(storageDirectory, directory: true, privateDirectory: true)
        let runtimeIdentity = try RuntimeFileIdentity.capture(runtime, directory: true, privateDirectory: true)
        let initialCheck: @Sendable () throws -> Void = {
            try registration.validate()
            try storageIdentity.validate(directory: true, privateDirectory: true)
            try runtimeIdentity.validate(directory: true, privateDirectory: true)
        }
        if metadata == nil { try Self.initializationCheckpoint?(.beforeJournal) }
        let host = try InProcessRuntimeHost(localDirectory: runtime, sourceCheck: initialCheck)
        do {
            let snapshot = try await host.snapshot()
            guard let storageID = snapshot.storageID, let workspaceID = snapshot.workspaceID else { throw RuntimeFailure.storageBlocked }
            let complete: Metadata
            if let metadata {
                guard metadata.storageID == storageID, metadata.workspaceID == workspaceID else { throw RuntimeFailure.storageBlocked }
                complete = metadata
            } else {
                guard snapshot.runs.isEmpty, try await host.workspaceTasks().isEmpty,
                      try await host.workspaceImport() == nil, try await host.parallelImport() == nil else { throw RuntimeFailure.storageBlocked }
                complete = Metadata(version: 1, storage: try .capture(storageDirectory, directory: true, privateDirectory: true),
                    runtime: try .capture(runtime, directory: true, privateDirectory: true), registration: registration,
                    storageID: storageID, workspaceID: workspaceID)
                try Self.initializationCheckpoint?(.beforeMetadata)
                try RuntimeStoragePolicy.write(complete, at: marker)
            }
            let sourceCheck: @Sendable () throws -> Void = {
                try initialCheck()
                guard try RuntimeStoragePolicy.read(Metadata.self, at: marker) == complete else { throw RuntimeFailure.storageBlocked }
            }
            try await host.bindLocalSourceCheck(sourceCheck)
            return RuntimeWorkspaceEngine(localHost: host, registration: registration, storageDirectory: storageDirectory,
                lockDirectory: lockDirectory, executionFactory: execution, sourceCheck: sourceCheck)
        } catch { await host.shutdown(); throw error }
    }
}
