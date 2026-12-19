import Foundation
import PlocCore
import Testing
@testable import PlocRuntime

struct WorkflowRuntimeRecordTests {
    struct Record: Codable, Equatable { let command: String; let task: String; let context: String; let preparation: String }
    @Test func workflowLargeBindingPreservesExactBytesWithoutRaisingFileLimit() throws {
        let root = URL(fileURLWithPath: RuntimePath.canonical(FileManager.default.temporaryDirectory)).appendingPathComponent("ploc-binding-\(UUID())")
        try RuntimeStoragePolicy.privateDirectory(root)
        defer { try? FileManager.default.removeItem(at: root) }
        let value = String(repeating: "bounded packet ", count: 1700)
        let record = Record(command: value, task: value, context: value, preparation: value)
        let file = root.appendingPathComponent("binding.json")
        try WorkflowRuntimeRecordStorage.write(record, at: file)
        #expect(try WorkflowRuntimeRecordStorage.read(Record.self, at: file) == record)
        for url in try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            #expect(try Data(contentsOf: url).count <= 65_536)
        }
    }
    @Test func workflowBindingPartsRejectCorruptionMissingFilesAndSymlinks() throws {
        let root = URL(fileURLWithPath: RuntimePath.canonical(FileManager.default.temporaryDirectory)).appendingPathComponent("ploc-binding-\(UUID())")
        try RuntimeStoragePolicy.privateDirectory(root)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("binding.json"), value = String(repeating: "part", count: 9000)
        let record = Record(command: value, task: value, context: value, preparation: value)
        try WorkflowRuntimeRecordStorage.write(record, at: file)
        let part = try #require(FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil).first { $0.lastPathComponent.hasPrefix("binding-part-") })
        let original = try Data(contentsOf: part)
        try RuntimeStoragePolicy.write(["bytes": Data("changed".utf8).base64EncodedString()], at: part)
        #expect(throws: (any Error).self) { try WorkflowRuntimeRecordStorage.read(Record.self, at: file) }
        try original.write(to: part)
        let backup = root.appendingPathComponent("backup")
        try FileManager.default.moveItem(at: part, to: backup)
        #expect(throws: (any Error).self) { try WorkflowRuntimeRecordStorage.read(Record.self, at: file) }
        try FileManager.default.createSymbolicLink(at: part, withDestinationURL: backup)
        #expect(throws: (any Error).self) { try WorkflowRuntimeRecordStorage.read(Record.self, at: file) }
    }

    @Test func workflowBindingLegacyFormatAndBoundedTotalRemainEnforced() throws {
        let root = URL(fileURLWithPath: RuntimePath.canonical(FileManager.default.temporaryDirectory)).appendingPathComponent("ploc-binding-\(UUID())")
        try RuntimeStoragePolicy.privateDirectory(root)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("binding.json"), record = Record(command: "c", task: "t", context: "x", preparation: "p")
        try RuntimeStoragePolicy.write(record, at: file)
        #expect(try WorkflowRuntimeRecordStorage.read(Record.self, at: file) == record)
        let huge = String(repeating: "x", count: 524_289)
        #expect(throws: (any Error).self) { try WorkflowRuntimeRecordStorage.write(huge, at: root.appendingPathComponent("huge.json")) }
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("huge.json").path))
        try RuntimeStoragePolicy.write(["storage": "unrecognized"], at: file)
        #expect(throws: (any Error).self) { try WorkflowRuntimeRecordStorage.read(Record.self, at: file) }
    }
}
