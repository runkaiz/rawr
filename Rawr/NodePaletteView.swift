import SwiftUI

// MARK: - NodePaletteView

/// The node library, in one strip above the graph so the graph keeps the full width.
struct NodePaletteView: View {
    @Binding var selectedNodeType: NodeType?
    var nodes: [NodeData] = []

    var body: some View {
        ViewThatFits(in: .horizontal) {
            strip(itemPadding: 9, groupSpacing: 8)
            strip(itemPadding: 4, groupSpacing: 3)
            ScrollView(.horizontal) {
                strip(itemPadding: 4, groupSpacing: 3)
            }
            .scrollIndicators(.never)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 42)
        .background(EditorTheme.panel)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Nodes")
    }

    private func strip(itemPadding: CGFloat, groupSpacing: CGFloat) -> some View {
        HStack(spacing: 2) {
            ForEach(NodeGroup.allCases, id: \.self) { group in
                if group != NodeGroup.allCases.first {
                    Rectangle()
                        .fill(EditorTheme.hairline)
                        .frame(width: 1, height: 18)
                        .padding(.horizontal, groupSpacing)
                }
                ForEach(group.types, id: \.self) { nodeType in
                    NodePaletteItem(
                        nodeType: nodeType,
                        isSelected: selectedNodeType == nodeType,
                        isDisabled: isNodeDisabled(nodeType),
                        padding: itemPadding
                    ) {
                        selectedNodeType = selectedNodeType == nodeType ? nil : nodeType
                    }
                }
            }
        }
        .padding(.horizontal, 10)
    }

    private func isNodeDisabled(_ nodeType: NodeType) -> Bool {
        // Check for mutual exclusivity: only one of imageInput or folderInput can exist
        if nodeType == .imageInput, nodes.contains(where: { $0.type == .folderInput }) { return true }
        if nodeType == .folderInput, nodes.contains(where: { $0.type == .imageInput }) { return true }

        // Check individual node type limits
        guard let maxCount = nodeType.maxAllowedCount else { return false }
        return nodes.filter { $0.type == nodeType }.count >= maxCount
    }
}

// MARK: - NodePaletteItem

struct NodePaletteItem: View {
    let nodeType: NodeType
    let isSelected: Bool
    let isDisabled: Bool
    let padding: CGFloat
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: nodeType.icon)
                    .foregroundStyle(isSelected ? .black : nodeType.group.color)
                Text(nodeType.rawValue)
                    .foregroundStyle(isSelected ? .black : .primary)
                    .fixedSize()
            }
            .padding(.horizontal, padding)
            .frame(height: 28)
            .background(
                isSelected ? nodeType.group.color : Color.white.opacity(isHovered && !isDisabled ? 0.09 : 0),
                in: RoundedRectangle(cornerRadius: 6)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.35 : 1)
        .onHover { isHovered = $0 }
        .help(isDisabled ? "This flow already has its input or preview" : "Select, then click the canvas to place it")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
