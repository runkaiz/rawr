//
//  ContentView.swift
//  Rawr
//
//  Created by Runkai Zhang on 4/29/25.
//

import SwiftUI
import UniformTypeIdentifiers

struct EditorActions {
    let export: (() -> Void)?
    let batchExport: (() -> Void)?
    let toggleLogs: () -> Void
}

struct GraphZoomActions {
    let zoomIn: () -> Void
    let zoomOut: () -> Void
    let reset: () -> Void
}

extension FocusedValues {
    @Entry var editorActions: EditorActions?
    @Entry var graphZoom: GraphZoomActions?
}

// MARK: - ContentView

struct ContentView: View {
    @Binding var document: RawrDocument

    var body: some View {
        EditorView(document: $document)
    }
}

// MARK: - EditorView

struct EditorView: View {
    @Binding var document: RawrDocument
    @StateObject private var rawrKit = RawrKit()
    @State private var selectedNodeType: NodeType?
    @State private var choosingDestination = false
    @State private var exportTask: Task<Void, Never>?
    @State private var batch: BatchProgress?
    @State private var exportingBatch = false
    @State private var cancelling = false
    @State private var errorMessage: String?
    @State private var summary: String?
    @State private var exportFormat: ExportFormat = .tiff
    @AppStorage("showLogs") private var showLogs = false

    var previewNode: NodeData? {
        document.flowDocument?.nodeGraph.nodes.first(where: { $0.type == .preview })
    }

    var isPreviewNodeConnected: Bool {
        guard let nodeGraph = document.flowDocument?.nodeGraph,
              let previewNode = previewNode
        else {
            return false
        }
        return nodeGraph.connections.contains(where: { $0.toNodeId == previewNode.id })
    }

    var canExport: Bool {
        isPreviewNodeConnected && !choosingDestination && exportTask == nil
    }

    var hasFolderInput: Bool {
        document.flowDocument?.nodeGraph.nodes.contains(where: { $0.type == .folderInput }) ?? false
    }

    var exportHelpText: String {
        if !isPreviewNodeConnected {
            return "Connect nodes to enable export"
        }
        return hasFolderInput ? "Batch export all images from folder at full resolution" : "Export processed image at full resolution"
    }

    /// The input always shows its photo, even while the flow is unfinished
    private var thumbnails: [UUID: CGImage] {
        var thumbnails = rawrKit.nodeThumbnails
        if let input = document.flowDocument?.nodeGraph.nodes.first(where: { $0.type == .imageInput || $0.type == .folderInput }),
           input.imageURL != nil, thumbnails[input.id] == nil {
            thumbnails[input.id] = rawrKit.previewImage
        }
        return thumbnails
    }

    /// The photo's name, and how long the last run took
    private var subtitle: String {
        let name = document.flowDocument?.nodeGraph.nodes
            .first { $0.type == .imageInput || $0.type == .folderInput }?.imageURL?.lastPathComponent
        let time = isPreviewNodeConnected ? rawrKit.performance.duration.map { "\(Int($0 * 1000)) ms" } : nil
        return [name, time].compactMap { $0 }.joined(separator: "  ·  ")
    }

