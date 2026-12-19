import SwiftUI

struct WorkspaceRowLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 9) {
            configuration.icon
                .font(.system(size: 14, weight: .regular))
                .frame(width: 19)
            configuration.title
        }
    }
}

struct WorkspaceSidebarAction: View {
    let title: LocalizedStringKey
    let symbol: String
    var selected = false
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(WorkspaceRowLabelStyle())
                .fontWeight(selected ? .semibold : .regular)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 9)
                .frame(minHeight: 30)
                .background {
                    if selected || (hovered && isEnabled) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(.primary.opacity(selected ? 0.13 : 0.07))
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .onHover { hovered = $0 }
    }
}
