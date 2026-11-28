import Darwin
import Foundation
import PlocCore
import PlocRuntime
import PlocRuntimeProtocol
import ServiceManagement

private let label = "dev.nemory.ploc-desktop.runtime-spike"
#if SPIKE_REBUILD
private let generation = "rebuilt"
#else
private let generation = "original"
#endif

@objc private protocol SpikeRPC {
    func request(_ data: Data, reply: @escaping @Sendable (Data) -> Void)
}

private struct Configuration: Codable {
    let root: String
    let uid: uid_t
    let toolPaths: [String: String]?
}

struct Response: Codable, Sendable {
    var ok = true
    var operation: String
    var detail: String?
    var pid: pid_t? = nil
    var uid: uid_t? = nil
    var childPID: pid_t? = nil
    var childStart: ProcessIdentity? = nil
    var environmentKeys: [String]? = nil
    var tools: [String: Bool]? = nil
    var helperLifetime: String? = nil
}

private func inspectEnvironment(operation: String, source: [String: String], root: String,
                                toolPaths: [String: String]) throws -> Response {
    let tools = Dictionary(uniqueKeysWithValues: ["git", "rg", "node", "ploc-missing-synthetic-tool"].map {
        ($0, RuntimeLaunchEnvironment.toolPath($0, override: toolPaths[$0]) != nil)
    })
    guard ["git", "rg", "node"].allSatisfy({ tools[$0] == true }) else {
        return Response(operation: operation, detail: "environmentNeedsAttention", tools: tools)
    }
    let env = try RuntimeLaunchEnvironment.synthetic(source: source, root: root,
        executable: "/usr/bin/true", toolPaths: toolPaths)
    return Response(operation: operation, detail: "toolsAvailable", environmentKeys: env.keys.sorted(), tools: tools)
}

private final class Evidence: @unchecked Sendable {
    private let lock = NSLock()
    private let file: FileHandle
    init(root: URL) throws {
        let path = root.appendingPathComponent("service.jsonl").path
        let descriptor = open(path, O_CREAT | O_APPEND | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw RuntimeFailure.notReady }
        file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }
    func record(_ response: Response) throws {
        lock.lock(); defer { lock.unlock() }
        try file.write(contentsOf: JSONEncoder().encode(response) + Data([10]))
        try file.synchronize()
    }
}

actor SpikeState {
    nonisolated let helperLifetime = UUID().uuidString
    let coordinator: RuntimeCoordinator
    let root: URL
    let launcher: URL
    let record: @Sendable (Response) throws -> Void
    let beforeDrain: @Sendable () async throws -> Void
    let toolPaths: [String: String]
    var child: OwnedProcess?
    var draining = false
    fileprivate init(root: URL, bundle: URL, evidence: Evidence, toolPaths: [String: String]) throws {
        let launcher = bundle.appendingPathComponent("Contents/Helpers/PlocPTYLauncher")
        try RuntimeDevelopmentIdentity.validateBundlePeer(launcher, bundle: bundle)
        _ = try RuntimeDevelopmentIdentity(executable: launcher)
        try self.init(root: root, launcher: launcher, toolPaths: toolPaths, record: { try evidence.record($0) })
    }

    // Internal fixture seam: the named-service initializer above always validates its signed bundle.
    init(root: URL, launcher: URL, toolPaths: [String: String],
         record: @escaping @Sendable (Response) throws -> Void,
         beforeDrain: @escaping @Sendable () async throws -> Void = {}) throws {
        self.root = try OwnedProcess.validateSyntheticRoot(root)
        self.launcher = launcher; self.toolPaths = toolPaths; self.record = record; self.beforeDrain = beforeDrain
        coordinator = try RuntimeCoordinator(directory: self.root)
    }

    func respond(_ operation: String) async throws -> Response {
        guard !draining else { throw RuntimeFailure.notReady }
        switch operation {
        case "handshake":
            let handshake = try await coordinator.handshake(protocolMajor: 1)
            guard handshake.capabilities == [.health] else { throw RuntimeFailure.notReady }
            return Response(operation: operation, detail: "bootstrapOnly-v1", pid: getpid(), uid: geteuid())
        case "environment", "environment-missing-rg":
            let ambient = ProcessInfo.processInfo.environment
            var selected = toolPaths
            if operation == "environment-missing-rg" { selected["rg"] = root.appendingPathComponent("missing/rg").path }
            try record(Response(operation: "launchd-environment", environmentKeys: ambient.keys.sorted()))
            return try inspectEnvironment(operation: operation, source: ambient, root: root.path, toolPaths: selected)
        case "run-true", "hold-true":
            guard child == nil else { throw RuntimeFailure.notReady }
            return try await CommandExecutionPolicy.$allowedTestExecutables.withValue(Set([launcher.path, "/usr/bin/true"])) {
                let process = try OwnedProcess.prepareSynthetic(launcher: launcher, executable: URL(fileURLWithPath: "/usr/bin/true"),
                    directory: root, mode: .stdio, environmentSource: ProcessInfo.processInfo.environment, toolPaths: toolPaths)
                child = process
                let response = Response(operation: operation, childPID: process.identity.pid, childStart: process.identity.start)
                try record(response)
                if operation == "hold-true" { return response }
                defer { process.close(); child = nil }
                try process.sendGO()
                let output = try await process.collect(timeout: 3)
                guard output.exitCode == 0, process.openDescriptorCount == 0, process.close() else { throw RuntimeFailure.notReady }
                return response
            }
        case "drain":
            draining = true
            do { try await beforeDrain() }
            catch {
                if let process = child {
                    guard process.close(), process.openDescriptorCount == 0 else { throw RuntimeFailure.notReady }
                    child = nil
                }
                throw error
            }
            if let process = child {
                guard process.close(), process.openDescriptorCount == 0 else { throw RuntimeFailure.notReady }
                child = nil
            }
            return Response(operation: operation, detail: "drained-no-owned-child")
        default: throw RuntimeFailure.unsupported
        }
    }
}

