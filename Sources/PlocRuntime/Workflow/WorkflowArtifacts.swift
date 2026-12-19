import Darwin
import Foundation
import PlocCore

public enum WorkflowArtifactError: Error, Equatable { case invalidBinding, changedRepository, unsupportedRepository, incomplete, conflict, limitExceeded }

public struct WorkflowArtifactSpace: Codable, Equatable, Sendable {
    public let attemptID: UUID
    public let directory: URL
    public let inputOID: String
    public let parentArtifactIDs: [UUID]
    public let composition: [WorkflowGitMerge]
    let dispatch: WorkflowDispatch
    let identity: RuntimeFileIdentity
    let administrative: RuntimeFileIdentity
    let markerDigest: String
}

public struct WorkflowCodeArtifact: Codable, Equatable, Sendable {
    public let id: UUID
    public let projectID: UUID
    public let workflowID: UUID
    public let planDigest: String
    public let stepID: UUID
    public let attemptID: UUID
    public let inputOID: String
    public let commitOID: String
    public let treeOID: String
    public let patchDigest: String
    public let parentArtifactIDs: [UUID]
    public let ref: String
    public var reference: WorkflowArtifactReference {
        .init(id: id, attemptID: attemptID, digest: WorkflowDigest.hash(Data(commitOID.utf8)), parentArtifactIDs: parentArtifactIDs, source: .synthetic)
    }
}

public struct WorkflowGitMerge: Codable, Equatable, Sendable {
    public let parents: [String]
    public let mergeBases: [String]
    public let resultOID: String
    public let strategy: String
}

/// Git-only candidate. Validation/review gates must still succeed before any target application.
public struct WorkflowGitCandidate: Codable, Equatable, Sendable {
    public let projectID: UUID
    public let workflowID: UUID
    public let planDigest: String
    public let baseOID: String
    public let commitOID: String
    public let treeOID: String
    public let artifactIDs: [UUID]
    public let sinkArtifactIDs: [UUID]
    public let composition: [WorkflowGitMerge]
    public let ref: String
}

public struct WorkflowArtifactExport: Codable, Equatable, Sendable {
    public struct File: Codable, Equatable, Sendable {
        public let path: String
        public let before: String?
        public let after: String?
    }
    public let projectID: UUID
    public let artifact: WorkflowArtifactReference?
    public let artifactIDs: [UUID]
    public let baseOID: String
    public let candidateOID: String
    public let targetOID: String
    public let diff: String
    public let files: [File]
    public var contextInput: WorkflowContextInput {
        get throws { .init(id: "git-diff-\(candidateOID)", projectID: projectID, text: String(decoding: try WorkflowDigest.encode(self), as: UTF8.self)) }
    }
    public var requirement: WorkflowContextRequirement {
        get throws { .init(input: try contextInput, kind: .diff, required: true) }
    }
}

