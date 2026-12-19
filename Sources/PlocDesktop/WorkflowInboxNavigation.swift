import Foundation
import PlocCore
import PlocRuntime

struct WorkflowInboxFilter: Equatable {
    var projectID: UUID?
    var history = false
    var query = ""

    func includes(_ request: WorkflowProviderRequest, goal: String, awaitingReceipt: Bool) -> Bool {
        (projectID == nil || projectID == request.dispatch.projectID) &&
        (history || awaitingReceipt || ![.expired, .resolved].contains(request.projection.state)) &&
        (query.isEmpty || request.approval.detail.localizedCaseInsensitiveContains(query) ||
         goal.localizedCaseInsensitiveContains(query))
    }
}

/// Only identities and revisions travel with a return link. Inputs stay in the request view.
struct WorkflowInboxRequestVersion: Hashable {
    let id: UUID
    let workflowID: UUID
    let runtimeRevision: UInt64
    let binding: String
    let target: String
    let canAnswer: Bool
    let state: String

    init(_ request: WorkflowProviderRequest) {
        id = request.id
        workflowID = request.dispatch.workflowID
        runtimeRevision = request.runtimeRevision
        binding = request.bindingDigest
        target = request.projection.targetDigest
        canAnswer = request.canAnswer
        state = request.projection.state.rawValue
    }
}

enum WorkflowNavigationAnchor: Hashable {
    case sidebar, inboxSearch, inboxHeading, detailHeading, detailInbox, returnLink
    case request(UUID), source(UUID), receipt(UUID), detailRequest(UUID), plan(UUID), recovery(UUID)
}

struct WorkflowNavigationFocus: Equatable {
    let token = UUID()
    let anchor: WorkflowNavigationAnchor
}

enum WorkflowReturnLocation: Equatable {
    case inbox(WorkflowInboxFilter, WorkflowNavigationAnchor, WorkflowInboxRequestVersion?, workflowRevision: UInt64)
    case detail(UUID, UInt64, WorkflowNavigationAnchor, inspected: Bool, request: WorkflowInboxRequestVersion?)
}

extension WorkflowAppModel {
    var visibleInboxRequests: [WorkflowProviderRequest] {
        providerRequests.filter { request in
            inboxFilter.includes(request, goal: workflowGoal(request.dispatch.workflowID),
                                 awaitingReceipt: pendingProviderAnswers[request.id] != nil)
        }.sorted(by: WorkflowInboxOrder.precedes)
    }

    func workflowGoal(_ id: UUID) -> String {
        workflows.first { $0.id == id }?.goal ?? "작업 \(id.uuidString.prefix(8))"
    }

    func readyForRecovery(_ record: WorkflowRecord) -> Bool {
        record.attempts.contains { attempt in
            record.execution?.results.contains { $0.attemptID == attempt.id } != true &&
            snapshot?.commands.contains { $0.id == attempt.commandID && [.terminationObserved, .undecidable].contains($0.recovery) } == true
        }
    }

    var workflowBackLabel: String? {
        switch returnLocations.last {
        case let .detail(id, _, _, _, _): "원래 작업으로 돌아가기 · " + workflowGoal(id)
        case .inbox: "확인하던 요청 목록으로 돌아가기"
        case nil: nil
        }
    }

    func clearWorkflowNavigation() {
        navigationGeneration = UUID()
        returnLocations.removeAll()
        navigationFocus = nil
        navigationNotice = nil
    }

    func openInbox(from anchor: WorkflowNavigationAnchor = .sidebar, request: WorkflowProviderRequest? = nil) {
        if !showsInbox && !showsMetrics && !showsRetrospectives, let record = selected {
            returnLocations.append(.detail(record.id, record.revision, anchor, inspected: detail?.workflow.id == record.id,
                                           request: request.map(WorkflowInboxRequestVersion.init)))
        } else if !showsInbox {
            clearWorkflowNavigation()
        }
        navigationGeneration = UUID()
        showsInbox = true
        showsMetrics = false
        showsRetrospectives = false
        navigationNotice = nil
        if let request {
            let current = providerRequests.first { $0.id == request.id }
            let displayed = current ?? request
            if !inboxFilter.includes(displayed, goal: workflowGoal(displayed.dispatch.workflowID),
                                     awaitingReceipt: pendingProviderAnswers[request.id] != nil) {
                inboxFilter = .init(projectID: displayed.dispatch.projectID,
                                    history: [.resolved, .expired].contains(displayed.projection.state))
            }
            if pendingProviderAnswers[request.id] != nil {
                navigationFocus = .init(anchor: .receipt(request.id))
            } else if let current, matchesCurrent(WorkflowInboxRequestVersion(request), current) {
                navigationFocus = .init(anchor: .request(request.id))
            } else {
                navigationNotice = "요청이 변경되었습니다. 최신 목록을 확인하세요."
                navigationFocus = .init(anchor: .inboxSearch)
            }
        } else {
            navigationFocus = .init(anchor: .inboxSearch)
        }
    }

