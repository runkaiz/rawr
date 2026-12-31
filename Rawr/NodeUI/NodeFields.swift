import SwiftUI

// MARK: - ScaleField

/// A labelled scale with its number beside it, which can also be typed for an exact value.
struct ScaleField: View {
    let label: LocalizedStringKey
    /// The same words for VoiceOver on the scale itself
    let name: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let neutral: Double
    let digits: ClosedRange<Int>

    init(_ name: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double, neutral: Double, digits: ClosedRange<Int> = 2 ... 6) {
        label = LocalizedStringKey(name)
        self.name = name
        _value = value
        self.range = range
        self.step = step
        self.neutral = neutral
        self.digits = digits
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(label)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                TextField(label, value: $value, format: .number.precision(.fractionLength(digits)))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .font(.callout.weight(.medium))
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 72)
            }
            ScaleSlider(value: $value, range: range, step: step, neutral: neutral, label: name)
        }
    }
}

// MARK: - NumberField

/// A typed value for measurements that have no useful scale.
struct NumberField: View {
    let label: LocalizedStringKey
    @Binding var value: Double
    var digits: ClosedRange<Int> = 0 ... 6

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .foregroundStyle(.secondary)
            TextField(label, value: $value, format: .number.precision(.fractionLength(digits)))
                .labelsHidden()
                .textFieldStyle(.plain)
                .monospacedDigit()
                .padding(.horizontal, 6)
                .frame(height: 22)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
        }
    }
}

// MARK: - NodeSection

/// Settings that most photos never need, folded away until asked for.
struct NodeSection<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    @Environment(\.keepsGraphView) private var keepsGraphView
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                // The node is about to change height; the graph should not zoom away from the pointer
                keepsGraphView.wrappedValue = true
                isExpanded.toggle()
            } label: {
                HStack {
                    Text(title)
                        .fontWeight(.medium)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .frame(height: 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? Text("Expanded") : Text("Collapsed"))

            if isExpanded { content }
        }
        .overlay(alignment: .top) {
            Rectangle().fill(.quaternary).frame(height: 1).offset(y: -4)
        }
    }
}

extension EnvironmentValues {
    /// True once the graph should stop fitting itself to its nodes
    @Entry var keepsGraphView: Binding<Bool> = .constant(false)
}

extension View {
    /// Shared look of the controls inside a node
    func nodeControls() -> some View {
        font(.caption)
            .toggleStyle(.checkbox)
            .controlSize(.small)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Explanations wrap instead of being cut off
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
    }
}
