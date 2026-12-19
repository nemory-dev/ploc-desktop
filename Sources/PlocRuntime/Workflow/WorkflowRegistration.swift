import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol

/// Local workflow registration is separate from the legacy/mobile implementation-only policy.
/// This constructor is synthetic-only until the actual provider gates are independently verified.
public struct WorkflowRegistration: Codable, Equatable, Sendable {
    public let projectID: UUID
    public let provider: WorkflowProvider
    public let role: WorkflowRole
    /// nil retains the legacy CLI-default behavior and encoding.
    public let modelRequest: WorkflowModelRequest?
    /// Independent, completed --version observation for these executable bytes. Not model attestation.
    public let cliVersionEvidence: WorkflowCLIVersionEvidence?
    let directory: RuntimeFileIdentity
    let executable: RuntimeFileIdentity
    let launcher: RuntimeFileIdentity
    let executableDigest: String
    private let launcherDigest: String
    public init(project: WorkflowProject, provider: WorkflowProvider, role: WorkflowRole,
                directory: URL, executable: URL, launcher: URL, modelRequest: WorkflowModelRequest? = nil,
                cliVersionEvidence: WorkflowCLIVersionEvidence? = nil) throws {
        guard project.isSynthetic else { throw WorkflowAdapterError.actualGateClosed }
        try modelRequest?.validate(provider: provider)
        try project.validate()
        _ = try OwnedProcess.validateSyntheticRoot(directory)
        guard executable.path.hasPrefix(directory.path + "/") else { throw RuntimeFailure.invalidScope }
        projectID = project.id; self.provider = provider; self.role = role
        self.modelRequest = modelRequest
        self.cliVersionEvidence = cliVersionEvidence
        self.directory = try .capture(directory, directory: true, privateDirectory: true)
        self.executable = try .capture(executable, directory: false)
        self.launcher = try .capture(launcher, directory: false)
        executableDigest = try Self.digest(self.executable)
        launcherDigest = try Self.digest(self.launcher)
        try cliVersionEvidence?.validate(projectID: projectID, provider: provider, executableDigest: executableDigest)
    }
    public func validate() throws {
        try modelRequest?.validate(provider: provider)
        _ = try OwnedProcess.validateSyntheticRoot(URL(fileURLWithPath: directory.path))
        try directory.validate(directory: true, privateDirectory: true)
        try executable.validate(directory: false)
        try launcher.validate(directory: false)
        guard executable.path.hasPrefix(directory.path + "/") else { throw RuntimeFailure.invalidScope }
        guard try Self.digest(executable) == executableDigest, try Self.digest(launcher) == launcherDigest
        else { throw RuntimeFailure.storageBlocked }
        try cliVersionEvidence?.validate(projectID: projectID, provider: provider, executableDigest: executableDigest)
    }
    static func digest(_ identity: RuntimeFileIdentity) throws -> String {
        let fd = Darwin.open(identity.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw RuntimeFailure.storageBlocked }
        defer { Darwin.close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, UInt64(info.st_dev) == identity.device, info.st_ino == identity.inode,
              info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1, info.st_size > 0, info.st_size <= 16_777_216
        else { throw RuntimeFailure.storageBlocked }
        var bytes = Data(count: Int(info.st_size)), offset = 0
        while offset < bytes.count {
            let count = bytes.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress!.advanced(by: offset), $0.count - offset) }
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { throw RuntimeFailure.storageBlocked }
            offset += count
        }
        var tail: UInt8 = 0
        var count: Int
        repeat { count = Darwin.read(fd, &tail, 1) } while count < 0 && errno == EINTR
        guard count == 0 else { throw RuntimeFailure.storageBlocked }
        try identity.validate(directory: false)
        return WorkflowDigest.hash(bytes)
    }
}

/// A journal's UUIDs alone cannot distinguish a replacement copy of its database.
struct WorkflowJournalFileIdentity: Codable, Equatable, Sendable {
    let path: String
    let device: UInt64
    let inode: UInt64
    static func capture(_ url: URL) throws -> Self {
        var info = stat()
        guard url.path == RuntimePath.canonical(url), lstat(url.path, &info) == 0,
              info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(), info.st_mode & 0o077 == 0, info.st_nlink == 1
        else { throw RuntimeFailure.storageBlocked }
        return .init(path: url.path, device: UInt64(info.st_dev), inode: info.st_ino)
    }
    func validate() throws {
        guard try Self.capture(URL(fileURLWithPath: path)) == self else { throw RuntimeFailure.storageBlocked }
    }
}
