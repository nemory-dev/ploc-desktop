import CryptoKit
import Darwin
import Foundation

public enum ParallelWorktreeState: String, Codable, Sendable {
    case creating, ready, integrating, conflicted, needsReview, attention
    public var title: String {
        switch self {
        case .creating: "격리 공간 준비 중"
        case .ready: "병렬 작업 준비"
        case .integrating: "통합 중"
        case .conflicted: "충돌 해결 필요"
        case .needsReview: "통합 결과 검토 필요"
        case .attention: "복구 확인 필요"
        }
    }
}

public struct ParallelWorktreeSource: Codable, Sendable {
    public let taskID: UUID
    public let runID: UUID
    public let provider: AgentProvider
    public let response: String
    public let expectedFingerprint: String
    public let responseHash: String?
    public let contentUnavailable: Bool?
    public init(taskID: UUID, runID: UUID, provider: AgentProvider, response: String, expectedFingerprint: String,
                responseHash: String? = nil, contentUnavailable: Bool? = nil) {
        self.taskID = taskID; self.runID = runID; self.provider = provider
        self.response = response; self.expectedFingerprint = expectedFingerprint
        self.responseHash = responseHash ?? AgentHandoff.hash(response); self.contentUnavailable = contentUnavailable
    }
}

extension ParallelWorktreeGroup {
    public mutating func removeRuntimeOutput(runID: UUID) {
        snapshots = snapshots.map { snapshot in
            guard snapshot.source.runID == runID else { return snapshot }
            let old = snapshot.source
            let source = ParallelWorktreeSource(taskID: old.taskID, runID: old.runID, provider: old.provider,
                response: "", expectedFingerprint: old.expectedFingerprint,
                responseHash: old.responseHash ?? AgentHandoff.hash(old.response), contentUnavailable: true)
            return ParallelWorktreeSnapshot(id: snapshot.id, source: source, patch: snapshot.patch, patchHash: snapshot.patchHash,
                workspacePath: snapshot.workspacePath, baseRevision: snapshot.baseRevision)
        }
    }
}

public struct ParallelWorktreeSnapshot: Codable, Sendable, Identifiable {
    public let id: UUID
    public let source: ParallelWorktreeSource
    public let patch: Data
    public let patchHash: String
    public let workspacePath: String
    public let baseRevision: String
}

public struct ParallelWorktreeGroup: Codable, Sendable, Identifiable {
    public let id: UUID
    public let repository: String
    public let baseRevision: String
    public let codexPath: String
    public let claudePath: String
    public let codexGoal: String
    public let claudeGoal: String
    public var integrationPath: String?
    public var integrationFingerprint: String? = nil
    public var state: ParallelWorktreeState
    public var snapshots: [ParallelWorktreeSnapshot]
    public var conflicts: [String]
    public var notice: String
    public var previousIntegrationPaths: [String]
    var nextSnapshotIndex: Int? = nil
}

/// Injected stores own the manifest's lifetime writer lease. Saves must be atomic.
public protocol ParallelManifestStore: Sendable {
    func load() async throws -> [ParallelWorktreeGroup]
    func save(_ groups: [ParallelWorktreeGroup]) async throws
}

