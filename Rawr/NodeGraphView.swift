import SwiftUI

// MARK: - NodeGraphView

struct NodeGraphView: View {
    @Binding var nodes: [NodeData]
    @Binding var connections: [Connection]
    @Binding var selectedNodeType: NodeType?
    /// The image as it leaves each node
    var thumbnails: [UUID: CGImage] = [:]
    var cropResults: [UUID: AutoCropResult] = [:]
    var negativeStatistics: [UUID: NegativeMeteringResult] = [:]
    var onMeasureRoll: ((UUID) -> Void)? = nil
    var onNodeLimit: (NodeType) -> Void
    var onInputNodeDeleted: (() -> Void)?
    @State private var connectingFrom: (nodeId: UUID, output: String)?
    @State private var currentMousePosition: CGPoint = .zero
    @State private var isHoveringInput: UUID?
    @State private var hoveredConnectionId: UUID?
    @State private var inputDotPositions: [UUID: [String: CGPoint]] = [:]
    @State private var outputDotPositions: [UUID: [String: CGPoint]] = [:]
    @State private var panOffset: CGSize = .zero
    @State private var dragStart: CGPoint?
    @State private var viewportSize: CGSize = .zero
    @State private var zoomScale: CGFloat = 1.0
    @State private var zoomAnchor: CGPoint = .zero
    @State private var baseZoomScale: CGFloat = 1.0
    @State private var isZooming: Bool = false
    @State private var currentMouseLocation: CGPoint = .zero
    @State private var gridOffset: CGPoint = .zero
    @State private var isDraggingNode: Bool = false
    @State private var nodeSizes: [UUID: CGSize] = [:]
    /// Until the view is moved by hand, it keeps the whole flow framed
    @State private var hasMovedView: Bool = false
    @State private var isPointerInside: Bool = false
    @FocusState private var isFocused: Bool

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // Background with tap gesture - always fills viewport
                EditorTheme.canvas
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        if let nodeType = selectedNodeType {
                            // Check if this node type has a maximum count
                            if let maxCount = nodeType.maxAllowedCount {
                                let existingCount = nodes.filter { $0.type == nodeType }.count
                                if existingCount >= maxCount {
                                    onNodeLimit(nodeType)
                                    selectedNodeType = nil
                                    return
                                }
                            }

                            // Adjust position to account for zoom, pan, and grid offset
                            let adjustedLocation = viewportToGraphCoordinates(location, viewportSize: geometry.size)
                            let newNode = NodeData(
                                type: nodeType,
                                position: adjustedLocation
                            )
                            hasMovedView = hasMovedView || !nodes.isEmpty
                            nodes.append(newNode)
                            selectedNodeType = nil
                        } else {
                            // Cancel connection when clicking on empty space
                            connectingFrom = nil
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 5)
                            .onChanged { value in
                                // Only pan if we're not connecting nodes
                                if connectingFrom == nil {
                                    hasMovedView = true
                                    if dragStart == nil {
                                        dragStart = value.startLocation
                                    }
                                    panOffset = CGSize(
                                        width: value.translation.width,
                                        height: value.translation.height
                                    )
                                }
                            }
                            .onEnded { _ in
                                // Apply the pan offset to gridOffset (which moves both grid and nodes)
                                gridOffset = CGPoint(
                                    x: gridOffset.x + panOffset.width / zoomScale,
                                    y: gridOffset.y + panOffset.height / zoomScale
                                )

                                panOffset = .zero
                                dragStart = nil
                            }
                    )

                GridPattern(
                    offset: CGPoint(
                        x: gridOffset.x + panOffset.width / zoomScale,
                        y: gridOffset.y + panOffset.height / zoomScale
                    ),
                    zoom: zoomScale
                )

                // Scaled content layer
                ZStack {
                    // Connection lines
                    ForEach(connections) { connection in
                        if let fromPos = outputDotPositions[connection.fromNodeId]?[connection.fromOutput],
                           let toPos = inputDotPositions[connection.toNodeId]?[connection.toInput]
                        {
                            ConnectionLine(
                                from: fromPos,
                                to: toPos,
                                isPreview: false,
                                color: color(of: connection.fromNodeId),
                                endColor: color(of: connection.toNodeId),
                                isHovering: hoveredConnectionId == connection.id,
                                onTap: {
                                    connections.removeAll { $0.id == connection.id }
                                }
                            )
                        }
                    }

                    // Preview connection line while connecting
                    if let from = connectingFrom,
                       let fromPos = outputDotPositions[from.nodeId]?[from.output]
                    {
                        ConnectionLine(
                            from: fromPos,
                            to: currentMousePosition,
                            isPreview: true,
                            color: color(of: from.nodeId),
                            endColor: color(of: from.nodeId),
                            isHovering: false,
                            onTap: nil
                        )
                    }

                    // Nodes
                    let steps = NodeGraph(nodes: nodes, connections: connections).stepNumbers
                    ForEach(nodes) { node in
                        nodeView(for: node, step: steps[node.id])
                            .offset(x: gridOffset.x + panOffset.width / zoomScale, y: gridOffset.y + panOffset.height / zoomScale)
                    }
                }
                .coordinateSpace(name: "nodeGraph")
                .scaleEffect(zoomScale, anchor: .center)

                if let nodeType = selectedNodeType, isPointerInside {
                    placementGhost(nodeType)
                }

                if nodes.isEmpty, selectedNodeType == nil {
                    Text("Select a node above, then click here to place it.")
                        .foregroundStyle(.secondary)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomTrailing) { zoomControls }
            .focusedSceneValue(\.graphZoom, GraphZoomActions(zoomIn: zoomIn, zoomOut: zoomOut, reset: resetZoom))
            .gesture(
                MagnificationGesture()
                    .onChanged { value in
                        if !isZooming {
                            // Start of zoom gesture - lock base scale and anchor
                            isZooming = true
                            hasMovedView = true
                            baseZoomScale = zoomScale
                            zoomAnchor = currentMouseLocation
                        }

                        let newZoomScale = max(0.25, min(baseZoomScale * value, 3.0))
                        let scaleDelta = newZoomScale / zoomScale

                        // Adjust grid offset to zoom toward cursor (this moves both grid and nodes)
                        let centerX = viewportSize.width / 2
                        let centerY = viewportSize.height / 2
                        let offsetX = (zoomAnchor.x - centerX) / zoomScale
                        let offsetY = (zoomAnchor.y - centerY) / zoomScale

                        gridOffset = CGPoint(
                            x: gridOffset.x - offsetX * (scaleDelta - 1),
                            y: gridOffset.y - offsetY * (scaleDelta - 1)
                        )

                        zoomScale = newZoomScale
                    }
                    .onEnded { _ in
                        isZooming = false
                    }
            )
            .onContinuousHover { phase in
                switch phase {
                case let .active(location):
                    isPointerInside = true
                    // Track current mouse location for zoom gesture
                    currentMouseLocation = location
                    // Convert viewport coordinates to "nodeGraph" coordinate space for connection lines
                    currentMousePosition = viewportToNodeGraphSpace(location, viewportSize: viewportSize)
                    // Skip expensive hover detection when dragging nodes or panning
                    if !isDraggingNode && panOffset == .zero {
                        updateHoveredConnection(at: location)
                    }
                case .ended:
                    isPointerInside = false
                    hoveredConnectionId = nil
                }
            }
            .onPreferenceChange(InputDotPositionKey.self) { positions in
                inputDotPositions = positions
            }
            .onPreferenceChange(OutputDotPositionKey.self) { positions in
                outputDotPositions = positions
            }
            .background(
                // Invisible focusable overlay for keyboard events
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .focusable()
                    .focusEffectDisabled()
                    .focused($isFocused)
                    .onKeyPress(.escape) {
                        // Cancel connection on Escape key
                        if connectingFrom != nil {
                            connectingFrom = nil
                            return .handled
                        }
                        if selectedNodeType != nil {
                            selectedNodeType = nil
                            return .handled
                        }
                        return .ignored
                    }
            )
            .onAppear {
                viewportSize = geometry.size
                zoomAnchor = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)
                frameNodes(minimumZoom: Self.openingZoom)
            }
            .onChange(of: geometry.size) {
                viewportSize = geometry.size
                if !hasMovedView { frameNodes(minimumZoom: Self.openingZoom) }
            }
            .onChange(of: nodeSizes) {
                if !hasMovedView { frameNodes(minimumZoom: Self.openingZoom) }
            }
            .onChange(of: selectedNodeType) {
                // So Escape reaches the graph
                if selectedNodeType != nil { isFocused = true }
            }
            .onChange(of: connectingFrom?.nodeId) {
                if connectingFrom != nil { isFocused = true }
            }
            .clipped()
        }
    }

    /// Controls for the graph's own view, kept on the graph
    private var zoomControls: some View {
        HStack(spacing: 0) {
            zoomButton("Center", systemImage: "scope", help: "Center view on nodes", action: centerOnNodes)
            zoomButton("Zoom Out", systemImage: "minus.magnifyingglass", help: "Zoom out", action: zoomOut)
            Text("\(Int((zoomScale * 100).rounded()))%")
                .font(.callout)
                .monospacedDigit()
                .frame(width: 44)
            zoomButton("Zoom In", systemImage: "plus.magnifyingglass", help: "Zoom in", action: zoomIn)
            zoomButton("Reset Zoom", systemImage: "1.magnifyingglass", help: "Reset zoom to 100%", action: resetZoom)
        }
        .padding(.horizontal, 4)
        .background(EditorTheme.film.opacity(0.85), in: Capsule())
        .overlay(Capsule().strokeBorder(EditorTheme.hairline))
        .padding(12)
    }

    private func zoomButton(_ title: String, systemImage: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(help)
    }

    /// Shows where the chosen node will land
    private func placementGhost(_ nodeType: NodeType) -> some View {
        RoundedRectangle(cornerRadius: 7)
            .fill(nodeType.group.color.opacity(0.1))
            .strokeBorder(nodeType.group.color.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            .frame(width: NodeView.width, height: 116)
            .overlay(alignment: .topLeading) {
                Label(nodeType.rawValue, systemImage: nodeType.icon)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(nodeType.group.color)
                    .padding(.horizontal, 14)
                    .frame(height: NodeView.headerHeight)
            }
            .frame(height: 0, alignment: .top)
            .scaleEffect(zoomScale, anchor: .center)
            .position(currentMouseLocation)
            .allowsHitTesting(false)
    }

    private func color(of nodeId: UUID) -> Color {
        nodes.first { $0.id == nodeId }?.type.group.color ?? .gray
    }

    private func zoomIn() {
        // Set zoom anchor to viewport center for button-based zoom
        zoomAnchor = CGPoint(x: viewportSize.width / 2, y: viewportSize.height / 2)
        hasMovedView = true
        withAnimation(.easeInOut(duration: 0.2)) {
            zoomScale = min(zoomScale * 1.2, 3.0)
        }
    }

    private func zoomOut() {
        // Set zoom anchor to viewport center for button-based zoom
        zoomAnchor = CGPoint(x: viewportSize.width / 2, y: viewportSize.height / 2)
        hasMovedView = true
        withAnimation(.easeInOut(duration: 0.2)) {
            zoomScale = max(zoomScale / 1.2, 0.25)
        }
    }

    private func resetZoom() {
        // Set zoom anchor to viewport center for button-based zoom
        zoomAnchor = CGPoint(x: viewportSize.width / 2, y: viewportSize.height / 2)
        hasMovedView = true
        withAnimation(.easeInOut(duration: 0.2)) {
            zoomScale = 1.0
        }
    }

    // Convert viewport coordinates to node position coordinates (for placing new nodes)
    private func viewportToGraphCoordinates(_ point: CGPoint, viewportSize: CGSize) -> CGPoint {
        let centerX = viewportSize.width / 2
        let centerY = viewportSize.height / 2
        return CGPoint(
            x: (point.x - centerX) / zoomScale + centerX - gridOffset.x - panOffset.width / zoomScale,
            y: (point.y - centerY) / zoomScale + centerY - gridOffset.y - panOffset.height / zoomScale
        )
    }

    // Convert viewport coordinates to "nodeGraph" coordinate space (for connection lines)
    private func viewportToNodeGraphSpace(_ point: CGPoint, viewportSize: CGSize) -> CGPoint {
        let centerX = viewportSize.width / 2
        let centerY = viewportSize.height / 2
        return CGPoint(
            x: (point.x - centerX) / zoomScale + centerX,
            y: (point.y - centerY) / zoomScale + centerY
        )
    }

    /// Below this a node's controls are hard to read, so a long flow opens at its start instead of shrinking further
    private static let openingZoom: CGFloat = 0.9

    private func centerOnNodes() {
        withAnimation(.easeInOut(duration: 0.3)) {
            frameNodes(minimumZoom: 0.25)
        }
    }

    /// Fills the canvas with the flow, as large as it fits up to 150%
    private func frameNodes(minimumZoom: CGFloat) {
        guard !nodes.isEmpty, viewportSize.width > 0, viewportSize.height > 0 else { return }

        let bounds = nodes.reduce(CGRect.null) { bounds, node in
            let size = nodeSizes[node.id] ?? CGSize(width: NodeView.width, height: 200)
            return bounds.union(CGRect(
                x: node.position.x - size.width / 2,
                y: node.position.y - NodeView.headerHeight / 2,
                width: size.width,
                height: size.height
            ))
        }

        let margin: CGFloat = 24
        let fit = min(
            (viewportSize.width - margin * 2) / bounds.width,
            (viewportSize.height - margin * 2) / bounds.height
        )
        let zoom = max(minimumZoom, min(fit, 1.5))

        // Centered, unless the flow is too long; then its first node sits at the left edge
        let visibleWidth = (viewportSize.width - margin * 2) / zoom
        let focusX = bounds.width > visibleWidth ? bounds.minX + visibleWidth / 2 : bounds.midX
        let visibleHeight = (viewportSize.height - margin * 2) / zoom
        let focusY = bounds.height > visibleHeight ? bounds.minY + visibleHeight / 2 : bounds.midY

        gridOffset = CGPoint(x: viewportSize.width / 2 - focusX, y: viewportSize.height / 2 - focusY)
        zoomScale = zoom
    }

    /// Connects the pending wire, unless that would loop the flow back on itself
    private func connect(to nodeId: UUID, input: String) {
        guard let from = connectingFrom else { return }
        connectingFrom = nil

        // Inputs can only have 1 connection
        var updated = connections.filter { !($0.toNodeId == nodeId && $0.toInput == input) }
        guard NodeGraph(nodes: nodes, connections: updated).canConnect(from: from.nodeId, to: nodeId) else { return }
        updated.append(Connection(fromNodeId: from.nodeId, fromOutput: from.output, toNodeId: nodeId, toInput: input))
        connections = updated
    }

    /// Ends a dragged wire on the nearest input, or drops it
    private func dropWire(at point: CGPoint) {
        let candidates = inputDotPositions.flatMap { nodeId, inputs in
            inputs.map { (nodeId: nodeId, input: $0.key, distance: hypot($0.value.x - point.x, $0.value.y - point.y)) }
        }
        if let nearest = candidates.min(by: { $0.distance < $1.distance }), nearest.distance < 28 {
            connect(to: nearest.nodeId, input: nearest.input)
        } else {
            connectingFrom = nil
        }
    }

    private func updateHoveredConnection(at location: CGPoint) {
        // Convert viewport coordinates to node graph space (same space as connection positions)
        let graphLocation = viewportToNodeGraphSpace(location, viewportSize: viewportSize)

        // Check all connections to find which one is being hovered
        for connection in connections {
            guard let fromPos = outputDotPositions[connection.fromNodeId]?[connection.fromOutput],
                  let toPos = inputDotPositions[connection.toNodeId]?[connection.toInput]
            else {
                continue
            }

            if isPointNearCurve(graphLocation, from: fromPos, to: toPos) {
                hoveredConnectionId = connection.id
                return
            }
        }
        hoveredConnectionId = nil
    }

    private func isPointNearCurve(_ point: CGPoint, from: CGPoint, to: CGPoint, threshold: CGFloat = 10) -> Bool {
        // Reduced sample count for better performance (20 samples is sufficient for accurate detection)
        let samples = 20
        for i in 0 ... samples {
            let t = CGFloat(i) / CGFloat(samples)
            let curvePoint = pointOnCurve(t: t, from: from, to: to)
            let distance = hypot(point.x - curvePoint.x, point.y - curvePoint.y)
            if distance <= threshold {
                return true
            }
        }
        return false
    }

    private func pointOnCurve(t: CGFloat, from: CGPoint, to: CGPoint) -> CGPoint {
        let controlPoint1 = CGPoint(x: from.x + (to.x - from.x) / 2, y: from.y)
        let controlPoint2 = CGPoint(x: from.x + (to.x - from.x) / 2, y: to.y)

        let oneMinusT = 1 - t
        let x = pow(oneMinusT, 3) * from.x +
            3 * pow(oneMinusT, 2) * t * controlPoint1.x +
            3 * oneMinusT * pow(t, 2) * controlPoint2.x +
            pow(t, 3) * to.x
        let y = pow(oneMinusT, 3) * from.y +
            3 * pow(oneMinusT, 2) * t * controlPoint1.y +
            3 * oneMinusT * pow(t, 2) * controlPoint2.y +
            pow(t, 3) * to.y

        return CGPoint(x: x, y: y)
    }

    private func selectedRollFrame(_ node: NodeData) -> String? {
        guard let roll = node.rollBaseline,
              let source = RawrKit.rollMeasurementPath(NodeGraph(nodes:nodes,connections:connections),nodeID:node.id)?.first,
              let index = source.parameters["selectedIndex"], index.isFinite,
              index >= 0, index < Double(roll.frames.count) else { return nil }
        return roll.frames[Int(index)].name
    }

    @ViewBuilder
    private func nodeView(for node: NodeData, step: Int?) -> some View {
        NodeView(
            node: node,
            cropResult: cropResults[node.id],
            negativeStatistics: negativeStatistics[node.id],
            rollFrameName: selectedRollFrame(node),
            onCustomAction: { action, value in
                if let index = nodes.firstIndex(where: { $0.id == node.id }) {
                    if action == "applyFilmPreset", let preset = value as? FilmPreset {
                        nodes[index].apply(preset)
                    }
                    if action == "setAutoCrop", let crop = value as? AutoCropSettings { nodes[index].autoCrop = crop }
                    if action == "setHealSpots", let spots = value as? [HealSpot] { nodes[index].healSpots = spots }
                    if action == "setInfrared" {
                        let url = value as? URL
                        nodes[index].infraredURL = url
                        nodes[index].infraredBookmark = url.flatMap { RawrKit.createSecurityBookmark(for: $0) }
                    }
                }
                if action == "measureRoll" { onMeasureRoll?(node.id) }
                if action == "setRoll", let index = nodes.firstIndex(where: { $0.id == node.id }) {
                    nodes[index].rollBaseline = value as? RollBaseline
                }
            },
            onConnectOutput: { output in
                connectingFrom = (node.id, output)
            },
            onConnectDrag: { currentMousePosition = $0 },
            onConnectDrop: { dropWire(at: $0) },
            onConnectInput: { input in
                connect(to: node.id, input: input)
            },
            onImageSelect: { url in
                if let index = nodes.firstIndex(where: { $0.id == node.id }) {
                    nodes[index].imageURL = url
                    // Create security-scoped bookmark using RawrKit
                    nodes[index].imageBookmark = RawrKit.createSecurityBookmark(for: url)
                }
            },
            onInputHover: { _ in
                if connectingFrom != nil {
                    isHoveringInput = node.id
                }
            },
            onInputHoverEnd: {
                isHoveringInput = nil
            },
            onDelete: {
                if let index = nodes.firstIndex(where: { $0.id == node.id }) {
                    let nodeId = nodes[index].id
                    let nodeType = nodes[index].type

                    // Remove connections to/from this node
                    connections.removeAll { connection in
                        connection.fromNodeId == nodeId || connection.toNodeId == nodeId
                    }
                    // Remove node
                    nodes.remove(at: index)

                    // If an input node was deleted, clear the preview images
                    if nodeType == .imageInput || nodeType == .folderInput {
                        onInputNodeDeleted?()
                    }
                }
            },
            onPositionChange: { newPosition in
                if let index = nodes.firstIndex(where: { $0.id == node.id }) {
                    hasMovedView = true
                    nodes[index].position = newPosition
                }
            },
            onParameterChange: { updatedParameters in
                if let index = nodes.firstIndex(where: { $0.id == node.id }) {
                    nodes[index].parameters = updatedParameters
                }
            },
            onDragStateChange: { isDragging in
                isDraggingNode = isDragging
            },
            isConnecting: connectingFrom != nil,
            thumbnail: thumbnails[node.id],
            step: step
        )
        .onGeometryChange(for: CGSize.self) { $0.size } action: { nodeSizes[node.id] = $0 }
        .onDisappear { nodeSizes[node.id] = nil }
        .environment(\.keepsGraphView, $hasMovedView)
        // Placed by the header, so nodes set side by side line up whatever their height
        .frame(height: NodeView.headerHeight, alignment: .top)
        .position(node.position)
    }
}

