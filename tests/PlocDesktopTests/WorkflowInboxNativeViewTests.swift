import SwiftUI
import Testing
@testable import PlocDesktop

@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["PLOC_WORKFLOW_NATIVE_UI_TEST"] == "1"))
@MainActor struct WorkflowInboxNativeViewTests {
    @Test(arguments: [false, true])
    func requestSourceRendersAndCanCloseAfterReturningToItsRow(immediateReceipt: Bool) async throws {
        let engine = InboxUIEngine(secret: !immediateReceipt, acceptsOption: immediateReceipt)
        let model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open()
        let original = try #require(model.workflows.first)
        let request = try #require(model.providerRequests.first)
        try #require(original.id != request.dispatch.workflowID)
        model.select(original.id)

        try await withWindow(model) { window in
            try await press(immediateReceipt ? "확인할 일에서 요청 보기" : "확인할 일", in: window)
            try await press("작업 진행 보기", in: window)
            try await press("확인하던 요청 목록으로 돌아가기", in: window)
            try await startInSearch(model, window)
            try await press("요청 원문 열기", in: window)
            for useEscape in [false, true] {
                let sheet = try await waitFor("원문 시트") { window.attachedSheet }
                _ = try await element("요청 해시 대조 완료", in: sheet)
                _ = try await element(request.approval.detail, in: sheet)
                let previous = model.navigationFocus
                if useEscape { try sendKey("\u{1b}", code: 53, in: sheet) }
                else { try await press("닫기", in: sheet) }
                _ = try await waitFor("원문 닫기") { window.attachedSheet == nil && previous != model.navigationFocus ? true : nil }
                try await checkFocus(.source(request.id), model, window)
                #expect(model.providerRequests.map(WorkflowInboxRequestVersion.init) == [WorkflowInboxRequestVersion(request)])
                #expect(model.hasCurrentObservation(for: request.dispatch.workflowID))
                if !useEscape { try sendKey(" ", code: 49, in: window) }
            }
            #expect(await engine.sourceReads == 2)
            #expect(await engine.answers == 0)
            try await startInSearch(model, window)
            if immediateReceipt {
                try await press("합성 선택지", in: window)
                try await press("답변 보내기", in: window)
            } else {
                try await press("거절", in: window)
                await engine.waitForAnswer()
                await engine.releaseAnswer()
                try await checkFocus(.receipt(request.id), model, window)
                try sendKey(" ", code: 49, in: window)
            }
            try await checkFocus(.returnLink, model, window)
            #expect(model.pendingProviderAnswers.isEmpty && model.providerAnswerReceipts[request.id]?.delivery == .written)
            #expect(await engine.queries == (immediateReceipt ? 0 : 1))
            let gate = AsyncStream<Void>.makeStream()
            defer { gate.continuation.finish() }
            await engine.beforeNextSnapshot {
                for await _ in gate.stream { break }
            }
            let refresh = Task { await model.refresh() }
            _ = try await waitFor("관측 시작") { model.canRetryObservation ? nil : true }
            try await waitForBackButton(enabled: true, in: window)
            try sendKey(" ", code: 49, in: window)
            if !immediateReceipt { try sendKey(" ", code: 49, in: window) }
            try await waitForBackButton(enabled: false, in: window)
            #expect(model.showsInbox && model.isReturningFromWorkflow)
            gate.continuation.finish()
            await refresh.value
            _ = try await element("확인할 일에서 요청 보기", in: window)
            try await checkFocus(immediateReceipt ? .detailInbox : .sidebar, model, window)
            #expect(model.selectedID == original.id && !model.showsInbox)
            try sendKey(" ", code: 49, in: window)
            _ = try await element("요청 원문 열기", in: window)
            #expect(model.showsInbox && model.inboxFilter.query == "합성")
            #expect(await engine.answers == 1)
        }
        #expect(await model.prepareToQuit())
    }

