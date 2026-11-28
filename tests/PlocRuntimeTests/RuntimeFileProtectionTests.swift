import Darwin
import Foundation
import Testing
import PlocRuntimeProtocol
@testable import PlocRuntime

@Suite(.serialized)
struct RuntimeFileProtectionTests {
    private let backupExclusionAttribute = "com.apple.metadata:com_apple_backup_excludeItem"

    @Test func outputAndApprovalCommitsPreserveUnchangedFileProtection() throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        // Prepare the already-excluded state synchronously. Foundation's setter can
        // rewrite the marker after returning and change ctime during the assertion.
        let marker = try PropertyListSerialization.data(fromPropertyList: "com.apple.backupd", format: .binary, options: 0)
        let seeded = marker.withUnsafeBytes {
            setxattr(fixture.root.path, backupExclusionAttribute, $0.baseAddress, $0.count, 0, XATTR_CREATE | XATTR_NOFOLLOW)
        }
        let seedError = errno
        try #require(seeded == 0, "initial backup exclusion marker: errno=\(seedError)")
        try requireBackupExclusion(fixture.root)
        let journal = try RuntimeJournal(directory: fixture.root); defer { journal.close() }
        let start = RuntimeCommand(kind: .startTask)
        let run = RuntimeRunSnapshot(commandID: start.commandID, goal: "synthetic metadata writes")
        _ = try journal.accept(start, hash: "start", run: run, isNew: true)
        // These small transactions stay in WAL. Neither the directory nor the main DB
        // needs a metadata write when its permissions and backup exclusion already match.
        let paths = [fixture.root, fixture.root.appendingPathComponent("runtime.sqlite")]
        for path in paths { try requireBackupExclusion(path) }
        let before = try paths.map(fileInfo)
        let bytes = Data(repeating: 65, count: 32 * 1024)
        try journal.appendProviderOutput(runID: run.id, bytes: bytes)
        let (base, _) = try approvalForTest()
        var scope = base.scope; scope.runID = run.id; scope.runGeneration = run.generation
        let approval = RuntimeApproval(scope: scope, detail: "synthetic approval", expiresAt: base.expiresAt)
        try journal.insertApproval(approval)
        let answer = RuntimeCommand(kind: .answerApproval, runID: run.id,
            approvalAnswer: .init(approvalID: approval.id, scope: scope, allow: true))
        _ = try journal.claimApproval(answer, hash: "redacted", record: journal.approvalRecord(approval.id),
            digest: "epoch-hmac", claimID: UUID())
        for (path, original) in zip(paths, before) {
            let current = try fileInfo(path)
            #expect(current.st_ino == original.st_ino)
            #expect(current.st_mtimespec.tv_sec == original.st_mtimespec.tv_sec)
            #expect(current.st_mtimespec.tv_nsec == original.st_mtimespec.tv_nsec)
            #expect(current.st_ctimespec.tv_sec == original.st_ctimespec.tv_sec &&
                current.st_ctimespec.tv_nsec == original.st_ctimespec.tv_nsec, "unchanged ctime: \(path.lastPathComponent)")
        }
        #expect(try journal.receipt(answer.commandID).approvalID == approval.id)
        #expect(try journal.outputStatus(run.id).retainedBytes == UInt64(bytes.count))
    }

    @Test func changedFileProtectionIsRecheckedAndRestoredBeforeCommit() throws {
        let fixture = try RuntimeFixture(); defer { fixture.remove() }
        let journal = try RuntimeJournal(directory: fixture.root); defer { journal.close() }
        let start = RuntimeCommand(kind: .startTask)
        let run = RuntimeRunSnapshot(commandID: start.commandID, goal: "synthetic protection repair")
        _ = try journal.accept(start, hash: "start", run: run, isNew: true)
        let names = ["", "runtime.sqlite", "runtime.sqlite-wal", "runtime.sqlite-shm"]
        for name in names {
            var url = name.isEmpty ? fixture.root : fixture.root.appendingPathComponent(name)
            // Inject the damage synchronously. Foundation's exclusion setter can change
            // the xattr again after returning, racing the journal's subsequent repair.
            // Children may inherit exclusion from the directory without their own xattr.
            let removed = removexattr(url.path, backupExclusionAttribute, XATTR_NOFOLLOW)
            let removalError = errno
            try #require(removed == 0 || removalError == ENOATTR,
                "backup exclusion removal: \(url.lastPathComponent), errno=\(removalError)")
            url.removeCachedResourceValue(forKey: .isExcludedFromBackupKey)
            try #require(url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == false,
                "backup exclusion damage: \(url.lastPathComponent)")
            if !name.isEmpty { try #require(chmod(url.path, 0o400) == 0) }
        }
        try journal.appendProviderOutput(runID: run.id, bytes: Data("retained".utf8))
        for name in names {
            var url = name.isEmpty ? fixture.root : fixture.root.appendingPathComponent(name)
            url.removeCachedResourceValue(forKey: .isExcludedFromBackupKey)
            #expect(try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true,
                "backup exclusion repair: \(url.lastPathComponent)")
            let info = try fileInfo(url)
            #expect(info.st_mode & 0o777 == (name.isEmpty ? 0o700 : 0o600))
        }
        #expect(try journal.outputStatus(run.id).retainedBytes == 8)
    }

    private func requireBackupExclusion(_ url: URL) throws {
        var fresh = url
        fresh.removeCachedResourceValue(forKey: .isExcludedFromBackupKey)
        try #require(fresh.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true,
            "initial backup exclusion: \(url.lastPathComponent)")
    }

    private func fileInfo(_ url: URL) throws -> stat {
        var info = stat()
        try #require(lstat(url.path, &info) == 0)
        return info
    }
}
