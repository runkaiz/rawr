import SwiftUI

// MARK: - EditorTheme

/// Neutral grays keep the surround from shifting how the photo's colors look.
/// Color appears only on wires and node marks, where it says what a node does.
enum EditorTheme {
    static let stage = Color(white: 0.09)
    static let canvas = Color(white: 0.17)
    static let panel = Color(white: 0.13)
    /// Nodes are frames of film: near-black base, printed edge, picture
    static let film = Color(white: 0.055)
    static let hairline = Color.white.opacity(0.1)
}

// MARK: - NodeGroup

/// What a node is for. Sorts the library and colors nodes and their wires.
enum NodeGroup: String, CaseIterable {
    case input = "Input"
    case cleanup = "Cleanup"
    case tone = "Tone"
    case detail = "Detail"
    case blend = "Blend"
    case output = "Output"

    var color: Color {
        switch self {
        case .input: return Color(white: 0.82)
        case .cleanup: return Color(red: 0.6, green: 0.76, blue: 0.38)
        case .tone: return Color(red: 0.93, green: 0.67, blue: 0.24)
        case .detail: return Color(red: 0.38, green: 0.73, blue: 0.68)
        case .blend: return Color(red: 0.66, green: 0.6, blue: 0.93)
        case .output: return Color(red: 0.93, green: 0.36, blue: 0.28)
        }
    }

    var types: [NodeType] {
        NodeType.allCases.filter { $0.group == self }
    }
}

extension NodeType {
    var group: NodeGroup {
        switch self {
        case .imageInput, .folderInput: return .input
        case .autoCrop, .dustRemoval: return .cleanup
        case .inversion, .negativeDevelop, .exposure, .gamma: return .tone
        case .denoise, .sharpening: return .detail
        case .combination: return .blend
        case .preview: return .output
        }
    }
}
