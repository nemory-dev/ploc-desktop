import Foundation

/// Connects the approval writer to the existing allowlisted synthetic launcher.
/// OwnedProcess cannot report a partial count: any error is conservatively unknown,
/// which closes this transport and never queues or retries the uncertain bytes.
public struct OwnedProcessApprovalSink: RuntimeApprovalSink {
    private let process: OwnedProcess
    public init(process: OwnedProcess) { self.process = process }
    public func write(_ bytes: Data) throws -> Int {
        try process.writeInput(bytes)
        return bytes.count
    }
    public func close() { _ = process.close() }
}
