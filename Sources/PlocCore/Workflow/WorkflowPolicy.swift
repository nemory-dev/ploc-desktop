import Foundation

public enum WorkflowError: Error, Equatable, Sendable {
    case invalidValue, invalidReference, invalidDigest, invalidPolicy, invalidTransition, conflict
}

public struct WorkflowPolicy: Codable, Equatable, Sendable {
    public let codexLimit: Int
    public let claudeLimit: Int
    public let maxRetries: Int
    public let attemptTimeoutSeconds: Int
    public let workflowTimeoutSeconds: Int
    public init(codexLimit: Int = 2, claudeLimit: Int = 1, maxRetries: Int = 2,
                attemptTimeoutSeconds: Int = 1_800, workflowTimeoutSeconds: Int = 7_200) {
        self.codexLimit = codexLimit; self.claudeLimit = claudeLimit; self.maxRetries = maxRetries
        self.attemptTimeoutSeconds = attemptTimeoutSeconds; self.workflowTimeoutSeconds = workflowTimeoutSeconds
    }
    public func validate() throws {
        guard (1...2).contains(codexLimit), claudeLimit == 1, (0...2).contains(maxRetries),
              (1...3_600).contains(attemptTimeoutSeconds), (1...14_400).contains(workflowTimeoutSeconds),
              attemptTimeoutSeconds <= workflowTimeoutSeconds else { throw WorkflowError.invalidPolicy }
    }
    public func timeoutSeconds(for role: WorkflowRole) -> Int {
        role == .implementation ? attemptTimeoutSeconds : min(attemptTimeoutSeconds, 600)
    }
}
