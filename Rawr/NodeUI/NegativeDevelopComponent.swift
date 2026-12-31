import SwiftUI

struct NegativeDevelopComponent: NodeUIComponent {
    func build(node: NodeData, context: NodeUIContext) -> some View {
        let optedOut = node.rollBaseline?.frames.first(where: { $0.name == context.rollFrameName })?.optOut == true
        let statistics = optedOut ? context.negativeStatistics : (node.rollBaseline?.displayStatistics(frame:context.negativeStatistics) ?? context.negativeStatistics)
        return VStack(alignment: .leading, spacing: 8) {
            FilmPresetMenu(node: node) { context.onCustomAction?("applyFilmPreset", $0) }
            NegativeDevelopControls(parameters: node.parameters, statistics: statistics,
                onChange: context.onParameterChange)
            NodeSection(title: "Roll consistency") {
                RollBaselineControls(baseline: node.rollBaseline, parameters: node.parameters, selectedName: context.rollFrameName,
                    onMeasure: { context.onCustomAction?("measureRoll", nil) },
                    onChange: { context.onCustomAction?("setRoll", $0) })
            }
            .nodeControls()
        }
    }
}

struct NegativeDevelopControls: View {
    let parameters: [String: Double]
    var statistics: NegativeMeteringResult? = nil
    let onChange: ([String: Double]) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScaleField("Exposure (EV)", value: binding("exposure"), in: -8 ... 8, step: 0.1, neutral: 0)
            ScaleField("Contrast", value: binding("contrast"), in: 0.1 ... 4, step: 0.05, neutral: 1)
            ScaleField("Toe", value: binding("toe"), in: 0 ... 0.5, step: 0.01, neutral: 0)
            ScaleField("Shoulder", value: binding("shoulder"), in: 0 ... 0.5, step: 0.01, neutral: 0)

            ScaleField("Warmth", value: binding("warmth"), in: -1 ... 1, step: 0.01, neutral: 0)
            ScaleField("Saturation", value: binding("saturation"), in: 0 ... 2, step: 0.01, neutral: 1)
                .help("Set to zero for monochrome.")

            if NegativeDevelopParameters(parameters) == nil {
                Text("Invalid calibration: check base, endpoints and balance.")
                    .foregroundStyle(.red)
            }

            Text(statistics == nil ? "Connect a source to meter" : "Automatic, with confidence")
                .foregroundStyle(.secondary)
            NegativeAutoControl(group: "Base", title: "Film base", confidence: statistics?.base.w,
                parameters: parameters, statistics: statistics, onChange: onChange)
            NegativeAutoControl(group: "Endpoints", title: "Density endpoints", confidence: statistics?.low.w,
                parameters: parameters, statistics: statistics, onChange: onChange)
            NegativeAutoControl(group: "Balance", title: "Neutral balance", confidence: statistics?.offset.w,
                parameters: parameters, statistics: statistics, onChange: onChange)

            NodeSection(title: "Manual calibration") {
                Text("Film base").fontWeight(.medium)
                if let statistics {
                    measured("Auto RGB \(statistics.base.x, specifier: "%.4f") / \(statistics.base.y, specifier: "%.4f") / \(statistics.base.z, specifier: "%.4f")")
                }
                HStack {
                    field("R", key: "baseR")
                    field("G", key: "baseG")
                    field("B", key: "baseB")
                }.disabled(parameters["autoBase"] == 1)

                Text("Density endpoints").fontWeight(.medium).padding(.top, 6)
                if let statistics {
                    measured("Auto \(statistics.low.y, specifier: "%.3f") → \(statistics.high.y, specifier: "%.3f") D")
                }
                Text("Low → black · High → white").foregroundStyle(.secondary)
                VStack(spacing: 6) {
                    HStack { field("R low", key: "lowR"); field("R high", key: "highR") }
                    HStack { field("G low", key: "lowG"); field("G high", key: "highG") }
                    HStack { field("B low", key: "lowB"); field("B high", key: "highB") }
                }.disabled(parameters["autoEndpoints"] == 1)

                Text("Neutral balance").fontWeight(.medium).padding(.top, 6)
                if let statistics {
                    measured("Auto shift \(statistics.offset.x, specifier: "%.3f") / \(statistics.offset.y, specifier: "%.3f") / \(statistics.offset.z, specifier: "%.3f") D")
                    measured("Auto slope \(statistics.slope.x, specifier: "%.3f") / \(statistics.slope.y, specifier: "%.3f") / \(statistics.slope.z, specifier: "%.3f")")
                }
                VStack(spacing: 6) {
                    HStack { field("R shift", key: "balanceR"); field("R slope", key: "slopeR") }
                    HStack { field("G shift", key: "balanceG"); field("G slope", key: "slopeG") }
                    HStack { field("B shift", key: "balanceB"); field("B slope", key: "slopeB") }
                }.disabled(parameters["autoBalance"] == 1)
            }
        }
        .nodeControls()
    }

    private func measured(_ text: LocalizedStringKey) -> some View {
        Text(text).monospacedDigit().foregroundStyle(.secondary)
    }

    private func binding(_ key: String) -> Binding<Double> {
        Binding(
            get: { parameters[key] ?? NegativeDevelopParameters.defaults[key]! },
            set: { value in
                var updated = parameters
                updated[key] = value
                onChange(updated)
            }
        )
    }

    private func field(_ label: LocalizedStringKey, key: String) -> some View {
        NumberField(label: label, value: binding(key))
    }
}

