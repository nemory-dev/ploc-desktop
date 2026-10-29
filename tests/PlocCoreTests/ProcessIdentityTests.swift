import Darwin
import Foundation
import Testing
@testable import PlocCore

@Test func processIdentityMatchesLiveInstanceAndRejectsReusedPIDWithoutChangingRecord() throws {
    let pid = getpid()
    let current = try #require(ProcessIdentity.capture(pid))
    var run = AgentRun(provider: .codex)
    run.processID = pid
    run.processIdentity = current
    #expect(run.hasUnresolvedProcess)
    run.processIdentity = ProcessIdentity(startSeconds: current.startSeconds - 1, startMicroseconds: current.startMicroseconds)
    #expect(!run.hasUnresolvedProcess)
    #expect(run.processID == pid)
    run.processIdentity = nil // Legacy records cannot prove a different process identity.
    #expect(run.hasUnresolvedProcess)
    run.processID = nil
    #expect(!run.hasUnresolvedProcess)
}

@Test func processIdentityBlocksPermissionErrorsAndUnavailableIdentity() throws {
    let expected = try #require(ProcessIdentity.capture(getpid()))
    for error in [EPERM, EACCES, EINTR] {
        let observed = ProcessIdentity.observe(getpid(), check: { _ in error }, identify: { _ in
            Issue.record("Permission failure must not be interpreted as absence")
            return expected
        })
        #expect(ProcessIdentity.blocksExecution(expected: expected, observation: observed))
    }
    let unavailable = ProcessIdentity.observe(getpid(), check: { _ in nil }, identify: { _ in nil })
    #expect(ProcessIdentity.blocksExecution(expected: expected, observation: unavailable))
    for invalid in [ProcessIdentity(startSeconds: 0, startMicroseconds: 0), ProcessIdentity(startSeconds: 1, startMicroseconds: 1_000_000)] {
        #expect(ProcessIdentity.blocksExecution(expected: invalid, observation: .present(expected)))
    }
    let absent = ProcessIdentity.observe(getpid(), check: { _ in ESRCH })
    #expect(!ProcessIdentity.blocksExecution(expected: expected, observation: absent))
}

@Test(arguments: [Int32(0), -1]) func processIdentityNeverProbesProcessGroupsFromInvalidRecords(pid: Int32) {
    let observed = ProcessIdentity.observe(pid, check: { _ in
        Issue.record("Invalid PID must not reach kill")
        return nil
    })
    #expect(ProcessIdentity.blocksExecution(expected: nil, observation: observed))
    #expect(ProcessIdentity.capture(pid) == nil)
}

@Test func processIdentityRoundTripsAndLegacyTaskJSONStillDecodes() throws {
    var task = AgentTask(workspace: "/synthetic", goal: "synthetic", provider: .codex)
    task.runs[0].processID = getpid()
    task.runs[0].processIdentity = try #require(ProcessIdentity.capture(getpid()))
    let data = try JSONEncoder().encode(task)
    let restored = try JSONDecoder().decode(AgentTask.self, from: data)
    #expect(restored.runs[0].processIdentity == task.runs[0].processIdentity)
    var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    var runs = try #require(json["runs"] as? [[String: Any]])
    runs[0].removeValue(forKey: "processIdentity")
    json["runs"] = runs
    let legacy = try JSONDecoder().decode(AgentTask.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(legacy.runs[0].processIdentity == nil)
    #expect(legacy.runs[0].hasUnresolvedProcess)
}