/// Owns only worktrees recorded in its private manifest. No branch, commit, reset, removal or CLI launch is performed.
public actor ParallelWorktreeManager {
    public let directory: URL
    public let lockDirectory: URL
    private let manifestStore: (any ParallelManifestStore)?
    private var operationInProgress = false
    private let manifestLimit = 64 * 1_024 * 1_024
    private let patchLimit = 16 * 1_024 * 1_024
    private struct Manifest: Codable { var version = 1; var groups: [ParallelWorktreeGroup] }

    public init(directory: URL, lockDirectory: URL, manifestStore: (any ParallelManifestStore)? = nil) {
        self.directory = directory; self.lockDirectory = lockDirectory; self.manifestStore = manifestStore
    }
    private var root: URL { URL(fileURLWithPath: RuntimePath.canonical(directory)) }
    private var manifest: URL { root.appendingPathComponent("parallel-worktrees.json") }

    public func load() async throws -> [ParallelWorktreeGroup] {
        let owner = try ownership(); defer { owner?.release(); operationInProgress = false }
        var groups = try await readManifest()
        var changed = false
        for i in groups.indices {
            try validateRecord(groups[i])
            if groups[i].state == .creating || groups[i].state == .integrating || (groups[i].state == .ready && !groups[i].snapshots.isEmpty) {
                groups[i].state = .attention
                groups[i].notice = "작업 공간 변경 도중 연결이 종료되었습니다. 이전 경로를 보존했습니다. 고정된 스냅샷으로 새 통합 공간을 만드세요."
                changed = true
            }
            let paths = [groups[i].codexPath, groups[i].claudePath] + (groups[i].integrationPath.map { [$0] } ?? [])
            do {
                let options = try await safeOptions(URL(fileURLWithPath: groups[i].repository))
                for path in paths { try await validateWorktree(path, group: groups[i], options: options) }
                if groups[i].state == .needsReview && groups[i].integrationFingerprint == nil {
                    throw failure("이전 통합의 검토 지문이 없습니다. 새 통합 시도를 만드세요.")
                }
            } catch {
                groups[i].state = .attention
                groups[i].notice = "관리 중인 공간의 경로·HEAD·Git 연결을 확인하지 못했습니다. 기존 경로를 보존했습니다. " + error.localizedDescription
                changed = true
            }
        }
        if changed { try await save(groups) }
        return groups
    }

    public func create(repository: URL, codexGoal: String, claudeGoal: String, id: UUID = UUID()) async throws -> ParallelWorktreeGroup {
        try validateGoal(codexGoal); try validateGoal(claudeGoal)
        try rejectSymbolicLink(repository)
        let selected = URL(fileURLWithPath: RuntimePath.canonical(repository))
        let options = try await safeOptions(selected)
        let gitRoot = try await gitText(["rev-parse", "--show-toplevel"], at: selected, options: options).trimmingCharacters(in: .whitespacesAndNewlines)
        let locks = RuntimePath.canonical(lockDirectory)
        guard gitRoot == selected.path, !root.path.hasPrefix(selected.path + "/"), root.path != selected.path,
              !selected.path.hasPrefix(root.path + "/"), locks != selected.path, !locks.hasPrefix(selected.path + "/") else {
            throw failure("프로젝트의 최상위 Git 폴더와 프로젝트 밖 저장 위치를 선택하세요.")
        }
        let owner = try ownership(); defer { owner?.release(); operationInProgress = false }
        let sourceLease = try WorkspaceLease(directory: selected, lockDirectory: lockDirectory)
        defer { sourceLease.release() }
        let metadata = try await metadataLease(selected, options: options)
        defer { metadata.release() }
        try await validateRegistration(selected, options: options, requireLinked: false)
        let base = try await head(selected, options: options)
        guard try await gitText(["status", "--porcelain=v1", "-z", "--untracked-files=all"], at: selected, options: options).isEmpty else {
            throw failure("원본 프로젝트에 미커밋 변경이 있습니다. 직접 변경을 정리한 뒤 격리 공간을 만드세요.")
        }
        try await validateSupportedIndex(selected, options: options)
        var groups = try await readManifest()
        guard !groups.contains(where: { $0.id == id }) else { throw failure("같은 격리 공간 ID가 이미 존재합니다.") }
        let groupRoot = root.appendingPathComponent("worktrees/" + id.uuidString.lowercased())
        var group = ParallelWorktreeGroup(id: id, repository: selected.path, baseRevision: base,
            codexPath: groupRoot.appendingPathComponent("codex").path, claudePath: groupRoot.appendingPathComponent("claude").path,
            codexGoal: codexGoal, claudeGoal: claudeGoal, state: .creating, snapshots: [], conflicts: [], notice: "격리 공간을 준비하고 있습니다.", previousIntegrationPaths: [])
        groups.append(group)
        // Journal paths before Git changes the common worktree metadata.
        try await save(groups)
        do {
            try makeOwnedDirectory(groupRoot)
            try await addWorktree(group.codexPath, group: group, options: options)
            try await addWorktree(group.claudePath, group: group, options: options)
            group.state = .ready; group.notice = "두 작업 공간은 같은 커밋에서 분리되었습니다. 원본 프로젝트와 분리해 작업하세요."
            try await replace(group, in: &groups)
            return group
        } catch {
            group.state = .attention
            group.notice = "격리 공간 준비를 완료하지 못했습니다. 일부 생성된 경로를 보존했습니다. " + error.localizedDescription
            try await replace(group, in: &groups)
            throw error
        }
    }

    public func integrate(groupID: UUID, sources: [ParallelWorktreeSource]) async throws -> ParallelWorktreeGroup {
        let owner = try ownership(); defer { owner?.release(); operationInProgress = false }
        var groups = try await readManifest()
        var group = try find(groupID, in: groups)
        try validateRecord(group)
        guard group.state == .ready, group.snapshots.isEmpty,
              sources.count == 2, Set(sources.map(\.provider)).count == 2,
              sources.allSatisfy({ !$0.response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.response.hasPrefix("[앞부분 생략") && $0.response.utf8.count <= 1_048_576 }) else {
            throw failure("두 제공자의 종료된 실행과 사용자 확인 결과가 필요합니다. 기존 통합은 새 시도로 복구하세요.")
        }
        let repository = URL(fileURLWithPath: group.repository)
        let options = try await safeOptions(repository)
        let metadata = try await metadataLease(repository, options: options); defer { metadata.release() }
        let leases = try acquirePaths([group.repository, group.codexPath, group.claudePath]); defer { leases.forEach { $0.release() } }
        var snapshots: [ParallelWorktreeSnapshot] = []
        for provider in AgentProvider.allCases {
            guard let source = sources.first(where: { $0.provider == provider }) else { throw failure("실행 출처가 누락되었습니다.") }
            let path = provider == .codex ? group.codexPath : group.claudePath
            try await validateWorktree(path, group: group, options: options)
            let current = try await WorkspaceReview.capture(directory: URL(fileURLWithPath: path))
            guard !current.truncated, current.fingerprint == source.expectedFingerprint else {
                throw failure("확인 이후 작업 공간이 변경되었거나 Git 수집이 잘렸습니다. 현재 결과를 다시 확인하세요.")
            }
            let patch = try await capturePatch(path, base: group.baseRevision, options: options)
            let after = try await WorkspaceReview.capture(directory: URL(fileURLWithPath: path))
            guard !after.truncated, after.fingerprint == current.fingerprint else {
                throw failure("스냅샷 수집 중 파일이 변경되었습니다. 실행을 멈추고 다시 확인하세요.")
            }
            snapshots.append(ParallelWorktreeSnapshot(id: UUID(), source: source, patch: patch, patchHash: digest(patch),
                workspacePath: path, baseRevision: group.baseRevision))
        }
        group.snapshots = snapshots; group.state = .integrating
        // Freeze both complete patches atomically before creating any integration checkout.
        try await replace(group, in: &groups)
        return try await newAttempt(group: group, groups: &groups, options: options)
    }

    public func rebuildIntegration(groupID: UUID) async throws -> ParallelWorktreeGroup {
        let owner = try ownership(); defer { owner?.release(); operationInProgress = false }
        var groups = try await readManifest()
        let group = try find(groupID, in: groups)
        try validateRecord(group); try validateSnapshots(group)
        guard [.conflicted, .attention, .needsReview].contains(group.state) else {
            throw failure("현재 상태에서는 통합을 새로 만들 수 없습니다.")
        }
        let repository = URL(fileURLWithPath: group.repository)
        let options = try await safeOptions(repository)
        let metadata = try await metadataLease(repository, options: options); defer { metadata.release() }
        let leases = try acquirePaths([group.repository] + (group.integrationPath.map { [$0] } ?? [])); defer { leases.forEach { $0.release() } }
        return try await newAttempt(group: group, groups: &groups, options: options)
    }

    public func continueIntegration(groupID: UUID) async throws -> ParallelWorktreeGroup {
        let owner = try ownership(); defer { owner?.release(); operationInProgress = false }
        var groups = try await readManifest()
        var group = try find(groupID, in: groups)
        try validateRecord(group); try validateSnapshots(group)
        guard group.state == .conflicted, let path = group.integrationPath, let next = group.nextSnapshotIndex,
              (0...group.snapshots.count).contains(next) else { throw failure("이어갈 수 있는 충돌 통합 기록이 없습니다. 새 시도를 만드세요.") }
        let repository = URL(fileURLWithPath: group.repository)
        let options = try await safeOptions(repository)
        let metadata = try await metadataLease(repository, options: options); defer { metadata.release() }
        let leases = try acquirePaths([group.repository, path]); defer { leases.forEach { $0.release() } }
        try await validateWorktree(path, group: group, options: options)
        guard try await conflicts(path, options: options).isEmpty,
              try await git(["diff", "--quiet", "--no-ext-diff", "--no-textconv"], at: URL(fileURLWithPath: path), options: options).exitCode == 0,
              try await gitText(["ls-files", "--others", "--exclude-standard", "-z"], at: URL(fileURLWithPath: path), options: options).isEmpty else {
            throw failure("충돌 파일을 직접 수정하고 git add로 해결을 기록하세요. 미해결 index·미스테이징 변경·새 파일이 있으면 이어가지 않습니다.")
        }
        group.conflicts = []; group.state = .integrating
        try await replace(group, in: &groups)
        return try await applyRemaining(group: group, groups: &groups, options: options)
    }

    private func newAttempt(group original: ParallelWorktreeGroup, groups: inout [ParallelWorktreeGroup], options: [String]) async throws -> ParallelWorktreeGroup {
        var group = original
        try validateSnapshots(group)
        if let previous = group.integrationPath { group.previousIntegrationPaths.append(previous) }
        let path = root.appendingPathComponent("worktrees/" + group.id.uuidString.lowercased() + "/integration-" + UUID().uuidString.lowercased()).path
        group.integrationPath = path; group.integrationFingerprint = nil; group.nextSnapshotIndex = 0; group.conflicts = []; group.state = .integrating
        group.notice = "고정된 두 결과를 새 통합 공간에 적용하고 있습니다."
        try await replace(group, in: &groups)
        let leases = try acquirePaths([path]); defer { leases.forEach { $0.release() } }
        do {
            try await addWorktree(path, group: group, options: options)
            return try await applyRemaining(group: group, groups: &groups, options: options)
        } catch {
            group.state = .attention
            group.notice = "통합 작업을 완료하지 못했습니다. 이전 경로와 스냅샷을 보존했습니다. 새 시도로 복구하세요. " + error.localizedDescription
            try await replace(group, in: &groups)
            throw error
        }
    }

    private func applyRemaining(group original: ParallelWorktreeGroup, groups: inout [ParallelWorktreeGroup], options: [String]) async throws -> ParallelWorktreeGroup {
        var group = original
        guard let path = group.integrationPath, let start = group.nextSnapshotIndex else { throw failure("통합 journal이 없습니다.") }
        do {
            for index in start..<group.snapshots.count {
                try Task.checkCancellation()
                let snapshot = group.snapshots[index]
                guard snapshot.patchHash == digest(snapshot.patch) else { throw failure("보존된 패치 해시가 다릅니다.") }
                // In-progress journal deliberately points to the current patch: crashes require a fresh attempt, never replay.
                group.nextSnapshotIndex = index; try await replace(group, in: &groups)
                if !snapshot.patch.isEmpty {
                    let patchFile = try temporaryFile(snapshot.patch, suffix: ".patch")
                    defer { try? FileManager.default.removeItem(at: patchFile) }
                    let result = try await git(["apply", "--3way", "--index", "--whitespace=nowarn", "--", patchFile.path], at: URL(fileURLWithPath: path), options: options)
                    if result.exitCode != 0 {
                        let unresolved = try await conflicts(path, options: options)
                        if !unresolved.isEmpty {
                            group.state = .conflicted; group.conflicts = unresolved; group.nextSnapshotIndex = index + 1
                            group.notice = "충돌을 직접 수정하고 git add한 뒤 이어가세요. 새 통합 시도도 만들 수 있습니다."
                            try await replace(group, in: &groups)
                            return group
                        }
                        throw failure("Git 패치를 적용하지 못했습니다. 기존 통합을 보존했습니다. " + result.errorText)
                    }
                }
                group.nextSnapshotIndex = index + 1; try await replace(group, in: &groups)
            }
            let review = try await WorkspaceReview.capture(directory: URL(fileURLWithPath: path))
            try Task.checkCancellation()
            guard !review.truncated else { throw failure("통합 결과 Git 수집이 잘렸습니다. 읽기 전용 검토를 시작하지 않았습니다.") }
            group.integrationFingerprint = review.fingerprint
            group.state = .needsReview; group.conflicts = []; group.notice = "통합 변경이 준비되었습니다. 테스트와 읽기 전용 검토 후 직접 반영 여부를 판단하세요."
            try await replace(group, in: &groups)
            return group
        } catch {
            group.state = .attention; group.notice = "통합 결과가 불확실합니다. 고정된 스냅샷으로 새 시도를 만드세요. " + error.localizedDescription
            try await replace(group, in: &groups)
            throw error
        }
    }

    private func capturePatch(_ path: String, base: String, options: [String]) async throws -> Data {
        let cwd = URL(fileURLWithPath: path)
        try await validateSupportedIndex(cwd, options: options)
        let indexFile = root.appendingPathComponent("temporary-index-" + UUID().uuidString.lowercased())
        defer {
            try? FileManager.default.removeItem(at: indexFile)
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: indexFile.path + ".lock"))
        }
        let environment = ["GIT_INDEX_FILE": indexFile.path]
        try await checked(["read-tree", base], at: cwd, options: options, environment: environment)
        try await checked(["add", "-A", "--", "."], at: cwd, options: options, environment: environment)
        let result = try await git(["diff", "--cached", "--binary", "--full-index", "--no-ext-diff", "--no-textconv", "--no-color", base, "--", "."],
            at: cwd, options: options, environment: environment, limit: patchLimit)
        guard result.exitCode == 0 else { throw failure("전체 Git 패치를 읽지 못했습니다. " + result.errorText) }
        return result.stdout
    }

    private func addWorktree(_ path: String, group: ParallelWorktreeGroup, options: [String]) async throws {
        try validateOwnedPath(path)
        guard !FileManager.default.fileExists(atPath: path) else { throw failure("새 작업 공간 경로가 이미 있습니다. 기존 경로를 보존했습니다.") }
        try await checked(["worktree", "add", "--detach", "--", path, group.baseRevision], at: URL(fileURLWithPath: group.repository), options: options)
        try await validateWorktree(path, group: group, options: options)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path)
    }

    private func validateWorktree(_ path: String, group: ParallelWorktreeGroup, options: [String]) async throws {
        try validateOwnedPath(path)
        let cwd = URL(fileURLWithPath: path)
        try await validateRegistration(cwd, options: options, requireLinked: true)
        let actualRoot = try await gitText(["rev-parse", "--show-toplevel"], at: cwd, options: options).trimmingCharacters(in: .whitespacesAndNewlines)
        guard actualRoot == path, try await head(cwd, options: options) == group.baseRevision else {
            throw failure("관리 작업 공간의 HEAD 또는 경로가 고정된 기준과 다릅니다. 자동으로 되돌리지 않았습니다.")
        }
        let common = try await commonDirectory(cwd, options: options)
        let originalCommon = try await commonDirectory(URL(fileURLWithPath: group.repository), options: options)
        guard common == originalCommon else { throw failure("관리 작업 공간이 다른 Git 저장소를 가리킵니다.") }
    }

    private func validateRegistration(_ cwd: URL, options: [String], requireLinked: Bool) async throws {
        let marker = cwd.appendingPathComponent(".git")
        try rejectSymbolicLink(marker)
        var info = stat()
        guard lstat(marker.path, &info) == 0 else { throw failure("작업 공간의 Git 연결 파일이 없습니다.") }
        let kind = info.st_mode & S_IFMT
        guard kind == S_IFREG || (!requireLinked && kind == S_IFDIR), info.st_size <= 65_536 else {
            throw failure("작업 공간의 Git 연결 형식이 올바르지 않습니다.")
        }
        let gitPath = try await gitText(["rev-parse", "--absolute-git-dir"], at: cwd, options: options).trimmingCharacters(in: .whitespacesAndNewlines)
        let administrative = RuntimePath.canonical(URL(fileURLWithPath: gitPath))
        let common = try await commonDirectory(cwd, options: options)
        if kind == S_IFDIR {
            guard administrative == RuntimePath.canonical(marker), common == administrative else { throw failure("원본 Git 디렉터리 연결이 일치하지 않습니다.") }
            return
        }
        guard administrative.hasPrefix(common + "/worktrees/") else { throw failure("등록된 Git worktree 연결이 아닙니다.") }
        let backlink = URL(fileURLWithPath: administrative).appendingPathComponent("gitdir")
        let fd = open(backlink.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw failure("Git worktree 등록의 역방향 경로를 읽지 못했습니다.") }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var backlinkInfo = stat()
        guard fstat(fd, &backlinkInfo) == 0, (backlinkInfo.st_mode & S_IFMT) == S_IFREG, backlinkInfo.st_size <= 65_536,
              let bytes = try handle.read(upToCount: 65_537), bytes.count <= 65_536,
              let value = String(data: bytes, encoding: .utf8),
              RuntimePath.canonical(URL(fileURLWithPath: value.trimmingCharacters(in: .whitespacesAndNewlines))) == marker.path else {
            throw failure("Git worktree가 다른 공간의 index를 가리킵니다. 기존 경로를 보존했습니다.")
        }
    }

    private func validateSupportedIndex(_ cwd: URL, options: [String]) async throws {
        let entries = try await gitText(["ls-files", "--stage", "-z"], at: cwd, options: options)
        guard !entries.split(separator: "\0").contains(where: { $0.hasPrefix("160000 ") }) else {
            throw failure("서브모듈이 있는 프로젝트의 전체 변경 수집은 아직 지원하지 않습니다.")
        }
        let flags = try await gitText(["ls-files", "-v", "-z"], at: cwd, options: options)
        guard !flags.split(separator: "\0").contains(where: { $0.first == "S" || $0.first?.isLowercase == true }) else {
            throw failure("숨겨진 index 변경(skip-worktree/assume-unchanged)은 지원하지 않습니다.")
        }
        let names = try await gitText(["ls-files", "--cached", "--others", "--exclude-standard", "-z"], at: cwd, options: options)
        let paths = names.split(separator: "\0")
        guard paths.count <= 100_000 else { throw failure("작업 공간 파일 수가 수집 한도를 초과했습니다.") }
        var total: Int64 = 0
        for relative in Set(paths) {
            let file = cwd.appendingPathComponent(String(relative))
            var info = stat()
            guard lstat(file.path, &info) == 0 else { if errno == ENOENT { continue }; throw failure("파일 상태를 확인할 수 없습니다.") }
            let type = info.st_mode & S_IFMT
            guard type == S_IFREG || type == S_IFLNK else { throw failure("일반 파일과 Git 심볼릭 링크만 수집할 수 있습니다.") }
            total += max(0, info.st_size)
            guard info.st_size <= 32 * 1_024 * 1_024, total <= 128 * 1_024 * 1_024 else { throw failure("파일 크기가 전체 패치 수집 한도를 초과했습니다.") }
        }
    }

    private func conflicts(_ path: String, options: [String]) async throws -> [String] {
        let value = try await gitText(["diff", "--name-only", "--diff-filter=U", "-z", "--"], at: URL(fileURLWithPath: path), options: options)
        return value.split(separator: "\0").map(String.init).sorted()
    }
    private func head(_ cwd: URL, options: [String]) async throws -> String {
        let value = try await gitText(["rev-parse", "--verify", "HEAD^{commit}"], at: cwd, options: options).trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.count == 40 || value.count == 64, value.allSatisfy(\.isHexDigit) else { throw failure("커밋된 Git HEAD가 필요합니다.") }
        return value
    }
    private func commonDirectory(_ cwd: URL, options: [String]) async throws -> String {
        let value = try await gitText(["rev-parse", "--path-format=absolute", "--git-common-dir"], at: cwd, options: options).trimmingCharacters(in: .whitespacesAndNewlines)
        return RuntimePath.canonical(URL(fileURLWithPath: value))
    }
    private func metadataLease(_ cwd: URL, options: [String]) async throws -> WorkspaceLease {
        try WorkspaceLease(directory: URL(fileURLWithPath: try await commonDirectory(cwd, options: options)), lockDirectory: lockDirectory)
    }
    private func acquirePaths(_ paths: [String]) throws -> [WorkspaceLease] {
        var leases: [WorkspaceLease] = []
        do {
            for path in Set(paths).sorted() { leases.append(try WorkspaceLease(directory: URL(fileURLWithPath: path), lockDirectory: lockDirectory)) }
            return leases
        } catch { leases.forEach { $0.release() }; throw error }
    }

    private func ownership() throws -> WorkspaceLease? {
        guard !operationInProgress else { throw failure("다른 병렬 작업 처리가 진행 중입니다.") }
        if manifestStore != nil {
            try rejectSymbolicLink(directory); try rejectSymbolicLink(lockDirectory)
            try makeOwnedDirectory(root); operationInProgress = true; return nil
        }
        try rejectSymbolicLink(directory); try rejectSymbolicLink(lockDirectory)
        let lease = try WorkspaceLease(directory: root, lockDirectory: lockDirectory)
        do { try makeOwnedDirectory(root); operationInProgress = true; return lease } catch { lease.release(); throw error }
    }
    private func rejectSymbolicLink(_ file: URL) throws {
        var info = stat()
        if lstat(file.path, &info) == 0, (info.st_mode & S_IFMT) == S_IFLNK { throw failure("심볼릭 링크 경로는 관리 작업 공간으로 사용할 수 없습니다.") }
    }
    private func validateOwnedPath(_ path: String) throws {
        guard path.hasPrefix(root.path + "/"), !path.split(separator: "/", omittingEmptySubsequences: false).dropFirst().contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else {
            throw failure("앱이 소유한 작업 공간 경로가 아닙니다.")
        }
        var cursor = root
        for component in path.dropFirst(root.path.count + 1).split(separator: "/") {
            cursor.appendPathComponent(String(component)); try rejectSymbolicLink(cursor)
        }
        guard RuntimePath.canonical(URL(fileURLWithPath: path)) == path else { throw failure("관리 경로가 심볼릭 링크로 변경되었습니다.") }
    }
    private func makeOwnedDirectory(_ url: URL) throws {
        if url.path != root.path { try validateOwnedPath(url.path) }
        try rejectSymbolicLink(url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    private func validateRecord(_ group: ParallelWorktreeGroup) throws {
        let expected = root.appendingPathComponent("worktrees/" + group.id.uuidString.lowercased()).path
        guard group.codexPath == expected + "/codex", group.claudePath == expected + "/claude",
              group.repository == RuntimePath.canonical(URL(fileURLWithPath: group.repository)),
              group.baseRevision.allSatisfy(\.isHexDigit), [40, 64].contains(group.baseRevision.count) else { throw failure("관리 기록의 경로 또는 기준 커밋이 잘못되었습니다.") }
        try validateOwnedPath(group.codexPath); try validateOwnedPath(group.claudePath)
        for path in group.previousIntegrationPaths + (group.integrationPath.map { [$0] } ?? []) {
            guard path.hasPrefix(expected + "/integration-"), UUID(uuidString: String(path.dropFirst((expected + "/integration-").count))) != nil else { throw failure("관리 기록의 통합 경로가 잘못되었습니다.") }
            try validateOwnedPath(path)
        }
        if !group.snapshots.isEmpty { try validateSnapshots(group) }
    }
    private func validateSnapshots(_ group: ParallelWorktreeGroup) throws {
        guard group.snapshots.count == 2, Set(group.snapshots.map { $0.source.provider }).count == 2 else { throw failure("완전한 두 제공자의 고정 스냅샷이 없습니다. 생성 실패의 일부 경로는 직접 확인하세요.") }
        for snapshot in group.snapshots {
            guard snapshot.patch.count <= patchLimit, snapshot.patchHash == digest(snapshot.patch), snapshot.baseRevision == group.baseRevision,
                  snapshot.workspacePath == (snapshot.source.provider == .codex ? group.codexPath : group.claudePath) else { throw failure("고정 스냅샷의 경로·크기·해시를 검증하지 못했습니다.") }
        }
    }
    private func validateGoal(_ value: String) throws {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, value.utf8.count <= 16_384 else { throw failure("각 작업 목표는 비어 있지 않은 16 KiB 이하 텍스트여야 합니다.") }
    }
    private func find(_ id: UUID, in groups: [ParallelWorktreeGroup]) throws -> ParallelWorktreeGroup {
        guard let value = groups.first(where: { $0.id == id }) else { throw failure("병렬 작업 기록을 찾지 못했습니다.") }
        return value
    }
    private func replace(_ group: ParallelWorktreeGroup, in groups: inout [ParallelWorktreeGroup]) async throws {
        guard let index = groups.firstIndex(where: { $0.id == group.id }) else { throw failure("병렬 작업 기록이 없습니다.") }
        groups[index] = group; try await save(groups)
    }
    private func readManifest() async throws -> [ParallelWorktreeGroup] {
        if let manifestStore { return try await manifestStore.load() }
        try rejectSymbolicLink(manifest)
        let fd = open(manifest.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { if errno == ENOENT { return [] }; throw failure("병렬 기록을 읽을 수 없습니다.") }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_size <= manifestLimit else { throw failure("병렬 기록의 형식 또는 크기가 올바르지 않습니다.") }
        let data = try handle.read(upToCount: manifestLimit + 1) ?? Data()
        guard data.count <= manifestLimit else { throw failure("병렬 기록 크기 한도를 초과했습니다.") }
        return try Self.decodeManifest(data)
    }
    public nonisolated static func decodeManifest(_ data: Data) throws -> [ParallelWorktreeGroup] {
        guard data.count <= 64 * 1_024 * 1_024 else { throw AgentRuntimeError.message("병렬 기록 크기 한도를 초과했습니다.") }
        let result = try JSONDecoder().decode(Manifest.self, from: data)
        guard result.version == 1, result.groups.count <= 200, Set(result.groups.map(\.id)).count == result.groups.count else { throw AgentRuntimeError.message("지원하지 않는 병렬 기록입니다.") }
        return result.groups
    }
    public nonisolated static func encodeManifest(_ groups: [ParallelWorktreeGroup]) throws -> Data {
        let data = try JSONEncoder().encode(Manifest(groups: groups))
        guard data.count <= 64 * 1_024 * 1_024, groups.count <= 200 else { throw AgentRuntimeError.message("병렬 기록 저장 한도를 초과했습니다.") }
        return data
    }
    private func save(_ groups: [ParallelWorktreeGroup]) async throws {
        if let manifestStore { try await manifestStore.save(groups); return }
        let data = try Self.encodeManifest(groups)
        try rejectSymbolicLink(manifest)
        let temporary = try temporaryFile(data, suffix: ".json")
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard rename(temporary.path, manifest.path) == 0 else { throw failure("병렬 기록을 교체하지 못했습니다. 기존 파일을 보존했습니다.") }
    }
    private func temporaryFile(_ data: Data, suffix: String) throws -> URL {
        let url = root.appendingPathComponent("temporary-" + UUID().uuidString.lowercased() + suffix)
        let fd = open(url.path, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw failure("비공개 임시 파일을 만들지 못했습니다.") }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do { try handle.write(contentsOf: data); try handle.synchronize(); try handle.close() }
        catch { try? handle.close(); try? FileManager.default.removeItem(at: url); throw error }
        return url
    }
    private func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    private func failure(_ message: String) -> AgentRuntimeError { .message(message) }

    // Reject executable Git extensions before operations. Binary patches remain Data throughout.
    private func safeOptions(_ cwd: URL) async throws -> [String] {
        let options = ["--no-optional-locks", "--no-pager", "--literal-pathspecs", "-c", "core.hooksPath=/dev/null", "-c", "core.fsmonitor=false",
                       "-c", "submodule.recurse=false", "-c", "core.autocrlf=false", "-c", "core.safecrlf=false",
                       "-c", "core.splitIndex=false", "-c", "gc.auto=0", "-c", "maintenance.auto=false"]
        let result = try await git(["config", "--null", "--name-only", "--get-regexp", "^(filter\\..*|merge\\..*\\.driver)$"], at: cwd, options: options)
        guard result.exitCode == 0 || result.exitCode == 1 else { throw failure("Git 확장 설정을 검사하지 못했습니다.") }
        guard try result.text().isEmpty else {
            throw failure("Git filter 또는 사용자 정의 merge driver가 설정된 프로젝트는 안전한 자동 수집·통합을 지원하지 않습니다. 기존 설정은 변경하지 않았습니다.")
        }
        return options
    }
    private func checked(_ args: [String], at cwd: URL, options: [String], environment: [String: String] = [:]) async throws {
        let result = try await git(args, at: cwd, options: options, environment: environment)
        guard result.exitCode == 0 else { throw failure("Git 작업을 완료하지 못했습니다. " + result.errorText) }
    }
    private func gitText(_ args: [String], at cwd: URL, options: [String]) async throws -> String {
        let result = try await git(args, at: cwd, options: options)
        guard result.exitCode == 0 else { throw failure("Git 상태를 읽지 못했습니다. " + result.errorText) }
        return try result.text()
    }
    private func git(_ args: [String], at cwd: URL, options: [String], environment: [String: String] = [:], limit: Int = 2 * 1_024 * 1_024) async throws -> ParallelGitResult {
        try Task.checkCancellation()
        var env = CLIConfiguration.environment(directory: cwd.path)
        for (key, value) in environment { env[key] = value }
        return try await ParallelGitCommand.run(arguments: options + args, directory: cwd, environment: env, limit: limit)
    }
}

private struct ParallelGitResult: Sendable {
    let stdout: Data
    let stderr: Data
    let exitCode: Int32
    var errorText: String { String(decoding: stderr.prefix(4_096), as: UTF8.self) }
    func text() throws -> String {
        guard let value = String(data: stdout, encoding: .utf8) else { throw AgentRuntimeError.message("UTF-8로 표현할 수 없는 Git 경로·출력은 지원하지 않습니다. 원문은 변경하지 않았습니다.") }
        return value
    }
}

private final class ParallelGitCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func cancel() { lock.lock(); value = true; lock.unlock() }
    var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return value }
}