private struct NegativeAutoControl: View {
    let group: String
    let title: LocalizedStringKey
    let confidence: Float?
    let parameters: [String: Double]
    let statistics: NegativeMeteringResult?
    let onChange: ([String: Double]) -> Void

    var body: some View {
        HStack {
            Toggle(title, isOn: Binding(
                get: { parameters["auto" + group] == 1 },
                set: { enabled in
                    var updated = parameters
                    updated["auto" + group] = enabled ? 1 : 0
                    onChange(updated)
                }
            ))
            Spacer(minLength: 0)
            if let confidence {
                Text("\(Int(confidence * 100))%")
                    .monospacedDigit()
                    .foregroundStyle(confidence < 0.5 ? .orange : .secondary)
                    .accessibilityLabel("Confidence \(Int(confidence * 100))%")
            }
            Button("Lock") {
                if let statistics { onChange(statistics.locking(group, in: parameters)) }
            }.disabled(statistics == nil || parameters["auto" + group] != 1)
        }
        .help("Checked: use the automatic estimate. Lock copies it into editable manual values. Uncheck to use your saved manual values.")
    }
}

struct FilmPresetMenu: View {
    let node: NodeData
    private var library: FilmPresetLibrary { .shared }
    let apply: (FilmPreset) -> Void
    @State private var naming = false
    @State private var name = ""
    @State private var deleting: FilmPreset?
    @State private var failure: String?

    var body: some View {
        let selected = node.selectedPreset(in: library)
        Menu {
            Section("Film stock") { choices(FilmPreset.builtIns, selected: selected) }
            if !library.saved.isEmpty {
                Section("My presets") { choices(library.saved, selected: selected) }
            }
            Divider()
            Button("Save print settings…") {
                name = ""
                naming = true
            }
            if !library.saved.isEmpty {
                Menu("Delete preset") {
                    ForEach(library.saved) { preset in
                        Button(preset.name) { deleting = preset }
                    }
                }
            }
        } label: {
            Text("Film · \(selected?.name ?? "Custom")").lineLimit(1)
        }
        .help("Applies print settings while preserving film base, metering and roll calibration.")
        .alert("Save print settings", isPresented: $naming) {
            TextField("Preset name", text: $name)
            Button("Save") {
                do { apply(try library.save(name: name, parameters: node.parameters)) }
                catch { failure = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Save exposure, contrast, toe, shoulder, warmth and saturation.")
        }
        .alert("Delete “\(deleting?.name ?? "")”?", isPresented: .init(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { preset in
            Button("Delete", role: .destructive) {
                do { try library.delete(preset) }
                catch { failure = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Couldn’t update presets", isPresented: .init(
            get: { failure != nil }, set: { if !$0 { failure = nil } }
        )) {} message: { Text(failure ?? "") }
    }

    private func choices(_ presets: [FilmPreset], selected: FilmPreset?) -> some View {
        ForEach(presets) { preset in
            Button { apply(preset) } label: {
                if preset.id == selected?.id { Label(preset.name, systemImage: "checkmark") }
                else { Text(preset.name) }
            }
        }
    }
}
