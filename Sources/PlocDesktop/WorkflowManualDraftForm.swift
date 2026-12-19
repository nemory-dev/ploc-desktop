import Foundation
import PlocCore
import PlocRuntime

struct WorkflowManualDraftStep: Identifiable {
    let id = UUID()
    var stepID = UUID().uuidString
    var role: WorkflowRole?
    var dependencies = Set<UUID>()
    var paths = ""
    var validationIDs = Set<String>()
}

struct WorkflowManualDraftForm {
    var workflowID = UUID().uuidString
    var planID = UUID().uuidString
    var goal = ""
    var steps: [WorkflowManualDraftStep] = []
    func request(projectID: UUID, allowedPaths: [String], validationIDs: [String]) throws -> WorkflowManualDraftRequest {
        guard let workflowID = UUID(uuidString: workflowID), let planID = UUID(uuidString: planID),
              !goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, goal.utf8.count <= 65_536, !goal.contains("\0"),
              Set(steps.map(\.id)).count == steps.count else { throw WorkflowError.invalidValue }
        let ids = try steps.map { step -> UUID in
            guard let id = UUID(uuidString: step.stepID) else { throw WorkflowError.invalidValue }; return id
        }
        let rowIDs = Set(steps.map(\.id))
        let values = try steps.enumerated().map { index, step -> WorkflowStep in
            guard let role = step.role, step.dependencies.isSubset(of: rowIDs),
                  step.validationIDs.isSubset(of: Set(validationIDs)) else { throw WorkflowError.invalidValue }
            let paths = step.paths.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard Set(paths).count == paths.count,
                  paths.allSatisfy({ path in allowedPaths.contains { path == $0 || path.hasPrefix($0 + "/") } })
            else { throw WorkflowError.invalidValue }
            return .init(id: ids[index], role: role,
                dependencies: steps.enumerated().compactMap { step.dependencies.contains($0.element.id) ? ids[$0.offset] : nil },
                allowedPaths: paths, validationIDs: step.validationIDs.sorted())
        }
        return try .init(workflowID: workflowID, projectID: projectID, goal: goal, planID: planID, steps: values)
    }
}
