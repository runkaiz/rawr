//
//  ContentView.swift
//  Rawr
//
//  Created by Runkai Zhang on 4/29/25.
//

import SwiftUI
import UniformTypeIdentifiers

// MARK: - Export Helper

/// Dummy document for file exporter (actual export is handled by RawrKit)
struct ExportDocument: FileDocument {
    static var readableContentTypes: [UTType] = [.tiff, .jpeg, .png]

    init() {}

    init(configuration: ReadConfiguration) throws {}

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        // Return empty file wrapper - actual export is handled by RawrKit
        return FileWrapper(regularFileWithContents: Data())
    }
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
    @State private var showExportDialog = false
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
        isPreviewNodeConnected
    }

    var hasFolderInput: Bool {
        document.flowDocument?.nodeGraph.nodes.contains(where: { $0.type == .folderInput }) ?? false
    }

    var exportHelpText: String {
        if !canExport {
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
                showExportDialog: $showExportDialog,
                exportFormat: $exportFormat,
                rawrKit: rawrKit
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
                                var updatedDoc = document
                                let connections = updatedDoc.flowDocument?.nodeGraph.connections ?? []
                                try? updatedDoc.updateNodeGraph(nodes: newNodes, connections: connections)
                                document = updatedDoc
                            }
                        ),
                        connections: Binding(
                            get: { document.flowDocument?.nodeGraph.connections ?? [] },
                            set: { newConnections in
                                var updatedDoc = document
                                let nodes = updatedDoc.flowDocument?.nodeGraph.nodes ?? []
                                try? updatedDoc.updateNodeGraph(nodes: nodes, connections: newConnections)
                                document = updatedDoc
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
                                var updated = document
                                try? updated.updateNodeGraph(nodes: nodes, connections: current.connections)
                                document = updated
                            }
                        },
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
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Toggle(isOn: $showLogs) {
                    Label("Logs", systemImage: "list.bullet.rectangle")
                }
                .help("Show processing logs")
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showExportDialog = true
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .disabled(!canExport)
                .help(exportHelpText)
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
    @Binding var showExportDialog: Bool
    @Binding var exportFormat: ExportFormat
    @ObservedObject var rawrKit: RawrKit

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

    var isFolderInputMode: Bool {
        folderInputNode != nil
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
        .onChange(of: showExportDialog) { oldValue, newValue in
            if newValue && isFolderInputMode {
                // For folder input, show folder picker for batch export
                showFolderPicker()
            }
            // For single image input, fileExporter will handle it
        }
        .fileExporter(
            isPresented: Binding(
                get: { showExportDialog && !isFolderInputMode },
                set: { showExportDialog = $0 }
            ),
            document: ExportDocument(),
            contentType: exportFormat.utType,
            defaultFilename: defaultExportFilename()
        ) { result in
            switch result {
            case .success(let url):
                exportImage(to: url)
            case .failure(let error):
                rawrKit.log("Export cancelled or failed: \(error.localizedDescription)", level: .error)
            }
        }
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
        var updatedDoc = document
        try? updatedDoc.updateNodeGraph(nodes: graph.nodes, connections: graph.connections)
        document = updatedDoc
    }

    private func selectSource(_ url: URL) {
        guard let graph = document.flowDocument?.nodeGraph,
              let index = graph.nodes.firstIndex(where: { $0.id == inputNode?.id })
        else { return }

        var nodes = graph.nodes
        nodes[index].imageURL = url
        nodes[index].imageBookmark = RawrKit.createSecurityBookmark(for: url)
        var updatedDoc = document
        try? updatedDoc.updateNodeGraph(nodes: nodes, connections: graph.connections)
        document = updatedDoc
    }

    private func defaultExportFilename() -> String {
        if let imageURL = inputNode?.imageURL {
            let baseName = imageURL.deletingPathExtension().lastPathComponent
            return "\(baseName)_processed.\(exportFormat.fileExtension)"
        }
        return "processed.\(exportFormat.fileExtension)"
    }

    private func exportImage(to url: URL) {
        guard let nodeGraph = document.flowDocument?.nodeGraph else {
            rawrKit.log("No node graph available for export", level: .error)
            return
        }

        Task {
            let success = await rawrKit.exportImage(nodeGraph, to: url, format: exportFormat)
            if success {
                rawrKit.log("Export completed successfully", level: .info)
            } else {
                rawrKit.log("Export failed", level: .error)
            }
        }
    }

    private func showFolderPicker() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Select output folder for batch export"
        panel.prompt = "Export"

        panel.begin { response in
            // Reset the dialog state
            showExportDialog = false

            if response == .OK, let outputFolder = panel.url {
                exportFolderBatch(to: outputFolder)
            } else {
                rawrKit.log("Batch export cancelled", level: .info)
            }
        }
    }

    private func exportFolderBatch(to outputFolder: URL) {
        guard let nodeGraph = document.flowDocument?.nodeGraph else {
            rawrKit.log("No node graph available for batch export", level: .error)
            return
        }

        Task {
            let success = await rawrKit.exportFolderBatch(nodeGraph, to: outputFolder, format: exportFormat)
            if success {
                rawrKit.log("Batch export completed successfully", level: .info)
            } else {
                rawrKit.log("Batch export completed with errors", level: .warning)
            }
        }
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
