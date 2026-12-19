import Foundation
import PlocCore

struct WorkflowManualResourceForm {
    struct Row: Identifiable {
        let role: WorkflowRole
        let validationID: String
        var sections = ""
        var id: String { "\(role.rawValue):\(validationID)" }
    }
    var rows: [Row]
    init(plan: WorkflowPlanVersion) {
        var seen = Set<String>()
        rows = plan.steps.filter { [.planning, .retrospective].contains($0.role) }.flatMap { step in
            step.validationIDs.compactMap { id in
                let row = Row(role: step.role, validationID: id)
                return seen.insert(row.id).inserted ? row : nil
            }
        }
    }
    func contracts() throws -> [WorkflowDocumentContract] {
        try rows.map { row in
            let sections = row.sections.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            let contract = WorkflowDocumentContract(id: row.validationID, role: row.role, requiredSections: sections)
            try contract.validate()
            return contract
        }
    }
}
