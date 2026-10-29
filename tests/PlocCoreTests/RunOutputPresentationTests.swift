import Foundation
import Testing
@testable import PlocCore

@Test func runOutputSeparatesFinalResponseFromToolLogWithoutChangingEvidence() {
    var run = AgentRun(provider: .codex)
    run.output = "[item/completed] {tool json and test output}\nsummary\nPLOC_LESSON: keep data\nPLOC_WHEN: writes\nPLOC_WHY: failures\nPLOC_END\n"
    run.assistantResponse = "summary\nPLOC_LESSON: keep data\nPLOC_WHEN: writes\nPLOC_WHY: failures\nPLOC_END\n"
    let original = run.output
    #expect(RunOutputPresentation.response(run) == "summary")
    #expect(run.output == original)
    #expect(RunOutputPresentation.log(run.output).text.contains("test output"))
}

@Test func runOutputKeepsIncompleteMetadataAndMakesLogTruncationExplicit() {
    var run = AgentRun(provider: .claude)
    run.assistantResponse = "answer\nPLOC_LESSON: incomplete"
    #expect(RunOutputPresentation.response(run) == run.assistantResponse)
    #expect(RunOutputPresentation.log(String(repeating: "한글", count: 30_000)).truncated)
    #expect(RunOutputPresentation.log(String(repeating: "한글", count: 30_000)).text.contains("생략"))
    #expect(!RunOutputPresentation.log("small").truncated)
    #expect(RunOutputPresentation.log("small").text == "small")
}