    var body: some View {
        StageSplit {
            PreviewSectionView(
                document: $document,
                rawrKit: rawrKit,
                updateGraph: updateGraph
            )
        } graph: {
            // The graph is where the work happens, so it gets the full width and the larger share
            VStack(spacing: 0) {
                NodePaletteView(
                    selectedNodeType: $selectedNodeType,
                    nodes: document.flowDocument?.nodeGraph.nodes ?? []
                )

                HStack(spacing: 0) {
                    NodeGraphView(
                        nodes: Binding(
                            get: { document.flowDocument?.nodeGraph.nodes ?? [] },
                            set: { newNodes in
                                updateGraph(newNodes, document.flowDocument?.nodeGraph.connections ?? [])
                            }
                        ),
                        connections: Binding(
                            get: { document.flowDocument?.nodeGraph.connections ?? [] },
                            set: { newConnections in
                                updateGraph(document.flowDocument?.nodeGraph.nodes ?? [], newConnections)
                            }
                        ),
                        selectedNodeType: $selectedNodeType,
                        thumbnails: thumbnails,
                        cropResults: rawrKit.cropResults,
                        negativeStatistics: rawrKit.negativeStatistics,
                        onMeasureRoll: { nodeID in
                            guard let graph = document.flowDocument?.nodeGraph else { return }
                            Task { @MainActor in
                                guard let baseline = await rawrKit.measureRoll(graph, nodeID: nodeID),
                                      let current = document.flowDocument?.nodeGraph,
                                      current.connections == graph.connections,
                                      current.nodes == graph.nodes,
                                      let index = current.nodes.firstIndex(where: { $0.id == nodeID }) else { return }
                                var nodes = current.nodes
                                nodes[index].rollBaseline = baseline
                                updateGraph(nodes, current.connections)
                            }
                        },
                        onNodeLimit: { errorMessage = "Flow can only contain one \($0.rawValue) node" },
                        onInputNodeDeleted: {
                            // Clear all cached images and folder scans when input node is deleted
                            rawrKit.clearSourceImageCache()
                            rawrKit.clearFolderCache()
                            // Clear preview images
                            Task { @MainActor in
                                rawrKit.previewImage = nil
                                rawrKit.processedPreviewImage = nil
                                rawrKit.nodeThumbnails = [:]
                            }
                        }
                    )

                    if showLogs {
                        LogsView(rawrKit: rawrKit)
                    }
                }
            }
        }
        .background(EditorTheme.stage)
        .preferredColorScheme(.dark)
        .navigationSubtitle(subtitle)
        .focusedSceneValue(\.editorActions, EditorActions(
            export: canExport && !hasFolderInput ? chooseDestination : nil,
            batchExport: canExport && hasFolderInput ? chooseDestination : nil,
            toggleLogs: { showLogs.toggle() }
        ))
        .onReceive(rawrKit.$logs.compactMap { $0.last }) { entry in
            // Keep the original decode/processor error through cascading graph failures.
            if entry.level == .error && errorMessage == nil { errorMessage = entry.message }
        }
        .onChange(of: document.flowDocument?.nodeGraph.processingRevision) { errorMessage = nil }
        .onDisappear { exportTask?.cancel() }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                if exportingBatch {
                    HStack {
                        if let batch {
                            ProgressView(value: Double(batch.completed), total: Double(batch.total))
                            Text("\(batch.completed) of \(batch.total)").monospacedDigit()
                        } else {
                            Text("Preparing batch…")
                            Spacer()
                        }
                        Button(cancelling ? "Cancelling…" : "Cancel") {
                            cancelling = true
                            exportTask?.cancel()
                        }
                        .disabled(cancelling)
                    }
                    .padding(10)
                }
                if let errorMessage {
                    banner(errorMessage, icon: "exclamationmark.triangle.fill") { self.errorMessage = nil }
                }
                if let summary {
                    banner(summary, icon: "info.circle") { self.summary = nil }
                }
            }
            .background(EditorTheme.panel)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Toggle(isOn: $showLogs) {
                    Label("Logs", systemImage: "list.bullet.rectangle")
                }
                .help("Show processing logs")
            }
            ToolbarItem(placement: .primaryAction) {
                Picker("Export Format", selection: $exportFormat) {
                    Text("TIFF").tag(ExportFormat.tiff)
                    Text("PNG").tag(ExportFormat.png)
                    Text("JPEG").tag(ExportFormat.jpeg(quality: 0.95))
                }
                .disabled(choosingDestination || exportTask != nil)
            }
            ToolbarItem(placement: .primaryAction) {
                Button(action: chooseDestination) {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .disabled(!canExport)
                .help(exportHelpText)
            }
        }
    }

    private func banner(_ message: String, icon: String, dismiss: @escaping () -> Void) -> some View {
        HStack {
            Label(message, systemImage: icon)
            Spacer()
            Button(action: dismiss) { Image(systemName: "xmark") }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
        }
        .padding(10)
    }

    private func updateGraph(_ nodes: [NodeData], _ connections: [Connection]) {
        do {
            var updated = document
            try updated.updateNodeGraph(nodes: nodes, connections: connections)
            document = updated
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func chooseDestination() {
        guard canExport, let graph = document.flowDocument?.nodeGraph else { return }
        let format = exportFormat
        let folder = hasFolderInput
        let panel: NSSavePanel
        if folder {
            let picker = NSOpenPanel()
            picker.canChooseFiles = false
            picker.canChooseDirectories = true
            picker.canCreateDirectories = true
            picker.message = "Select output folder for batch export"
            panel = picker
        } else {
            panel = NSSavePanel()
            panel.allowedContentTypes = [format.utType]
            let source = graph.nodes.first { $0.type == .imageInput }?.imageURL
            let stem = source.map { $0.deletingPathExtension().lastPathComponent + "_processed" } ?? "processed"
            panel.nameFieldStringValue = "\(stem).\(format.fileExtension)"
        }
        panel.prompt = "Export"
        choosingDestination = true
        panel.begin { response in
            choosingDestination = false
            guard response == .OK, let url = panel.url else { return }
            errorMessage = nil
            summary = nil
            batch = nil
            exportingBatch = folder
            cancelling = false
            exportTask = Task { @MainActor in
                defer {
                    exportingBatch = false
                    exportTask = nil
                }
                if folder {
                    let success = await rawrKit.exportFolderBatch(graph, to: url, format: format) { batch = $0 }
                    let result = success ? "Batch complete" :
                        (Task.isCancelled ? "Batch cancelled" : "Batch finished with errors")
                    let counts = batch ?? BatchProgress(total: 0)
                    summary = "\(result) · \(counts.succeeded) succeeded · \(counts.failed) failed · \(counts.warnings) warnings · \(counts.skipped) skipped"
                } else {
                    let success = await rawrKit.exportImage(graph, to: url, format: format)
                    summary = success ? "Exported \(url.lastPathComponent)" : "Export failed for \(url.lastPathComponent)"
                }
            }
        }
    }
}

// MARK: - StageSplit

/// The photo above, the graph below, with a divider to share the height between them.
private struct StageSplit<Stage: View, Graph: View>: View {
    @ViewBuilder let stage: Stage
    @ViewBuilder let graph: Graph

    @AppStorage("graphShare") private var graphShare = 0.58

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let graphHeight = min(height - 200, max(280, height * graphShare)).rounded()

            VStack(spacing: 0) {
                stage
                    .frame(height: max(0, height - graphHeight))
                graph
                    .frame(height: max(0, graphHeight))
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(EditorTheme.hairline)
                            .frame(height: 1)
                            .frame(height: 9)
                            .contentShape(Rectangle())
                            .offset(y: -4)
                            .gesture(
                                DragGesture(minimumDistance: 1, coordinateSpace: .named("split"))
                                    .onChanged { graphShare = min(0.8, max(0.3, 1 - $0.location.y / height)) }
                            )
                            .onHover { $0 ? NSCursor.resizeUpDown.push() : NSCursor.pop() }
                            .accessibilityLabel("Resize photo and graph")
                    }
            }
            .coordinateSpace(name: "split")
        }
    }
}

