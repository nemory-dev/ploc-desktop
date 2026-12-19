import Foundation
import PlocCore
import Testing
@testable import PlocDesktop

struct WorkflowManualResourceFormTests {
    @Test func humanSectionsKeepOrderAndSharedRoleUsesOneContract() throws {
        let plan = try WorkflowPlanVersion(workflowID: UUID(), version: 1, steps: [
            .init(role: .planning, allowedPaths: ["src"], validationIDs: ["test"]),
            .init(role: .planning, allowedPaths: ["src"], validationIDs: ["test"]),
            .init(role: .implementation, allowedPaths: ["src"], validationIDs: ["test"]),
            .init(role: .retrospective, allowedPaths: ["src"], validationIDs: ["test"])])
        var form = WorkflowManualResourceForm(plan: plan)
        #expect(form.rows.count == 2)
        form.rows[0].sections = " approach \n\nchecks\n"
        form.rows[1].sections = "lessons\nnext"
        #expect(try form.contracts() == [.init(id: "test", role: .planning, requiredSections: ["approach", "checks"]),
            .init(id: "test", role: .retrospective, requiredSections: ["lessons", "next"])])
    }
    @Test func missingDuplicateAndInvalidSectionsAreRejected() throws {
        let plan = try WorkflowPlanVersion(workflowID: UUID(), version: 1,
            steps: [.init(role: .planning, allowedPaths: ["src"], validationIDs: ["test"])])
        var form = WorkflowManualResourceForm(plan: plan)
        for text in ["", " \n ", "same\nsame", "bad\0value", (0..<33).map(String.init).joined(separator: "\n")] {
            form.rows[0].sections = text
            #expect(throws: (any Error).self) { try form.contracts() }
        }
    }
}