// MARK: - ConnectionLine

struct ConnectionLine: View {
    let from: CGPoint
    let to: CGPoint
    let isPreview: Bool
    let color: Color
    let endColor: Color
    let isHovering: Bool
    var onTap: (() -> Void)?

    private func curvePath(in _: CGSize) -> Path {
        Path { path in
            path.move(to: from)
            let controlPoint1 = CGPoint(x: from.x + (to.x - from.x) / 2, y: from.y)
            let controlPoint2 = CGPoint(x: from.x + (to.x - from.x) / 2, y: to.y)
            path.addCurve(to: to, control1: controlPoint1, control2: controlPoint2)
        }
    }

    private func unitPoint(_ point: CGPoint, in size: CGSize) -> UnitPoint {
        UnitPoint(x: point.x / max(size.width, 1), y: point.y / max(size.height, 1))
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // Invisible wider hit area for easier clicking
                curvePath(in: geometry.size)
                    .stroke(
                        Color.clear,
                        style: StrokeStyle(lineWidth: 20, lineCap: .round)
                    )
                    .contentShape(curvePath(in: geometry.size).strokedPath(StrokeStyle(lineWidth: 20, lineCap: .round)))
                    .onTapGesture {
                        if !isPreview {
                            onTap?()
                        }
                    }

                // Visible line
                curvePath(in: geometry.size)
                    .stroke(
                        LinearGradient(
                            colors: isHovering ? [.red, .red] : [color, endColor],
                            startPoint: unitPoint(from, in: geometry.size),
                            endPoint: unitPoint(to, in: geometry.size)
                        ),
                        style: StrokeStyle(
                            lineWidth: isHovering ? 4 : 3,
                            lineCap: .round,
                            dash: isPreview ? [6, 5] : []
                        )
                    )
                    .allowsHitTesting(false)
                    .animation(.easeInOut(duration: 0.15), value: from)
                    .animation(.easeInOut(duration: 0.15), value: to)
                    .animation(.easeInOut(duration: 0.1), value: isHovering)
            }
        }
    }
}

// MARK: - GridPattern

/// Dots that move with the graph. Only what is on screen gets drawn.
struct GridPattern: View, Animatable {
    var offset: CGPoint
    var zoom: CGFloat

    var animatableData: AnimatablePair<CGPoint.AnimatableData, CGFloat> {
        get { AnimatablePair(offset.animatableData, zoom) }
        set {
            offset.animatableData = newValue.first
            zoom = newValue.second
        }
    }

    var body: some View {
        Canvas { context, size in
            var spacing = 24 * zoom
            while spacing < 14 { spacing *= 2 }

            let originX = (offset.x - size.width / 2) * zoom + size.width / 2
            let originY = (offset.y - size.height / 2) * zoom + size.height / 2
            let startX = originX - (originX / spacing).rounded(.down) * spacing
            let startY = originY - (originY / spacing).rounded(.down) * spacing

            var dots = Path()
            for x in stride(from: startX, through: size.width, by: spacing) {
                for y in stride(from: startY, through: size.height, by: spacing) {
                    dots.addEllipse(in: CGRect(x: x - 1, y: y - 1, width: 2, height: 2))
                }
            }
            context.fill(dots, with: .color(.white.opacity(0.09)))
        }
        .allowsHitTesting(false)
    }
}
