import SwiftUI

enum AppDestination: String, CaseIterable {
    case tasks = "작업"
    case workflow = "Workflow"
    case records = "기록 검색"
    case parallel = "병렬 작업"
    case comparison = "비교 검토"
    case connected = "연결 작업"

    var symbol: String {
        switch self {
        case .tasks: "terminal"
        case .workflow: "point.3.connected.trianglepath.dotted"
        case .records: "magnifyingglass"
        case .parallel: "rectangle.split.3x1"
        case .comparison: "rectangle.2.swap"
        case .connected: "iphone.gen3.radiowaves.left.and.right"
        }
    }

    var minimumSize: CGSize? {
        switch self {
        case .tasks, .connected: CGSize(width: 1100, height: 440)
        case .records: CGSize(width: 1000, height: 680)
        case .parallel, .comparison: CGSize(width: 1100, height: 740)
        case .workflow: nil
        }
    }
}

struct ShellNavigation {
    static let sidebarWidths: ClosedRange<CGFloat> = 220...320

    @Binding var destination: AppDestination
    @Binding var visibility: NavigationSplitViewVisibility
    @Binding var sidebarWidth: CGFloat
    let hasConnectedWorkspace: Bool
    let showConnection: () -> Void
}

struct ShellSplitView<Primary: View, Sidebar: View, Detail: View>: View {
    let navigation: ShellNavigation
    @ViewBuilder let primaryAction: () -> Primary
    @ViewBuilder let sidebar: () -> Sidebar
    @ViewBuilder let detail: () -> Detail

    var body: some View {
        let widths = ShellNavigation.sidebarWidths
        NavigationSplitView(columnVisibility: navigation.$visibility) {
            VStack(spacing: 0) {
                // Keep the navigation rows aligned even without a primary action.
                Color.clear.frame(height: 40).overlay { primaryAction() }
                    .padding(.horizontal, 8)
                VStack(spacing: 2) {
                    ForEach(AppDestination.allCases.filter { $0 != .connected }, id: \.self) { item in
                        row(item)
                    }
                }.padding(.horizontal, 8).padding(.bottom, 6)
                Divider()
                sidebar()
                Spacer(minLength: 0)
                Divider()
                VStack(spacing: 2) {
                    WorkspaceSidebarAction(title: "Android 연결", symbol: "iphone", action: navigation.showConnection)
                    if navigation.hasConnectedWorkspace { row(.connected) }
                }.padding(8)
            }
            .background {
                GeometryReader { geometry in
                    Color.clear.onChange(of: geometry.size.width, initial: true) { _, width in
                        if widths.contains(width), navigation.visibility != .detailOnly {
                            navigation.sidebarWidth = width
                        }
                    }
                }
            }
            .toolbar(removing: .sidebarToggle)
            .frame(minWidth: widths.lowerBound, idealWidth: navigation.sidebarWidth, maxWidth: widths.upperBound)
            .navigationSplitViewColumnWidth(min: widths.lowerBound, ideal: navigation.sidebarWidth, max: widths.upperBound)
        } detail: {
            detail()
        }
    }

    private func row(_ item: AppDestination) -> some View {
        WorkspaceSidebarAction(title: LocalizedStringKey(item.rawValue), symbol: item.symbol,
                               selected: navigation.destination == item) {
            navigation.destination = item
        }
        .focusable()
        .onKeyPress(.space, phases: .down) { press in
            guard press.modifiers.isEmpty else { return .ignored }
            navigation.destination = item
            return .handled
        }
    }
}
