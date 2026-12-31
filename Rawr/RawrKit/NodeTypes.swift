import Foundation
import SwiftUI

public enum NodeType: String, Codable, CaseIterable, Hashable {
    case imageInput = "Image Input"
    case folderInput = "Folder Input"
    case inversion = "Inversion"
    case negativeDevelop = "Negative Develop"
    case exposure = "Exposure"
    case gamma = "Gamma"
    case autoCrop = "Auto Crop"
    case dustRemoval = "Dust Removal"
    case denoise = "Denoise"
    case sharpening = "Sharpening"
    case combination = "Combination"
    case preview = "Preview"

    public var icon: String {
        switch self {
        case .imageInput: return "photo"
        case .folderInput: return "folder"
        case .inversion: return "circle.lefthalf.filled"
        case .negativeDevelop: return "camera.filters"
        case .exposure: return "sun.max"
        case .gamma: return "slider.horizontal.3"
        case .autoCrop: return "crop.rotate"
        case .dustRemoval: return "bubbles.and.sparkles"
        case .denoise: return "waveform.path"
        case .sharpening: return "sparkles"
        case .combination: return "square.stack.3d.down.right"
        case .preview: return "eye"
        }
    }

    public var maxAllowedCount: Int? {
        switch self {
        case .imageInput: return 1
        case .folderInput: return 1
        case .preview: return 1
        case .autoCrop, .dustRemoval, .negativeDevelop, .inversion, .exposure, .gamma, .denoise, .sharpening, .combination: return nil
        }
    }
}

public struct NodeData: Identifiable, Codable, Equatable, Hashable {
    public let id: UUID
    public var type: NodeType
    public var position: CGPoint
    public var inputs: [String] = []
    public var outputs: [String] = []
    public var imageURL: URL?
    public var imageBookmark: Data? // Security-scoped bookmark data
    public var infraredURL: URL?
    public var infraredBookmark: Data?
    public var healSpots: [HealSpot] = []
    public var autoCrop: AutoCropSettings?
    public var rollBaseline: RollBaseline?
    var filmPresetID: String?
    public var parameters: [String: Double] = [:] {
        didSet {
            if filmPresetID != nil && FilmPreset.snapshot(parameters) != FilmPreset.snapshot(oldValue) {
                filmPresetID = nil
            }
        }
    }

    public init(id: UUID = UUID(), type: NodeType, position: CGPoint) {
        self.id = id
        self.type = type
        self.position = position

        switch type {
        case .imageInput:
            self.outputs = ["Image"]
        case .folderInput:
            self.outputs = ["Image"]
            self.parameters = ["selectedIndex": 0.0] // Default: first image in folder
        case .negativeDevelop:
            self.inputs = ["Input"]
            self.outputs = ["Output"]
            self.parameters = NegativeDevelopParameters.defaults
            self.parameters.merge(["autoBase": 1, "autoEndpoints": 1, "autoBalance": 1]) { _, new in new }
        case .inversion:
            self.inputs = ["Input"]
            self.outputs = ["Output"]
        case .exposure:
            self.inputs = ["Input"]
            self.outputs = ["Output"]
            self.parameters = ["stops": 0.0] // Default: no exposure adjustment
        case .gamma:
            self.inputs = ["Input"]
            self.outputs = ["Output"]
            self.parameters = ["gamma": 2.2] // Default: sRGB standard gamma
        case .autoCrop:
            self.inputs = ["Input"]
            self.outputs = ["Output"]
            self.autoCrop = AutoCropSettings()
        case .dustRemoval:
            self.inputs = ["Input"]
            self.outputs = ["Output", "Mask"]
            self.parameters = DustParameters.defaults
        case .denoise:
            self.inputs = ["Input"]
            self.outputs = ["Output"]
            self.parameters = ["strength": 1.0, "colorSigma": 0.2] // Default: moderate denoising
        case .sharpening:
            self.inputs = ["Input"]
            self.outputs = ["Output"]
            self.parameters = [
                "algorithm": 0.0,        // 0=Default, 1=Detail-max
                "strength": 1.0,         // Overall sharpening strength
                "radius": 1.0,           // Deconvolution radius
                "iterations": 3.0        // Richardson-Lucy iterations
            ]
        case .combination:
            self.inputs = ["Input A", "Input B"]
            self.outputs = ["Output"]
        case .preview:
            self.inputs = ["Input"]
        }
    }