/// Synthetic-only artifact store. Target mutation requires a separate explicit integration intent.
/// A returned artifact proves Git provenance, not successful validation or workflow completion.
public actor WorkflowArtifacts {
    private struct Registration: Codable, Equatable {
        let project: WorkflowProject
        let plan: WorkflowPlanVersion
        let repository: RuntimeFileIdentity
        let common: RuntimeFileIdentity
        let objects: RuntimeFileIdentity
        let refs: RuntimeFileIdentity
        let administrative: RuntimeFileIdentity
        let root: RuntimeFileIdentity
        let locks: RuntimeFileIdentity
        let markerDigest: String
        let configDigest: String
        let baseOID: String
        let gitVersion: String
        let gitOptions: [String]
        let commitEnvironment: [String: String]
    }
    private let registration: Registration
    private var busy = false
    private var repository: URL { URL(fileURLWithPath: registration.repository.path) }
    private var root: URL { URL(fileURLWithPath: registration.root.path) }
    private var locks: URL { URL(fileURLWithPath: registration.locks.path) }
    private init(_ registration: Registration) { self.registration = registration }

    public static func openSynthetic(project: WorkflowProject, plan: WorkflowPlanVersion, repository: URL,
                                     directory: URL, lockDirectory: URL) async throws -> WorkflowArtifacts {
        guard project.isSynthetic else { throw WorkflowAdapterError.actualGateClosed }
        try project.validate(); try plan.validate()
        _ = try OwnedProcess.validateSyntheticRoot(repository)
        guard project.repositoryIdentity == repository.path,
              directory.path == RuntimePath.canonical(directory), lockDirectory.path == RuntimePath.canonical(lockDirectory),
              !directory.path.hasPrefix(repository.path + "/"), !repository.path.hasPrefix(directory.path + "/")
        else { throw WorkflowArtifactError.invalidBinding }
        guard Self.syntheticPath(directory.path), Self.syntheticPath(lockDirectory.path) else { throw WorkflowArtifactError.invalidBinding }
        try RuntimeStoragePolicy.privateDirectory(directory); try RuntimeStoragePolicy.privateDirectory(lockDirectory)
        _ = try OwnedProcess.validateSyntheticRoot(directory)
        let rootLease = try WorkspaceLease(directory: directory, lockDirectory: lockDirectory); defer { rootLease.release() }
        let common = try await WorkflowGit.text(["rev-parse", "--path-format=absolute", "--git-common-dir"], at: repository)
        guard Self.syntheticPath(common) else { throw WorkflowArtifactError.invalidBinding }
        let commonIdentity = try RuntimeFileIdentity.capture(URL(fileURLWithPath: common), directory: true)
        let gitLease = try WorkspaceLease(directory: URL(fileURLWithPath: common), lockDirectory: lockDirectory); defer { gitLease.release() }
        let file = directory.appendingPathComponent("registration.json")
        let registration: Registration
        if try RuntimeStoragePolicy.exists(file) {
            registration = try RuntimeStoragePolicy.read(Registration.self, at: file)
            guard registration.project == project, registration.plan == plan, registration.repository.path == repository.path,
                  registration.root.path == directory.path, registration.locks.path == lockDirectory.path,
                  registration.common == commonIdentity else { throw WorkflowArtifactError.invalidBinding }
        } else {
            let admin = try await WorkflowGit.text(["rev-parse", "--absolute-git-dir"], at: repository)
            registration = Registration(project: project, plan: plan,
                repository: try .capture(repository, directory: true, privateDirectory: true), common: commonIdentity,
                objects: try .capture(URL(fileURLWithPath: common).appendingPathComponent("objects"), directory: true),
                refs: try .capture(URL(fileURLWithPath: common).appendingPathComponent("refs"), directory: true),
                administrative: try .capture(URL(fileURLWithPath: admin), directory: true),
                root: try .capture(directory, directory: true, privateDirectory: true),
                locks: try .capture(lockDirectory, directory: true, privateDirectory: true),
                markerDigest: try markerDigest(repository), configDigest: try configDigest(common: common),
                baseOID: try await WorkflowGit.oid(["rev-parse", "--verify", "HEAD^{commit}"], at: repository),
                gitVersion: try await WorkflowGit.text(["--version"], at: repository),
                gitOptions: WorkflowGit.options, commitEnvironment: Self.commitEnvironment)
        }
        let result = WorkflowArtifacts(registration)
        try await result.validateRepository()
        if !(try RuntimeStoragePolicy.exists(file)) { try RuntimeStoragePolicy.write(registration, at: file) }
        return result
    }

    public func prepare(_ dispatch: WorkflowDispatch) async throws -> WorkflowArtifactSpace {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try await validateRepository()
        guard dispatch.projectID == registration.project.id, dispatch.workflowID == registration.plan.workflowID,
              dispatch.planDigest == registration.plan.digest, dispatch.attempt.planID == registration.plan.id,
              [.planning, .implementation, .retrospective].contains(dispatch.attempt.role), dispatch.attempt.provider == .codex,
              dispatch.reservation.attemptID == dispatch.attempt.id,
              let step = registration.plan.steps.first(where: { $0.id == dispatch.attempt.stepID }), step.role == dispatch.attempt.role,
              Set(dispatch.reservation.inputArtifactIDs).count == dispatch.reservation.inputArtifactIDs.count
        else { throw WorkflowArtifactError.invalidBinding }
        let file = spaceFile(dispatch.attempt.id)
        if try RuntimeStoragePolicy.exists(file) {
            let existing = try RuntimeStoragePolicy.read(WorkflowArtifactSpace.self, at: file)
            guard existing.dispatch == dispatch else { throw WorkflowArtifactError.invalidBinding }
            try await validateSpace(existing)
            for id in existing.parentArtifactIDs { _ = try await readNode(id) }
            return existing
        }
        var parents: [WorkflowArtifactNode] = []
        for id in dispatch.reservation.inputArtifactIDs { parents.append(try await readNode(id)) }
        if let refinement = dispatch.reservation.refinement {
            guard step.role == .implementation, parents.count == 1,
                  parents.first?.reference == refinement.artifact, parents.first?.stepID == step.id,
                  let source = parents.first else { throw WorkflowArtifactError.invalidBinding }
            let original = try RuntimeStoragePolicy.read(WorkflowDispatch.self, at: root.appendingPathComponent("prepare-\(source.reference.attemptID).json"))
            guard original.reservation.dependencyArtifactIDs == refinement.dependencyArtifactIDs else { throw WorkflowArtifactError.invalidBinding }
        } else {
            guard Set(parents.map(\.stepID)) == Set(step.dependencies), parents.count == step.dependencies.count else {
                throw WorkflowArtifactError.invalidBinding
            }
        }
        // Dependency order is the accepted plan's deterministic topological order, not caller array order.
        let order = try WorkflowGraph(plan: registration.plan).orderedSteps.map(\.id)
        parents.sort { order.firstIndex(of: $0.stepID)! < order.firstIndex(of: $1.stepID)! }
        try await validateAncestry(parents)
        let assembly = try await assemble(parents), input = assembly.oid
        let directory = root.appendingPathComponent("attempt-\(dispatch.attempt.id)")
        guard !(try RuntimeStoragePolicy.exists(directory)) else { throw WorkflowArtifactError.incomplete }
        // A durable creation intent prevents an interrupted command from being silently replayed.
        let intent = root.appendingPathComponent("prepare-\(dispatch.attempt.id).json")
        guard !(try RuntimeStoragePolicy.exists(intent)) else { throw WorkflowArtifactError.incomplete }
        try RuntimeStoragePolicy.write(dispatch, at: intent)
        try await WorkflowGit.checked(["worktree", "add", "--detach", "--", directory.path, input], at: repository)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let admin = try await WorkflowGit.text(["rev-parse", "--absolute-git-dir"], at: directory)
        let space = WorkflowArtifactSpace(attemptID: dispatch.attempt.id, directory: directory, inputOID: input,
            parentArtifactIDs: dispatch.reservation.inputArtifactIDs, composition: assembly.merges, dispatch: dispatch,
            identity: try .capture(directory, directory: true, privateDirectory: true),
            administrative: try .capture(URL(fileURLWithPath: admin), directory: true), markerDigest: try Self.markerDigest(directory))
        try await validateSpace(space); try await validateRepository()
        try RuntimeStoragePolicy.write(space, at: file)
        return space
    }

    /// Before provider dispatch, the entire prepared checkout/index must still equal its committed input.
    func validateReviewBase(_ baseOID: String) async throws {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        guard baseOID == registration.baseOID else { throw WorkflowArtifactError.invalidBinding }
        try await validateRepository()
    }

    /// Before provider dispatch, the entire prepared checkout/index must still equal its committed input.
    func validatePreparedInput(_ space: WorkflowArtifactSpace) async throws {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try await validateRepository(); try await validateSpace(space)
        guard try RuntimeStoragePolicy.read(WorkflowArtifactSpace.self, at: spaceFile(space.attemptID)) == space,
              try await WorkflowGit.text(["status", "--porcelain=v1", "--untracked-files=all", "--ignored"], at: space.directory).isEmpty
        else { throw WorkflowArtifactError.changedRepository }
        try await supportedIndex(at: space.directory)
    }

    public func finalize(attemptID: UUID) async throws -> WorkflowCodeArtifact {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try await validateRepository()
        let artifactFile = artifactFile(attemptID)
        if try RuntimeStoragePolicy.exists(artifactFile) { return try await readArtifact(attemptID) }
        let space = try RuntimeStoragePolicy.read(WorkflowArtifactSpace.self, at: spaceFile(attemptID))
        try await validateSpace(space, allowWorkerCommits: true)
        guard let step = registration.plan.steps.first(where: { $0.id == space.dispatch.attempt.stepID }), step.role == .implementation
        else { throw WorkflowArtifactError.invalidBinding }
        try await supportedIndex(at: space.directory)
        let index = root.appendingPathComponent("index-\(UUID())")
        defer { try? FileManager.default.removeItem(at: index); try? FileManager.default.removeItem(atPath: index.path + ".lock") }
        let environment = ["GIT_INDEX_FILE": index.path]
        try await WorkflowGit.checked(["read-tree", space.inputOID], at: space.directory, environment: environment)
        try await WorkflowGit.checked(["add", "-A", "--", "."], at: space.directory, environment: environment)
        let tree = try await WorkflowGit.oid(["write-tree"], at: space.directory, environment: environment)
        try await supportedTree(tree)
        let paths = try await changedPaths(from: space.inputOID, to: tree)
        guard paths.allSatisfy({ path in step.allowedPaths.contains { Self.allows(path, scope: $0) } }) else { throw WorkflowArtifactError.invalidBinding }
        let diff = try await patch(from: space.inputOID, to: tree)
        let oid = try await commit(tree: tree, parents: [space.inputOID], message: "Ploc workflow artifact \(attemptID)")
        let artifact = WorkflowCodeArtifact(id: attemptID, projectID: registration.project.id, workflowID: registration.plan.workflowID,
            planDigest: registration.plan.digest, stepID: step.id, attemptID: attemptID, inputOID: space.inputOID,
            commitOID: oid, treeOID: tree, patchDigest: WorkflowDigest.hash(diff), parentArtifactIDs: space.parentArtifactIDs,
            ref: "refs/ploc/workflow/\(registration.plan.workflowID)/\(attemptID)")
        try await validateSpace(space, allowWorkerCommits: true); try await validateRepository()
        // Persist before CAS. A missing/replaced ref on reopen is incomplete, never an automatic replay.
        try RuntimeStoragePolicy.write(artifact, at: artifactFile)
        try await retain(ref: artifact.ref, oid: oid)
        return try await readArtifact(attemptID)
    }

    public func artifact(id: UUID) async throws -> WorkflowCodeArtifact {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try await validateRepository(); return try await readArtifact(id)
    }

    public func finalizeDocument(attemptID: UUID, document: WorkflowDocument) async throws -> WorkflowDocumentArtifact {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try await validateRepository(); try document.validate()
        let file = documentFile(attemptID)
        if try RuntimeStoragePolicy.exists(file) {
            let saved = try await readDocument(attemptID)
            guard saved.document == document else { throw WorkflowArtifactError.invalidBinding }
            try await validateAncestry([WorkflowArtifactNode(saved)])
            return saved
        }
        let space = try RuntimeStoragePolicy.read(WorkflowArtifactSpace.self, at: spaceFile(attemptID))
        try await validateSpace(space)
        guard document.role == space.dispatch.attempt.role,
              try await WorkflowGit.text(["status", "--porcelain=v1", "--untracked-files=all", "--ignored"], at: space.directory).isEmpty
        else { throw WorkflowArtifactError.invalidBinding }
        try await supportedIndex(at: space.directory)
        var parents: [WorkflowArtifactNode] = []
        for id in space.parentArtifactIDs { parents.append(try await readNode(id)) }
        try await validateAncestry(parents)
        let result = WorkflowDocumentArtifact(id: attemptID, projectID: registration.project.id,
            workflowID: registration.plan.workflowID, planDigest: registration.plan.digest,
            stepID: space.dispatch.attempt.stepID, attemptID: attemptID, inputOID: space.inputOID,
            parentArtifactIDs: space.parentArtifactIDs, document: document,
            contentDigest: WorkflowDigest.hash(try WorkflowDigest.encode(document)),
            ref: "refs/ploc/workflow/\(registration.plan.workflowID)/\(attemptID)")
        try await validateRepository()
        try RuntimeStoragePolicy.write(result, at: file)
        try await retain(ref: result.ref, oid: result.inputOID)
        let saved = try await readDocument(attemptID)
        try await validateAncestry([WorkflowArtifactNode(saved)])
        return saved
    }

    public func document(id: UUID) async throws -> WorkflowDocumentArtifact {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try await validateRepository()
        let result = try await readDocument(id)
        try await validateAncestry([WorkflowArtifactNode(result)])
        return result
    }

    public func reference(id: UUID) async throws -> WorkflowArtifactReference {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try await validateRepository()
        let result = try await readNode(id)
        try await validateAncestry([result]); return result.reference
    }

    private func readNode(_ id: UUID) async throws -> WorkflowArtifactNode {
        if try RuntimeStoragePolicy.exists(planReviewFile(id)) {
            guard try !RuntimeStoragePolicy.exists(documentFile(id)), try !RuntimeStoragePolicy.exists(artifactFile(id)) else { throw WorkflowArtifactError.invalidBinding }
            let value = try await readPlanReview(id)
            return WorkflowArtifactNode(value)
        }
        if try RuntimeStoragePolicy.exists(documentFile(id)) {
            guard !(try RuntimeStoragePolicy.exists(artifactFile(id))) else { throw WorkflowArtifactError.invalidBinding }
            return WorkflowArtifactNode(try await readDocument(id))
        }
        return WorkflowArtifactNode(try await readArtifact(id))
    }

    private func planReviewFile(_ id: UUID) -> URL { root.appendingPathComponent("plan-review-\(id).json") }

    func recordPlanReview(_ decision: WorkflowCandidateReviewDecision) async throws -> WorkflowManualPlanReviewArtifact {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try await validateRepository(); try decision.validatePlanFiles()
        let dispatch = decision.dispatch
        guard decision.action == .approve, dispatch.projectID == registration.project.id,
              dispatch.workflowID == registration.plan.workflowID, dispatch.planDigest == registration.plan.digest,
              dispatch.attempt.planID == registration.plan.id,
              decision.result.planReview?.binding.baseOID == registration.baseOID,
              let step = registration.plan.steps.first(where: { $0.id == dispatch.attempt.stepID }), step.role == .review,
              decision.result.satisfies(step, reservation: dispatch.reservation)
        else { throw WorkflowArtifactError.invalidBinding }
        if try RuntimeStoragePolicy.exists(planReviewFile(dispatch.attempt.id)) {
            let saved = try await readPlanReview(dispatch.attempt.id)
            guard saved.decision == decision else { throw WorkflowArtifactError.invalidBinding }
            return saved
        }
        var parents: [WorkflowArtifactNode] = []
        for id in dispatch.reservation.inputArtifactIDs { parents.append(try await readNode(id)) }
        guard parents.count == step.dependencies.count, Set(parents.map(\.stepID)) == Set(step.dependencies),
              parents.allSatisfy({ parent in registration.plan.steps.contains { $0.id == parent.stepID && $0.role == .planning } })
        else { throw WorkflowArtifactError.invalidBinding }
        let order = try WorkflowGraph(plan: registration.plan).orderedSteps.map(\.id)
        parents.sort { order.firstIndex(of: $0.stepID)! < order.firstIndex(of: $1.stepID)! }
        try await validateAncestry(parents)
        let value = try await WorkflowManualPlanReviewArtifact(decision: decision, inputOID: assemble(parents).oid)
        try await validateRepository(); try Task.checkCancellation(); try decision.validatePlanFiles()
        // Pin a composed input before publishing the export. A missing saved ref is never repaired by a read.
        try await retain(ref: value.ref, oid: value.inputOID)
        try Task.checkCancellation(); try decision.validatePlanFiles()
        try RuntimeStoragePolicy.write(value, at: planReviewFile(dispatch.attempt.id))
        return try await readPlanReview(dispatch.attempt.id)
    }

    func planReview(id: UUID) async throws -> WorkflowManualPlanReviewArtifact {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try await validateRepository()
        let value = try await readPlanReview(id)
        try await validateAncestry([WorkflowArtifactNode(value)])
        return value
    }

    private func readPlanReview(_ id: UUID) async throws -> WorkflowManualPlanReviewArtifact {
        let value = try RuntimeStoragePolicy.read(WorkflowManualPlanReviewArtifact.self, at: planReviewFile(id))
        try value.decision.validatePlanFiles()
        let dispatch = value.decision.dispatch
        guard value.decision.action == .approve, dispatch.attempt.id == id, dispatch.projectID == registration.project.id,
              dispatch.workflowID == registration.plan.workflowID, dispatch.planDigest == registration.plan.digest,
              dispatch.attempt.planID == registration.plan.id, value.decision.result.planReview?.binding.baseOID == registration.baseOID,
              let step = registration.plan.steps.first(where: { $0.id == dispatch.attempt.stepID }), step.role == .review,
              value.decision.result.satisfies(step, reservation: dispatch.reservation), WorkflowGit.validOID(value.inputOID),
              try await WorkflowGit.oid(["rev-parse", "--verify", value.ref + "^{commit}"], at: repository) == value.inputOID
        else { throw WorkflowArtifactError.invalidBinding }
        // Only planning documents can precede a front gate. They retain their unchanged code input.
        var parents: [WorkflowArtifactNode] = []
        for parent in dispatch.reservation.inputArtifactIDs { parents.append(WorkflowArtifactNode(try await readDocument(parent))) }
        guard parents.count == step.dependencies.count, Set(parents.map(\.stepID)) == Set(step.dependencies),
              parents.allSatisfy({ parent in registration.plan.steps.contains { $0.id == parent.stepID && $0.role == .planning } })
        else { throw WorkflowArtifactError.invalidBinding }
        let order = try WorkflowGraph(plan: registration.plan).orderedSteps.map(\.id)
        parents.sort { order.firstIndex(of: $0.stepID)! < order.firstIndex(of: $1.stepID)! }
        guard try await assemble(parents).oid == value.inputOID else { throw WorkflowArtifactError.invalidBinding }
        return value
    }

    private func readDocument(_ id: UUID) async throws -> WorkflowDocumentArtifact {
        let a = try RuntimeStoragePolicy.read(WorkflowDocumentArtifact.self, at: documentFile(id))
        let space = try RuntimeStoragePolicy.read(WorkflowArtifactSpace.self, at: spaceFile(id))
        let intent = try RuntimeStoragePolicy.read(WorkflowDispatch.self, at: root.appendingPathComponent("prepare-\(id).json"))
        try a.document.validate()
        guard space.dispatch == intent, a.id == id, a.attemptID == id, space.attemptID == id,
              a.projectID == registration.project.id, a.workflowID == registration.plan.workflowID,
              a.planDigest == registration.plan.digest, a.stepID == intent.attempt.stepID,
              intent.attempt.planID == registration.plan.id,
              registration.plan.steps.first(where: { $0.id == a.stepID })?.role == a.document.role,
              a.document.role == intent.attempt.role, a.parentArtifactIDs == space.parentArtifactIDs,
              a.parentArtifactIDs == intent.reservation.inputArtifactIDs, a.inputOID == space.inputOID,
              WorkflowGit.validOID(a.inputOID), a.contentDigest == (try WorkflowDigest.hash(WorkflowDigest.encode(a.document))),
              a.ref == "refs/ploc/workflow/\(registration.plan.workflowID)/\(id)",
              try await WorkflowGit.oid(["rev-parse", "--verify", a.ref], at: repository) == a.inputOID
        else { throw WorkflowArtifactError.invalidBinding }
        return a
    }

    /// Completion checks the retained ancestors as well as the exact space bound before dispatch.
    func completionArtifact(_ space: WorkflowArtifactSpace) async throws -> WorkflowCodeArtifact {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try await validateRepository()
        guard try RuntimeStoragePolicy.read(WorkflowArtifactSpace.self, at: spaceFile(space.attemptID)) == space
        else { throw WorkflowArtifactError.invalidBinding }
        let artifact = try await readArtifact(space.attemptID)
        try await validateAncestry([WorkflowArtifactNode(artifact)])
        try await validateRepository()
        return artifact
    }

    /// Exact committed bytes for a fixed validation command, never the worker's mutable checkout.
    func validationInput(id: UUID, validationID: String) async throws -> WorkflowValidationInput {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try await validateRepository()
        let artifact = try await readArtifact(id)
        guard registration.plan.steps.first(where: { $0.id == artifact.stepID })?.validationIDs.contains(validationID) == true
        else { throw WorkflowArtifactError.invalidBinding }
        let files = try await validationFiles(treeOID: artifact.treeOID)
        try await validateRepository(); _ = try await readArtifact(id)
        return .init(artifact: .code(artifact), files: files)
    }

    func validationInput(candidate: WorkflowCandidateValidationTarget, validationID: String) async throws -> WorkflowValidationInput {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try await validateRepository()
        let target = WorkflowValidationTarget.candidate(candidate)
        try target.validate(project: registration.project, plan: registration.plan, validationID: validationID)
        try await validateCandidate(candidate.candidate)
        let files = try await validationFiles(treeOID: candidate.candidate.treeOID)
        try await validateRepository(); try await validateCandidate(candidate.candidate)
        return .init(artifact: target, files: files)
    }

    func validateValidationTarget(_ target: WorkflowValidationTarget) async throws {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try await validateRepository()
        switch target {
        case .code(let value):
            guard try await readArtifact(value.id) == value else { throw WorkflowValidationError.changedInput }
        case .candidate(let value): try await validateCandidate(value.candidate)
        }
        try await validateRepository()
    }

    private func validationFiles(treeOID: String) async throws -> [WorkflowValidationInput.File] {
        try await supportedTree(treeOID)
        let tree = try await WorkflowGit.text(["ls-tree", "-rz", "--full-tree", treeOID], at: repository, trim: false)
        var files: [WorkflowValidationInput.File] = [], total = 0
        for entry in tree.split(separator: "\0") {
            let parts = entry.split(separator: "\t", maxSplits: 1), metadata = parts[0].split(separator: " ")
            guard parts.count == 2, metadata.count == 3 else { throw WorkflowArtifactError.incomplete }
            let data = try await WorkflowGit.run(["cat-file", "blob", String(metadata[2])], at: repository)
            guard data.exitCode == 0 else { throw WorkflowArtifactError.incomplete }
            total += data.stdout.count
            guard files.count < 1024, total <= 16_777_216 else { throw WorkflowArtifactError.limitExceeded }
            files.append(.init(path: String(parts[1]), bytes: data.stdout, executable: metadata[0] == "100755"))
        }
        return files
    }

    public func candidate(artifactIDs: [UUID]) async throws -> WorkflowGitCandidate {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try await validateRepository()
        // Review is a separate gate; all code and document producers must be present.
        let producers = registration.plan.steps.filter { $0.role != .review }
        guard artifactIDs.count == producers.count, Set(artifactIDs).count == artifactIDs.count
        else { throw WorkflowArtifactError.incomplete }
        var artifacts: [WorkflowArtifactNode] = []
        for id in artifactIDs { artifacts.append(try await readNode(id)) }
        let order = try WorkflowGraph(plan: registration.plan).orderedSteps.filter { $0.role != .review }.map(\.id)
        guard Set(artifacts.map(\.stepID)) == Set(order) else { throw WorkflowArtifactError.invalidBinding }
        artifacts.sort { order.firstIndex(of: $0.stepID)! < order.firstIndex(of: $1.stepID)! }
        try await validateAncestry(artifacts)
        let dependencies = Set(producers.flatMap(\.dependencies))
        let sinks = artifacts.filter { !dependencies.contains($0.stepID) }
        let key = try WorkflowDigest.hash(WorkflowDigest.encode(artifacts.map(\.reference)))
        let file = root.appendingPathComponent("candidate-\(key).json")
        if try RuntimeStoragePolicy.exists(file) {
            let saved = try RuntimeStoragePolicy.read(WorkflowGitCandidate.self, at: file)
            guard saved.artifactIDs == artifacts.map(\.id), saved.sinkArtifactIDs == sinks.map(\.id) else { throw WorkflowArtifactError.invalidBinding }
            try await validateCandidate(saved); return saved
        }
        let assembly = try await assemble(sinks)
        let result = WorkflowGitCandidate(projectID: registration.project.id, workflowID: registration.plan.workflowID,
            planDigest: registration.plan.digest, baseOID: registration.baseOID, commitOID: assembly.oid,
            treeOID: try await WorkflowGit.oid(["rev-parse", assembly.oid + "^{tree}"], at: repository),
            artifactIDs: artifacts.map(\.id), sinkArtifactIDs: sinks.map(\.id), composition: assembly.merges,
            ref: "refs/ploc/workflow/\(registration.plan.workflowID)/candidates/\(key)")
        try await validateRepository()
        try RuntimeStoragePolicy.write(result, at: file)
        try await retain(ref: result.ref, oid: result.commitOID)
        try await validateCandidate(result); return result
    }

    /// Capture the registered checkout only after checking the reviewed candidate and
    /// the exact index/worktree. Detached artifact worktrees may coexist; another checkout
    /// of the target branch cannot. No index refresh or write-tree runs during inspection.
    func integrationTarget(_ candidate: WorkflowGitCandidate) async throws -> WorkflowIntegrationTarget {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try await validateRepository(); try await validateCandidate(candidate)
        let worktrees = try await WorkflowGit.text(["worktree", "list", "--porcelain", "-z"], at: repository, trim: false)
        let matching = worktrees.components(separatedBy: "\0\0").filter {
            $0.split(separator: "\0").contains(Substring("branch " + registration.project.targetRef))
        }
        guard matching.count == 1,
              matching[0].split(separator: "\0").first == Substring("worktree " + repository.path),
              try await WorkflowGit.text(["rev-parse", "--is-bare-repository"], at: repository) == "false",
              try await WorkflowGit.text(["status", "--porcelain=v1", "--untracked-files=all", "--ignored"], at: repository).isEmpty,
              try await WorkflowGit.run(["merge-base", "--is-ancestor", registration.baseOID, candidate.commitOID], at: repository).exitCode == 0
        else { throw WorkflowArtifactError.changedRepository }
        let tree = try await WorkflowGit.oid(["rev-parse", registration.baseOID + "^{tree}"], at: repository)
        let index = URL(fileURLWithPath: registration.administrative.path).appendingPathComponent("index")
        let digest = WorkflowDigest.hash(try Self.fileBytes(index))
        try await validateRepository()
        guard WorkflowDigest.hash(try Self.fileBytes(index)) == digest else { throw WorkflowArtifactError.changedRepository }
        return .init(checkout: repository.path, targetRef: registration.project.targetRef, expectedOID: registration.baseOID,
            indexTreeOID: tree, repository: registration.repository, administrative: registration.administrative,
            common: registration.common, registrationDigest: try WorkflowDigest.hash(WorkflowDigest.encode(registration)), indexDigest: digest)
    }

    public func exportCandidate(_ candidate: WorkflowGitCandidate, allowedPaths: [String]) async throws -> WorkflowArtifactExport {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try await validateRepository(); try await validateCandidate(candidate)
        let result = try await exportCommit(candidate.commitOID, artifact: nil, artifactIDs: candidate.artifactIDs, allowedPaths: allowedPaths)
        try await validateCandidate(candidate); return result
    }
    /// Planning scopes may name directories. Resolve only changed files inside those approved scopes;
    /// the existing explicit-file export keeps its original meaning.
    func exportCandidate(_ candidate: WorkflowGitCandidate, withinScopes scopes: [String]) async throws -> WorkflowArtifactExport {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try await validateRepository(); try await validateCandidate(candidate)
        let paths = try await scopedPaths(commitOID: candidate.commitOID, scopes: scopes)
        let result = try await exportCommit(candidate.commitOID, artifact: nil, artifactIDs: candidate.artifactIDs, allowedPaths: paths)
        try await validateCandidate(candidate); return result
    }
    func export(id: UUID, withinScopes scopes: [String]) async throws -> WorkflowArtifactExport {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try await validateRepository()
        let artifact = try await readNode(id)
        try await validateAncestry([artifact])
        let paths = try await scopedPaths(commitOID: artifact.commitOID, scopes: scopes)
        let result = try await exportCommit(artifact.commitOID, artifact: artifact.reference, artifactIDs: [artifact.id], allowedPaths: paths)
        _ = try await readNode(id); return result
    }
    private func scopedPaths(commitOID: String, scopes: [String]) async throws -> [String] {
        let paths = try await changedPaths(from: registration.baseOID, to: commitOID)
        guard !scopes.isEmpty, Set(scopes).count == scopes.count, scopes.allSatisfy(Self.safePath),
              paths.allSatisfy({ path in scopes.contains { Self.allows(path, scope: $0) } }) else { throw WorkflowArtifactError.invalidBinding }
        return paths
    }

    private func validateCandidate(_ candidate: WorkflowGitCandidate) async throws {
        guard candidate.artifactIDs.count == registration.plan.steps.filter({ $0.role != .review }).count,
              Set(candidate.artifactIDs).count == candidate.artifactIDs.count,
              !candidate.sinkArtifactIDs.isEmpty, Set(candidate.sinkArtifactIDs).isSubset(of: Set(candidate.artifactIDs)),
              [candidate.commitOID, candidate.treeOID, candidate.baseOID].allSatisfy(WorkflowGit.validOID)
        else { throw WorkflowArtifactError.invalidBinding }
        var artifacts: [WorkflowArtifactNode] = []
        for id in candidate.artifactIDs { artifacts.append(try await readNode(id)) }
        try await validateAncestry(artifacts)
        let key = try WorkflowDigest.hash(WorkflowDigest.encode(artifacts.map(\.reference)))
        guard candidate.projectID == registration.project.id, candidate.workflowID == registration.plan.workflowID,
              candidate.planDigest == registration.plan.digest, candidate.baseOID == registration.baseOID,
              candidate.ref == "refs/ploc/workflow/\(registration.plan.workflowID)/candidates/\(key)",
              try RuntimeStoragePolicy.read(WorkflowGitCandidate.self, at: root.appendingPathComponent("candidate-\(key).json")) == candidate,
              try await WorkflowGit.oid(["rev-parse", "--verify", candidate.ref], at: repository) == candidate.commitOID,
              try await WorkflowGit.oid(["rev-parse", candidate.commitOID + "^{tree}"], at: repository) == candidate.treeOID
        else { throw WorkflowArtifactError.invalidBinding }
    }

    public func export(id: UUID, allowedPaths: [String]) async throws -> WorkflowArtifactExport {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try await validateRepository()
        let artifact = try await readNode(id)
        try await validateAncestry([artifact])
        let result = try await exportCommit(artifact.commitOID, artifact: artifact.reference, artifactIDs: [artifact.id], allowedPaths: allowedPaths)
        _ = try await readNode(id); return result
    }
    private func exportCommit(_ commitOID: String, artifact: WorkflowArtifactReference?, artifactIDs: [UUID],
                              allowedPaths: [String]) async throws -> WorkflowArtifactExport {
        let paths = try await changedPaths(from: registration.baseOID, to: commitOID)
        guard Set(allowedPaths).count == allowedPaths.count, allowedPaths.allSatisfy(Self.safePath),
              Set(paths).isSubset(of: Set(allowedPaths)) else { throw WorkflowArtifactError.invalidBinding }
        var files: [WorkflowArtifactExport.File] = []
        for path in allowedPaths.sorted() {
            let before = try await blob(path: path, commit: registration.baseOID)
            let after = try await blob(path: path, commit: commitOID)
            guard before != nil || after != nil else { throw WorkflowArtifactError.invalidBinding }
            files.append(.init(path: path, before: before, after: after))
        }
        let diff = try await patch(from: registration.baseOID, to: commitOID)
        guard let text = String(data: diff, encoding: .utf8), !text.contains("\0") else { throw WorkflowArtifactError.unsupportedRepository }
        let export = WorkflowArtifactExport(projectID: registration.project.id, artifact: artifact, artifactIDs: artifactIDs,
            baseOID: registration.baseOID, candidateOID: commitOID, targetOID: registration.baseOID, diff: text, files: files)
        guard try WorkflowDigest.encode(export).count <= 24_576 else { throw WorkflowArtifactError.limitExceeded }
        try await validateRepository()
        return export
    }

    private func acquire() throws -> [WorkspaceLease] {
        guard !busy else { throw WorkflowArtifactError.conflict }
        try registration.root.validate(directory: true, privateDirectory: true)
        try registration.locks.validate(directory: true, privateDirectory: true)
        try registration.common.validate(directory: true)
        let rootLease = try WorkspaceLease(directory: root, lockDirectory: locks)
        do {
            let commonLease = try WorkspaceLease(directory: URL(fileURLWithPath: registration.common.path), lockDirectory: locks)
            busy = true; return [rootLease, commonLease]
        } catch { rootLease.release(); throw error }
    }
    private func validateRepository() async throws {
        try await validateRepositoryIdentity()
        guard try await WorkflowGit.text(["symbolic-ref", "HEAD"], at: repository) == registration.project.targetRef,
              try await WorkflowGit.oid(["rev-parse", "HEAD^{commit}"], at: repository) == registration.baseOID
        else { throw WorkflowArtifactError.changedRepository }
        try await supportedIndex(at: repository)
        guard try await WorkflowGit.text(["status", "--porcelain=v1", "--untracked-files=all"], at: repository).isEmpty else { throw WorkflowArtifactError.changedRepository }
    }
    private func validateRepositoryIdentity() async throws {
        try registration.repository.validate(directory: true, privateDirectory: true)
        try registration.common.validate(directory: true); try registration.administrative.validate(directory: true)
        try registration.objects.validate(directory: true); try registration.refs.validate(directory: true)
        for child in try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: registration.objects.path), includingPropertiesForKeys: nil) {
            _ = try RuntimeFileIdentity.capture(child, directory: true)
        }
        for path in ["worktrees", "refs/ploc", "refs/ploc/workflow", "refs/ploc/workflow/\(registration.plan.workflowID)",
                     "refs/ploc/workflow/\(registration.plan.workflowID)/candidates"] {
            let directory = URL(fileURLWithPath: registration.common.path).appendingPathComponent(path)
            if try RuntimeStoragePolicy.exists(directory) { _ = try RuntimeFileIdentity.capture(directory, directory: true) }
        }
        try registration.root.validate(directory: true, privateDirectory: true)
        guard registration.gitOptions == WorkflowGit.options, registration.commitEnvironment == Self.commitEnvironment,
              try Self.markerDigest(repository) == registration.markerDigest,
              try Self.configDigest(common: registration.common.path) == registration.configDigest,
              try await WorkflowGit.text(["--version"], at: repository) == registration.gitVersion,
              try await WorkflowGit.text(["rev-parse", "--path-format=absolute", "--git-common-dir"], at: repository) == registration.common.path,
              try await WorkflowGit.text(["rev-parse", "--absolute-git-dir"], at: repository) == registration.administrative.path,
              try await WorkflowGit.text(["rev-parse", "--show-toplevel"], at: repository) == repository.path
        else { throw WorkflowArtifactError.changedRepository }
        try await validateLink(repository, admin: registration.administrative.path)
        try await supportedConfig()
        try await supportedTree(registration.baseOID)
    }
    private func validateSpace(_ space: WorkflowArtifactSpace, allowWorkerCommits: Bool = false) async throws {
        guard space.attemptID == space.dispatch.attempt.id, space.directory.path == root.appendingPathComponent("attempt-\(space.attemptID)").path,
              space.dispatch.projectID == registration.project.id, space.dispatch.workflowID == registration.plan.workflowID,
              space.dispatch.planDigest == registration.plan.digest, space.dispatch.attempt.planID == registration.plan.id,
              space.parentArtifactIDs == space.dispatch.reservation.inputArtifactIDs, WorkflowGit.validOID(space.inputOID),
              space.identity.path == space.directory.path else { throw WorkflowArtifactError.invalidBinding }
        try space.identity.validate(directory: true, privateDirectory: true); try space.administrative.validate(directory: true)
        guard try Self.markerDigest(space.directory) == space.markerDigest,
              try await WorkflowGit.text(["rev-parse", "--absolute-git-dir"], at: space.directory) == space.administrative.path,
              try await WorkflowGit.text(["rev-parse", "--path-format=absolute", "--git-common-dir"], at: space.directory) == registration.common.path,
              try await WorkflowGit.run(["symbolic-ref", "-q", "HEAD"], at: space.directory).exitCode == 1
        else { throw WorkflowArtifactError.changedRepository }
        let head = try await WorkflowGit.oid(["rev-parse", "HEAD^{commit}"], at: space.directory)
        if allowWorkerCommits {
            guard try await WorkflowGit.run(["merge-base", "--is-ancestor", space.inputOID, head], at: space.directory).exitCode == 0
            else { throw WorkflowArtifactError.changedRepository }
        } else if head != space.inputOID { throw WorkflowArtifactError.changedRepository }
        try await validateLink(space.directory, admin: space.administrative.path)
    }
    private func validateLink(_ directory: URL, admin: String) async throws {
        let marker = directory.appendingPathComponent(".git")
        var info = stat(); guard lstat(marker.path, &info) == 0 else { throw WorkflowArtifactError.changedRepository }
        if info.st_mode & S_IFMT == S_IFDIR {
            guard admin == marker.path, admin == registration.common.path else { throw WorkflowArtifactError.changedRepository }
        } else {
            guard admin.hasPrefix(registration.common.path + "/worktrees/"),
                  String(data: try Self.fileBytes(URL(fileURLWithPath: admin).appendingPathComponent("gitdir")), encoding: .utf8)?.trimmingCharacters(in: .newlines) == marker.path
            else { throw WorkflowArtifactError.changedRepository }
        }
    }
    private func supportedConfig() async throws {
        let config = try await WorkflowGit.text(["config", "--local", "--no-includes", "--name-only", "--list"], at: repository)
        let safe: Set<String> = ["core.repositoryformatversion", "core.filemode", "core.bare", "core.logallrefupdates", "core.ignorecase", "core.precomposeunicode"]
        guard config.split(separator: "\n").allSatisfy({ safe.contains($0.lowercased()) }) else { throw WorkflowArtifactError.unsupportedRepository }
        for path in ["info/attributes", "info/grafts", "objects/info/alternates", "shallow", "config.worktree"] {
            if try RuntimeStoragePolicy.exists(URL(fileURLWithPath: registration.common.path).appendingPathComponent(path)) { throw WorkflowArtifactError.unsupportedRepository }
        }
    }
    private func supportedTree(_ oid: String) async throws {
        let tree = try await WorkflowGit.text(["ls-tree", "-rz", "--full-tree", oid], at: repository, trim: false)
        for entry in tree.split(separator: "\0") {
            let parts = entry.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2, entry.hasPrefix("100644 blob ") || entry.hasPrefix("100755 blob "), Self.safePath(String(parts[1])),
                  ![".gitattributes", ".gitmodules"].contains(String(parts[1]).split(separator: "/").last.map(String.init) ?? "")
            else { throw WorkflowArtifactError.unsupportedRepository }
        }
    }
    private func supportedIndex(at directory: URL) async throws {
        let flags = try await WorkflowGit.text(["ls-files", "-v", "-z"], at: directory, trim: false)
        guard !flags.split(separator: "\0").contains(where: { $0.first == "S" || $0.first?.isLowercase == true }) else { throw WorkflowArtifactError.unsupportedRepository }
        let entries = try await WorkflowGit.text(["ls-files", "--stage", "-z"], at: directory, trim: false)
        guard !entries.split(separator: "\0").contains(where: { !$0.hasPrefix("100644 ") && !$0.hasPrefix("100755 ") }) else { throw WorkflowArtifactError.unsupportedRepository }
        let names = try await WorkflowGit.text(["ls-files", "--cached", "--others", "--exclude-standard", "-z"], at: directory, trim: false)
        var total: Int64 = 0
        for name in Set(names.split(separator: "\0").map(String.init)) {
            guard Self.safePath(name), ![".gitattributes", ".gitmodules"].contains(name.split(separator: "/").last.map(String.init) ?? "") else { throw WorkflowArtifactError.unsupportedRepository }
            let url = directory.appendingPathComponent(name)
            guard url.path == RuntimePath.canonical(url) else { throw WorkflowArtifactError.changedRepository }
            var info = stat()
            if lstat(url.path, &info) != 0 { if errno == ENOENT { continue }; throw WorkflowArtifactError.changedRepository }
            guard info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1, info.st_size <= 2_097_152 else { throw WorkflowArtifactError.unsupportedRepository }
            total += info.st_size; guard total <= 16_777_216 else { throw WorkflowArtifactError.limitExceeded }
        }
    }
    private func validateAncestry(_ parents: [WorkflowArtifactNode]) async throws {
        var pending = parents.map { ($0, false) }, visited: Set<UUID> = [], byStep: [UUID: UUID] = [:]
        while let (artifact, historical) = pending.popLast() {
            if !historical {
                if let previous = byStep[artifact.stepID], previous != artifact.id { throw WorkflowArtifactError.invalidBinding }
                byStep[artifact.stepID] = artifact.id
            }
            guard visited.insert(artifact.id).inserted else { continue }
            // Policy permits an initial attempt plus at most two revisions/retries.
            guard visited.count <= registration.plan.steps.count * 3 else { throw WorkflowArtifactError.invalidBinding }
            for id in artifact.parentArtifactIDs {
                let parent = try await readNode(id), sameStep = parent.stepID == artifact.stepID
                if sameStep {
                    let dispatch = try RuntimeStoragePolicy.read(WorkflowDispatch.self,
                        at: root.appendingPathComponent("prepare-\(artifact.reference.attemptID).json"))
                    guard dispatch.reservation.refinement?.artifact == parent.reference else { throw WorkflowArtifactError.invalidBinding }
                }
                pending.append((parent, sameStep))
            }
        }
    }

    /// Serialize selection with candidate application using the same Git and artifact leases.
    func admitRefinement(_ operation: @Sendable () throws -> Void) async throws {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try await validateRepository(); try Task.checkCancellation(); try operation()
    }
    private func assemble(_ artifacts: [WorkflowArtifactNode]) async throws -> (oid: String, merges: [WorkflowGitMerge]) {
        var input = registration.baseOID, merges: [WorkflowGitMerge] = []
        for artifact in artifacts {
            let before = input
            let bases = try await WorkflowGit.text(["merge-base", "--all", input, artifact.commitOID], at: repository).split(separator: "\n").map(String.init)
            let ancestry = try await WorkflowGit.run(["merge-base", "--is-ancestor", artifact.commitOID, input], at: repository)
            if ancestry.exitCode == 0 {
                merges.append(.init(parents: [before, artifact.commitOID], mergeBases: bases, resultOID: input, strategy: "already-contained")); continue
            }
            guard ancestry.exitCode == 1 else { throw WorkflowArtifactError.incomplete }
            let forward = try await WorkflowGit.run(["merge-base", "--is-ancestor", input, artifact.commitOID], at: repository)
            if forward.exitCode == 0 {
                input = artifact.commitOID
                merges.append(.init(parents: [before, artifact.commitOID], mergeBases: bases, resultOID: input, strategy: "fast-forward")); continue
            }
            guard forward.exitCode == 1 else { throw WorkflowArtifactError.incomplete }
            // merge-tree uses Git's three-way ancestry and never changes either checkout/index.
            let merge = try await WorkflowGit.run(["merge-tree", "--write-tree", input, artifact.commitOID], at: repository)
            guard merge.exitCode == 0, let tree = String(data: merge.stdout, encoding: .utf8)?.split(separator: "\n").first,
                  WorkflowGit.validOID(String(tree)) else { throw WorkflowArtifactError.conflict }
            input = try await commit(tree: String(tree), parents: [input, artifact.commitOID], message: "Ploc workflow input")
            merges.append(.init(parents: [before, artifact.commitOID], mergeBases: bases, resultOID: input, strategy: "merge-tree-ort"))
        }
        return (input, merges)
    }
    private func readArtifact(_ id: UUID) async throws -> WorkflowCodeArtifact {
        let a = try RuntimeStoragePolicy.read(WorkflowCodeArtifact.self, at: artifactFile(id))
        let space = try RuntimeStoragePolicy.read(WorkflowArtifactSpace.self, at: spaceFile(id))
        let intent = try RuntimeStoragePolicy.read(WorkflowDispatch.self, at: root.appendingPathComponent("prepare-\(id).json"))
        guard space.dispatch == intent, a.attemptID == space.attemptID, a.stepID == intent.attempt.stepID,
              intent.attempt.role == .implementation,
              registration.plan.steps.first(where: { $0.id == a.stepID })?.role == .implementation,
              a.inputOID == space.inputOID, a.parentArtifactIDs == space.parentArtifactIDs,
              a.parentArtifactIDs == intent.reservation.inputArtifactIDs else { throw WorkflowArtifactError.invalidBinding }
        guard a.id == id, a.attemptID == id, a.projectID == registration.project.id, a.workflowID == registration.plan.workflowID,
              a.planDigest == registration.plan.digest, [a.inputOID, a.commitOID, a.treeOID].allSatisfy(WorkflowGit.validOID),
              a.ref == "refs/ploc/workflow/\(registration.plan.workflowID)/\(id)",
              try await WorkflowGit.oid(["rev-parse", "--verify", a.ref], at: repository) == a.commitOID,
              try await WorkflowGit.oid(["rev-parse", a.commitOID + "^{tree}"], at: repository) == a.treeOID,
              try await WorkflowGit.text(["rev-list", "--parents", "-n", "1", a.commitOID], at: repository) == "\(a.commitOID) \(a.inputOID)",
              try WorkflowDigest.hash(await patch(from: a.inputOID, to: a.commitOID)) == a.patchDigest
        else { throw WorkflowArtifactError.incomplete }
        return a
    }
    private func retain(ref: String, oid: String) async throws {
        guard !(try RuntimeStoragePolicy.exists(URL(fileURLWithPath: registration.common.path).appendingPathComponent(ref)))
        else { throw WorkflowArtifactError.conflict }
        try await WorkflowGit.checked(["update-ref", "--no-deref", ref, oid, String(repeating: "0", count: oid.count)], at: repository)
    }
    private func changedPaths(from base: String, to candidate: String) async throws -> [String] {
        try await WorkflowGit.text(["diff", "--name-only", "--no-renames", "-z", base, candidate, "--"], at: repository, trim: false).split(separator: "\0").map(String.init).sorted()
    }
    private func patch(from base: String, to candidate: String) async throws -> Data {
        let result = try await WorkflowGit.run(["diff", "--binary", "--full-index", "--no-ext-diff", "--no-textconv", "--no-renames", "--no-color", base, candidate, "--"], at: repository)
        guard result.exitCode == 0 else { throw WorkflowArtifactError.incomplete }; return result.stdout
    }
    private static let commitEnvironment = ["GIT_AUTHOR_NAME": "Ploc", "GIT_AUTHOR_EMAIL": "workflow@example.invalid",
        "GIT_COMMITTER_NAME": "Ploc", "GIT_COMMITTER_EMAIL": "workflow@example.invalid",
        "GIT_AUTHOR_DATE": "2000-01-01T00:00:00Z", "GIT_COMMITTER_DATE": "2000-01-01T00:00:00Z"]
    private func commit(tree: String, parents: [String], message: String) async throws -> String {
        try await WorkflowGit.oid(["commit-tree", tree] + parents.flatMap { ["-p", $0] } + ["-m", message], at: repository,
                                  environment: registration.commitEnvironment)
    }
    private func blob(path: String, commit: String) async throws -> String? {
        let entry = try await WorkflowGit.text(["ls-tree", "-z", commit, "--", path], at: repository, trim: false)
        if entry.isEmpty { return nil }
        guard entry.hasPrefix("100644 blob ") || entry.hasPrefix("100755 blob ") else { throw WorkflowArtifactError.unsupportedRepository }
        let result = try await WorkflowGit.run(["cat-file", "blob", commit + ":" + path], at: repository)
        guard result.exitCode == 0, let text = String(data: result.stdout, encoding: .utf8), !text.contains("\0") else { throw WorkflowArtifactError.unsupportedRepository }
        return text
    }
    private func spaceFile(_ id: UUID) -> URL { root.appendingPathComponent("space-\(id).json") }
    private func artifactFile(_ id: UUID) -> URL { root.appendingPathComponent("artifact-\(id).json") }
    private func documentFile(_ id: UUID) -> URL { root.appendingPathComponent("document-\(id).json") }
    private static func syntheticPath(_ path: String) -> Bool {
        path.hasPrefix(RuntimePath.canonical(FileManager.default.temporaryDirectory) + "/") || path.hasPrefix("/private/tmp/")
    }
    private static func safePath(_ path: String) -> Bool {
        !path.isEmpty && !path.hasPrefix("/") && !path.contains("\0") && !path.contains("\n") && !path.contains("\t") &&
        path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." && $0.lowercased() != ".git" }
    }
    private static func allows(_ path: String, scope: String) -> Bool {
        safePath(path) && (scope == "." || path == scope || path.hasPrefix(scope + "/"))
    }
    private static func configDigest(common: String) throws -> String { WorkflowDigest.hash(try fileBytes(URL(fileURLWithPath: common).appendingPathComponent("config"))) }
    private static func markerDigest(_ directory: URL) throws -> String {
        let marker = directory.appendingPathComponent(".git")
        var info = stat()
        guard marker.path == RuntimePath.canonical(marker), lstat(marker.path, &info) == 0 else { throw WorkflowArtifactError.changedRepository }
        if info.st_mode & S_IFMT == S_IFDIR { return "directory:\(info.st_dev):\(info.st_ino)" }
        return WorkflowDigest.hash(try fileBytes(marker)) + ":\(info.st_dev):\(info.st_ino)"
    }
    private static func fileBytes(_ url: URL) throws -> Data {
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw WorkflowArtifactError.changedRepository }; defer { Darwin.close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(), info.st_nlink == 1,
              info.st_size >= 0, info.st_size <= 65_536 else { throw WorkflowArtifactError.changedRepository }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        let bytes = try handle.read(upToCount: 65_537) ?? Data()
        guard bytes.count == info.st_size else { throw WorkflowArtifactError.changedRepository }; return bytes
    }
}

