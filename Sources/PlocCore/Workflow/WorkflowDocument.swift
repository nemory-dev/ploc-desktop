import Foundation

/// A bounded provider response. These fields establish structure, not factual or human approval.
public struct WorkflowDocument: Codable, Equatable, Sendable {
    public struct Section: Codable, Equatable, Sendable {
        public let id: String
        public let text: String
        public init(id: String, text: String) { self.id = id; self.text = text }
    }
    public let schemaVersion: Int
    public let role: WorkflowRole
    public let title: String
    public let sections: [Section]
    public init(schemaVersion: Int = 1, role: WorkflowRole, title: String, sections: [Section]) {
        self.schemaVersion = schemaVersion; self.role = role; self.title = title; self.sections = sections
    }
    public static func decode(_ data: Data) throws -> Self {
        guard data.count <= 16_384,
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(object.keys) == ["schemaVersion", "role", "title", "sections"],
              let sections = object["sections"] as? [[String: Any]],
              sections.allSatisfy({ Set($0.keys) == ["id", "text"] }) else { throw WorkflowError.invalidValue }
        let result = try JSONDecoder().decode(Self.self, from: data)
        try result.validate(); return result
    }
    public static func responseSchema(role: WorkflowRole) throws -> String {
        guard [.planning, .retrospective].contains(role) else { throw WorkflowError.invalidValue }
        let text: [String: Any] = ["type": "string", "minLength": 1]
        let section: [String: Any] = ["type": "object", "additionalProperties": false,
            "required": ["id", "text"], "properties": ["id": text, "text": text]]
        let schema: [String: Any] = ["type": "object", "additionalProperties": false,
            "required": ["schemaVersion", "role", "title", "sections"], "properties": [
                "schemaVersion": ["const": 1], "role": ["const": role.rawValue], "title": text,
                "sections": ["type": "array", "minItems": 1, "maxItems": 32, "items": section]]]
        return String(decoding: try JSONSerialization.data(withJSONObject: schema, options: [.sortedKeys]), as: UTF8.self)
    }
    public func validate() throws {
        guard schemaVersion == 1, [.planning, .retrospective].contains(role), Self.text(title),
              !sections.isEmpty, sections.count <= 32, Set(sections.map(\.id)).count == sections.count,
              sections.allSatisfy({ Self.text($0.id) && Self.text($0.text) }),
              try WorkflowDigest.encode(self).count <= 16_384 else { throw WorkflowError.invalidValue }
    }
    static func text(_ value: String) -> Bool {
        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !value.contains("\0")
    }
}

/// App-selected structural checks are pinned before dispatch and sent as required input.
/// Semantic review and human acceptance remain separate gates.
public struct WorkflowDocumentContract: Codable, Equatable, Sendable {
    public let id: String
    public let version: Int
    public let role: WorkflowRole
    public let requiredSections: [String]
    public init(id: String, version: Int = 1, role: WorkflowRole, requiredSections: [String]) {
        self.id = id; self.version = version; self.role = role; self.requiredSections = requiredSections
    }
    public func validate() throws {
        guard WorkflowDocument.text(id), version > 0, [.planning, .retrospective].contains(role),
              !requiredSections.isEmpty, requiredSections.count <= 32,
              Set(requiredSections).count == requiredSections.count, requiredSections.allSatisfy(WorkflowDocument.text)
        else { throw WorkflowError.invalidValue }
    }
    public func evidence(document: WorkflowDocument, artifact: WorkflowArtifactReference) throws -> WorkflowValidationEvidence {
        try validate(); try document.validate()
        let passed = document.role == role && Set(requiredSections).isSubset(of: Set(document.sections.map(\.id)))
        return .init(attemptID: artifact.attemptID, targetDigest: artifact.digest, validationID: id,
            source: .synthetic, exitCode: passed ? 0 : 1, timedOut: false)
    }
}