    // Custom decoder to ensure nodes loaded from old documents have correct inputs/outputs
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        id = try container.decode(UUID.self, forKey: .id)
        type = try container.decode(NodeType.self, forKey: .type)
        position = try container.decode(CGPoint.self, forKey: .position)
        imageURL = try container.decodeIfPresent(URL.self, forKey: .imageURL)
        imageBookmark = try container.decodeIfPresent(Data.self, forKey: .imageBookmark)
        infraredURL = try container.decodeIfPresent(URL.self, forKey: .infraredURL)
        infraredBookmark = try container.decodeIfPresent(Data.self, forKey: .infraredBookmark)
        healSpots = try container.decodeIfPresent([HealSpot].self, forKey: .healSpots) ?? []
        autoCrop = try container.decodeIfPresent(AutoCropSettings.self, forKey: .autoCrop)
        filmPresetID = try container.decodeIfPresent(String.self, forKey: .filmPresetID)
        rollBaseline = try container.decodeIfPresent(RollBaseline.self, forKey: .rollBaseline)
        parameters = try container.decodeIfPresent([String: Double].self, forKey: .parameters) ?? [:]

        // Ignore decoded inputs/outputs and set expected values based on type (migration for old documents)
        _ = try container.decodeIfPresent([String].self, forKey: .inputs)
        _ = try container.decodeIfPresent([String].self, forKey: .outputs)

        // Set expected inputs/outputs based on type
        switch type {
        case .negativeDevelop:
            inputs = ["Input"]
            outputs = ["Output"]
            parameters.merge(NegativeDevelopParameters.defaults) { saved, _ in saved }
        case .imageInput:
            outputs = ["Image"]
        case .folderInput:
            outputs = ["Image"]
            if parameters["selectedIndex"] == nil {
                parameters["selectedIndex"] = 0.0
            }
        case .inversion:
            inputs = ["Input"]
            outputs = ["Output"]
        case .exposure:
            inputs = ["Input"]
            outputs = ["Output"]
            if parameters["stops"] == nil {
                parameters["stops"] = 0.0
            }
        case .gamma:
            inputs = ["Input"]
            outputs = ["Output"]
            if parameters["gamma"] == nil {
                parameters["gamma"] = 2.2
            }
        case .autoCrop:
            inputs = ["Input"]
            outputs = ["Output"]
            autoCrop = autoCrop ?? AutoCropSettings()
        case .dustRemoval:
            inputs = ["Input"]
            outputs = ["Output", "Mask"]
            parameters.merge(DustParameters.defaults) { saved, _ in saved }
        case .denoise:
            inputs = ["Input"]
            outputs = ["Output"]
            if parameters["strength"] == nil {
                parameters["strength"] = 1.0
            }
            if parameters["colorSigma"] == nil {
                parameters["colorSigma"] = 0.2
            }
        case .sharpening:
            inputs = ["Input"]
            outputs = ["Output"]
            if parameters["algorithm"] == nil {
                parameters["algorithm"] = 0.0
            }
            if parameters["strength"] == nil {
                parameters["strength"] = 1.0
            }
            if parameters["radius"] == nil {
                parameters["radius"] = 1.0
            }
            if parameters["iterations"] == nil {
                parameters["iterations"] = 3.0
            }
        case .combination:
            inputs = ["Input A", "Input B"]
            outputs = ["Output"]
        case .preview:
            inputs = ["Input"]
        }
    }
}

public struct Connection: Identifiable, Codable, Equatable {
    public let id: UUID
    public let fromNodeId: UUID
    public let fromOutput: String
    public let toNodeId: UUID
    public let toInput: String

    public init(id: UUID = UUID(), fromNodeId: UUID, fromOutput: String, toNodeId: UUID, toInput: String) {
        self.id = id
        self.fromNodeId = fromNodeId
        self.fromOutput = fromOutput
        self.toNodeId = toNodeId
        self.toInput = toInput
    }
}