// MARK: - PreviewSectionView

struct PreviewSectionView: View {
    @Binding var document: RawrDocument
    @ObservedObject var rawrKit: RawrKit
    let updateGraph: ([NodeData], [Connection]) -> Void

    var imageInputNode: NodeData? {
        document.flowDocument?.nodeGraph.nodes.first(where: { $0.type == .imageInput })
    }

    var folderInputNode: NodeData? {
        document.flowDocument?.nodeGraph.nodes.first(where: { $0.type == .folderInput })
    }

    var inputNode: NodeData? {
        imageInputNode ?? folderInputNode
    }

    var previewNode: NodeData? {
        document.flowDocument?.nodeGraph.nodes.first(where: { $0.type == .preview })
    }

    var isPreviewNodeConnected: Bool {
        guard let nodeGraph = document.flowDocument?.nodeGraph,
              let previewNode = previewNode
        else {
            return false
        }
        return nodeGraph.connections.contains(where: { $0.toNodeId == previewNode.id })
    }

    /// Where the result sits in the original, so both sides of the comparison line up
    private var appliedCrop: CropGeometry {
        guard let steps = document.flowDocument?.nodeGraph.stepNumbers else { return CropGeometry() }
        let crops = rawrKit.cropResults.filter { steps[$0.key] != nil }
        return crops.count == 1 ? crops.first!.value.applied : CropGeometry()
    }

