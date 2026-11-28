import Darwin
import CryptoKit
import Foundation

public struct WorkspaceReview: Codable, Sendable {
    public let capturedAt: Date
    public let rootPath: String
    public let revision: String
    public let status: String
    public let diff: String
    public let truncated: Bool
    public var handoffDiff: String? = nil

    private static func runGit(_ args: [String], in directory: URL, allowFailure: Bool = false,
                               literalPaths: Bool = true) async throws -> CommandResult {
        let result = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"),
            arguments: ["--no-optional-locks"] + (literalPaths ? ["--literal-pathspecs"] : []) + ["-c", "core.fsmonitor=false"] + args,
            directory: directory, timeout: 15)
        guard allowFailure || result.exitCode == 0 else {
            throw AgentRuntimeError.message("Git 상태를 읽을 수 없습니다. Git 프로젝트 폴더와 접근 권한을 확인하세요.")
        }
        return result
    }

    package static func repositoryRoot(directory: URL) async throws -> String {
        let root = try await runGit(["rev-parse", "--show-toplevel"], in: directory)
        return RuntimePath.canonical(URL(fileURLWithPath: root.stdout.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    public static func capture(directory: URL) async throws -> WorkspaceReview {
        func git(_ args: [String], allowFailure: Bool = false, literalPaths: Bool = true) async throws -> CommandResult {
            try await runGit(args, in: directory, allowFailure: allowFailure, literalPaths: literalPaths)
        }
        let rootPath = try await repositoryRoot(directory: directory)
        let revision = try await git(["rev-parse", "--verify", "HEAD"], allowFailure: true)
        let status = try await git(["status", "--porcelain=v1", "-z", "--untracked-files=normal"])
        let unstaged = try await git(["diff", "--no-ext-diff", "--no-textconv", "--no-color", "--", "."])
        let staged = try await git(["diff", "--cached", "--no-ext-diff", "--no-textconv", "--no-color", "--", "."])
        let publicUnstaged = try await git(["diff", "--no-ext-diff", "--no-textconv", "--no-color", "--", "."] + HandoffScope.exclusions, literalPaths: false)
        let publicStaged = try await git(["diff", "--cached", "--no-ext-diff", "--no-textconv", "--no-color", "--", "."] + HandoffScope.exclusions, literalPaths: false)
        let newFiles = try await git(["ls-files", "--others", "--exclude-standard", "-z", "--", "."])
        let paths = newFiles.stdout.split(separator: "\0").map(String.init)
        var previews = "", safePreviews = "", previewTruncated = paths.count > 20 || newFiles.truncated
        for relative in paths.prefix(20) {
            let start = previews.endIndex
            defer {
                safePreviews += HandoffScope.isPrivate(relative) ? "\n[인증/환경 설정 파일 내용 제외]\n" : String(previews[start...])
            }
            let file = URL(fileURLWithPath: RuntimePath.canonical(directory.appendingPathComponent(relative)))
            previews += "\n새 파일: \(relative)\n"
            if (try? directory.appendingPathComponent(relative).resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
                if let target = try? FileManager.default.destinationOfSymbolicLink(atPath: directory.appendingPathComponent(relative).path) {
                    let hash = SHA256.hash(data: Data(target.utf8)).map { String(format: "%02x", $0) }.joined()
                    previews += "[심볼릭 링크 · 대상 문자열 SHA256: \(hash) · 대상 내용 생략]\n"
                } else {
                    previews += "[심볼릭 링크 대상 확인 실패 · 내용 생략]\n"
                    previewTruncated = true
                }
                continue
            }
            guard file.path.hasPrefix(rootPath + "/"),
                  (try? directory.appendingPathComponent(relative).resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true else {
                previews += "[심볼릭 링크 또는 프로젝트 밖 파일 · 내용 생략]\n"
                continue
            }
            let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else { previews += "[읽기 실패]\n"; continue }
            defer { close(fd) }
            var info = stat()
            var actual = [CChar](repeating: 0, count: Int(MAXPATHLEN))
            guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
                  fcntl(fd, F_GETPATH, &actual) == 0,
                  String(decoding: actual.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self).hasPrefix(rootPath + "/") else {
                previews += "[일반 프로젝트 파일이 아님 · 내용 생략]\n"; continue
            }
            var bytes = [UInt8](repeating: 0, count: 65_536)
            let count = read(fd, &bytes, bytes.count)
            guard count >= 0 else { previews += "[읽기 실패]\n"; continue }
            let data = Data(bytes.prefix(count))
            previews += "[SHA256: " + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() + "]\n"
            if data.contains(0) { previews += "[바이너리 · 내용 생략]\n" }
            else { previews += String(decoding: data, as: UTF8.self) + "\n" }
            if info.st_size > count { previews += "[64 KiB 이후 생략]\n"; previewTruncated = true }
        }
        return WorkspaceReview(capturedAt: Date(), rootPath: rootPath,
                               revision: revision.exitCode == 0 ? revision.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : "커밋 없음",
                               status: status.stdout.replacingOccurrences(of: "\0", with: "\n"),
                               diff: "미스테이징 변경\n" + unstaged.stdout + "\n스테이징 변경\n" + staged.stdout + "\n새 파일 미리보기\n" + previews,
                               truncated: status.truncated || unstaged.truncated || staged.truncated || publicUnstaged.truncated || publicStaged.truncated || previewTruncated,
                               handoffDiff: "미스테이징 변경\n" + publicUnstaged.stdout + "\n스테이징 변경\n" + publicStaged.stdout + "\n새 파일 미리보기\n" + safePreviews)
    }
}
