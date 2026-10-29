import Foundation
import Network
import Security
import PlocRuntimeProtocol

@available(macOS 15.0, *)
public final class TLSServer: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "dev.ploc.pairing.tls")
    private let router: PairingRouter
    private var active: [UUID: NWConnection] = [:] // Accessed only on queue.
    private var started = false
    private var stopped = false
    private var startContinuation: CheckedContinuation<UInt16, any Error>?
    public init(bind: String, port: UInt16, identity: TLSIdentity, router: PairingRouter) throws {
        guard TLSIdentity.isPrivateIPv4(bind), let endpointPort = NWEndpoint.Port(rawValue: port) else { throw PairingError.malformed }
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, identity.identity)
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        let tcp = NWProtocolTCP.Options(); tcp.connectionTimeout = 5
        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.requiredLocalEndpoint = .hostPort(host: .init(bind), port: endpointPort)
        parameters.allowLocalEndpointReuse = true
        self.listener = try NWListener(using: parameters)
        self.router = router
    }
    public func start() async throws -> UInt16 {
        try Task.checkCancellation()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    guard !self.started, !self.stopped else { continuation.resume(throwing: RuntimeFailure.notReady); return }
                    self.started = true; self.startContinuation = continuation
                    self.listener.stateUpdateHandler = { [weak self] state in
                        guard let self else { return }
                        switch state {
                        case .ready:
                            guard !self.stopped, let port = self.listener.port else {
                                self.finishStart(.failure(RuntimeFailure.notReady)); return
                            }
                            self.finishStart(.success(port.rawValue))
                        case .failed(let error):
                            self.stopped = true; self.finishStart(.failure(error)); self.cancelConnections(); self.listener.cancel()
                        case .cancelled:
                            self.stopped = true; self.finishStart(.failure(RuntimeFailure.notReady)); self.cancelConnections()
                        default: break
                        }
                    }
                    self.listener.newConnectionHandler = { [weak self] connection in
                        guard let self, !self.stopped else { connection.cancel(); return }
                        self.accept(connection)
                    }
                    self.listener.start(queue: self.queue)
                }
            }
        } onCancel: { self.stop() }
    }
    // All continuation and connection bookkeeping stays on the listener's serial queue.
    private func finishStart(_ result: Result<UInt16, any Error>) {
        let continuation = startContinuation; startContinuation = nil
        continuation?.resume(with: result)
    }
    private func cancelConnections() { for connection in active.values { connection.cancel() } }
    private func accept(_ connection: NWConnection) {
        guard active.count < 16 else { connection.cancel(); return }
        let id = UUID(); active[id] = connection
        connection.stateUpdateHandler = { [weak self] state in
            if case .cancelled = state { self?.active.removeValue(forKey: id) }
            if case .failed = state { connection.cancel() }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 10) { connection.cancel() }
        receive(connection, data: Data())
    }
    private func receive(_ connection: NWConnection, data: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: min(16_384, 108_193 - data.count)) { [weak self] chunk, _, complete, error in
            guard let self else { connection.cancel(); return }
            do {
                var next = data; next.append(chunk ?? Data())
                if let request = try HTTPMessage.parse(next) {
                    Task {
                        do { self.reply(connection, status: 200, data: try await self.router.handle(path: request.path, bytes: request.body)) }
                        catch { self.reply(connection, status: 403, data: Data(#"{"error":"request_rejected"}"#.utf8)) }
                    }
                } else if complete || error != nil { connection.cancel() }
                else { self.receive(connection, data: next) }
            } catch { self.reply(connection, status: 400, data: Data(#"{"error":"invalid_request"}"#.utf8)) }
        }
    }
    private func reply(_ connection: NWConnection, status: Int, data: Data) {
        guard data.count <= 1_048_576 else { connection.cancel(); return }
        var response = Data("HTTP/1.1 \(status) \(status == 200 ? "OK" : "Rejected")\r\nContent-Type: application/json\r\nContent-Length: \(data.count)\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n".utf8)
        response.append(data)
        connection.send(content: response, completion: .contentProcessed { _ in connection.cancel() })
    }
    public func stop() {
        queue.async {
            self.stopped = true; self.finishStart(.failure(RuntimeFailure.notReady))
            self.listener.cancel(); self.cancelConnections()
        }
    }
}
