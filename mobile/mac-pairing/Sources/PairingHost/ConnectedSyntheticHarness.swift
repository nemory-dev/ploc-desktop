import Darwin
import AppKit
import CoreImage
import Foundation
import PairingCore
import PlocCore
import PlocRuntime
import PlocRuntimeProtocol

/// Explicit fixtures. Physical LAN requires its own flag and dedicated private root;
/// --connected-synthetic keeps its loopback-only boundary.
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
        let physical = arguments.contains("--physical-device-synthetic")
        let bind = try option("--bind", fallback: "127.0.0.1")
        let advertise = try option("--advertise", fallback: "127.0.0.1")
        guard let port = UInt16(try option("--port", fallback: "0")) else { throw PairingError.denied }
        if physical {
            guard !arguments.contains("--connected-synthetic"),
                  path.hasPrefix("/private/tmp/ploc-physical-g6-"),
                  bind == advertise, !bind.hasPrefix("127."), TLSIdentity.isPrivateIPv4(bind) else { throw PairingError.denied }
        } else {
            guard path.hasPrefix("/private/tmp/ploc-connected-e2e-"),
                  bind == "127.0.0.1", advertise == "127.0.0.1" else { throw PairingError.denied }
        }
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
            let identity = try TLSIdentity(directory: gateway, advertisedHost: advertise)
            let authority = try PairingAuthority(directory: gateway, hostID: PairingAuthority.digest(identity.certificate), accessGate: gate)
            let bridge = WorkspacePairingBridge(facade: facade, workspace: workspace, gate: gate, alias: access.alias)
            let router = PairingRouter(authority: authority, bridge: bridge)
            var server: TLSServer?
            var actualPort: UInt16?
            func offerQR() async throws {
                guard let actualPort else { throw PairingError.denied }
                let token = try await authority.offer()
                let qr = try JSONSerialization.data(withJSONObject: ["version": 1, "endpoint": "https://\(advertise):\(actualPort)",
                    "certificate": identity.certificate.base64EncodedString(), "token": token,
                    "expiresAt": Int(Date().addingTimeInterval(120).timeIntervalSince1970)])
                let encoded = qr.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
                let text = "ploc-pair:v1:" + encoded
                try PrivateFiles.write(Data(text.utf8), to: gateway.appendingPathComponent("pairing-qr.txt"))
                if physical {
                    guard let filter = CIFilter(name: "CIQRCodeGenerator") else { throw PairingError.storage }
                    filter.setValue(Data(text.utf8), forKey: "inputMessage"); filter.setValue("M", forKey: "inputCorrectionLevel")
                    guard let output = filter.outputImage else { throw PairingError.storage }
                    let padded = output.composited(over: CIImage(color: .white).cropped(to: output.extent.insetBy(dx: -4, dy: -4)))
                    let scaled = padded.transformed(by: CGAffineTransform(scaleX: 6, y: 6))
                    guard let cg = CIContext().createCGImage(scaled, from: scaled.extent),
                          let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { throw PairingError.storage }
                    try PrivateFiles.write(png, to: gateway.appendingPathComponent("pairing-qr.png"))
                }
            }
            do {
                print("READY_OFF"); fflush(stdout)
                while let line = await Task.detached(operation: { readLine() }).value {
                    let parts = line.split(separator: " ").map(String.init)
                    do {
                        switch parts.first {
                        case "listener-on":
                            guard server == nil else { throw PairingError.denied }
                            let created = try TLSServer(bind: bind, port: port, identity: identity, router: router)
                            let actual = try await created.start()
                            server = created; stop.set(created)
                            actualPort = actual
                            try await offerQR()
                            print("READY https://\(advertise):\(actual)")
                        case "qr":
                            try await offerQR(); print("QR_RENEWED")
                        case "pending":
                            for device in await authority.pendingDevices() { print("PENDING \(device.id)") }
                        case "approve" where parts.count == 2:
                            try await authority.approve(parts[1]); print("APPROVED \(parts[1])")
                        case "share" where parts.count == 2:
                            try await access.setPermissions([.read, .respond, .interrupt], for: parts[1]); print("SHARED \(parts[1])")
                        case "permissions" where parts.count == 3 && physical:
                            let names = parts[2].split(separator: ",").map(String.init)
                            let permissions = names.compactMap(WorkspacePermission.init(rawValue:))
                            guard permissions.count == names.count else { throw PairingError.malformed }
                            try await access.setPermissions(Set(permissions), for: parts[1]); print("PERMISSIONS_SAVED")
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
