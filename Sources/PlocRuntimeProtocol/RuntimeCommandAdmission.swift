import Foundation

/// Implementations may throw RuntimeAdmissionDenied only BEFORE calling body.
/// Body/transaction errors must propagate unchanged. No provider/network await belongs in this lock.
public protocol RuntimeCommandAdmission: Sendable {
    func commit(_ body: () throws -> RuntimeReceipt) throws -> RuntimeReceipt
}
public enum RuntimeAdmissionDenied: Error, Sendable { case accessChanged }
public enum RuntimeCommandAcceptance: String, Codable, Sendable { case rejectedBeforeCommit, uncertain }

/// Only the journal owner can prove rejectedBeforeCommit for a command ID with no receipt/in-flight accept.
/// A bridge must use uncertain unless it receives this typed proof from that owner.
public struct RuntimeCommandFailure: Error, Codable, Sendable {
    public let code: String
    public let commandID: UUID?
    public let acceptance: RuntimeCommandAcceptance
    public init(code: RuntimeFailure, commandID: UUID? = nil, acceptance: RuntimeCommandAcceptance = .uncertain) {
        self.code = code.rawValue; self.commandID = commandID; self.acceptance = acceptance
    }
    private enum CodingKeys: String, CodingKey { case code, commandID, acceptance }
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        code = try values.decode(String.self, forKey: .code)
        commandID = try values.decodeIfPresent(UUID.self, forKey: .commandID)
        let raw = try values.decodeIfPresent(String.self, forKey: .acceptance)
        acceptance = RuntimeFailure(rawValue: code) == nil ? .uncertain : raw.flatMap(RuntimeCommandAcceptance.init(rawValue:)) ?? .uncertain
    }
}
public struct RuntimeErrorEnvelope: Codable, Sendable {
    public let error: RuntimeCommandFailure
    public init(error: RuntimeCommandFailure) { self.error = error }
}

/// Cumulative thresholds only stop NEW shared runs. Responses keep their existing journal hard quota;
/// owned interrupt has a separate 512-receipt control limit. These reserves do not promise unlimited questions.
public enum RuntimeSharedWorkspaceLimits {
    public static let goalBytes = 4096
    public static let runs = 64
    public static let newRunReceiptThreshold = 224
    public static let newRunApprovalThreshold = 224
    public static let newRunApprovalBytesThreshold = 224 * 1024
    public static let receiptHardLimit = 256
    public static let approvalHardLimit = 256
    public static let approvalBytesHardLimit = 256 * 1024
    public static let controlReceiptHardLimit = 512
    public static func permitsNewRun(runCount: Int, receiptCount: Int, approvalCount: Int, approvalBytes: Int) -> Bool {
        runCount >= 0 && receiptCount >= 0 && approvalCount >= 0 && approvalBytes >= 0 &&
        runCount < runs && receiptCount < newRunReceiptThreshold && approvalCount < newRunApprovalThreshold &&
        approvalBytes < newRunApprovalBytesThreshold
    }
}