private enum ParallelGitCommand {
    static func run(arguments: [String], directory: URL, environment: [String: String], limit: Int) async throws -> ParallelGitResult {
        let cancellation = ParallelGitCancellation()
        return try await withTaskCancellationHandler {
            try await Task.detached(priority: .userInitiated) {
                let process = Process(), output = Pipe(), errors = Pipe()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
                process.arguments = arguments; process.currentDirectoryURL = directory; process.environment = environment
                process.standardInput = FileHandle.nullDevice; process.standardOutput = output; process.standardError = errors
                try Task.checkCancellation()
                try process.run()
                let outFD = output.fileHandleForReading.fileDescriptor, errFD = errors.fileHandleForReading.fileDescriptor
                defer { try? output.fileHandleForReading.close(); try? errors.fileHandleForReading.close() }
                _ = fcntl(outFD, F_SETFL, O_NONBLOCK); _ = fcntl(errFD, F_SETFL, O_NONBLOCK)
                var out = Data(), err = Data(), truncated = false
                func drain(_ fd: Int32, into data: inout Data) {
                    var bytes = [UInt8](repeating: 0, count: 16_384)
                    while true {
                        let count = read(fd, &bytes, bytes.count)
                        guard count > 0 else { break }
                        let remaining = max(0, limit - data.count)
                        data.append(contentsOf: bytes.prefix(min(count, remaining)))
                        if count > remaining { truncated = true }
                    }
                }
                let deadline = Date().addingTimeInterval(30)
                var failure: Error?
                while true {
                    drain(outFD, into: &out); drain(errFD, into: &err)
                    if !process.isRunning { break }
                    if cancellation.cancelled || Date() >= deadline || truncated {
                        failure = cancellation.cancelled ? CancellationError() : AgentRuntimeError.message(truncated ? "Git 출력 수집 한도를 초과했습니다. 부분 패치를 사용하지 않았습니다." : "Git 작업 시간이 초과되었습니다. 기존 경로를 보존했습니다.")
                        if process.isRunning { process.terminate() }
                        let grace = Date().addingTimeInterval(0.3)
                        while process.isRunning && Date() < grace { try await Task.sleep(for: .milliseconds(10)) }
                        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                        process.waitUntilExit(); break
                    }
                    try await Task.sleep(for: .milliseconds(10))
                }
                drain(outFD, into: &out); drain(errFD, into: &err)
                if let failure { throw failure }
                guard !truncated else { throw AgentRuntimeError.message("Git 출력 수집 한도를 초과했습니다. 부분 패치를 사용하지 않았습니다.") }
                return ParallelGitResult(stdout: out, stderr: err, exitCode: process.terminationStatus)
            }.value
        } onCancel: { cancellation.cancel() }
    }
}
