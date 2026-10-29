import Foundation

extension AgentTask {
    /// Remove the selected transcript and local copies in handoff/experience prompts.
    /// Immutable source hashes and task/run identities remain evidence of missing content.
    public mutating func removeRuntimeOutput(runID: UUID, dependentRunIDs: Set<UUID> = []) {
        var unavailable: Set<UUID> = dependentRunIDs.union([runID])
        var changed = true
        while changed {
            changed = false
            for run in runs where !unavailable.contains(run.id) {
                let references = [run.context?.sourceRunID, run.context?.implementationRunID,
                    run.independentReviewContext?.rootRunID, run.independentReviewContext?.sourceRunID].compactMap { $0 }
                if references.contains(where: unavailable.contains) || run.experienceContext?.uses.contains(where: { unavailable.contains($0.sourceRunID) }) == true {
                    unavailable.insert(run.id); changed = true
                }
            }
        }
        for index in runs.indices where unavailable.contains(runs[index].id) {
            runs[index].outputContentUnavailable = true
            runs[index].initialPrompt = nil
            runs[index].context = runs[index].context?.removingOutputPrompt()
            runs[index].independentReviewContext = runs[index].independentReviewContext?.removingOutputPrompt()
            runs[index].experienceContext = nil
            runs[index].experienceNotice = "출처 원문 삭제 · 이 근거로 다음 단계를 시작할 수 없습니다."
            if runs[index].id == runID { runs[index].output = ""; runs[index].assistantResponse = nil }
        }
        if experiences != nil {
            for index in experiences!.indices where experiences![index].evidence.runID == runID {
                experiences![index].removeEvidenceOutput()
            }
        }
    }
}