    var body: some View {
        Group {
            if rawrKit.previewImage == nil, rawrKit.processedPreviewImage == nil {
                EmptyStageView(inputNode: inputNode, onStart: startFlow, onSelect: selectSource)
            } else {
                CompareView(
                    before: rawrKit.previewImage,
                    after: isPreviewNodeConnected ? rawrKit.processedPreviewImage : nil,
                    crop: appliedCrop
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottomTrailing) {
            // Quick runs finish before this appears
            ProgressView()
                .controlSize(.small)
                .padding(12)
                .opacity(rawrKit.isProcessing ? 1 : 0)
                .animation(rawrKit.isProcessing ? .easeIn(duration: 0.2).delay(0.5) : .none, value: rawrKit.isProcessing)
        }
        .background(EditorTheme.stage)
        .onAppear {
            loadImageOrExecuteGraph()
        }
        .task(id: imageInputNode?.imageURL) {
            // Clear source image cache when image URL changes
            rawrKit.clearSourceImageCache()
            loadImageOrExecuteGraph()
        }
        .task(id: folderInputNode?.imageURL) {
            // Clear folder cache when folder URL changes
            rawrKit.clearFolderCache()
            rawrKit.clearSourceImageCache()
            loadImageOrExecuteGraph()
        }
        .task(id: document.flowDocument?.nodeGraph.processingRevision) {
            // Rendering follows image settings and wiring; moving a canvas node
            // only updates its layout and does not submit another GPU frame.
            loadImageOrExecuteGraph()
        }
    }

    private func startFlow(_ flow: StarterFlow) {
        let graph = flow.makeGraph(spacing: NodeView.width + 28)
        updateGraph(graph.nodes, graph.connections)
    }

    private func selectSource(_ url: URL) {
        guard let graph = document.flowDocument?.nodeGraph,
              let index = graph.nodes.firstIndex(where: { $0.id == inputNode?.id })
        else { return }

        var nodes = graph.nodes
        nodes[index].imageURL = url
        nodes[index].imageBookmark = RawrKit.createSecurityBookmark(for: url)
        updateGraph(nodes, graph.connections)
    }

    private func loadImageOrExecuteGraph() {
        guard let nodeGraph = document.flowDocument?.nodeGraph else {
            print("PreviewSectionView: No nodeGraph available")
            return
        }

        // Check if preview node is connected
        let hasPreviewNode = nodeGraph.nodes.contains(where: { $0.type == .preview })
        let previewNodeConnected = hasPreviewNode && nodeGraph.nodes.first(where: { $0.type == .preview }).map { previewNode in
            nodeGraph.connections.contains(where: { $0.toNodeId == previewNode.id })
        } ?? false

        // If we have a connected preview node, execute the full graph
        if previewNodeConnected {
            executeGraph()
        } else {
            // Clear processed preview when preview node is not connected
            rawrKit.clearProcessedPreview()

            // Load input image for the "Before" view (either from imageInput or folderInput)
            if let imageInputNode = nodeGraph.nodes.first(where: { $0.type == .imageInput }) {
                // Resolve URL from bookmark if available
                let urlToLoad: URL?
                if let bookmarkData = imageInputNode.imageBookmark {
                    urlToLoad = rawrKit.resolveBookmark(bookmarkData)
                } else {
                    urlToLoad = imageInputNode.imageURL
                }

                if let url = urlToLoad {
                    print("PreviewSectionView: Loading image from: \(url.path)")
                    Task {
                        let success = await rawrKit.loadRawFile(from: url)
                        print("PreviewSectionView: Image load result: \(success)")
                    }
                } else {
                    print("PreviewSectionView: No valid URL or bookmark for image input node")
                }
            } else if let folderInputNode = nodeGraph.nodes.first(where: { $0.type == .folderInput }) {
                // Handle folder input
                let folderURL: URL?
                if let bookmarkData = folderInputNode.imageBookmark {
                    folderURL = rawrKit.resolveBookmark(bookmarkData)
                } else {
                    folderURL = folderInputNode.imageURL
                }

                if let folder = folderURL {
                    let selectedIndex = Int(folderInputNode.parameters["selectedIndex"] ?? 0.0)
                    print("PreviewSectionView: Loading image \(selectedIndex) from folder: \(folder.path)")
                    Task {
                        // Load image from folder with proper security scoping
                        if let cgImage = await rawrKit.loadImageFromFolder(folderURL: folder, selectedIndex: selectedIndex) {
                            await MainActor.run {
                                // Set the preview image directly (already scaled)
                                rawrKit.previewImage = cgImage
                            }
                            print("PreviewSectionView: Folder image loaded successfully")
                        } else {
                            print("PreviewSectionView: Failed to load image from folder")
                        }
                    }
                } else {
                    print("PreviewSectionView: No valid URL or bookmark for folder input node")
                }
            } else {
                print("PreviewSectionView: No input node (imageInput or folderInput)")
            }
        }
    }

    private func executeGraph() {
        guard let nodeGraph = document.flowDocument?.nodeGraph else {
            return
        }

        // Only execute if we have all required nodes (either imageInput or folderInput)
        let hasInputNode = nodeGraph.nodes.contains(where: { $0.type == .imageInput || $0.type == .folderInput })
        let hasPreviewNode = nodeGraph.nodes.contains(where: { $0.type == .preview })

        guard hasInputNode && hasPreviewNode else {
            return
        }

        Task {
            let result = await rawrKit.executeInteractivePreview(nodeGraph)
            if case .failed = result {
                rawrKit.log("Graph execution failed", level: .error)
                rawrKit.clearProcessedPreview()
            }
        }
    }
}

// MARK: - CompareView

/// The photo, with a divider to drag between the original and the result.
struct CompareView: View {
    let before: CGImage?
    let after: CGImage?
    var crop = CropGeometry()

    @State private var split: CGFloat = 0.5

    var body: some View {
        GeometryReader { proxy in
            if let image = after ?? before {
                let size = fittedSize(for: image, in: proxy.size)

                ZStack(alignment: .leading) {
                    photo(image, size)

                    if let before, after != nil {
                        cropped(before, size)
                            .mask(alignment: .leading) {
                                Rectangle().frame(width: size.width * split)
                            }

                        divider(size)
                    }
                }
                .frame(width: size.width, height: size.height)
                .overlay(alignment: .topLeading) {
                    if before != nil, after != nil { label("Before").opacity(split > 0.12 ? 1 : 0) }
                }
                .overlay(alignment: .topTrailing) {
                    if before != nil, after != nil { label("After").opacity(split < 0.88 ? 1 : 0) }
                }
                .overlay(alignment: .topTrailing) {
                    if after == nil { label("No preview available") }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(16)
    }

    private func photo(_ image: CGImage, _ size: CGSize) -> some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .interpolation(.high)
            .frame(width: size.width, height: size.height)
    }

    /// The original, moved and turned so the cropped area fills the frame
    private func cropped(_ image: CGImage, _ size: CGSize) -> some View {
        let full = CGSize(width: size.width / crop.width, height: size.height / crop.height)
        return photo(image, full)
            .offset(x: (0.5 - crop.centerX) * full.width, y: (0.5 - crop.centerY) * full.height)
            .rotationEffect(.degrees(-crop.degrees))
            .frame(width: size.width, height: size.height)
            .clipped()
    }

    private func divider(_ size: CGSize) -> some View {
        Rectangle()
            .fill(.white)
            .frame(width: 1.5, height: size.height)
            .overlay {
                Circle()
                    .fill(.white)
                    .frame(width: 30, height: 30)
                    .overlay {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.left")
                            Image(systemName: "chevron.right")
                        }
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(.black)
                    }
                    .shadow(color: .black.opacity(0.4), radius: 4)
            }
            .frame(width: 30)
            .contentShape(Rectangle())
            .offset(x: size.width * split - 15)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("compare"))
                    .onChanged { split = min(1, max(0, $0.location.x / size.width)) }
            )
            .onHover { $0 ? NSCursor.resizeLeftRight.push() : NSCursor.pop() }
            .frame(width: size.width, height: size.height, alignment: .leading)
            .coordinateSpace(name: "compare")
            .accessibilityElement()
            .accessibilityLabel("Before and after divider")
            .accessibilityValue("\(Int(split * 100))%")
            .accessibilityAdjustableAction { direction in
                split = min(1, max(0, split + (direction == .increment ? 0.1 : -0.1)))
            }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.callout.weight(.medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 5))
            .padding(10)
            .allowsHitTesting(false)
    }

    private func fittedSize(for image: CGImage, in bounds: CGSize) -> CGSize {
        let scale = min(bounds.width / CGFloat(image.width), bounds.height / CGFloat(image.height))
        return CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
    }
}

// MARK: - LogsView

struct LogsView: View {
    @ObservedObject var rawrKit: RawrKit

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(rawrKit.logs) { log in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(log.timestamp, style: .time)
                                .foregroundStyle(.secondary)
                            Text(log.message)
                                .foregroundStyle(log.level == .info || log.level == .debug ? Color.primary : log.level.color)
                                .textSelection(.enabled)
                        }
                        .id(log.id)
                    }
                }
                .font(.caption)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            }
            .defaultScrollAnchor(.bottom)
            .onChange(of: rawrKit.logs.count) {
                if let lastLog = rawrKit.logs.last {
                    proxy.scrollTo(lastLog.id, anchor: .bottom)
                }
            }
        }
        .frame(width: 260)
        .background(EditorTheme.panel)
    }
}

#Preview {
    ContentView(document: .constant(RawrDocument()))
}
