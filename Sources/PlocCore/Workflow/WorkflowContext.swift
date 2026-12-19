import Foundation

public struct WorkflowContextInstruction: Codable, Equatable, Sendable {
    public let id: String
    public let version: Int
    public let text: String
    public init(id: String, version: Int, text: String) { self.id = id; self.version = version; self.text = text }
}

public struct WorkflowContextInput: Codable, Equatable, Sendable {
    public let id: String
    public let projectID: UUID
    public let text: String
    public init(id: String, projectID: UUID, text: String) { self.id = id; self.projectID = projectID; self.text = text }
}

/// Trusted selection made before constructing the packet. Providers cannot change required coverage.
public struct WorkflowContextRequirement: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case plan, diff, validation, evidence }
    public let id: String
    public let projectID: UUID
    public let kind: Kind
    public let digest: String
    public let byteCount: Int
    public let required: Bool
    public init(input: WorkflowContextInput, kind: Kind, required: Bool) {
        id = input.id; projectID = input.projectID; self.kind = kind
        digest = WorkflowDigest.hash(Data(input.text.utf8)); byteCount = input.text.utf8.count; self.required = required
    }
}

public struct WorkflowContextManifest: Codable, Equatable, Sendable {
    public let projectID: UUID
    public let workflowID: UUID
    public let attemptID: UUID
    public let role: WorkflowRole
    public let planDigest: String
    public let goal: String
    public let instructionVersion: Int
    public let testConfigurationVersion: Int
    public let instructions: [WorkflowContextInstruction]
    public let artifacts: [WorkflowArtifactReference]
    public let inputs: [WorkflowContextRequirement]
    public let omittedInputIDs: [String]
    public var digest: String { get throws { try WorkflowDigest.hash(WorkflowDigest.encode(self)) } }
}

/// Only this exact bounded JSON is sent. Text is data, never executable argv, policy or an extra file path.
public struct WorkflowContextPacket: Codable, Equatable, Sendable {
    public let manifest: WorkflowContextManifest
    public let inputs: [WorkflowContextInput]
    public init(projectID: UUID, workflowID: UUID, attemptID: UUID, role: WorkflowRole, planDigest: String,
                goal: String, instructionVersion: Int, testConfigurationVersion: Int,
                instructions: [WorkflowContextInstruction], artifacts: [WorkflowArtifactReference],
                requirements: [WorkflowContextRequirement], inputs: [WorkflowContextInput]) throws {
        let ids = Set(inputs.map(\.id))
        manifest = .init(projectID: projectID, workflowID: workflowID, attemptID: attemptID, role: role,
            planDigest: planDigest, goal: goal, instructionVersion: instructionVersion, testConfigurationVersion: testConfigurationVersion,
            instructions: instructions, artifacts: artifacts, inputs: requirements, omittedInputIDs: requirements.filter { !ids.contains($0.id) }.map(\.id))
        self.inputs = inputs
        _ = try validatedPrompt()
    }

    public func validatedPrompt() throws -> String {
        let m = manifest
        guard WorkflowDigest.isValid(m.planDigest), Self.text(m.goal), m.instructionVersion > 0, m.testConfigurationVersion > 0,
              !m.instructions.isEmpty, Set(m.instructions.map(\.id)).count == m.instructions.count,
              m.instructions.allSatisfy({ Self.text($0.id) && $0.version > 0 && Self.text($0.text) }),
              Set(m.artifacts.map(\.id)).count == m.artifacts.count,
              m.artifacts.allSatisfy({ WorkflowDigest.isValid($0.digest) }),
              Set(m.inputs.map(\.id)).count == m.inputs.count, Set(inputs.map(\.id)).count == inputs.count,
              Set(inputs.map(\.id)).isSubset(of: Set(m.inputs.map(\.id))),
              m.inputs.allSatisfy({ Self.text($0.id) && $0.projectID == m.projectID && WorkflowDigest.isValid($0.digest) &&
                  $0.byteCount > 0 && $0.byteCount <= 32_768 && ($0.kind == .evidence || $0.required) })
        else { throw WorkflowError.invalidValue }
        if m.role == .review, !m.inputs.contains(where: { $0.kind == .plan && $0.required }) { throw WorkflowError.invalidReference }
        var omitted: [String] = []
        for requirement in m.inputs {
            guard let input = inputs.first(where: { $0.id == requirement.id }) else {
                guard !requirement.required else { throw WorkflowError.invalidReference }
                omitted.append(requirement.id); continue
            }
            guard input.projectID == m.projectID, Self.text(input.text), input.text.utf8.count == requirement.byteCount,
                  WorkflowDigest.hash(Data(input.text.utf8)) == requirement.digest else { throw WorkflowError.invalidDigest }
        }
        guard omitted == m.omittedInputIDs else { throw WorkflowError.invalidReference }
        let bytes = try WorkflowDigest.encode(self)
        guard bytes.count <= 32_768 else { throw WorkflowError.invalidValue }
        return String(decoding: bytes, as: UTF8.self)
    }
    private static func text(_ value: String) -> Bool {
        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !value.contains("\0")
    }
}
