import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowStudyConfigurationTests {
    @Test func structuredConditionsAreImmutableAndDoNotAttestProviderConfiguration() async throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let store = try f.open(), manifest = try configuredStudy(f)
        let saved = try store.registerMeasurementStudy(manifest)
        #expect(saved.manifest.assignments.allSatisfy { $0.configuration != nil })
        let changed = try configuredStudy(f, original: manifest, model: "different-model")
        #expect(try saved.manifest.digest != changed.digest)
        #expect(throws: WorkflowError.conflict) {
            try store.registerMeasurementStudy(changed)
        }
        store.close()
        let workspace = try #require(try await WorkflowWorkspace.openIfPresent(storageDirectory: f.root))
        #expect(try await workspace.measurementStudies() == [saved])
        let dataset = try await workspace.measurementDataset(studyID: manifest.id)
        #expect(dataset.observations.flatMap(\.usage).allSatisfy { $0.configurationDigest == nil })
        let audits = try await workspace.measurementConfigurationAudits(studyID: manifest.id)
        #expect(audits.count == 2 && audits.allSatisfy { $0.calls.isEmpty && !$0.hasMismatch })
        #expect(audits.allSatisfy { $0.findings.contains { $0.issue == .roleUnobserved } })
        let package = try WorkflowMeasurementExport.make(dataset)
        let text = package.files.values.map { String(decoding: $0, as: UTF8.self) }.joined()
        #expect(!text.contains("private-model") && !text.contains("private-cli") && !text.contains("private-effort"))
        #expect(try await workspace.snapshot(observing: false).commands.isEmpty)
        await workspace.close()
    }

    @Test func legacyManifestEncodingAndPrefixDigestRemainUnchanged() throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let manifest = studyManifest(f), bytes = try WorkflowDigest.encode(manifest)
        var object = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        var assignments = try #require(object["assignments"] as? [[String: Any]])
        #expect(assignments.allSatisfy { $0["configuration"] == nil })
        for index in assignments.indices { assignments[index].removeValue(forKey: "configuration") }
        object["assignments"] = assignments
        let legacy = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        let decoded = try JSONDecoder().decode(WorkflowStudyManifest.self, from: legacy)
        #expect(try WorkflowDigest.encode(decoded) == bytes)
        #expect(decoded == manifest)
    }

    @Test(arguments: ["missing-role", "duplicate-role", "wrong-provider", "empty-model", "invalid-digest", "missing-review"])
    func structuredConditionsRejectIncompleteOrInvalidDeclarations(mode: String) throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let store = try f.open(); defer { store.close() }
        #expect(throws: (any Error).self) { try store.registerMeasurementStudy(configuredStudy(f, mode: mode)) }
        #expect(try store.measurementStudies().isEmpty)
    }

    @Test func registeredPolicyMustMatchOriginalWorkflowPolicy() throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let store = try f.open(); defer { store.close() }
        #expect(throws: WorkflowError.conflict) {
            try store.registerMeasurementStudy(configuredStudy(f, policy: .init(maxRetries: 0)))
        }
        #expect(try store.loadWorkflow(f.first.id) == f.first)
    }

    @Test func comparedConditionsCannotMixDeclaredModelsOrDropConfiguration() throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let original = try configuredStudy(f), changed = try configuredStudy(f, original: original, model: "different-model")
        for assignment in [changed.assignments[1], studyManifest(f).assignments[1]] {
            let mixed = WorkflowStudyManifest(id: original.id, protocolVersion: original.protocolVersion,
                protocolText: original.protocolText, assignmentSeed: original.assignmentSeed, appVersion: original.appVersion,
                blocks: original.blocks, assignments: [original.assignments[0],
                    .init(id: original.assignments[1].id, blockID: original.assignments[1].blockID,
                        workflowID: original.assignments[1].workflowID, projectID: original.assignments[1].projectID,
                        baseOID: original.assignments[1].baseOID, requirements: original.assignments[1].requirements,
                        rubricVersion: 1, checks: original.assignments[1].checks, configuration: assignment.configuration)])
            #expect(throws: WorkflowError.invalidValue) { try mixed.validate() }
        }
    }

    @Test func originalInstructionScopeMustMatchDeclaration() throws {
        let f = try HumanMeasurementFixture(); defer { f.remove() }
        let configuration = try #require(configuredStudy(f).assignments[0].configuration)
        var workflow = f.first
        workflow.planning = .init(scope: planningScope())
        #expect(throws: WorkflowError.conflict) { try configuration.validate(workflow: workflow) }
    }
}

private func configuredStudy(_ f: HumanMeasurementFixture, original: WorkflowStudyManifest? = nil, model: String = "private-model",
                             mode: String = "valid", policy: WorkflowPolicy = .init()) throws -> WorkflowStudyManifest {
    let original = original ?? studyManifest(f)
    var providers = [WorkflowRole.planning, .implementation, .review, .retrospective].map { role in
        WorkflowStudyProviderCondition(role: role, provider: role == .review ? .claude : .codex,
            requestedModel: mode == "empty-model" ? " " : model, effort: "private-effort", cliVersion: "private-cli-v1",
            executableDigest: mode == "invalid-digest" ? "invalid" : WorkflowDigest.hash(Data("synthetic executable".utf8)))
    }
    if mode == "missing-role" { providers.removeLast() }
    if mode == "duplicate-role" { providers.append(providers[0]) }
    if mode == "wrong-provider" {
        providers[0] = .init(role: .planning, provider: .claude, requestedModel: model,
            effort: "private-effort", cliVersion: "private-cli-v1", executableDigest: WorkflowDigest.hash(Data()))
    }
    let configuration = WorkflowStudyConfiguration(providers: providers, policy: policy, instructionVersion: 1,
        instructionsDigest: WorkflowDigest.hash(try WorkflowDigest.encode([WorkflowContextInstruction]())),
        reviewCheckpoints: mode == "missing-review" ? [.plan] : [.plan, .candidate], cacheState: .unobserved)
    return .init(id: original.id, protocolVersion: original.protocolVersion, protocolText: original.protocolText,
        assignmentSeed: original.assignmentSeed, appVersion: original.appVersion, blocks: original.blocks,
        assignments: original.assignments.map {
            .init(id: $0.id, blockID: $0.blockID, workflowID: $0.workflowID, projectID: $0.projectID,
                baseOID: $0.baseOID, requirements: $0.requirements, rubricVersion: $0.rubricVersion, checks: $0.checks,
                configuration: configuration)
        })
}
