import Foundation

// MARK: - Graph order

public extension NodeGraph {
    /// Position of each node on the way to the preview, starting at 1.
    /// Empty while the preview has no complete path back to an input.
    var stepNumbers: [UUID: Int] {
        guard let preview = nodes.first(where: { $0.type == .preview }),
              connections.contains(where: { $0.toNodeId == preview.id })
        else { return [:] }

        var steps: [UUID: Int] = [:]
        var isComplete = true
        var visited: Set<UUID> = []

        func visit(_ id: UUID) {
            guard visited.insert(id).inserted, let node = nodes.first(where: { $0.id == id }) else { return }
            for input in node.inputs {
                if let connection = connections.first(where: { $0.toNodeId == id && $0.toInput == input }) {
                    visit(connection.fromNodeId)
                } else {
                    isComplete = false
                }
            }
            steps[id] = steps.count + 1
        }

        visit(preview.id)
        return isComplete ? steps : [:]
    }

    /// False when the connection would feed a node its own output, which could never finish executing.
    func canConnect(from source: UUID, to target: UUID) -> Bool {
        var pending = [source]
        var visited: Set<UUID> = []
        while let id = pending.popLast() {
            if id == target { return false }
            guard visited.insert(id).inserted else { continue }
            pending += connections.filter { $0.toNodeId == id }.map(\.fromNodeId)
        }
        return true
    }
}

// MARK: - StarterFlow

/// Ready-wired graphs for a new document
public enum StarterFlow: String, CaseIterable, Identifiable {
    case filmNegative = "Film negative"
    case digitalRAW = "Digital RAW"

    public var id: Self { self }

    public var steps: [NodeType] {
        switch self {
        case .filmNegative: return [.imageInput, .inversion, .exposure, .gamma, .preview]
        case .digitalRAW: return [.imageInput, .exposure, .denoise, .sharpening, .preview]
        }
    }

    public func makeGraph(spacing: CGFloat) -> NodeGraph {
        var nodes = steps.enumerated().map { index, type in
            NodeData(type: type, position: CGPoint(x: CGFloat(index) * spacing, y: 0))
        }
        // Start neutral so the first picture shows only what the photographer asked for
        for index in nodes.indices where nodes[index].type == .gamma {
            nodes[index].parameters["gamma"] = 1.0
        }
        let connections = zip(nodes, nodes.dropFirst()).map { from, to in
            Connection(fromNodeId: from.id, fromOutput: from.outputs[0], toNodeId: to.id, toInput: to.inputs[0])
        }
        return NodeGraph(nodes: nodes, connections: connections)
    }
}