final class SpikeServer: NSObject, NSXPCListenerDelegate, @unchecked Sendable {
    let listener: NSXPCListener
    let state: SpikeState
    let record: @Sendable (Response) throws -> Void
    private let lock = NSLock()
    private var draining = false
    private var rejectNextUID = false
    private var connections: [NSXPCConnection] = []

    convenience init(root: URL, bundle: URL, toolPaths: [String: String]) throws {
        let evidence = try Evidence(root: root)
        let state = try SpikeState(root: root, bundle: bundle, evidence: evidence, toolPaths: toolPaths)
        let peer = bundle.appendingPathComponent("Contents/MacOS/PlocRuntimeSpike")
        try RuntimeDevelopmentIdentity.validateBundlePeer(peer, bundle: bundle)
        let identity = try RuntimeDevelopmentIdentity(executable: peer)
        try evidence.record(Response(operation: "service-start", detail: generation, pid: getpid(), uid: geteuid(),
                                     helperLifetime: state.helperLifetime))
        self.init(listener: NSXPCListener(machServiceName: label), state: state,
                  requirement: identity.requirement, record: { try evidence.record($0) })
    }

    init(listener: NSXPCListener, state: SpikeState, requirement: String,
         record: @escaping @Sendable (Response) throws -> Void) {
        self.listener = listener; self.state = state; self.record = record
        super.init()
        listener.setConnectionCodeSigningRequirement(requirement)
        listener.delegate = self
        listener.resume()
    }

    var acceptedConnectionCount: Int { lock.lock(); defer { lock.unlock() }; return connections.count }
    func invalidate() {
        stopAdmission()
        listener.invalidate()
        lock.lock(); let active = connections; connections.removeAll(); lock.unlock()
        for connection in active { connection.invalidate() }
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        lock.lock(); defer { lock.unlock() }
        let expectedUID = rejectNextUID ? geteuid() + 1 : geteuid()
        rejectNextUID = false
        guard !draining, connection.effectiveUserIdentifier == expectedUID else {
            do { try record(Response(ok: false, operation: "uid-or-drain-rejected", pid: connection.processIdentifier,
                                              uid: connection.effectiveUserIdentifier)) } catch { return false }
            return false
        }
        do { try record(Response(operation: "accepted", pid: connection.processIdentifier, uid: connection.effectiveUserIdentifier)) }
        catch { return false }
        connection.exportedInterface = NSXPCInterface(with: SpikeRPC.self)
        connection.exportedObject = SpikeExport(server: self)
        connections.append(connection)
        connection.resume()
        return true
    }

    // Invalidating the listener here can tear down the connection carrying the drain ACK.
    // Reject new peers in the delegate; keep the existing connection until unregister after the ACK.
    func stopAdmission() { lock.lock(); draining = true; lock.unlock() }
    func armUIDRejection() { lock.lock(); rejectNextUID = true; lock.unlock() }
}

private final class SpikeExport: NSObject, SpikeRPC, Sendable {
    let server: SpikeServer
    // An exported object belongs to one connection; handshake always precedes operational requests.
    let session = SpikeSession()
    init(server: SpikeServer) { self.server = server }
    func request(_ data: Data, reply: @escaping @Sendable (Data) -> Void) {
        Task {
            var response: Response
            do {
                guard data.count <= 1024, let operation = String(data: data, encoding: .utf8) else { throw RuntimeFailure.malformed }
                try await session.validate(operation)
                if operation == "reject-next-uid" {
                    server.armUIDRejection()
                    response = Response(operation: operation)
                } else {
                    if operation == "drain" { server.stopAdmission() }
                    response = try await server.state.respond(operation)
                }
                response.helperLifetime = server.state.helperLifetime
                try server.record(response)
            } catch { response = Response(ok: false, operation: "error", detail: String(describing: error)) }
            reply((try? JSONEncoder().encode(response)) ?? Data())
        }
    }
}

