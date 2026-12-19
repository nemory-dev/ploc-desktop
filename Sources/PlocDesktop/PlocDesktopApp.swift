import PlocCore
import SwiftUI

@main
struct PlocDesktopApp: App {
    @NSApplicationDelegateAdaptor(WorkspaceAppDelegate.self) private var appDelegate
    @StateObject private var workspace: AgentWorkspaceModel
    @StateObject private var parallel: ParallelWorkspaceModel
    @StateObject private var connected: ConnectedWorkspaceCoordinator
    @StateObject private var comparison: ComparisonWorkspaceModel
    @StateObject private var workflow: WorkflowAppModel
    private let comparisonReadOnly: Bool
    private let startsInWorkflow: Bool

    init() {
        let locks = URL(fileURLWithPath: RuntimePath.canonical(FileManager.default.temporaryDirectory.appendingPathComponent("PlocDesktopWorkspaceLocks")))
        let normal: AgentWorkspaceModel
        let parallelModel: ParallelWorkspaceModel
        startsInWorkflow = ProcessInfo.processInfo.arguments.contains("--workflow-synthetic-config")
        let restriction: String?
        do {
            let configuration = try RuntimeSyntheticLaunch.configuration(arguments: ProcessInfo.processInfo.arguments)
            restriction = configuration == nil && !startsInWorkflow ? nil : "숨김 합성 실행 중에는 일반 연결 작업 공간을 열지 않습니다. 합성 옵션 없이 앱을 다시 시작하세요."
            normal = AgentWorkspaceModel(lockDirectory: locks, runtimeConfiguration: configuration)
            parallelModel = ParallelWorkspaceModel(lockDirectory: locks, runtimeConfiguration: configuration)
        } catch {
            let message = "합성 엔진 옵션을 확인하지 못했습니다. 개인 저장소로 전환하지 않았습니다. " + error.localizedDescription
            restriction = message
            normal = AgentWorkspaceModel(lockDirectory: locks, runtimeLaunchError: message)
            parallelModel = ParallelWorkspaceModel(lockDirectory: locks, executionDisabledReason: message)
        }
        let coordinator = ConnectedWorkspaceCoordinator(lockDirectory: locks, launchRestriction: restriction)
        let readOnly = ProcessInfo.processInfo.arguments.contains("--comparison-read-only")
        comparisonReadOnly = readOnly
        let comparisonModel = ComparisonWorkspaceModel(lockDirectory: locks, readOnly: readOnly)
        let workflowModel: WorkflowAppModel
        do {
            workflowModel = try WorkflowAppModel(configuration: RuntimeSyntheticLaunch.workflowConfiguration(arguments: ProcessInfo.processInfo.arguments))
        } catch {
            workflowModel = WorkflowAppModel(launchError: "Workflow 합성 옵션을 확인하지 못했습니다. 개인 저장소로 전환하지 않습니다. \(error)")
        }
        _workspace = StateObject(wrappedValue: normal)
        _parallel = StateObject(wrappedValue: parallelModel)
        _connected = StateObject(wrappedValue: coordinator)
        _comparison = StateObject(wrappedValue: comparisonModel)
        _workflow = StateObject(wrappedValue: workflowModel)
        appDelegate.model = normal; appDelegate.parallel = parallelModel; appDelegate.connected = coordinator; appDelegate.comparison = comparisonModel
        appDelegate.workflow = workflowModel
    }

    var body: some Scene {
        Window("Ploc · 작업과 검토", id: "review") {
            AppShellView(model: workspace, parallel: parallel, connected: connected, comparison: comparison, workflow: workflow,
                startsInComparison: comparisonReadOnly, startsInWorkflow: startsInWorkflow)
                .environment(\.comparisonTextScale, comparisonReadOnly && ProcessInfo.processInfo.arguments.contains("--comparison-ui-large-text") ? 2 : 1)
                .task {
                    if startsInWorkflow { return }
                    await comparison.restoreIfPresent()
                    guard !comparisonReadOnly else { return }
                    await connected.restoreIfPresent()
                    await workspace.load()
                    await parallel.load()
                }
        }.defaultSize(width: 1320, height: 860)
            .commands { WorkspaceWindowCommands() }
    }
}

struct AppShellView: View {
    @ObservedObject var model: AgentWorkspaceModel
    @ObservedObject var parallel: ParallelWorkspaceModel
    @ObservedObject var connected: ConnectedWorkspaceCoordinator
    @ObservedObject var comparison: ComparisonWorkspaceModel
    @ObservedObject var workflow: WorkflowAppModel
    @State private var showsConnection = false
    @State private var destination: AppDestination
    @State private var visibility: NavigationSplitViewVisibility = .all
    @State private var sidebarWidth: CGFloat = 260

    init(model: AgentWorkspaceModel, parallel: ParallelWorkspaceModel, connected: ConnectedWorkspaceCoordinator,
         comparison: ComparisonWorkspaceModel, workflow: WorkflowAppModel, startsInComparison: Bool, startsInWorkflow: Bool) {
        self.model = model; self.parallel = parallel; self.connected = connected; self.comparison = comparison; self.workflow = workflow
        _destination = State(initialValue: startsInWorkflow ? .workflow : startsInComparison ? .comparison : .tasks)
    }

