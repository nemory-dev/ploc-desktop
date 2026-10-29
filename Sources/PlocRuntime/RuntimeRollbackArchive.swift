import Darwin
import Foundation
import PlocCore
import PlocRuntimeProtocol

/// Trusted local compatibility export. It never selects a legacy writer or overwrites a source.
public enum RuntimeRollbackArchive {
    public static func create(single: RuntimeOperationsHost, parallel: RuntimeOperationsHost, to destination: URL) async throws {
        guard single !== parallel, single.workspace != nil, parallel.parallel != nil,
              destination.path == RuntimePath.canonical(destination), !FileManager.default.fileExists(atPath: destination.path) else { throw RuntimeFailure.invalidScope }
        _ = try OwnedProcess.validateSyntheticRoot(destination.deletingLastPathComponent())
        try await single.suspendForArchive()
        do { try await parallel.suspendForArchive() }
        catch { await single.resumeAfterArchive(); throw error }
        do {
            let before = try await checkpoints(single: single, parallel: parallel)
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            let incomplete = destination.appendingPathComponent("rollback-incomplete")
            guard FileManager.default.createFile(atPath: incomplete.path, contents: Data("unverified".utf8), attributes: [.posixPermissions: 0o600]) else { throw RuntimeFailure.storageBlocked }
            try await single.exportCompatibility(to: destination.appendingPathComponent("single"))
            try await parallel.exportCompatibility(to: destination.appendingPathComponent("parallel"))
            // Both exporters decode and compare their records. Check sources and revisions again
            // after both awaits; a partial export never authorizes a legacy writer.
            guard try await checkpoints(single: single, parallel: parallel) == before else { throw RuntimeFailure.staleRevision }
            try RuntimeLegacySource.reconcileMarker(directory: destination, manifest: before, name: "rollback-archive.json")
            try FileManager.default.removeItem(at: incomplete)
            let fd = open(destination.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { throw RuntimeFailure.storageBlocked }
            defer { close(fd) }
            guard fsync(fd) == 0 else { throw RuntimeFailure.storageBlocked }
        } catch {
            await parallel.resumeAfterArchive(); await single.resumeAfterArchive()
            throw error
        }
        await parallel.resumeAfterArchive(); await single.resumeAfterArchive()
    }
    private struct Checkpoint: Codable, Equatable {
        let storageID: UUID
        let workspaceID: UUID
        let revision: UInt64
        let eventSequence: UInt64
        init(_ snapshot: RuntimeSnapshot) throws {
            guard let storageID = snapshot.storageID, let workspaceID = snapshot.workspaceID, let revision = snapshot.revision else { throw RuntimeFailure.notReady }
            self.storageID = storageID; self.workspaceID = workspaceID; self.revision = revision; eventSequence = snapshot.eventSequence
        }
    }
    private struct Manifest: Codable, Equatable {
        let version: Int
        let single: Checkpoint
        let parallel: Checkpoint
    }
    private static func checkpoints(single: RuntimeOperationsHost, parallel: RuntimeOperationsHost) async throws -> Manifest {
        try await .init(version: 1, single: Checkpoint(single.archiveCheckpoint()), parallel: Checkpoint(parallel.archiveCheckpoint()))
    }
}