private actor SpikeSession {
    var connected = false
    func validate(_ operation: String) throws {
        guard connected || operation == "handshake" else { throw RuntimeFailure.handshakeRequired }
        if operation == "handshake" { connected = true }
    }
}

private final class Pending: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Data, any Error>?
    private var result: Result<Data, any Error>?
    var isPending: Bool { lock.withLock { result == nil && continuation != nil } }
    func install(_ continuation: CheckedContinuation<Data, any Error>) -> Bool {
        lock.lock()
        if let result { lock.unlock(); continuation.resume(with: result); return false }
        self.continuation = continuation
        lock.unlock()
        return true
    }
    func finish(_ result: Result<Data, any Error>) {
        lock.lock()
        guard self.result == nil else { lock.unlock(); return }
        self.result = result
        let pending = continuation; continuation = nil
        lock.unlock()
        pending?.resume(with: result)
    }
}

final class SpikeClient: @unchecked Sendable {
    let connection: NSXPCConnection
    let expectedUID: uid_t
    convenience init(bundle: URL, mismatch: String = "") throws {
        let peer = bundle.appendingPathComponent("Contents/Helpers/PlocRuntimeSpikeService")
        try RuntimeDevelopmentIdentity.validateBundlePeer(peer, bundle: bundle)
        let identity = try RuntimeDevelopmentIdentity(executable: peer)
        let requirement: String
        switch mismatch {
        case "hash": requirement = "identifier \"\(identity.identifier)\" and cdhash H\"\(String(repeating: "0", count: 40))\""
        case "identifier": requirement = "identifier \"dev.nemory.ploc.wrong-service\" and cdhash H\"\(identity.cdhash)\""
        default: requirement = identity.requirement
        }
        self.init(connection: NSXPCConnection(machServiceName: label), requirement: requirement,
                  expectedUID: mismatch == "uid" ? geteuid() + 1 : geteuid())
    }
    init(connection: NSXPCConnection, requirement: String, expectedUID: uid_t = geteuid()) {
        self.connection = connection; self.expectedUID = expectedUID
        connection.remoteObjectInterface = NSXPCInterface(with: SpikeRPC.self)
        connection.setCodeSigningRequirement(requirement)
        connection.resume()
    }
    func invalidate() { connection.invalidate() }
    deinit { invalidate() }
    func call(_ operation: String, timeout: TimeInterval = 4,
              onReply: @escaping @Sendable () -> Void = {}) async throws -> Response {
        let pending = Pending()
        let bytes: Data = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard pending.install(continuation) else { return }
                let queue = DispatchQueue.global(qos: .userInitiated)
                queue.asyncAfter(deadline: .now() + timeout) { pending.finish(.failure(RuntimeFailure.connectionLost)) }
                queue.async { [self] in
                    guard pending.isPending else { return }
                    guard let proxy = connection.remoteObjectProxyWithErrorHandler({ _ in
                        pending.finish(.failure(RuntimeFailure.connectionLost))
                    }) as? SpikeRPC else { pending.finish(.failure(RuntimeFailure.connectionLost)); return }
                    proxy.request(Data(operation.utf8)) { data in
                        onReply()
                        guard self.connection.effectiveUserIdentifier == self.expectedUID else {
                            pending.finish(.failure(RuntimeFailure.connectionLost)); return
                        }
                        pending.finish(.success(data))
                    }
                }
            }
        } onCancel: { pending.finish(.failure(CancellationError())) }
        guard bytes.count <= 65536 else { throw RuntimeFailure.payloadTooLarge }
        let response = try JSONDecoder().decode(Response.self, from: bytes)
        guard response.ok else { throw RuntimeFailure.notReady }
        return response
    }
}

