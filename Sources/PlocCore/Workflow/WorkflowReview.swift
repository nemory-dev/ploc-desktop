import Foundation

public struct WorkflowReviewBinding: Codable, Equatable, Sendable {
    public let planHash: String
    public let baseOID: String
    public let instructionVersion: Int
    public let testConfigurationVersion: Int
    public let manifestDigest: String
    public let candidateOID: String?
    public let targetExpectedOID: String?
    public init(planHash: String, baseOID: String, instructionVersion: Int, testConfigurationVersion: Int, manifestDigest: String,
                candidateOID: String? = nil, targetExpectedOID: String? = nil) {
        self.planHash = planHash; self.baseOID = baseOID; self.instructionVersion = instructionVersion
        self.testConfigurationVersion = testConfigurationVersion; self.manifestDigest = manifestDigest
        self.candidateOID = candidateOID; self.targetExpectedOID = targetExpectedOID
    }
    public func validate() throws {
        guard WorkflowDigest.isValid(planHash), WorkflowDigest.isValid(manifestDigest), Self.oid(baseOID),
              instructionVersion > 0, testConfigurationVersion > 0,
              (candidateOID == nil) == (targetExpectedOID == nil),
              candidateOID.map(Self.oid) != false, targetExpectedOID.map(Self.oid) != false
        else { throw WorkflowError.invalidValue }
    }
    private static func oid(_ value: String) -> Bool {
        [40, 64].contains(value.utf8.count) && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}

public struct WorkflowReviewCoverage: Codable, Equatable, Sendable {
    public let complete: Bool
    public let omissions: [String]
    public init(complete: Bool, omissions: [String]) { self.complete = complete; self.omissions = omissions }
}
public enum WorkflowReviewVerdict: String, Codable, Sendable { case accept, revise }
public struct WorkflowReviewFinding: Codable, Equatable, Sendable {
    public enum Severity: String, Codable, Sendable { case blocking, high, medium, low }
    public let id: String
    public let severity: Severity
    public let location: String
    public let evidence: String
    public let impact: String
    public let suggestion: String
    public init(id: String, severity: Severity, location: String, evidence: String, impact: String, suggestion: String) {
        self.id = id; self.severity = severity; self.location = location; self.evidence = evidence; self.impact = impact; self.suggestion = suggestion
    }
}

/// App/user decisions are supplied separately; no disposition in a model response grants authority.
public struct WorkflowReviewDisposition: Codable, Equatable, Sendable {
    public enum Action: String, Codable, Sendable { case applied, deferred, rejected }
    public enum Actor: String, Codable, Sendable { case human, agent }
    public let findingID: String
    public let reviewDigest: String
    public let action: Action
    public let decidedBy: Actor
    public let reason: String
    public init(findingID: String, reviewDigest: String, action: Action, decidedBy: Actor, reason: String) {
        self.findingID = findingID; self.reviewDigest = reviewDigest; self.action = action; self.decidedBy = decidedBy; self.reason = reason
    }
}
public enum WorkflowReviewBlocker: String, Hashable, Sendable {
    case bindingMismatch, incompleteInput, readOnlyUnverified, validationFailed, unresolvedFinding
}
public struct WorkflowReviewResult: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let binding: WorkflowReviewBinding
    public let coverage: WorkflowReviewCoverage
    public let findings: [WorkflowReviewFinding]
    public let verdict: WorkflowReviewVerdict
    public var digest: String { get throws { try WorkflowDigest.hash(WorkflowDigest.encode(self)) } }
    public init(schemaVersion: Int, binding: WorkflowReviewBinding, coverage: WorkflowReviewCoverage,
                findings: [WorkflowReviewFinding], verdict: WorkflowReviewVerdict) {
        self.schemaVersion = schemaVersion; self.binding = binding; self.coverage = coverage; self.findings = findings; self.verdict = verdict
    }
    public static func decode(_ data: Data) throws -> Self {
        guard !data.isEmpty, data.count <= 1_048_576 else { throw WorkflowError.invalidValue }
        let result = try JSONDecoder().decode(Self.self, from: data)
        try result.validate(); return result
    }
    public func validate() throws {
        try binding.validate()
        guard schemaVersion == 1, findings.count <= 256, Set(findings.map(\.id)).count == findings.count,
              Set(coverage.omissions).count == coverage.omissions.count,
              coverage.omissions.allSatisfy(Self.text), findings.allSatisfy({
                  [$0.id, $0.location, $0.evidence, $0.impact, $0.suggestion].allSatisfy(Self.text)
              }) else { throw WorkflowError.invalidValue }
    }
    /// Eligibility only. Actual-provider permission, workflow transitions and human approvals remain separate gates.
    public func blockers(expected: WorkflowReviewBinding, attemptID: UUID, validationTargetDigest: String,
                         requiredValidationIDs: [String], validations: [WorkflowValidationEvidence],
                         dispositions: [WorkflowReviewDisposition], readOnlyVerified: Bool, inputComplete: Bool) throws -> Set<WorkflowReviewBlocker> {
        var result = try contentBlockers(expected: expected, dispositions: dispositions,
                                         readOnlyVerified: readOnlyVerified, inputComplete: inputComplete)
        if !WorkflowDigest.isValid(validationTargetDigest) || requiredValidationIDs.isEmpty ||
            Set(requiredValidationIDs).count != requiredValidationIDs.count ||
            Set(validations.map(\.validationID)).count != validations.count ||
            !requiredValidationIDs.allSatisfy({ id in validations.contains { $0.validationID == id && $0.attemptID == attemptID &&
                $0.targetDigest == validationTargetDigest && $0.passed } }) { result.insert(.validationFailed) }
        return result
    }
    /// Shared review checks. A plan's structural validation is separate from executed code tests.
    public func contentBlockers(expected: WorkflowReviewBinding, dispositions: [WorkflowReviewDisposition],
                                readOnlyVerified: Bool, inputComplete: Bool) throws -> Set<WorkflowReviewBlocker> {
        try validate(); try expected.validate()
        let reviewDigest = try digest
        var result: Set<WorkflowReviewBlocker> = []
        if binding != expected { result.insert(.bindingMismatch) }
        if !inputComplete || !coverage.complete || !coverage.omissions.isEmpty { result.insert(.incompleteInput) }
        if !readOnlyVerified { result.insert(.readOnlyUnverified) }
        if Set(dispositions.map(\.findingID)).count != dispositions.count ||
            !Set(dispositions.map(\.findingID)).isSubset(of: Set(findings.map(\.id))) { result.insert(.unresolvedFinding) }
        for finding in findings {
            guard let decision = dispositions.first(where: { $0.findingID == finding.id }),
                  decision.reviewDigest == reviewDigest, Self.text(decision.reason) else {
                result.insert(.unresolvedFinding); continue
            }
            if [.blocking, .high].contains(finding.severity), decision.action != .rejected || decision.decidedBy != .human {
                result.insert(.unresolvedFinding)
            }
        }
        if verdict == .revise && findings.isEmpty { result.insert(.unresolvedFinding) }
        return result
    }
    private static func text(_ value: String) -> Bool {
        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !value.contains("\0") && value.utf8.count <= 32_768
    }
}
