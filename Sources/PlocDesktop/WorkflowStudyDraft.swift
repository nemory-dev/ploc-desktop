import Foundation
import PlocCore
import PlocRuntime

struct WorkflowStudyDraftIssue: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct WorkflowStudyPairDraft: Identifiable {
    let id = UUID()
    let manualID = UUID()
    let workflowID = UUID()
    var manualFirst = true
    var durationSeconds = "7200"
    var blocks: [UUID] { manualFirst ? [manualID, workflowID] : [workflowID, manualID] }
}

struct WorkflowStudyCheckDraft: Identifiable {
    let id = UUID()
    var validationID = ""
    var commandDigest = ""
    var fixedFiles = ""
    func value() throws -> WorkflowStudyCheck {
        var files: [String: String] = [:]
        for line in fixedFiles.split(separator: "\n") where !line.trimmingCharacters(in: .whitespaces).isEmpty {
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, !parts[0].isEmpty, WorkflowDigest.isValid(parts[1]),
                  files.updateValue(parts[1], forKey: parts[0]) == nil else {
                throw WorkflowStudyDraftIssue(message: "고정 파일은 중복 없이 ‘상대 경로=SHA-256’으로 입력하세요.")
            }
        }
        guard !validationID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, WorkflowDigest.isValid(commandDigest) else {
            throw WorkflowStudyDraftIssue(message: "검증 ID와 원래 등록 명령의 SHA-256을 입력하세요.")
        }
        return .init(validationID: validationID, commandDigest: commandDigest, fixedFiles: files)
    }
}

struct WorkflowStudyAssignmentDraft: Identifiable {
    let id = UUID()
    var blockID: UUID
    var workflowID: UUID?
    var baseOID = ""
    var requirements = ""
    var rubricVersion = "1"
    var checks: [WorkflowStudyCheckDraft] = [.init()]
    var instructionVersion = "1"
    var instructionsDigest = ""
    var cacheState: WorkflowStudyCacheState = .unobserved
}

struct WorkflowStudyProviderDraft: Identifiable {
    let role: WorkflowRole
    var id: WorkflowRole { role }
    var model = ""
    var effort = ""
    var cliVersion = ""
    var executableDigest = ""
    func value() throws -> WorkflowStudyProviderCondition {
        guard [model, effort, cliVersion].allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.utf8.count <= 256 }),
              WorkflowDigest.isValid(executableDigest) else {
            throw WorkflowStudyDraftIssue(message: "각 역할의 모델·effort·CLI 버전·실행 파일 SHA-256을 입력하세요.")
        }
        return .init(role: role, provider: role == .review ? .claude : .codex,
            requestedModel: model, effort: effort, cliVersion: cliVersion, executableDigest: executableDigest)
    }
}

struct WorkflowStudyDraft {
    let id = UUID()
    var protocolText = ""
    var protocolVersion = "1"
    var assignmentSeed = ""
    var appVersion = ""
    var pairs: [WorkflowStudyPairDraft] = []
    var assignments: [WorkflowStudyAssignmentDraft] = []
    var declaresConfiguration = false
    var providers: [WorkflowStudyProviderDraft] = [.init(role: .planning), .init(role: .implementation), .init(role: .review), .init(role: .retrospective)]
    var planningTimeout = "600"
    init() { addPair() }
    mutating func addPair() {
        let pair = WorkflowStudyPairDraft(); pairs.append(pair)
        assignments += [.init(blockID: pair.manualID), .init(blockID: pair.workflowID)]
    }
    mutating func removePair(_ id: UUID) {
        guard let pair = pairs.first(where: { $0.id == id }) else { return }
        assignments.removeAll { pair.blocks.contains($0.blockID) }; pairs.removeAll { $0.id == id }
    }
    func manifest(workflows: [WorkflowRecord]) throws -> WorkflowStudyManifest {
        guard !protocolText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let version = Int(protocolVersion), version > 0, let seed = UInt64(assignmentSeed),
              !appVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !pairs.isEmpty, pairs.count <= 128, !assignments.isEmpty, assignments.count <= 512,
              Set(assignments.compactMap(\.workflowID)).count == assignments.count else {
            throw WorkflowStudyDraftIssue(message: "절차·버전·seed와 각 배정의 서로 다른 미실행 작업을 입력하세요.")
        }
        var blocks: [WorkflowStudyBlock] = []
        for pair in pairs {
            guard let duration = Double(pair.durationSeconds), duration.isFinite, duration > 0, duration <= 604800,
                  assignments.contains(where: { $0.blockID == pair.manualID }),
                  assignments.filter({ $0.blockID == pair.manualID }).count == assignments.filter({ $0.blockID == pair.workflowID }).count
            else { throw WorkflowStudyDraftIssue(message: "대응 A/B의 배정 수를 같게 하고 유효한 공통 제한 시간(초)을 입력하세요.") }
            blocks += pair.blocks.map { .init(id: $0, pairID: pair.id, condition: $0 == pair.manualID ? .manual : .workflow, durationSeconds: duration) }
        }
        let providerConditions = try declaresConfiguration ? providers.map { try $0.value() } : []
        let values = try assignments.map { draft -> WorkflowStudyAssignment in
            guard blocks.contains(where: { $0.id == draft.blockID }),
                  let workflow = workflows.first(where: { $0.id == draft.workflowID }), workflow.state == .draft,
                  workflow.attempts.isEmpty, workflow.execution == nil, (workflow.planning?.calls.isEmpty ?? true),
                  workflow.planning?.approval == nil, let rubric = Int(draft.rubricVersion), rubric > 0,
                  [40, 64].contains(draft.baseOID.utf8.count), draft.baseOID.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
            else { throw WorkflowStudyDraftIssue(message: "미실행 작업·base commit·평가표 버전을 확인하세요.") }
            let requirements = draft.requirements.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard !requirements.isEmpty, requirements.count <= 128, !draft.checks.isEmpty, draft.checks.count <= 64,
                  Set(draft.checks.map(\.validationID)).count == draft.checks.count else {
                throw WorkflowStudyDraftIssue(message: "요구사항과 중복 없는 고정 검증을 입력하세요.")
            }
            var configuration: WorkflowStudyConfiguration?
            if declaresConfiguration {
                guard let instructionVersion = Int(draft.instructionVersion), instructionVersion > 0,
                      WorkflowDigest.isValid(draft.instructionsDigest), let timeout = Int(planningTimeout), (1...3600).contains(timeout)
                else { throw WorkflowStudyDraftIssue(message: "지침 버전·SHA-256·계획 호출 제한 시간을 확인하세요.") }
                configuration = try .init(providers: providerConditions, policy: workflow.policy,
                    instructionVersion: instructionVersion, instructionsDigest: draft.instructionsDigest,
                    reviewCheckpoints: [.plan, .candidate], cacheState: draft.cacheState,
                    executionBounds: .init(planningCallTimeoutSeconds: timeout, retrospectiveCallTimeoutSeconds: 600),
                    retrospectiveInstructions: .retrospective())
            }
            return try .init(id: draft.id, blockID: draft.blockID, workflowID: workflow.id, projectID: workflow.projectID,
                baseOID: draft.baseOID, requirements: requirements, rubricVersion: rubric, checks: draft.checks.map { try $0.value() }, configuration: configuration)
        }
        return .init(id: id, protocolVersion: version, protocolText: protocolText, assignmentSeed: seed,
            appVersion: appVersion, blocks: blocks, assignments: values)
    }
}
