import PlocCore
import SwiftUI

@main
struct PlocDesktopApp: App {
    @NSApplicationDelegateAdaptor(WorkspaceAppDelegate.self) private var appDelegate
    @StateObject private var workspace: AgentWorkspaceModel
    @StateObject private var parallel: ParallelWorkspaceModel
    @StateObject private var connected: ConnectedWorkspaceCoordinator
    @StateObject private var comparison: ComparisonWorkspaceModel
    private let comparisonReadOnly: Bool

    init() {
        let locks = URL(fileURLWithPath: RuntimePath.canonical(FileManager.default.temporaryDirectory.appendingPathComponent("PlocDesktopWorkspaceLocks")))
        let normal: AgentWorkspaceModel
        let parallelModel: ParallelWorkspaceModel
        let restriction: String?
        do {
            let configuration = try RuntimeSyntheticLaunch.configuration(arguments: ProcessInfo.processInfo.arguments)
            restriction = configuration == nil ? nil : "숨김 합성 실행 중에는 일반 연결 작업 공간을 열지 않습니다. 합성 옵션 없이 앱을 다시 시작하세요."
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
        _workspace = StateObject(wrappedValue: normal)
        _parallel = StateObject(wrappedValue: parallelModel)
        _connected = StateObject(wrappedValue: coordinator)
        _comparison = StateObject(wrappedValue: comparisonModel)
        appDelegate.model = normal; appDelegate.parallel = parallelModel; appDelegate.connected = coordinator; appDelegate.comparison = comparisonModel
    }

    var body: some Scene {
        Window("Ploc · 작업과 검토", id: "review") {
            WorkspaceRootView(model: workspace, parallel: parallel, connected: connected, comparison: comparison, startsInComparison: comparisonReadOnly)
                .environment(\.comparisonTextScale, comparisonReadOnly && ProcessInfo.processInfo.arguments.contains("--comparison-ui-large-text") ? 2 : 1)
                .task {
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

private struct WorkspaceRootView: View {
    @ObservedObject var model: AgentWorkspaceModel
    @ObservedObject var parallel: ParallelWorkspaceModel
    @ObservedObject var connected: ConnectedWorkspaceCoordinator
    @ObservedObject var comparison: ComparisonWorkspaceModel
    let startsInComparison: Bool
    @State private var showsConnection = false
    @State private var surface = WorkspaceSurface.tasks

    private enum WorkspaceSurface { case tasks, records, parallel, connected, comparison }
    var body: some View {
        GeometryReader { geometry in
        VStack(spacing: 0) {
            HStack {
                if geometry.size.width < 1240 { surfacePicker.pickerStyle(.menu).frame(width: 200) }
                else { surfacePicker.pickerStyle(.segmented).frame(width: connected.ownsEngine ? 720 : 620) }
                Spacer()
                Button("Android 연결") { showsConnection = true }
                if model.hasActiveRun || parallel.hasActiveRun || comparison.hasActiveRun { Text("실행 연결 중 · 창을 닫아도 유지 · 종료 전에 중단·저장을 확인합니다").font(.caption).foregroundStyle(.secondary) }
            }.padding(.horizontal, 16).padding(.vertical, 9)
            Divider()
            switch surface {
            case .tasks: TaskWorkspaceView(model: model)
            case .records: ReviewView()
            case .parallel: ParallelWorkspaceView(model: parallel)
            case .comparison: ComparisonWorkspaceView(model: comparison)
            case .connected:
                if let projection = connected.model { TaskWorkspaceView(model: projection) }
                else { ContentUnavailableView("연결 공간을 먼저 등록하세요", systemImage: "iphone.gen3.radiowaves.left.and.right") }
            }
        }
        .onAppear { if startsInComparison { surface = .comparison } }
        .sheet(isPresented: $showsConnection) {
            MobileConnectionView(model: connected) { surface = .connected }
        }
        }
    }
    private var surfacePicker: some View {
        Picker("작업 영역", selection: $surface) {
                    Text("작업 실행·검토").tag(WorkspaceSurface.tasks)
                    Text("저장된 기록 검색").tag(WorkspaceSurface.records)
                    Text("병렬 작업").tag(WorkspaceSurface.parallel)
                    Text("비교 검토").tag(WorkspaceSurface.comparison)
                    if connected.ownsEngine { Text("연결 작업").tag(WorkspaceSurface.connected) }
        }
    }
}

@MainActor
final class WorkspaceAppDelegate: NSObject, NSApplicationDelegate {
    var connected: ConnectedWorkspaceCoordinator?
    weak var model: AgentWorkspaceModel?
    weak var parallel: ParallelWorkspaceModel?
    var comparison: ComparisonWorkspaceModel?
    private var quitting = false
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        if connected?.ownsEngine == true || connected?.isBusy == true || model?.usesRuntime == true || comparison?.ownsEngine == true || comparison?.hasDraft == true { return false }
        return true
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if quitting { return .terminateLater }
        let model = model
        let parallel = parallel
        let connected = connected
        let comparison = comparison
        guard model != nil || parallel != nil || connected != nil || comparison != nil else { return .terminateNow }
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
                { await comparison?.prepareToQuit() ?? true }
            ])
            if !safe {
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
