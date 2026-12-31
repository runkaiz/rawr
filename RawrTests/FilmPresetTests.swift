import Foundation
import Testing

@MainActor
struct FilmPresetTests {
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private var url: URL { root.appending(path: "presets.json") }

    private func roundTrip(_ node: NodeData) throws -> NodeData {
        let flow = FlowDocument(version: "1.0", sourceFile: nil, metadata: DocumentMetadata(),
                                nodeGraph: NodeGraph(nodes: [node]))
        let data = try JSONEncoder().encode(flow)
        return try JSONDecoder().decode(FlowDocument.self, from: data).nodeGraph.nodes[0]
    }

    @Test func `Legacy flows preserve numeric settings and stock edits become Custom`() throws {
        let library = FilmPresetLibrary(url: url)
        var node = NodeData(type: .negativeDevelop, position: .zero)
        node.parameters = ["baseR": 0.76]
        node = try roundTrip(node)
        #expect(node.selectedPreset(in: library) == .neutral)
        #expect(node.parameters["autoBase"] == 0)
        node.parameters["toe"] = 0.24
        node = try roundTrip(node)
        #expect(node.parameters["toe"] == 0.24)
        #expect(node.selectedPreset(in: library) == nil)
        for preset in FilmPreset.builtIns {
            node.apply(preset)
            let loaded = try roundTrip(node)
            #expect(loaded == node)
            #expect(loaded.selectedPreset(in: library) == preset)
            #expect(node.parameters["baseR"] == 0.76)
            node.parameters["exposure"] = 1
            #expect(node.selectedPreset(in: library) == nil)
        }
    }

    @Test func `Stock changes preserve automatic groups and measured roll alignment`() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data().write(to: url)
        var node = NodeData(type: .negativeDevelop, position: .zero)
        let roll = RollBaseline(folder: root, calibration: ["baseR": 0.7, "lowG": 0.1, "highG": 1.4],
                                confidence: 0.8, frames: [try RollFrame(url: url, included: true, densityShift: 0.25)])
        node.rollBaseline = roll
        for preset in FilmPreset.builtIns {
            node.apply(preset)
            #expect(node.rollBaseline == roll)
            for key in ["autoBase", "autoEndpoints", "autoBalance"] { #expect(node.parameters[key] == 1) }
            let result = try #require(roll.parameters(for: url, node: node.parameters))
            #expect(result["baseR"] == 0.7)
            #expect(result["highG"] == 1.4)
            #expect(result["rollDensityShift"] == 0.25)
            #expect(FilmPreset.snapshot(result) == preset.values)
        }
    }

    @Test func `Portable user prints survive deletion and recover from corrupt JSON`() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        var library = FilmPresetLibrary(url: url)
        #expect(library.saved.isEmpty)
        let saved = try library.save(name: " Paper ", parameters: ["baseR": 0.32, "exposure": -1, "saturation": 0])
        #expect(saved.name == "Paper")
        #expect(saved.values["baseR"] == nil)
        library = FilmPresetLibrary(url: url)
        #expect(library.saved == [saved])
        for name in ["", "paper", "Neutral", "Custom"] {
            #expect(throws: FilmPresetLibrary.LibraryError.self) { try library.save(name: name, parameters: [:]) }
        }
        var node = NodeData(type: .negativeDevelop, position: .zero)
        node.apply(saved)
        node = try roundTrip(node)
        #expect(node.selectedPreset(in: library) == saved)
        #expect(node.parameters["baseR"] == 1)
        try library.delete(saved)
        #expect(FilmPresetLibrary(url: url).saved.isEmpty)
        #expect(node.selectedPreset(in: library) == nil)
        #expect(node.parameters["exposure"] == -1)
        try Data("broken".utf8).write(to: url)
        library = FilmPresetLibrary(url: url)
        #expect(library.saved.isEmpty)
        let recovered = try library.save(name: "Recovered", parameters: node.parameters)
        #expect(FilmPresetLibrary(url: url).saved == [recovered])
        #expect(NegativeDevelopParameters(["warmth": 1.1]) == nil)
        #expect(NegativeDevelopParameters(["saturation": -1]) == nil)
    }
}