@main private struct SpikeMain {
    static func emit(_ response: Response) throws {
        try FileHandle.standardOutput.write(contentsOf: JSONEncoder().encode(response) + Data([10]))
    }
    static func status(_ service: SMAppService) -> String {
        switch service.status {
        case .notRegistered: return "notRegistered"
        case .enabled: return "enabled"
        case .requiresApproval: return "requiresApproval"
        case .notFound: return "notFound"
        @unknown default: return "unknown"
        }
    }
    static func main() async {
        do {
            guard CommandLine.arguments.count == 2 else { throw RuntimeFailure.malformed }
            let command = CommandLine.arguments[1]
            if command == "check-environment" {
                // Read-only local diagnostic: the same resolver as the helper, without registration or child execution.
                let source = ProcessInfo.processInfo.environment
                let paths = source["PLOC_SPIKE_RG_PATH"].map { ["rg": $0] } ?? [:]
                let response = try inspectEnvironment(operation: command, source: source, root: "/private/tmp", toolPaths: paths)
                try emit(response)
                if response.detail != "toolsAvailable" { exit(1) }
                return
            }
            // PROC_PIDPATHINFO_MAXSIZE is (4 * MAXPATHLEN), a macro Swift does not import.
            var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
            guard proc_pidpath(getpid(), &path, UInt32(path.count)) > 0 else { throw RuntimeFailure.notReady }
            let executable = URL(fileURLWithPath: String(decoding: path.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self))
            let bundle = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            guard bundle.lastPathComponent == "PlocRuntimeSpike.app" else { throw RuntimeFailure.notReady }
            try RuntimeDevelopmentIdentity.validateBundlePeer(executable, bundle: bundle)
            let configURL = bundle.appendingPathComponent("Contents/Resources/spike.json")
            try RuntimeDevelopmentIdentity.validateBundlePeer(configURL, bundle: bundle)
            let config = try JSONDecoder().decode(Configuration.self, from: Data(contentsOf: configURL))
            guard config.uid == geteuid(), config.root.hasPrefix("/private/tmp/ploc-runtime-spike-"),
                  UUID(uuidString: String(config.root.dropFirst("/private/tmp/ploc-runtime-spike-".count))) != nil else {
                throw RuntimeFailure.notReady
            }
            let root = try OwnedProcess.validateSyntheticRoot(URL(fileURLWithPath: config.root))
            let service = SMAppService.agent(plistName: label + ".plist")
            switch command {
            case "serve":
                guard ProcessInfo.processInfo.environment["PLOC_TEST_MODE"] == "1" else { throw RuntimeFailure.notReady }
                let server = try SpikeServer(root: root, bundle: bundle, toolPaths: config.toolPaths ?? [:])
                // Bounded lifetime even if the controlling harness is interrupted. Registration cleanup is separate.
                try await Task.sleep(for: .seconds(300))
                server.stopAdmission()
                _ = try await server.state.respond("drain")
            case "status": try emit(Response(operation: command, detail: status(service)))
            case "register":
                guard service.status == .notRegistered || service.status == .notFound else { throw RuntimeFailure.notReady }
                do { try service.register() }
                catch {
                    let error = error as NSError
                    try emit(Response(ok: false, operation: command, detail: "\(status(service));\(error.domain):\(error.code)"))
                    exit(1)
                }
                try emit(Response(operation: command, detail: status(service)))
            case "unregister":
                if service.status != .notRegistered && service.status != .notFound { try await service.unregister() }
                try emit(Response(operation: command, detail: status(service)))
            case "rebuild-controller":
                // Keep the original signed process alive across atomic replacement of the app executable.
                // No copy of the final app hash is embedded back into its own sealed resources.
                let client = try SpikeClient(bundle: bundle)
                let handshake = try await client.call("handshake")
                try emit(Response(operation: "controller-ready", pid: getpid(), helperLifetime: handshake.helperLifetime))
                do {
                    let signal = root.appendingPathComponent("controller-go")
                    for _ in 0..<300 {
                        if FileManager.default.fileExists(atPath: signal.path) { break }
                        try await Task.sleep(for: .milliseconds(100))
                    }
                    guard FileManager.default.fileExists(atPath: signal.path) else { throw RuntimeFailure.connectionLost }
                    try emit(try await client.call("hold-true"))
                    try emit(try await client.call("drain"))
                } catch {
                    try emit(try await client.call("drain"))
                    throw error
                }
            case "expect-rejected", "wrong-service-hash", "wrong-service-identifier", "wrong-service-uid":
                let mismatch = command.replacingOccurrences(of: "wrong-service-", with: "")
                let client = try SpikeClient(bundle: bundle, mismatch: mismatch)
                do {
                    _ = try await client.call("handshake")
                    try emit(Response(ok: false, operation: command, detail: "unexpectedly-accepted")); exit(1)
                } catch { try emit(Response(operation: command, detail: "rejected")) }
            default:
                let client = try SpikeClient(bundle: bundle)
                let handshake = try await client.call("handshake")
                if command == "probe" { try emit(handshake) }
                else if ["environment", "environment-missing-rg", "run-true", "hold-true", "drain", "reject-next-uid"].contains(command) {
                    try emit(try await client.call(command))
                } else { throw RuntimeFailure.unsupported }
            }
        } catch {
            let error = error as NSError
            try? emit(Response(ok: false, operation: "error", detail: "\(error.domain):\(error.code)"))
            exit(1)
        }
    }
}
