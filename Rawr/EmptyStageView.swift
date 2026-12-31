import SwiftUI
import UniformTypeIdentifiers

// MARK: - EmptyStageView

/// What the stage shows before there is a photo: a flow to start from, then the photo to put through it.
struct EmptyStageView: View {
    let inputNode: NodeData?
    let onStart: (StarterFlow) -> Void
    let onSelect: (URL) -> Void

    @State private var isSelecting = false

    private var isFolder: Bool { inputNode?.type == .folderInput }

    var body: some View {
        Group {
            if inputNode == nil {
                VStack(spacing: 22) {
                    Text("Start with a flow")
                        .font(.title2.weight(.semibold))

                    ViewThatFits {
                        HStack(spacing: 20) { starters }
                        VStack(spacing: 12) { starters }
                    }

                    Text("Or place nodes one at a time below.")
                        .foregroundStyle(.secondary)
                }
            } else {
                VStack(spacing: 14) {
                    Text("No image loaded")
                        .font(.title2.weight(.semibold))

                    Button {
                        isSelecting = true
                    } label: {
                        Label(
                            isFolder ? "Select Folder" : "Select Image",
                            systemImage: isFolder ? "folder.badge.plus" : "photo.badge.plus"
                        )
                    }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                    .tint(Color(white: 0.9))
                    .foregroundStyle(.black)
                }
            }
        }
        .padding(16)
        .fileImporter(
            isPresented: $isSelecting,
            allowedContentTypes: isFolder ? [.folder] : [.image, .rawImage],
            allowsMultipleSelection: false
        ) { result in
            if case let .success(urls) = result, let url = urls.first {
                onSelect(url)
            }
        }
    }

    private var starters: some View {
        ForEach(StarterFlow.allCases) { flow in
            StarterFlowButton(flow: flow) { onStart(flow) }
        }
    }
}

// MARK: - StarterFlowButton

/// A flow drawn as a short strip of film, one unexposed frame per step.
private struct StarterFlowButton: View {
    let flow: StarterFlow
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 3) {
                    ForEach(Array(flow.steps.enumerated()), id: \.offset) { index, type in
                        VStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(type.group.color.opacity(isHovered ? 0.3 : 0.16))
                                .frame(width: 76, height: 54)
                                .overlay {
                                    Image(systemName: type.icon)
                                        .font(.title3)
                                        .foregroundStyle(type.group.color)
                                }
                            Text(type.rawValue)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityLabel("Step \(index + 1), \(type.rawValue)")
                    }
                }
                .padding(10)
                .background(.black, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.white.opacity(isHovered ? 0.35 : 0.1)))

                Text(flow.rawValue)
                    .font(.headline)
                    .padding(.leading, 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
    }
}
