import Foundation
import PlocCore

/// Isolated synthetic roots. Never opens legacy tasks, HOME or an installed model CLI.
struct ConnectedWorkspaceFixture {
    let runtime: RuntimeFixture
    let storage: URL
    let project: URL
    let gateway: URL
    let locks: URL
    init() throws {
        runtime = try RuntimeFixture()
        storage = runtime.root.appendingPathComponent("storage")
        project = runtime.root.appendingPathComponent("project")
        gateway = runtime.root.appendingPathComponent("gateway")
        locks = runtime.root.appendingPathComponent("locks")
        for directory in [storage, gateway, locks] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        }
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o755])
    }
    func initializeGit() async throws {
        _ = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"), arguments: ["init", "-q"], directory: project)
    }
    func remove() { runtime.remove() }
}
