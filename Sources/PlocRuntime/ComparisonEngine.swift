import Foundation
import PlocCore

public enum ComparisonEngineError: Error, Equatable, Sendable { case conflict, busy, closing, invalidPreview, blocked, driftAcknowledgementRequired }
public struct ComparisonPreview: Sendable {
    public let id: UUID
    public let inputID: String
    public let planDigest: String
    public let prompt: Data
    public let plan: ComparisonPlan
    public let canStart: Bool
    public let parentComparisonID: UUID?
    public let drift: ComparisonDrift
}

/// Single app-lifetime owner. Every effect is preceded by a durable intent and a final actor check.
public actor ComparisonEngine {
    private let store: ComparisonStore
    private let codex: any ComparisonCandidateExecution
    private let claude: any ComparisonCandidateExecution
    private let now: @Sendable () -> Duration
    private let observe: @Sendable (ComparisonProcessEvidence) -> ComparisonProcessObservation
    private let observeDrift: @Sendable (ComparisonInput) async -> ComparisonDrift
    private var previews: [UUID: (ComparisonPreview, PreparedComparisonInput)] = [:]
    private var records: [UUID: ComparisonRecord] = [:]
    private struct Live: Sendable { let comparisonID: UUID; let attemptID: UUID; let generation: UUID; let child: any ComparisonPreparedCandidate }
    private var owned: [ComparisonSlot: Live] = [:]
    private var stopping = Set<ComparisonSlot>()
    private var preparing = Set<ComparisonSlot>()
    private var work = 0
    private var pendingDecisions = 0
    private var closing = false
    private var wallDeadlines: [UUID: Duration] = [:]
    private var phaseDeadline: Duration?
    private var monitor: Task<Void, Never>?

    public init(store: ComparisonStore) {
        self.store = store; codex = ComparisonCodexExecution(); claude = ComparisonClaudeExecution()
        let origin = ContinuousClock.now
        now = { origin.duration(to: ContinuousClock.now) }; observe = ComparisonProcessProbe.observe
        observeDrift = { await ComparisonSourceObserver.observe($0).drift }
    }
    init(store: ComparisonStore, codex: any ComparisonCandidateExecution, claude: any ComparisonCandidateExecution,
         now: @escaping @Sendable () -> Duration, observe: @escaping @Sendable (ComparisonProcessEvidence) -> ComparisonProcessObservation = ComparisonProcessProbe.observe,
         observeDrift: @escaping @Sendable (ComparisonInput) async -> ComparisonDrift = { _ in .unavailable }) {
        self.store = store; self.codex = codex; self.claude = claude; self.now = now; self.observe = observe
        self.observeDrift = observeDrift
    }
    private func execution(_ slot: ComparisonSlot) -> any ComparisonCandidateExecution { slot == .codex ? codex : claude }

    public func preview(prepared: PreparedComparisonInput, codexSpec: ComparisonCandidateSpec = .init(slot: .codex),
                        claudeSpec: ComparisonCandidateSpec = .init(slot: .claude), timeoutSeconds: Int = 300,
                        parentComparisonID: UUID? = nil) async throws -> ComparisonPreview {
        guard !closing else { throw ComparisonEngineError.closing }
        guard !store.readOnly, !store.storageBlocked else { throw ComparisonEngineError.blocked }
        guard codexSpec.slot == .codex, claudeSpec.slot == .claude, (60...600).contains(timeoutSeconds) else { throw ComparisonEngineError.invalidPreview }
        _ = try prepared.readVerifiedInput()
        let plan = ComparisonPlan(input: prepared.input, codex: codexSpec, claude: claudeSpec, timeoutSeconds: timeoutSeconds)
        let available = (try? codex.validate(spec: codexSpec)) != nil && (try? claude.validate(spec: claudeSpec)) != nil
        let drift = await observeDrift(prepared.input)
        guard !closing, !store.storageBlocked else { throw ComparisonEngineError.blocked }
        let preview = ComparisonPreview(id: UUID(), inputID: prepared.input.inputID, planDigest: plan.digest,
            prompt: prepared.prompt, plan: plan, canStart: available, parentComparisonID: parentComparisonID, drift: drift)
        // Preview invalidation never touches already accepted runs.
        previews = [preview.id: (preview, prepared)]
        return preview
    }

    public func start(commandID: UUID, expectedRevision: UInt64, previewID: UUID, inputID: String, planDigest: String) async throws -> ComparisonReceipt {
        let payload = digest(["start", String(expectedRevision), previewID.uuidString, inputID, planDigest])
        if let receipt = try store.queryReceipt(commandID, payloadHash: payload) { return receipt }
        guard let (_, prepared) = previews[previewID] else { throw ComparisonEngineError.invalidPreview }
        let drift = await observeDrift(prepared.input)
        if let receipt = try store.queryReceipt(commandID, payloadHash: payload) { return receipt }
        guard !closing else { throw ComparisonEngineError.closing }
        guard !store.readOnly, !store.storageBlocked else { throw ComparisonEngineError.blocked }
        guard work == 0, owned.isEmpty else { throw ComparisonEngineError.busy }
        for id in try store.comparisonIDs() {
            let record = try store.load(id).record
            guard ![record.codex, record.claude].contains(where: { $0.execution.isActive || ($0.execution == .unknown && !$0.processResolved) }) else {
                throw ComparisonEngineError.busy
            }
        }
        guard expectedRevision == 0, let (preview, input) = previews[previewID], preview.inputID == inputID,
              preview.planDigest == planDigest else { throw ComparisonEngineError.invalidPreview }
        _ = try input.readVerifiedInput()
        var record = ComparisonRecord(parentComparisonID: preview.parentComparisonID, plan: preview.plan)
        record.drift = drift; record.driftObservedAt = Date()
        let receipt = ComparisonReceipt(commandID: commandID, payloadHash: payload, acceptedRevision: 0,
            comparisonID: record.id, kind: .start, accepted: true)
        record.receipts = [receipt]
        records[record.id] = record
        _ = try store.create(record: record, prepared: input)
        work += 1
        wallDeadlines[record.id] = now() + .seconds(record.timeoutSeconds)
        startMonitor()
        Task { await self.launch(record.id) }
        return receipt
    }

    public func queryReceipt(_ id: UUID) throws -> ComparisonReceipt? { try store.queryReceipt(id) }
    public func comparisonIDs() throws -> [UUID] { try store.comparisonIDs() }
    public func input(_ id: UUID) throws -> PreparedComparisonInput { try store.preparedInput(id) }
    public func output(_ id: UUID, slot: ComparisonSlot) throws -> ComparisonStoredOutput { try store.output(comparisonID: id, slot: slot) }
    public func state(_ id: UUID) throws -> ComparisonProjection {
        do {
            let control = try store.load(id)
            let record = store.readOnly ? recovered(control) : control.record
            records[id] = record
            return .derive(record: record, storageBlocked: store.storageBlocked)
        } catch {
            guard let record = records[id] ?? (try? store.metadata(id).record) else { throw error }
            return .derive(record: record, storageBlocked: true)
        }
    }

    public func cancel(commandID: UUID, expectedRevision: UInt64, comparisonID: UUID, slot: ComparisonSlot? = nil) async throws -> ComparisonReceipt {
        let payload = digest(["cancel", String(expectedRevision), comparisonID.uuidString, slot?.rawValue ?? "both"])
        if let receipt = try store.queryReceipt(commandID, payloadHash: payload) { return receipt }
        guard !closing else { throw ComparisonEngineError.closing }
        var record = try store.load(comparisonID).record
        guard record.revision == expectedRevision else { throw ComparisonEngineError.conflict }
        let slots = slot.map { [$0] } ?? ComparisonSlot.allCases
        let active = slots.filter { record[$0].execution.isActive }
        record.revision += 1
        let receipt = ComparisonReceipt(commandID: commandID, payloadHash: payload, acceptedRevision: record.revision,
            comparisonID: comparisonID, kind: .cancel, slot: slot, accepted: !active.isEmpty,
            reason: active.isEmpty ? "alreadyTerminal" : nil)
        record.receipts.append(receipt)
        for target in active { record[target].cancelRequested = true; record[target].execution = .stopping }
        do { try store.commit(record: record, expectedRevision: expectedRevision); records[comparisonID] = record }
        catch { await storageFailed(); throw error }
        await stopSlots(active.map { (comparisonID, $0) })
        return receipt
    }

    public func decide(commandID: UUID, expectedRevision: UInt64, comparisonID: UUID,
                       decision: ComparisonDecision) async throws -> ComparisonReceipt {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let payload = ComparisonDigest.hash(ComparisonDigest.framed([
            Data("decide".utf8), Data(comparisonID.uuidString.utf8), Data(String(expectedRevision).utf8), try encoder.encode(decision)
        ]))
        if let receipt = try store.queryReceipt(commandID, payloadHash: payload) { return receipt }
        guard !closing else { throw ComparisonEngineError.closing }
        guard !store.readOnly, !store.storageBlocked else { throw ComparisonEngineError.blocked }
        pendingDecisions += 1
        defer { pendingDecisions -= 1 }
        var record = try store.load(comparisonID).record
        guard record.revision == expectedRevision else { throw ComparisonEngineError.conflict }
        let input = try store.preparedInput(comparisonID).input
        let allowed = ComparisonProjection.derive(record: record).allowedChoices
        var accepted = allowed.contains(decision.choice)
            && !decision.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && decision.reason.utf8.count <= 4_096
            && decision.revision == expectedRevision && !record.decisions.contains { $0.id == decision.id }
            && decision.supersedes == record.decisions.last?.id
        let targets = decision.targets
        accepted = accepted && targets.count <= 64 && Set(targets).count == targets.count
        for target in targets {
            let attempt = record[target.slot]
            accepted = accepted && attempt.isUsable && target.attemptID == attempt.id
                && target.outputHash == attempt.responseHash && attempt.claimIDs.contains(target.claimID)
        }
        switch decision.choice {
        case .partial: accepted = accepted && !targets.isEmpty
        case .adoptCodex: accepted = accepted && targets.allSatisfy { $0.slot == .codex }
        case .adoptClaude: accepted = accepted && targets.allSatisfy { $0.slot == .claude }
        case .reject, .deferDecision: accepted = accepted && targets.isEmpty
        }
        let drift = accepted ? await observeDrift(input) : record.drift
        // Every suspension ends with health, closing, revision and raw/input revalidation.
        if let receipt = try store.queryReceipt(commandID, payloadHash: payload) { return receipt }
        guard !closing, !store.storageBlocked else { throw ComparisonEngineError.blocked }
        record = try store.load(comparisonID).record
        guard record.revision == expectedRevision else { throw ComparisonEngineError.conflict }
        let adoption = decision.choice == .adoptCodex || decision.choice == .adoptClaude || decision.choice == .partial
        if accepted && adoption && drift != .unchanged && !decision.historicalSnapshotAcknowledged {
            // No command was submitted; the UI keeps this draft and its unsubmitted IDs.
            throw ComparisonEngineError.driftAcknowledgementRequired
        }
        record.revision += 1
        let receipt = ComparisonReceipt(commandID: commandID, payloadHash: payload, acceptedRevision: record.revision,
            comparisonID: comparisonID, kind: .decide, accepted: accepted, reason: accepted ? nil : "invalidDecision")
        record.receipts.append(receipt)
        if accepted {
            let observedAt = Date()
            record.drift = drift; record.driftObservedAt = observedAt
            record.decisions.append(.init(id: decision.id, revision: record.revision, choice: decision.choice, targets: targets,
                reason: decision.reason, drift: drift, driftObservedAt: observedAt,
                historicalSnapshotAcknowledged: decision.historicalSnapshotAcknowledged, createdAt: observedAt, supersedes: decision.supersedes))
        }
        do { try store.commit(record: record, expectedRevision: expectedRevision); records[comparisonID] = record }
        catch { await storageFailed(); throw error }
        return receipt
    }

    /// Read-only observation; it never reconstructs a handle or runs a provider.
    @discardableResult public func recover() throws -> [ComparisonProjection] {
        guard work == 0, owned.isEmpty else { throw ComparisonEngineError.busy }
        var result: [ComparisonProjection] = []
        for id in try store.comparisonIDs() {
            let control: ComparisonStoredControl
            do { control = try store.load(id) }
            catch {
                let metadata = try store.metadata(id)
                let record = recovered(metadata); records[id] = record
                result.append(.derive(record: record, storageBlocked: true))
                continue
            }
            var record = recovered(control)
            let changed = [control.record.codex, control.record.claude].contains { $0.execution.isActive || $0.execution == .unknown }
            if changed && !store.readOnly && !store.storageBlocked {
                let revision = record.revision; record.revision += 1
                try store.commit(record: record, expectedRevision: revision)
            }
            records[id] = record
            result.append(.derive(record: record, storageBlocked: store.storageBlocked))
        }
        return result
    }
    private func recovered(_ control: ComparisonStoredControl) -> ComparisonRecord {
        var record = control.record
        for slot in ComparisonSlot.allCases where record[slot].execution.isActive || record[slot].execution == .unknown {
            let provablyNotPrepared = record[slot].execution == .queued && record[slot].dispatchPhase == .notDispatched
            let previouslyResolved = record[slot].execution == .unknown && record[slot].processResolved
            record[slot].execution = .unknown
            record[slot].processResolved = control.process(slot).map { observe($0) == .absent }
                ?? (provablyNotPrepared || previouslyResolved)
        }
        return record
    }
    public func retryStorageOnly() throws {
        guard work == 0, owned.isEmpty else { throw ComparisonEngineError.busy }
        try store.retryStorageOnly()
        // Any interrupted dispatch intent is observed as UNKNOWN, never resumed.
        _ = try recover()
    }
    public func prepareToQuit() async -> Bool {
        closing = true
        await stopSlots(owned.map { ($0.value.comparisonID, $0.key) })
        // An awaited prepare/write/append still belongs to this owner. A later retry may confirm drain.
        return work == 0 && pendingDecisions == 0 && owned.isEmpty && (store.readOnly || !store.storageBlocked)
    }

    private func digest(_ fields: [String]) -> String { ComparisonDigest.hash(ComparisonDigest.framed(fields.map { Data($0.utf8) })) }
    private func update(_ id: UUID, _ change: (inout ComparisonRecord) throws -> Void) throws {
        var record = try store.load(id).record
        let revision = record.revision
        try change(&record); record.revision += 1
        try store.commit(record: record, expectedRevision: revision); records[id] = record
    }
    private func canProceed(_ id: UUID, slot: ComparisonSlot) throws -> Bool {
        let r = try store.load(id).record
        return !closing && !store.storageBlocked && r[slot].execution.isActive && !r[slot].cancelRequested && r[slot].failure == nil
    }
    private func launch(_ id: UUID) async {
        defer { work -= 1; phaseDeadline = nil }
        do {
            let record = try store.load(id).record
            // Both static gates precede any process. No fallback to an existing review adapter.
            try codex.validate(spec: record.codex.spec); try claude.validate(spec: record.claude.spec)
            for slot in ComparisonSlot.allCases {
                guard try canProceed(id, slot: slot) else { continue }
                try update(id) { $0[slot].execution = .preparing }
                phaseDeadline = now() + .seconds(15)
                preparing.insert(slot)
                let child: any ComparisonPreparedCandidate
                do { child = try await execution(slot).prepare(spec: record[slot].spec); preparing.remove(slot) }
                catch { preparing.remove(slot); throw error }
                let live = Live(comparisonID: id, attemptID: record[slot].id, generation: record[slot].generation, child: child)
                owned[slot] = live
                guard try canProceed(id, slot: slot) else { await stopSlot(id, slot: slot); continue }
                var current = try store.load(id).record
                let revision = current.revision
                current[slot].dispatchPhase = .launchIntent; current.revision += 1
                try store.commitLaunchIntent(record: current, expectedRevision: revision, slot: slot, process: child.identity)
                records[id] = current
            }
            for slot in ComparisonSlot.allCases {
                guard let live = owned[slot], try canProceed(id, slot: slot) else { continue }
                try live.child.start()
                try update(id) { $0[slot].dispatchPhase = .cliStarted }
            }
            for slot in ComparisonSlot.allCases {
                guard let live = owned[slot], try canProceed(id, slot: slot) else { continue }
                phaseDeadline = now() + .seconds(15)
                let attestation = try await live.child.attestBeforePrompt(spec: record[slot].spec)
                guard try canProceed(id, slot: slot) else { await stopSlot(id, slot: slot); continue }
                guard !attestation.identity.isEmpty else { throw ComparisonExecutionError(.unsupportedCapability) }
                guard record[slot].spec.model.matches(reported: attestation.effectiveModel),
                      record[slot].spec.effort.matches(reported: attestation.effectiveEffort) else {
                    throw ComparisonExecutionError(.selectionMismatch)
                }
                try update(id) {
                    $0[slot].capabilityAttested = true; $0[slot].attestationIdentity = attestation.identity
                }
            }
            phaseDeadline = nil
            // Gate every remaining candidate before sending either prompt.
            let ready = try store.load(id).record
            for slot in ComparisonSlot.allCases where ready[slot].execution.isActive && !ready[slot].cancelRequested {
                guard ready[slot].capabilityAttested else { throw ComparisonExecutionError(.unsupportedCapability) }
            }
            let prompt = try store.preparedInput(id).prompt
            for slot in ComparisonSlot.allCases {
                guard let live = owned[slot], try canProceed(id, slot: slot) else { continue }
                try update(id) { $0[slot].dispatchPhase = .promptIntent; $0[slot].execution = .running }
                do { try await live.child.sendPrompt(prompt) }
                catch {
                    // Partial transport writes may have reached the provider. Never resend or erase that uncertainty.
                    try update(id) { $0[slot].execution = .unknown; $0[slot].failure = (error as? ComparisonExecutionError)?.reason ?? .providerUnknown }
                    await stopSlot(id, slot: slot)
                    continue
                }
                guard try canProceed(id, slot: slot) else { await stopSlot(id, slot: slot); continue }
                try update(id) { $0[slot].dispatchPhase = .promptWritten }
                work += 1
                Task { await self.collect(live, slot: slot) }
            }
        } catch {
            if store.storageBlocked { await storageFailed() }
            else { await failAll(id, reason: (error as? ComparisonExecutionError)?.reason ?? .providerUnknown) }
        }
    }
    private func collect(_ live: Live, slot: ComparisonSlot) async {
        defer { work -= 1 }
        do {
            let completion = try await live.child.collect { bytes in try await self.append(live, slot: slot, bytes: bytes) }
            try await completed(live, slot: slot, completion: completion)
        } catch {
            if store.storageBlocked { await storageFailed() }
            else if isCurrent(live, slot: slot) {
                do {
                    let attempt = try store.load(live.comparisonID).record[slot]
                    if attempt.execution.isActive && !attempt.cancelRequested && !closing {
                        try update(live.comparisonID) {
                            $0[slot].failure = $0[slot].failure ?? (error as? ComparisonExecutionError)?.reason ?? .providerUnknown
                        }
                    }
                }
                catch { await storageFailed(); return }
                await stopSlot(live.comparisonID, slot: slot)
            }
        }
    }
    private func isCurrent(_ live: Live, slot: ComparisonSlot) -> Bool {
        owned[slot]?.comparisonID == live.comparisonID && owned[slot]?.generation == live.generation
    }
    private func append(_ live: Live, slot: ComparisonSlot, bytes: Data) throws {
        guard isCurrent(live, slot: slot) else { return }
        let control = try store.load(live.comparisonID)
        guard control.record[slot].execution.isActive else { return }
        guard !bytes.isEmpty, bytes.count <= 32 * 1_024, control[slot].byteCount <= 1_024 * 1_024 - bytes.count else {
            throw ComparisonExecutionError(.outputLimit)
        }
        let stored = try store.appendOutput(comparisonID: live.comparisonID, slot: slot, attemptID: live.attemptID,
            generation: live.generation, sequence: control[slot].sequence + 1, bytes: bytes)
        records[live.comparisonID] = stored.record
    }
    private func completed(_ live: Live, slot: ComparisonSlot, completion: ComparisonCompletion) async throws {
        guard isCurrent(live, slot: slot) else { return }
        let id = live.comparisonID
        guard try store.load(id).record[slot].execution.isActive else { return }
        if let response = completion.response {
            guard response.count <= 1_024 * 1_024 else { throw ComparisonExecutionError(.outputLimit) }
            let result = try store.finalizeArtifact(comparisonID: id, slot: slot, attemptID: live.attemptID,
                generation: live.generation, response: response)
            records[id] = result.record
        }
        let input = try store.preparedInput(id).input
        let parsed = completion.protocolComplete ? completion.response.flatMap { try? ComparisonResponseParser.parse($0, input: input) } : nil
        let evidence = try store.finalizeEvidence(comparisonID: id, slot: slot, attemptID: live.attemptID,
            generation: live.generation, evidence: completion.evidence ?? .init(), deriveClaims: parsed != nil)
        records[id] = evidence.record
        try update(id) { record in
            record[slot].toolObservation = completion.toolObservation
            record[slot].effectiveModel = completion.effectiveModel
            record[slot].effectiveEffort = completion.effectiveEffort
            // Remain active until stop() confirms group absence and closes the transport.
            record[slot].execution = .stopping
            record[slot].coverage = completion.response == nil ? (record[slot].responseHash == nil ? .missing : .partial) : .complete
            if completion.protocolComplete, let response = completion.response {
                do {
                    let parsed = try ComparisonResponseParser.parse(response, input: input)
                    record[slot].format = .valid; record[slot].outcome = parsed.outcome; record[slot].claimIDs = parsed.claims.map(\.id)
                } catch { record[slot].format = .invalid }
            } else { record[slot].format = .responseUnconfirmed; record[slot].coverage = .partial }
        }
        stopping.insert(slot)
        if !completion.processExited { await live.child.interrupt() }
        let confirmed = await live.child.stop()
        guard isCurrent(live, slot: slot) else { return }
        let drift = await observeDrift(input)
        guard isCurrent(live, slot: slot) else { return }
        stopping.remove(slot)
        if confirmed { owned[slot] = nil }
        try update(id) { record in
            record.drift = drift; record.driftObservedAt = Date()
            var reason = record[slot].failure ?? completion.failure
            if reason == nil && completion.toolObservation != .none { reason = .toolForbidden }
            if reason == nil && completion.exitCode != 0 { reason = .nonzeroExit }
            if reason == nil && !record[slot].selectionVerified { reason = .selectionMismatch }
            record[slot].failure = reason; record[slot].processResolved = confirmed
            if !completion.processExited || !confirmed { record[slot].execution = .unknown }
            else if record[slot].cancelRequested || closing { record[slot].execution = .cancelled }
            else { record[slot].execution = reason == nil ? .exited : .failed }
        }
    }
    private func stopSlot(_ id: UUID, slot: ComparisonSlot) async {
        guard !stopping.contains(slot) else { return }
        guard let live = owned[slot] else {
            // An in-flight prepare must return to its owner before it can be confirmed absent.
            if !preparing.contains(slot) {
                do { try update(id) { if $0[slot].execution.isActive { $0[slot].execution = .cancelled; $0[slot].processResolved = true } } }
                catch { /* The sticky store health remains visible and Quit stays blocked. */ }
            }
            return
        }
        stopping.insert(slot)
        await live.child.interrupt()
        let confirmed = await live.child.stop()
        stopping.remove(slot)
        guard isCurrent(live, slot: slot) else { return }
        if confirmed { owned[slot] = nil }
        do {
            try update(id) { r in
                if r[slot].execution.isActive || r[slot].execution == .unknown {
                    let unknown = r[slot].execution == .unknown
                    r[slot].processResolved = confirmed
                    r[slot].execution = !confirmed || unknown ? .unknown : (r[slot].cancelRequested || closing ? .cancelled : .failed)
                    if r[slot].coverage != .complete { r[slot].coverage = .partial }
                }
            }
        } catch { /* Never undo cleanup because control storage failed. */ }
    }
    private func stopSlots(_ slots: [(UUID, ComparisonSlot)]) async {
        await withTaskGroup(of: Void.self) { group in
            for (id, slot) in slots { group.addTask { await self.stopSlot(id, slot: slot) } }
        }
    }
    private func failAll(_ id: UUID, reason: ComparisonFailureReason) async {
        do { try update(id) { r in
            for slot in ComparisonSlot.allCases where r[slot].execution.isActive {
                r[slot].failure = reason
                if owned[slot] == nil && !preparing.contains(slot) { r[slot].execution = .failed; r[slot].processResolved = true }
                else { r[slot].execution = .stopping }
            }
        } } catch { await storageFailed(); return }
        await stopSlots(ComparisonSlot.allCases.filter { owned[$0] != nil }.map { (id, $0) })
    }
    private func storageFailed() async {
        // Disk errors never authorize another GO, prompt, append retry, or automatic dispatch.
        await stopSlots(owned.map { ($0.value.comparisonID, $0.key) })
    }
    private func startMonitor() {
        guard monitor == nil else { return }
        monitor = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(10))
                guard let self, await self.tick() else { break }
            }
        }
    }
    private func tick() async -> Bool {
        guard work > 0 else { monitor = nil; return false }
        for (id, deadline) in wallDeadlines {
            if let record = records[id], !record.codex.execution.isActive && !record.claude.execution.isActive {
                wallDeadlines[id] = nil
                continue
            }
            if now() >= deadline || (phaseDeadline.map { now() >= $0 } ?? false) {
                wallDeadlines[id] = nil; phaseDeadline = nil
                await failAll(id, reason: .timeout)
            }
        }
        return true
    }
}