    @Test func answerFromInboxWithoutReturnLinkKeepsTheRequestAction() async throws {
        let engine = InboxUIEngine(acceptsOption: true)
        let model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open()
        let request = try #require(model.providerRequests.first)
        try await withWindow(model) { window in
            try await startInSearch(model, window)
            try await press("합성 선택지", in: window)
            try await press("답변 보내기", in: window)
            try await checkFocus(.request(request.id), model, window)
            try sendKey(" ", code: 49, in: window)
            _ = try await element("확인하던 요청 목록으로 돌아가기", in: window)
            #expect(model.selectedID == request.dispatch.workflowID && !model.showsInbox)
            #expect(await engine.answers == 1)
        }
        #expect(await model.prepareToQuit())
    }

    @Test(arguments: InboxChange.allCases)
    func staleSourceDoesNotSendKeysToSearch(change: InboxChange) async throws {
        let engine = InboxUIEngine()
        let model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open()
        try await withWindow(model) { window in
            try await startInSearch(model, window)
            try await press("요청 원문 열기", in: window)
            let sheet = try await waitFor("원문 시트") { window.attachedSheet }
            _ = try await element("요청 해시 대조 완료", in: sheet)
            await engine.changeRequest(change)
            try sendKey("\u{1b}", code: 53, in: sheet)
            _ = try await element("원래 요청의 현재 상태", in: window)
            try await checkFocus(.inboxHeading, model, window)
            try sendKey(" ", code: 49, in: window)
            #expect(window.attachedSheet == nil && model.inboxFilter.query == "합성")
            #expect(await engine.answers == 0)
        }
        #expect(await model.prepareToQuit())
    }

    @Test(arguments: [false, true])
    func dismissDuringObservationHonorsLaterSelection(switchTask: Bool) async throws {
        let engine = InboxUIEngine()
        let model = WorkflowAppModel(engine: engine, interval: .seconds(60))
        await model.open()
        let other = try #require(model.workflows.first)
        let request = try #require(model.providerRequests.first)
        try await withWindow(model) { window in
            try await startInSearch(model, window)
            try await press("요청 원문 열기", in: window)
            let sheet = try await waitFor("원문 시트") { window.attachedSheet }
            _ = try await element("요청 해시 대조 완료", in: sheet)
            let gate = AsyncStream<Void>.makeStream()
            defer { gate.continuation.finish() }
            await engine.beforeNextSnapshot {
                for await _ in gate.stream { break }
            }
            let refresh = Task { await model.refresh() }
            _ = try await waitFor("관측 시작") { model.canRetryObservation ? nil : true }
            try await press("닫기", in: sheet)
            try await checkFocus(.inboxHeading, model, window)
            if switchTask { model.select(other.id) }
            gate.continuation.finish()
            await refresh.value
            if switchTask {
                _ = try await element("확인할 일에서 요청 보기", in: window)
                #expect(model.selectedID == other.id && model.navigationFocus == nil && model.navigationNotice == nil)
                #expect(!(window.firstResponder is NSTextView))
            } else {
                try await checkFocus(.source(request.id), model, window)
                try sendKey(" ", code: 49, in: window)
                let reopened = try await waitFor("관측 완료 후 원문") { window.attachedSheet }
                try await press("닫기", in: reopened)
                _ = try await waitFor("원문 닫기") { window.attachedSheet == nil && model.canRetryObservation ? true : nil }
            }
            #expect(await engine.answers == 0)
        }
        #expect(await model.prepareToQuit())
    }

    private func waitForBackButton(enabled: Bool, in window: NSWindow) async throws {
        _ = try await waitFor("복귀 버튼 활성 상태 \(enabled)") {
            guard let content = window.contentView, let button = find("원래 작업으로 돌아가기", in: content) else { return nil as NSObject? }
            return (button as AnyObject).isAccessibilityEnabled?() == enabled ? button : nil
        }
    }

    private func startInSearch(_ model: WorkflowAppModel, _ window: NSWindow) async throws {
        _ = try await element("요청 원문 열기", in: window)
        model.inboxFilter.query = "합성"
        model.navigationFocus = .init(anchor: .inboxSearch)
        _ = try await waitFor("검색칸 편집") { window.firstResponder as? NSTextView }
    }

