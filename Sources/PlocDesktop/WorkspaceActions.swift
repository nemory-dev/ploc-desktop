import Foundation

enum WorkspaceAction: CaseIterable, Hashable {
    case start, resume, review, fix, refresh, experience, terminal, purge, respond, interrupt
    static let all = Set(allCases)
    static let connected: Set<Self> = [.start, .respond, .interrupt]
}