extension WorkflowArtifacts {
    /// Historical restoration for a separate draft only. Execution methods still validate the original base.
    static func openRestartHistory(project: WorkflowProject, plan: WorkflowPlanVersion, directory: URL,
                                   lockDirectory: URL, source: WorkflowRecord) async throws -> WorkflowArtifacts {
        let registration = try RuntimeStoragePolicy.read(Registration.self, at: directory.appendingPathComponent("registration.json"))
        guard project.isSynthetic, WorkflowRestartDraftPreview.eligible(source), source.id == plan.workflowID,
              source.projectID == project.id, source.execution?.planID == plan.id,
              registration.project == project, registration.plan == plan, registration.root.path == directory.path,
              registration.locks.path == lockDirectory.path, source.planning?.scope.baseOID == registration.baseOID
        else { throw WorkflowArtifactError.invalidBinding }
        let result = WorkflowArtifacts(registration)
        _ = try await result.restartEvidenceDigest(source, candidates: [])
        return result
    }
    func restartEvidenceDigest(_ source: WorkflowRecord, candidates: [WorkflowGitCandidate]) async throws -> String {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        guard WorkflowRestartDraftPreview.eligible(source), source.id == registration.plan.workflowID,
              source.projectID == registration.project.id, source.execution?.planID == registration.plan.id,
              source.planning?.scope.baseOID == registration.baseOID,
              try RuntimeStoragePolicy.read(Registration.self, at: root.appendingPathComponent("registration.json")) == registration
        else { throw WorkflowArtifactError.invalidBinding }
        try await validateRepositoryIdentity()
        var references: [WorkflowArtifactReference] = []
        for expected in source.execution?.results.compactMap(\.artifact) ?? [] {
            // Review results reference a candidate decision, not a producer artifact file.
            guard source.attempts.first(where: { $0.id == expected.attemptID })?.role != .review else { continue }
            let node = try await readNode(expected.id)
            guard node.reference == expected else { throw WorkflowArtifactError.invalidBinding }
            try await validateAncestry([node]); references.append(node.reference)
        }
        for candidate in candidates { try await validateCandidate(candidate) }
        var bytes = try WorkflowDigest.encode(registration)
        bytes.append(try WorkflowDigest.encode(references)); bytes.append(try WorkflowDigest.encode(candidates))
        return WorkflowDigest.hash(bytes)
    }
    /// Restoration is observation-only. Existing prepare/finalize/validation methods
    /// continue to require the original base, including on this returned instance.
    static func openIntegration(project: WorkflowProject, plan: WorkflowPlanVersion, directory: URL,
                                lockDirectory: URL, intent: WorkflowMergeIntent, store: WorkflowStore) async throws -> WorkflowArtifacts {
        try intent.validate(store: store)
        let registration = try RuntimeStoragePolicy.read(Registration.self, at: directory.appendingPathComponent("registration.json"))
        guard project.isSynthetic, registration.project == project, registration.plan == plan,
              registration.root.path == directory.path, registration.locks.path == lockDirectory.path
        else { throw WorkflowArtifactError.invalidBinding }
        let result = WorkflowArtifacts(registration)
        try await result.validateIntegrationForOpen(intent)
        return result
    }
    private func validateIntegrationForOpen(_ intent: WorkflowMergeIntent) async throws {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try await validateIntegrationRegistration(intent)
    }