    private func checkFocus(_ target: WorkflowNavigationAnchor, _ model: WorkflowAppModel, _ window: NSWindow) async throws {
        // SwiftUI buttons share a hosting responder. Verify the rendered AX target too.
        let title: String = switch target {
        case .source: "요청 원문 열기"
        case .receipt: "원래 응답 접수 확인"
        case .returnLink: "원래 작업으로 돌아가기"
        case .detailInbox: "확인할 일에서 요청 보기"
        case .inboxHeading, .sidebar: "확인할 일"
        case .request: "작업 진행 보기"
        default: String(describing: target)
        }
        _ = try await waitFor("키보드 복귀 \(target)") {
            guard !model.isBusy, model.navigationFocus?.anchor == target, window.attachedSheet == nil,
                  let responder = window.firstResponder as? NSView, !(responder is NSTextView),
                  let content = window.contentView else { return nil as NSObject? }
            return find(title, in: content, focused: true)
        }
        try sendKey("x", code: 7, in: window)
        #expect(model.inboxFilter.query == "합성")
    }

    private func withWindow(_ model: WorkflowAppModel, run: (NSWindow) async throws -> Void) async throws {
        let app = NSApplication.shared
        let policy = app.activationPolicy()
        app.setActivationPolicy(.regular)
        defer { app.setActivationPolicy(policy) }
        let attributeName = "AXEnhancedUserInterface"
        let oldValue = app.perform(NSSelectorFromString("accessibilityAttributeValue:"), with: attributeName)?
            .takeUnretainedValue() as? NSNumber
        let setter = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        // Expose the SwiftUI tree in this test process, even when no screen reader is running.
        _ = app.perform(setter, with: NSNumber(value: true), with: attributeName)
        defer { _ = app.perform(setter, with: oldValue ?? NSNumber(value: false), with: attributeName) }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1320, height: 860),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: WorkflowRootView(model: model, returnToTasks: {}))
        app.activate()
        window.makeKeyAndOrderFront(nil)
        window.makeKey()
        defer { window.close() }

        try await run(window)
    }

    private func sendKey(_ key: String, code: UInt16, in window: NSWindow) throws {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let event = try #require(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
            window.sendEvent(event)
        }
    }

    private func press(_ label: String, in window: NSWindow) async throws {
        let button = try await element(label, in: window)
        try #require(button.responds(to: NSSelectorFromString("accessibilityPerformPress")))
        try #require((button as AnyObject).accessibilityPerformPress?() == true)
    }

    private func element(_ label: String, in window: NSWindow) async throws -> NSObject {
        try await waitFor(label) { window.contentView.flatMap { find(label, in: $0) } }
    }

    private func find(_ label: String, in node: NSObject, focused: Bool = false) -> NSObject? {
        // SwiftUI exposes its hosted controls through the AppKit accessibility selectors.
        for key in ["accessibilityTitle", "accessibilityLabel", "accessibilityValue"] {
            if let text = attribute(key, of: node) as? String, text.contains(label),
               !focused || (node as AnyObject).isAccessibilityFocused?() == true { return node }
        }
        let children = attribute("accessibilityChildren", of: node) as? [NSObject] ?? []
        for child in children {
            if let found = find(label, in: child, focused: focused) { return found }
        }
        return nil
    }

    private func attribute(_ key: String, of node: NSObject) -> AnyObject? {
        let selector = NSSelectorFromString(key)
        guard node.responds(to: selector) else { return nil }
        return node.perform(selector)?.takeUnretainedValue()
    }

    private func waitFor<T>(_ label: String, _ lookup: () -> T?) async throws -> T {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(5))
        while clock.now < deadline {
            if let match = lookup() { return match }
            try await Task.sleep(for: .milliseconds(50))
        }
        return try #require(lookup(), "찾을 수 없는 항목: \(label)")
    }
}