    private func matchesCurrent(_ version: WorkflowInboxRequestVersion, _ request: WorkflowProviderRequest) -> Bool {
        hasCurrentObservation(for: request.dispatch.workflowID) && WorkflowInboxRequestVersion(request) == version &&
        !(request.canAnswer && request.approval.expiresAt <= Date())
    }

    func restoreRequestSource(_ shown: WorkflowProviderRequest, entry: UUID) async {
        guard showsInbox, entry == navigationGeneration else { return }
        let filter = inboxFilter
        let waiting = WorkflowNavigationFocus(anchor: .inboxHeading)
        navigationFocus = waiting
        await refreshForNavigation()
        guard showsInbox, entry == navigationGeneration, navigationFocus == waiting,
              filter == inboxFilter, !Task.isCancelled else { return }
        if canRetryObservation, let current = visibleInboxRequests.first(where: { $0.id == shown.id }),
           matchesCurrent(WorkflowInboxRequestVersion(shown), current) {
            navigationNotice = nil
            navigationFocus = .init(anchor: .source(current.id))
        } else {
            navigationNotice = "원래 요청의 현재 상태를 다시 확인하세요."
        }
    }

    func focusAfterInboxAnswer(_ id: UUID, entry: UUID) {
        guard entry == navigationGeneration, showsInbox else { return }
        if let pending = pendingProviderAnswers[id] {
            let visible = inboxFilter.includes(pending.request, goal: workflowGoal(pending.request.dispatch.workflowID), awaitingReceipt: true)
            navigationFocus = .init(anchor: visible ? .receipt(id) : .inboxHeading)
        } else if providerAnswerReceipts[id] != nil, workflowBackLabel != nil {
            navigationFocus = .init(anchor: .returnLink)
        } else {
            navigationFocus = .init(anchor: visibleInboxRequests.contains { $0.id == id } ? .request(id) : .inboxHeading)
        }
    }

    func openWorkflowFromInbox(_ id: UUID, at anchor: WorkflowNavigationAnchor, request: WorkflowProviderRequest? = nil) {
        guard showsInbox, let record = workflows.first(where: { $0.id == id }) else { return }
        let trail = returnLocations + [.inbox(inboxFilter, anchor, request.map(WorkflowInboxRequestVersion.init), workflowRevision: record.revision)]
        select(id)
        returnLocations = trail
        navigationFocus = .init(anchor: .detailHeading)
    }

    func returnFromWorkflowLink() async {
        guard canReturnFromWorkflow, let destination = returnLocations.last else { return }
        isReturningFromWorkflow = true
        defer { isReturningFromWorkflow = false }
        let entry = navigationGeneration
        await refreshForNavigation()
        guard !Task.isCancelled, canRetryObservation, !isBusy, !isInspecting, !isLoadingChanges,
              navigationGeneration == entry, returnLocations.last == destination else { return }
        navigationGeneration = UUID()
        let trail = Array(returnLocations.dropLast())
        navigationNotice = nil
        switch destination {
        case let .detail(id, revision, anchor, inspected, version):
            guard let record = workflows.first(where: { $0.id == id }) else {
                returnLocations = []
                openInbox()
                navigationNotice = "원래 작업을 찾을 수 없습니다. 현재 요청 목록을 확인하세요."
                return
            }
            select(id)
            returnLocations = trail
            let restored = navigationGeneration
            if inspected { await inspect() }
            guard restored == navigationGeneration, selectedID == id, !showsInbox, !showsMetrics, !showsRetrospectives else { return }
            let validRequest = version.map { original in
                providerRequests.contains { matchesCurrent(original, $0) }
            } ?? true
            let valid = record.revision == revision && validRequest && hasCurrentObservation(for: id)
                && (!inspected || (detailIsCurrent && detail?.issues.isEmpty == true))
            if !valid {
                navigationNotice = "작업 상태를 다시 확인하세요. 현재 관측 상태를 표시합니다."
            }
            let available: Bool
            if case let .detailRequest(requestID) = anchor { available = detail?.requests.contains { $0.id == requestID } == true }
            else { available = true }
            navigationFocus = .init(anchor: valid && available ? anchor : .detailHeading)
        case let .inbox(filter, anchor, version, revision):
            showsInbox = true
            showsMetrics = false
            showsRetrospectives = false
            inboxFilter = filter
            returnLocations = trail
            var present = true
            switch anchor {
            case let .request(id):
                if let version, let request = visibleInboxRequests.first(where: { $0.id == id }) {
                    present = matchesCurrent(version, request)
                } else { present = false }
            case let .plan(id):
                present = hasCurrentObservation(for: id) && workflows.contains { $0.id == id && $0.revision == revision && $0.state == .awaitingPlanApproval }
            case let .recovery(id):
                present = hasCurrentObservation(for: id) && workflows.contains { $0.id == id && $0.revision == revision && readyForRecovery($0) }
            default: break
            }
            if !present { navigationNotice = "이전에 보던 요청이 변경되었거나 현재 조건에서 사라졌습니다. 최신 목록을 확인하세요." }
            navigationFocus = .init(anchor: present ? anchor : .inboxSearch)
        }
    }
}