    var body: some View {
        let navigation = ShellNavigation(destination: $destination, visibility: $visibility, sidebarWidth: $sidebarWidth,
                                         hasConnectedWorkspace: connected.ownsEngine, showConnection: { showsConnection = true })
        let minimum = destination.minimumSize
        content(navigation)
            .frame(minWidth: minimum?.width, minHeight: minimum?.height)
            .toolbar {
                // The system toggle disappears when a destination replaces its split view.
                ToolbarItem(placement: .navigation) {
                    Button(visibility == .detailOnly ? "Show Sidebar" : "Hide Sidebar", systemImage: "sidebar.left") {
                        withAnimation { visibility = visibility == .detailOnly ? .all : .detailOnly }
                    }
                    .labelStyle(.iconOnly)
                }
                if model.hasActiveRun || parallel.hasActiveRun || comparison.hasActiveRun {
                    ToolbarItem(placement: .status) {
                        Text("● 실행 중")
                            .help("실행 연결 중 · 창을 닫아도 유지 · 종료 전에 중단·저장을 확인합니다")
                    }
                }
            }
            .sheet(isPresented: $showsConnection) {
                MobileConnectionView(model: connected) { destination = .connected }
            }
    }

    @ViewBuilder private func content(_ navigation: ShellNavigation) -> some View {
        switch destination {
        case .tasks:
            TaskWorkspaceView(model: model, navigation: navigation)
        case .records:
            ReviewView(navigation: navigation)
        case .connected:
            if let projection = connected.model, connected.ownsEngine {
                TaskWorkspaceView(model: projection, navigation: navigation)
            } else {
                ShellSplitView(navigation: navigation) {} sidebar: {} detail: {
                    ContentUnavailableView("연결 공간을 먼저 등록하세요", systemImage: AppDestination.connected.symbol)
                }
            }
        case .workflow, .parallel, .comparison:
            ShellSplitView(navigation: navigation) {} sidebar: {} detail: {
                Group {
                    switch destination {
                    case .workflow: WorkflowRootView(model: workflow, returnToTasks: { destination = .tasks })
                    case .parallel: ParallelWorkspaceView(model: parallel)
                    default: ComparisonWorkspaceView(model: comparison)
                    }
                }
                .navigationTitle(destination.rawValue)
            }
        }
    }
}

@MainActor
final class WorkspaceAppDelegate: NSObject, NSApplicationDelegate {
    var connected: ConnectedWorkspaceCoordinator?
    weak var model: AgentWorkspaceModel?
    weak var parallel: ParallelWorkspaceModel?
    var comparison: ComparisonWorkspaceModel?
    var workflow: WorkflowAppModel?
    private var quitting = false
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        if connected?.ownsEngine == true || connected?.isBusy == true || model?.usesRuntime == true || comparison?.ownsEngine == true || comparison?.hasDraft == true || workflow?.ownsEngine == true { return false }
        return true
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if quitting { return .terminateLater }
        let model = model
        let parallel = parallel
        let connected = connected
        let comparison = comparison
        let workflow = workflow
        let workflowWasOpen = workflow?.ownsEngine == true
        guard model != nil || parallel != nil || connected != nil || comparison != nil || workflow != nil else { return .terminateNow }
        if comparison?.hasActiveRun == true || comparison?.hasDraft == true {
            let alert = NSAlert()
            alert.messageText = "비교 중단·저장 확인 후 종료하시겠습니까?"
            alert.informativeText = "두 후보의 중단과 저장을 모두 확인합니다. 저장하지 않은 입력·판단 초안은 종료하면 사라집니다."
            alert.addButton(withTitle: "중단·저장 확인 후 종료"); alert.addButton(withTitle: "계속 보기")
            if alert.runModal() != .alertFirstButtonReturn { return .terminateCancel }
        }
        quitting = true
        Task {
            let safe = await WorkspaceQuitCoordinator.drain([
                { await connected?.prepareToQuit() ?? true },
                { await model?.prepareToQuit() ?? true },
                { await parallel?.prepareToQuit() ?? true },
                { await comparison?.prepareToQuit() ?? true },
                { await workflow?.prepareToQuit() ?? true }
            ])
            if !safe {
                if workflowWasOpen { await workflow?.resumeAfterCancelledQuit() }
                let alert = NSAlert()
                alert.messageText = "CLI 종료 또는 기록 저장을 확인하지 못했습니다."
                alert.informativeText = "앱에서 중단·저장을 다시 확인하세요. 비교 판단 반영이나 프로세스 종료가 미확인이면 종료하지 않습니다. 이미 발생한 파일 변경은 유지됩니다."
                alert.runModal()
            }
            quitting = false
            sender.reply(toApplicationShouldTerminate: safe)
        }
        return .terminateLater
    }
}

private struct WorkspaceWindowCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    var body: some Commands {
        CommandGroup(after: .windowArrangement) {
            Button("작업 창 열기") { openWindow(id: "review") }.keyboardShortcut("1", modifiers: .command)
        }
    }
}
