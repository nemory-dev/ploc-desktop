import Foundation
import PairingCore
import PlocRuntime

@MainActor struct ConnectedSharingContext {
    let workspace: RuntimeWorkspaceEngine
    let facade: RuntimeOperationsHost
    let gate: WorkspaceAccessGate
    let access: WorkspaceAccessController
    let directory: URL
    let authority: PairingAuthority?
}
@MainActor protocol ConnectedWorkspaceSharing: AnyObject {
    var authority: PairingAuthority { get }
    var certificate: Data { get }
    func start() async throws -> String
    func stopTransport()
}
@available(macOS 15.0, *)
@MainActor final class ConnectedLANSharing: ConnectedWorkspaceSharing {
    let authority: PairingAuthority
    let certificate: Data
    private let identity: TLSIdentity
    private let router: PairingRouter
    private let bind: String
    private var server: TLSServer?
    init(context: ConnectedSharingContext, bind: String) throws {
        identity = try TLSIdentity(directory: context.directory, advertisedHost: bind)
        certificate = identity.certificate; self.bind = bind
        authority = try context.authority ?? PairingAuthority(directory: context.directory,
            hostID: PairingAuthority.digest(certificate), accessGate: context.gate)
        router = PairingRouter(authority: authority, bridge: WorkspacePairingBridge(facade: context.facade,
            workspace: context.workspace, gate: context.gate, alias: context.access.alias))
    }
    func start() async throws -> String {
        let listener = try TLSServer(bind: bind, port: 0, identity: identity, router: router)
        server = listener
        let port = try await listener.start()
        return "https://\(bind):\(port)"
    }
    func stopTransport() { server?.stop(); server = nil }
}
