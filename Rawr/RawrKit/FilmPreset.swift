import Foundation
import Observation

/// Portable print settings only. Capture calibration belongs to the frame or roll.
struct FilmPreset: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let name: String
    let values: [String: Double]

    private static let keys: Set<String> = ["exposure", "contrast", "toe", "shoulder", "warmth", "saturation"]

    private init(_ id: String, _ name: String, contrast: Double = 1, toe: Double = 0,
                 shoulder: Double = 0, warmth: Double = 0, saturation: Double = 1) {
        self.id = id
        self.name = name
        values = ["exposure": 0, "contrast": contrast, "toe": toe, "shoulder": shoulder,
                  "warmth": warmth, "saturation": saturation]
    }

    // Original creative starting points, not measured sensitometric curves.
    static let neutral = FilmPreset("neutral", "Neutral")
    static let builtIns: [FilmPreset] = [
        neutral,
        FilmPreset("portra400", "Portra 400", contrast: 0.98, toe: 0.08, shoulder: 0.15, warmth: 0.06, saturation: 0.94),
        FilmPreset("portra800", "Portra 800", contrast: 0.96, toe: 0.12, shoulder: 0.18, warmth: 0.10, saturation: 0.98),
        FilmPreset("gold200", "Gold 200", contrast: 1.05, toe: 0.14, shoulder: 0.16, warmth: 0.18, saturation: 1.12),
        FilmPreset("cinestill800t", "CineStill 800T", toe: 0.16, shoulder: 0.22, warmth: -0.09, saturation: 0.97),
        FilmPreset("santacolor100", "SantaColor 100", toe: 0.04, shoulder: 0.05, warmth: 0.02, saturation: 1.04),
        FilmPreset("hp5", "HP5 Plus", contrast: 0.98, toe: 0.08, shoulder: 0.12, saturation: 0),
        FilmPreset("tmax400", "T-Max 400", contrast: 1.04, toe: 0.12, shoulder: 0.10, saturation: 0),
        FilmPreset("acros100", "Acros II 100", toe: 0.06, shoulder: 0.16, saturation: 0)
    ]

    fileprivate init(name: String, parameters: [String: Double]) {
        id = UUID().uuidString
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        values = Self.snapshot(parameters)
    }

    static func snapshot(_ parameters: [String: Double]) -> [String: Double] {
        Dictionary(uniqueKeysWithValues: keys.map { ($0, parameters[$0] ?? NegativeDevelopParameters.defaults[$0]!) })
    }

    fileprivate var validUserPreset: Bool {
        UUID(uuidString: id) != nil && Set(values.keys) == Self.keys && NegativeDevelopParameters(values) != nil
    }
}

extension NodeData {
    mutating func apply(_ preset: FilmPreset) {
        guard type == .negativeDevelop else { return }
        parameters.merge(preset.values) { _, new in new }
        filmPresetID = preset.id
    }

    @MainActor func selectedPreset(in library: FilmPresetLibrary) -> FilmPreset? {
        let id = filmPresetID ?? FilmPreset.neutral.id
        let preset = FilmPreset.builtIns.first { $0.id == id } ?? library.saved.first { $0.id == id }
        return preset?.values == FilmPreset.snapshot(parameters) ? preset : nil
    }
}

@MainActor @Observable
final class FilmPresetLibrary {
    static let shared = FilmPresetLibrary(url: URL.applicationSupportDirectory
        .appending(path: "RawrKit/FilmPresets.json"))

    private let url: URL
    private(set) var saved: [FilmPreset] = []

    enum LibraryError: LocalizedError {
        case invalidName, invalidSettings
        var errorDescription: String? {
            switch self {
            case .invalidName: "Choose a unique preset name of 1–64 characters."
            case .invalidSettings: "Check the print settings before saving."
            }
        }
    }

    init(url: URL) {
        self.url = url
        guard let data = try? Data(contentsOf: url),
              let presets = try? JSONDecoder().decode([FilmPreset].self, from: data) else { return }
        for preset in presets where preset.validUserPreset && available(preset.name) {
            if !saved.contains(where: { $0.id == preset.id }) { saved.append(preset) }
        }
    }

    private func available(_ name: String) -> Bool {
        let reserved = ["Custom"] + FilmPreset.builtIns.map(\.name) + saved.map(\.name)
        return (1...64).contains(name.count) && name == name.trimmingCharacters(in: .whitespacesAndNewlines)
            && !reserved.contains { $0.caseInsensitiveCompare(name) == .orderedSame }
    }

    func save(name: String, parameters: [String: Double]) throws -> FilmPreset {
        let preset = FilmPreset(name: name, parameters: parameters)
        guard available(preset.name) else { throw LibraryError.invalidName }
        guard preset.validUserPreset else { throw LibraryError.invalidSettings }
        try write(saved + [preset])
        return preset
    }

    func delete(_ preset: FilmPreset) throws {
        guard saved.contains(preset) else { return }
        try write(saved.filter { $0.id != preset.id })
    }

    private func write(_ presets: [FilmPreset]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(presets).write(to: url, options: .atomic)
        saved = presets
    }
}
