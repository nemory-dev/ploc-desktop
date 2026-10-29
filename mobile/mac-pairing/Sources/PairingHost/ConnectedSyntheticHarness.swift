import Darwin
import Foundation
import PairingCore
import PlocCore
import PlocRuntime
import PlocRuntimeProtocol

/// Explicit loopback-only fixture. The default PairingHost remains the original synthetic host.
@available(macOS 15.0, *)
enum ConnectedSyntheticHarness {
    private final class ServerStop: @unchecked Sendable {
        private let lock = NSLock()
        private var value: TLSServer?
        func set(_ server: TLSServer) { lock.withLock { value = server } }
        func stop() { lock.withLock { value }?.stop() }
    }
    @MainActor static func run(arguments: [String]) async throws {
        func option(_ name: String, fallback: String? = nil) throws -> String {
            if let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) { return arguments[index + 1] }
            if let fallback { return fallback }; throw PairingError.malformed
        }
        let path = try option("--storage-directory")
        guard path.hasPrefix("/private/tmp/ploc-connected-e2e-"),
              try option("--bind", fallback: "127.0.0.1") == "127.0.0.1",
              try option("--advertise", fallback: "127.0.0.1") == "127.0.0.1",
              let port = UInt16(try option("--port", fallback: "0")) else { throw PairingError.denied }
        let root = URL(fileURLWithPath: path)
        try PrivateFiles.validateDirectory(root)
        let processLock = open(root.appendingPathComponent("connected-harness.lock").path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard processLock >= 0 else { throw PairingError.storage }
        defer { close(processLock) }
        guard flock(processLock, LOCK_EX | LOCK_NB) == 0 else { throw PairingError.storage }
        func directory(_ name: String) throws -> URL {
            let value = root.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: value.path) {
                try FileManager.default.createDirectory(at: value, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            }
            try PrivateFiles.validateDirectory(value); return value
        }
        let repository = try directory("repository"), storage = try directory("workspace"), gateway = try directory("gateway"), locks = try directory("locks")
        if !FileManager.default.fileExists(atPath: repository.appendingPathComponent(".git").path) {
            let result = try await BoundedCommand.run(executable: URL(fileURLWithPath: "/usr/bin/git"),
                arguments: ["-c", "core.hooksPath=/dev/null", "init", "--quiet"], directory: repository)
            guard result.exitCode == 0 else { throw PairingError.storage }
        }
        let launcher = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("PlocPTYLauncher")
        let fixture = try SyntheticPairingExecution(root: repository, launcher: launcher)
        let executable = repository.appendingPathComponent("synthetic-device-task.sh")
        try await CommandExecutionPolicy.$allowedTestExecutables.withValue([launcher.path, executable.path]) {
            let local = RuntimeLocalWorkspace(storageDirectory: storage, repository: repository, launcher: launcher, codex: executable, lockDirectory: locks)
            let workspace = try await local.open(executionFactory: { _, _, _ in fixture })
            let repositoryID = UUID(), facade = RuntimeOperationsHost(workspace: workspace, repositories: [repositoryID: repository])
            let scope = try await facade.workspaceScope()
            let gate = WorkspaceAccessGate(storageID: scope.storageID, workspaceID: scope.workspaceID), stop = ServerStop()
            let access = try WorkspaceAccessController(directory: storage, storageID: scope.storageID, workspaceID: scope.workspaceID,
                alias: "합성 연결 작업 공간", gate: gate, onFailure: { stop.stop() })
            let identity = try TLSIdentity(directory: gateway, advertisedHost: "127.0.0.1")
            let authority = try PairingAuthority(directory: gateway, hostID: PairingAuthority.digest(identity.certificate), accessGate: gate)
            let bridge = WorkspacePairingBridge(facade: facade, workspace: workspace, gate: gate, alias: access.alias)
            let router = PairingRouter(authority: authority, bridge: bridge)
            var server: TLSServer?
            do {
                print("READY_OFF"); fflush(stdout)
                while let line = await Task.detached(operation: { readLine() }).value {
                    let parts = line.split(separator: " ").map(String.init)
                    do {
                        switch parts.first {
                        case "listener-on":
                            guard server == nil else { throw PairingError.denied }
                            let created = try TLSServer(bind: "127.0.0.1", port: port, identity: identity, router: router)
                            let actual = try await created.start(), token = try await authority.offer()
                            server = created; stop.set(created)
                            let qr = try JSONSerialization.data(withJSONObject: ["version": 1, "endpoint": "https://127.0.0.1:\(actual)",
                                "certificate": identity.certificate.base64EncodedString(), "token": token,
                                "expiresAt": Int(Date().addingTimeInterval(120).timeIntervalSince1970)])
                            let encoded = qr.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
                            try PrivateFiles.write(Data(("ploc-pair:v1:" + encoded).utf8), to: gateway.appendingPathComponent("pairing-qr.txt"))
                            print("READY https://127.0.0.1:\(actual)")
                        case "pending":
                            for device in await authority.pendingDevices() { print("PENDING \(device.id)") }
                        case "approve" where parts.count == 2:
                            try await authority.approve(parts[1]); print("APPROVED \(parts[1])")
                        case "share" where parts.count == 2:
                            try await access.setPermissions([.read, .respond, .interrupt], for: parts[1]); print("SHARED \(parts[1])")
                        case "sharing-on":
                            guard server != nil else { throw PairingError.denied }
                            try await access.setSharing(true); print("SHARING_ON")
                        case "sharing-off":
                            try await access.setSharing(false); server?.stop(); server = nil; print("SHARING_OFF")
                        case "start":
                            let scope = try await facade.workspaceScope()
                            let command = RuntimeCommand(kind: .startTask, storageID: scope.storageID, serviceEpoch: scope.serviceEpoch,
                                workspaceID: scope.workspaceID, expectedRevision: scope.revision,
                                workspaceMutation: .start(repositoryID: repositoryID, goal: "합성 연결 목표", provider: .codex, excluding: []))
                            let receipt = try await facade.execute(command); print("STARTED \(receipt.runID)")
                        case "revoke" where parts.count == 2:
                            try await access.revokeAccess(parts[1]); try await authority.revoke(parts[1]); print("REVOKED \(parts[1])")
                        case "quit":
                            gate.close(); server?.stop()
                            guard await workspace.shutdown() else { throw PairingError.storage }
                            print("STOPPED"); fflush(stdout); return
                        default: print("INVALID_COMMAND")
                        }
                    } catch { print("FAILED \(error)") }
                    fflush(stdout)
                }
                gate.close(); server?.stop()
                guard await workspace.shutdown() else { throw PairingError.storage }
            } catch {
                gate.close(); server?.stop(); _ = await workspace.shutdown(); throw error
            }
        }
    }
}
