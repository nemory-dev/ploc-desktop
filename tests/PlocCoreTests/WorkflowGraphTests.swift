import Foundation
import Testing
@testable import PlocCore

struct WorkflowGraphTests {
    @Test func workflowRejectsCycleAndMissingDependency() throws {
        let a = UUID(), b = UUID(), workflow = UUID()
        let cycle = try WorkflowPlanVersion(workflowID: workflow, version: 1, steps: [
            step(a, dependencies: [b]), step(b, dependencies: [a])
        ])
        #expect(throws: WorkflowError.invalidReference) { try cycle.validate() }
        let missing = try WorkflowPlanVersion(workflowID: workflow, version: 1, steps: [step(a, dependencies: [b])])
        #expect(throws: WorkflowError.invalidReference) { try missing.validate() }
    }

    private func step(_ id: UUID, dependencies: [UUID] = []) -> WorkflowStep {
        .init(id: id, role: .implementation, dependencies: dependencies, allowedPaths: ["Sources"], validationIDs: ["unit"])
    }
}