    private func validateIntegrationRegistration(_ intent: WorkflowMergeIntent) async throws {
        guard intent.dispatch.projectID == registration.project.id, registration.project.isSynthetic,
              intent.dispatch.workflowID == registration.plan.workflowID, intent.dispatch.planDigest == registration.plan.digest,
              intent.target.repository == registration.repository, intent.target.administrative == registration.administrative,
              intent.target.common == registration.common, intent.target.checkout == repository.path,
              intent.target.targetRef == registration.project.targetRef, intent.target.expectedOID == registration.baseOID,
              intent.target.registrationDigest == (try WorkflowDigest.hash(WorkflowDigest.encode(registration)))
        else { throw WorkflowArtifactError.invalidBinding }
        try registration.root.validate(directory: true, privateDirectory: true)
        try registration.locks.validate(directory: true, privateDirectory: true)
        _ = try OwnedProcess.validateSyntheticRoot(repository)
        guard try RuntimeStoragePolicy.read(Registration.self, at: root.appendingPathComponent("registration.json")) == registration
        else { throw WorkflowArtifactError.invalidBinding }
        try await validateRepositoryIdentity(); try await validateCandidate(intent.candidate)
    }
    private func validateIntegrationCheckout(_ intent: WorkflowMergeIntent) async throws -> String {
        try await validateIntegrationRegistration(intent)
        let worktrees = try await WorkflowGit.text(["worktree", "list", "--porcelain", "-z"], at: repository, trim: false)
        let matching = worktrees.components(separatedBy: "\0\0").filter {
            $0.split(separator: "\0").contains(Substring("branch " + intent.target.targetRef))
        }
        guard matching.count == 1, matching[0].split(separator: "\0").first == Substring("worktree " + repository.path),
              try await WorkflowGit.text(["rev-parse", "--is-bare-repository"], at: repository) == "false",
              try await WorkflowGit.text(["symbolic-ref", "HEAD"], at: repository) == intent.target.targetRef,
              try await WorkflowGit.run(["merge-base", "--is-ancestor", intent.target.expectedOID, intent.candidate.commitOID], at: repository).exitCode == 0
        else { throw WorkflowArtifactError.changedRepository }
        try await supportedIndex(at: repository)
        return try await WorkflowGit.oid(["rev-parse", "HEAD^{commit}"], at: repository)
    }
    private func integrationTreeMatches(_ oid: String, at checkout: URL? = nil, allowUntracked: Bool = false) async throws -> Bool {
        let repository = checkout ?? self.repository
        guard try await WorkflowGit.run(["diff-index", "--cached", "--quiet", oid, "--"], at: repository).exitCode == 0 else { return false }
        if !allowUntracked, try await !WorkflowGit.text(["ls-files", "--others", "-z"], at: repository, trim: false).isEmpty { return false }
        // Read exact committed bytes, not just Git's stat-cache assertion of clean.
        for file in try await validationFiles(treeOID: oid) {
            let url = repository.appendingPathComponent(file.path)
            guard url.path == RuntimePath.canonical(url) else { return false }
            let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else { return false }
            defer { Darwin.close(fd) }
            var info = stat()
            guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(), info.st_nlink == 1,
                  info.st_size == file.bytes.count, (info.st_mode & 0o100 != 0) == file.executable else { return false }
            let bytes = try FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: file.bytes.count + 1) ?? Data()
            guard bytes == file.bytes else { return false }
        }
        return true
    }
    private func originalIntegrationFiles(_ intent: WorkflowMergeIntent) async throws -> Bool {
        let index = URL(fileURLWithPath: registration.administrative.path).appendingPathComponent("index")
        guard try WorkflowDigest.hash(Self.fileBytes(index)) == intent.target.indexDigest else { return false }
        return try await integrationTreeMatches(intent.target.expectedOID)
    }
    func observeIntegration(_ intent: WorkflowMergeIntent, store: WorkflowStore) async throws -> WorkflowMergeSnapshot {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        return try await integrationObservation(intent, store: store)
    }
    func mergeRecoveries(_ intent: WorkflowMergeIntent, store: WorkflowStore) throws -> [WorkflowDeliveryRecovery] {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try intent.validate(store: store)
        return try WorkflowMergeJournal.read(intent, store: store).commands.compactMap { command in
            guard !command.stopped, try !command.terminationReleased(intent, store: store) else { return nil }
            return try command.recovery(intent)
        }
    }
    func confirmMergeTermination(_ intent: WorkflowMergeIntent, recovery: WorkflowDeliveryRecovery,
                                 confirmation: WorkflowTerminationConfirmation, store: WorkflowStore) throws {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try intent.validate(store: store)
        let journal = try WorkflowMergeJournal.read(intent, store: store)
        guard let command = journal.commands.first(where: { $0.id == recovery.id }), !command.terminationConfirmed
        else { throw WorkflowValidationError.invalidBinding }
        try WorkflowDeliveryTerminationRelease.confirm(recovery, current: command.recovery(intent), confirmation: confirmation,
            root: store.directory.appendingPathComponent("artifacts"))
    }
    private func integrationObservation(_ intent: WorkflowMergeIntent, store: WorkflowStore) async throws -> WorkflowMergeSnapshot {
        try intent.validate(store: store)
        let journal: WorkflowMergeJournal
        do { journal = try WorkflowMergeJournal.read(intent, store: store) }
        catch { return .init(intent: intent, state: .unknown, journalDigest: "", message: "반영 실행 기록을 확인할 수 없습니다. 자동 재실행하지 않습니다.") }
        let digest = try journal.digest
        guard try journal.commands.allSatisfy({ try $0.stopped || $0.terminationReleased(intent, store: store) }) else {
            return .init(intent: intent, state: .unknown, journalDigest: digest, message: "Git 자식 실행 중 또는 종료 미확인 · 관측만 가능합니다.")
        }
        var head: String?
        do {
            head = try await validateIntegrationCheckout(intent)
            let state: WorkflowMergeState
            if head == intent.candidate.commitOID {
                if try await integrationTreeMatches(intent.candidate.commitOID) { state = .applied }
                else if try await originalIntegrationFiles(intent) { state = .branchOnly }
                else { state = .needsAttention }
            } else if head == intent.target.expectedOID, try await originalIntegrationFiles(intent) {
                state = journal.commands.contains(where: { $0.operation == .compareAndSwap && $0.succeeded }) ? .needsAttention : .notApplied
            }
            else { state = .needsAttention }
            guard try await validateIntegrationCheckout(intent) == head,
                  try WorkflowMergeJournal.read(intent, store: store) == journal else { throw WorkflowArtifactError.changedRepository }
            let message: String
            switch state {
            case .applied: message = "정확한 후보 반영됨 · 반영 후 E2E는 별도 실행입니다."
            case .branchOnly: message = "브랜치만 반영됨 · 파일 갱신 필요 · 이 상태로 커밋하지 마세요."
            case .notApplied: message = "미반영 · 원래 파일 유지. 이 승인을 자동 재사용하지 않습니다."
            case .needsAttention: message = "외부 변경 또는 반영된 파일 불일치 · 자동 reset·재반영 없이 수동 확인이 필요합니다."
            case .unknown: message = "판정 불가"
            }
            let cancellation = try WorkflowMergeCancellation.read(intent, store: store)
            let releases = try journal.commands.compactMap {
                try WorkflowDeliveryTerminationRelease.read($0.recovery(intent), root: store.directory.appendingPathComponent("artifacts"))
            }
            return .init(intent: intent, state: state, journalDigest: digest,
                message: cancellation != nil && state == .notApplied ? "반영 승인 취소됨 · 원래 근거 보존 · 새 승인이 필요합니다." : message,
                cancellation: cancellation, terminationReleases: releases,
                continuations: [intent.continuation].compactMap { $0 } + journal.commands.compactMap(\.continuation))
        } catch {
            return .init(intent: intent, state: head == intent.candidate.commitOID ? .needsAttention : .unknown,
                journalDigest: digest, message: "반영 상태 확인 필요 · \(error)")
        }
    }
    func deliveryContinuation(_ merge: WorkflowMergeSnapshot, e2e: WorkflowE2ESnapshot?, store: WorkflowStore) async throws -> WorkflowDeliveryContinuationPreview {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        let record = try WorkflowDeliveryContinuation.eligible(merge.intent, store: store)
        guard try await integrationObservation(merge.intent, store: store) == merge else { throw WorkflowError.conflict }
        let action: WorkflowDeliveryContinuationAction
        switch merge.state {
        case .notApplied where merge.cancellation != nil: action = .apply
        case .branchOnly: action = .completeFiles
        case .applied:
            guard let e2e, e2e.mergeID == merge.intent.id,
                  e2e.state == .notRun || (e2e.state == .incomplete && e2e.terminationRelease != nil)
            else { throw WorkflowArtifactError.incomplete }
            action = .e2e
        default: throw WorkflowArtifactError.incomplete
        }
        let diff = try await WorkflowGit.text(["diff", "--no-ext-diff", "--no-textconv", merge.intent.target.expectedOID,
            merge.intent.candidate.commitOID, "--"], at: repository)
        guard try store.loadWorkflow(record.id) == record else { throw WorkflowError.conflict }
        return .init(merge: merge, e2e: e2e, action: action, workflowDigest: try WorkflowDeliveryContinuation.digest(record),
            originalDeadline: record.execution!.deadline, originalAttemptDeadline: merge.intent.dispatch.reservation.deadline, diff: diff)
    }
    private func e2eCheckout(_ merge: WorkflowMergeSnapshot, store: WorkflowStore) async throws -> WorkflowE2ECheckout {
        guard try await integrationObservation(merge.intent, store: store) == merge, merge.state == .applied else { throw WorkflowValidationError.changedInput }
        let index = URL(fileURLWithPath: registration.administrative.path).appendingPathComponent("index")
        var modes: [String: UInt16] = [:]
        for file in try await validationFiles(treeOID: merge.intent.candidate.treeOID) {
            var info = stat()
            guard lstat(repository.appendingPathComponent(file.path).path, &info) == 0 else { throw WorkflowValidationError.changedInput }
            modes[file.path] = info.st_mode & 0o7777
        }
        return try .init(indexDigest: WorkflowDigest.hash(Self.fileBytes(index)), modes: modes)
    }
    func executeE2E(_ merge: WorkflowMergeSnapshot, authority: WorkflowE2EAuthority, store: WorkflowStore,
                    cancellation: WorkflowValidationCancellation,
                    superseding: WorkflowE2EIntent? = nil, continuation: WorkflowDeliveryContinuation? = nil,
                    checkpoint: @Sendable (WorkflowE2ECheckpoint) async throws -> Void,
                    validateAuthority: @Sendable () async throws -> Void) async throws -> WorkflowE2ESnapshot {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        if let continuation {
            guard continuation.action == .e2e else { throw WorkflowError.invalidReference }
            try continuation.authorize(merge.intent, store: store)
        }
        let executionID = continuation?.executionID ?? UUID()
        try merge.intent.validateDelivery(store: store, continuation: continuation, action: .e2e, executionID: executionID)
        let checkout = try await e2eCheckout(merge, store: store)
        let intent = WorkflowE2EIntent(id: executionID, merge: merge.intent, mergeJournalDigest: merge.journalDigest,
            authority: authority, checkout: checkout, startedAt: Date(), supersedesIntentID: superseding?.id, continuation: continuation)
        return try await WorkflowE2ERun.execute(intent, store: store, cancellation: cancellation, checkpoint: checkpoint,
            superseding: superseding,
            validateAuthority: validateAuthority, validateTarget: {
                guard try await self.e2eCheckout(merge, store: store) == checkout else { throw WorkflowValidationError.changedInput }
            }, captureSpace: { try await self.captureE2ESpace($0) }, validateSpace: { try await self.validateE2ESpace($0, space: $1) })
    }
    private func captureE2ESpace(_ intent: WorkflowE2EIntent) async throws -> WorkflowE2ESpace {
        // Git-created nested directories are made private only inside this new synthetic worktree.
        if intent.cwd != intent.worktree {
            guard intent.cwd.path == RuntimePath.canonical(intent.cwd) else { throw WorkflowValidationError.changedInput }
            _ = try RuntimeFileIdentity.capture(intent.cwd, directory: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: intent.cwd.path)
        }
        let admin = try await WorkflowGit.text(["rev-parse", "--absolute-git-dir"], at: intent.worktree)
        let space = try WorkflowE2ESpace(directory: .capture(intent.worktree, directory: true, privateDirectory: true),
            administrative: .capture(URL(fileURLWithPath: admin), directory: true),
            cwd: .capture(intent.cwd, directory: true, privateDirectory: true), markerDigest: Self.markerDigest(intent.worktree))
        try await validateE2ESpace(intent, space: space); return space
    }
    private func validateE2ESpace(_ intent: WorkflowE2EIntent, space: WorkflowE2ESpace) async throws {
        guard space.directory.path == intent.worktree.path, space.cwd.path == intent.cwd.path,
              space.administrative.path.hasPrefix(registration.common.path + "/worktrees/") else { throw WorkflowValidationError.invalidBinding }
        try space.directory.validate(directory: true, privateDirectory: true)
        try space.cwd.validate(directory: true, privateDirectory: true); try space.administrative.validate(directory: true)
        try await validateLink(intent.worktree, admin: space.administrative.path)
        guard try Self.markerDigest(intent.worktree) == space.markerDigest,
              try await WorkflowGit.text(["rev-parse", "--absolute-git-dir"], at: intent.worktree) == space.administrative.path,
              try await WorkflowGit.text(["rev-parse", "--path-format=absolute", "--git-common-dir"], at: intent.worktree) == registration.common.path,
              try await WorkflowGit.run(["symbolic-ref", "-q", "HEAD"], at: intent.worktree).exitCode == 1,
              try await WorkflowGit.oid(["rev-parse", "HEAD^{commit}"], at: intent.worktree) == intent.merge.candidate.commitOID,
              try await integrationTreeMatches(intent.merge.candidate.commitOID, at: intent.worktree, allowUntracked: true)
        else { throw WorkflowValidationError.changedInput }
        try await supportedIndex(at: intent.worktree)
    }
    func applyIntegration(_ intent: WorkflowMergeIntent, store: WorkflowStore,
                          checkpoint: @Sendable (WorkflowMergeCheckpoint) async throws -> Void) async throws -> WorkflowMergeSnapshot {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        let intentFile = WorkflowMergeIntent.file(intent.dispatch.workflowID, store: store)
        if try RuntimeStoragePolicy.exists(intentFile) {
            let previous = try RuntimeStoragePolicy.read(WorkflowMergeIntent.self, at: intentFile)
            let observation = try await integrationObservation(previous, store: store)
            guard intent.supersedesIntentID == previous.id, observation.state == .notApplied,
                  observation.cancellation != nil, previous.dispatch == intent.dispatch,
                  previous.candidate == intent.candidate, previous.target == intent.target,
                  previous.decision == intent.decision else { throw WorkflowArtifactError.conflict }
        } else if intent.supersedesIntentID != nil { throw WorkflowArtifactError.invalidBinding }
        if let continuation = intent.continuation {
            let source = try RuntimeStoragePolicy.read(WorkflowMergeIntent.self, at: intentFile)
            guard continuation.action == .apply, continuation.executionID == intent.id else { throw WorkflowError.invalidReference }
            try continuation.authorize(source, store: store)
        } else if let approval = intent.initialApproval {
            try approval.authorize(intent, store: store)
        } else { _ = try intent.decision.snapshot.validateCurrent(store: store) }
        try await validateRepository()
        guard try await validateIntegrationCheckout(intent) == intent.target.expectedOID,
              try await originalIntegrationFiles(intent) else { throw WorkflowArtifactError.changedRepository }
        try Task.checkCancellation()
        var journal = WorkflowMergeJournal(intentID: intent.id)
        try RuntimeStoragePolicy.write(journal, at: WorkflowMergeJournal.file(intent, store: store))
        // Publish the new approval only after its journal exists. The retired approval
        // is already durable in history and cancellation files, including across crashes.
        try RuntimeStoragePolicy.write(intent, at: intentFile)
        try await checkpoint(.intentSaved)
        let cas = try await journal.execute(.compareAndSwap, intent: intent, store: store, checkpoint: checkpoint) {
            guard try await self.validateIntegrationCheckout(intent) == intent.target.expectedOID,
                  try await self.originalIntegrationFiles(intent) else { throw WorkflowArtifactError.changedRepository }
        }
        guard cas else { return try await integrationObservation(intent, store: store) }
        try await checkpoint(.afterCAS)
        let observed = try await integrationObservation(intent, store: store)
        // Equal trees/no code changes can already be fully applied after CAS.
        guard observed.state == .branchOnly else { return observed }
        _ = try await journal.execute(.updateFiles, intent: intent, store: store, checkpoint: checkpoint) {
            guard try await self.validateIntegrationCheckout(intent) == intent.candidate.commitOID,
                  try await self.originalIntegrationFiles(intent) else { throw WorkflowArtifactError.changedRepository }
        }
        try await checkpoint(.afterFiles)
        return try await integrationObservation(intent, store: store)
    }
    func cancelIntegration(_ shown: WorkflowMergeSnapshot, reason: String, store: WorkflowStore) async throws -> WorkflowMergeSnapshot {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        try WorkflowMergeCancellation.validateReason(reason)
        let intent = shown.intent
        guard shown.state == .notApplied, shown.cancellation == nil,
              try await integrationObservation(intent, store: store) == shown else { throw WorkflowArtifactError.changedRepository }
        try Task.checkCancellation()
        let archive = WorkflowMergeIntent.archive(intent, store: store)
        if try RuntimeStoragePolicy.exists(archive) {
            guard try RuntimeStoragePolicy.read(WorkflowMergeIntent.self, at: archive) == intent else { throw WorkflowArtifactError.invalidBinding }
        } else { try RuntimeStoragePolicy.write(intent, at: archive) }
        let cancellation = WorkflowMergeCancellation(intent: intent, journalDigest: shown.journalDigest, reason: reason, cancelledAt: Date())
        try RuntimeStoragePolicy.write(cancellation, at: WorkflowMergeCancellation.file(intent, store: store))
        return try await integrationObservation(intent, store: store)
    }
    func completeIntegrationFiles(_ shown: WorkflowMergeSnapshot, reason: String, store: WorkflowStore,
                                  continuation: WorkflowDeliveryContinuation? = nil,
                                  checkpoint: @Sendable (WorkflowMergeCheckpoint) async throws -> Void) async throws -> WorkflowMergeSnapshot {
        let held = try acquire(); defer { held.forEach { $0.release() }; busy = false }
        let intent = shown.intent
        guard shown.state == .branchOnly, try await integrationObservation(intent, store: store) == shown
        else { throw WorkflowArtifactError.changedRepository }
        if let continuation {
            guard continuation.action == .completeFiles else { throw WorkflowError.invalidReference }
            try continuation.authorize(intent, store: store)
        }
        try intent.validateDelivery(store: store, continuation: continuation, action: .completeFiles, executionID: continuation?.executionID ?? intent.id)
        var journal = try WorkflowMergeJournal.read(intent, store: store)
        _ = try await journal.execute(.updateFiles, intent: intent, store: store, recovery: reason, continuation: continuation, checkpoint: checkpoint) {
            guard try await self.validateIntegrationCheckout(intent) == intent.candidate.commitOID,
                  try await self.originalIntegrationFiles(intent) else { throw WorkflowArtifactError.changedRepository }
        }
        try await checkpoint(.afterFiles)
        return try await integrationObservation(intent, store: store)
    }
}
