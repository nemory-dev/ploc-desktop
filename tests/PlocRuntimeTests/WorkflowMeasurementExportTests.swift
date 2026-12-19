import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowMeasurementExportTests {
    @Test func workflowExportWritesNewPrivatePackageWithoutOverwriting() throws {
        let root = URL(fileURLWithPath: RuntimePath.canonical(FileManager.default.temporaryDirectory.appendingPathComponent("workflow-export-\(UUID())")))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let destination = root.appendingPathComponent("package"), package = try WorkflowMeasurementExport.make(exportFixture())
        try WorkflowMeasurementExport.write(package, toNewDirectory: destination)
        var files: [String: Data] = [:]
        for name in package.files.keys {
            let url = destination.appendingPathComponent(name)
            files[name] = try Data(contentsOf: url)
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        }
        #expect(try WorkflowMeasurementExport.verify(.init(files: files)) == WorkflowMeasurementExport.verify(package))
        #expect(throws: WorkflowError.conflict) { try WorkflowMeasurementExport.write(package, toNewDirectory: destination) }
        #expect(try Data(contentsOf: destination.appendingPathComponent("study.json")) == package.files["study.json"])
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: destination)
        #expect(throws: WorkflowError.conflict) { try WorkflowMeasurementExport.write(package, toNewDirectory: link) }
    }

    @Test func workflowExportRejectsPrivateUnknownFieldsEvenWithUpdatedHashes() throws {
        let package = try WorkflowMeasurementExport.make(exportFixture())
        var files = package.files
        var study = try #require(JSONSerialization.jsonObject(with: files["study.json"]!) as? [String: Any])
        study["privateNotes"] = "=SECRET /Users/private-owner/token"
        files["study.json"] = try JSONSerialization.data(withJSONObject: study, options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes])
        var manifest = try #require(JSONSerialization.jsonObject(with: files["manifest.json"]!) as? [String: Any])
        var hashes = try #require(manifest["files"] as? [String: String])
        hashes["study.json"] = WorkflowDigest.hash(files["study.json"]!); manifest["files"] = hashes
        manifest["datasetHash"] = hashes["study.json"]
        files["manifest.json"] = try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes])
        #expect(throws: WorkflowError.invalidValue) { try WorkflowMeasurementExport.verify(.init(files: files)) }
    }

    @Test func workflowExportRedactsPrivateFields() throws {
        let input = exportFixture()
        let package = try WorkflowMeasurementExport.make(input)
        #expect(Set(package.files.keys) == Set(["study.json", "trials.csv", "metrics.csv", "coverage.json", "method.md", "summary.md", "manifest.json"]))
        let combined = package.files.values.compactMap { String(data: $0, encoding: .utf8) }.joined()
        for id in [input.studyID, input.blocks[0].id, input.blocks[0].pairID, input.assignments[0].id] {
            #expect(!combined.contains(id.uuidString))
        }
        #expect(!combined.contains(String(repeating: "a", count: 64)))
        for key in ["workflowID", "projectID", "reason", "goal", "prompt", "path", "receipt", "proof", "improvement", "retrospective", "error"] {
            #expect(!combined.contains("\"\(key)\""))
        }
        let restored = try WorkflowMeasurementExport.verify(package)
        let before = try WorkflowComparison.calculate(input), after = try WorkflowComparison.calculate(restored)
        #expect(before.conditions[0].assigned == after.conditions[0].assigned)
        #expect(before.conditions[0].providers[0].observedInputTokens == after.conditions[0].providers[0].observedInputTokens)
        #expect(before.conditions[0].humanMinutesPerAccepted == after.conditions[0].humanMinutesPerAccepted)
        #expect(before.humanReductionPercent == after.humanReductionPercent)
        #expect(before.providerComparisons == after.providerComparisons)
        #expect(restored.studyID != input.studyID)
        #expect(try WorkflowMeasurementExport.make(input).files["study.json"] != package.files["study.json"])
    }

    @Test func workflowExportNeutralizesCSVFormulas() {
        for value in ["=HYPERLINK(\"https://example.invalid\")", "+cmd", "-cmd", "@SUM(A1)", "\t=1", "\r+1", "\n@1", "  =1", "\u{FEFF}=1"] {
            #expect(WorkflowMeasurementExport.csvCell(value).hasPrefix("\"'"))
        }
        #expect(WorkflowMeasurementExport.csvCell("line,\"quoted\"\nnext") == "\"line,\"\"quoted\"\"\nnext\"")
        #expect(WorkflowMeasurementExport.csvCell("trial-1") == "\"trial-1\"")
    }

    @Test func workflowExportRejectsTamperingExtraFilesAndForgedSummaries() throws {
        let package = try WorkflowMeasurementExport.make(exportFixture())
        var changed = package.files; changed["summary.md"] = Data("100% improvement".utf8)
        #expect(throws: WorkflowError.invalidValue) { try WorkflowMeasurementExport.verify(.init(files: changed)) }
        changed = package.files; changed["../private.txt"] = Data("private".utf8)
        #expect(throws: WorkflowError.invalidValue) { try WorkflowMeasurementExport.verify(.init(files: changed)) }
        changed = package.files; changed.removeValue(forKey: "coverage.json")
        #expect(throws: WorkflowError.invalidValue) { try WorkflowMeasurementExport.verify(.init(files: changed)) }
        changed = package.files; changed["summary.md"] = Data("forged with valid file hash".utf8)
        var manifest = try #require(JSONSerialization.jsonObject(with: package.files["manifest.json"]!) as? [String: Any])
        var hashes = try #require(manifest["files"] as? [String: String])
        hashes["summary.md"] = WorkflowDigest.hash(changed["summary.md"]!)
        manifest["files"] = hashes
        changed["manifest.json"] = try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys, .prettyPrinted])
        #expect(throws: WorkflowError.invalidValue) { try WorkflowMeasurementExport.verify(.init(files: changed)) }
    }

    @Test func workflowExportEmptyAndMissingDataRemainExplicit() throws {
        let package = try WorkflowMeasurementExport.make(.init(studyID: UUID(), source: .synthetic))
        let restored = try WorkflowMeasurementExport.verify(package)
        #expect(restored.assignments.isEmpty)
        let summary = String(decoding: package.files["summary.md"]!, as: UTF8.self)
        #expect(summary.contains("배정된 측정 자료가 없습니다"))
        #expect(!summary.contains("0.0%"))
        var data = exportFixture(); data.observations.removeAll()
        let missing = try WorkflowMeasurementExport.verify(WorkflowMeasurementExport.make(data))
        let result = try WorkflowComparison.calculate(missing)
        #expect(result.conditions[0].unknown == 1 && result.conditions[1].unknown == 1)
        #expect(result.humanReductionPercent == nil)
    }
}

private func exportFixture() -> WorkflowMeasurementDataset {
    let pair = UUID(), a = UUID(), b = UUID(), ta = UUID(), tb = UUID()
    return .init(studyID: UUID(), source: .synthetic,
        blocks: [.init(id: a, pairID: pair, condition: .manual, commonHumanMinutes: 4, humanCoverage: .complete, allocationFixedBeforeStart: true),
                 .init(id: b, pairID: pair, condition: .workflow, commonHumanMinutes: 1, humanCoverage: .complete, allocationFixedBeforeStart: true)],
        assignments: [.init(id: ta, blockID: a), .init(id: tb, blockID: b)],
        observations: [ta, tb].enumerated().map { index, id in
            .init(trialID: id, outcome: .accepted, humanMinutes: Double(10 - index * 5), humanCoverage: .complete, isSettled: true,
                usage: [.init(provider: .codex, inputTokens: Int64(100 - index * 25), outputTokens: 20,
                    expectedCalls: 1, completeCalls: 1, ledgerComplete: true, scopeVerified: true,
                    configurationDigest: String(repeating: "a", count: 64), source: .synthetic)])
        })
}
