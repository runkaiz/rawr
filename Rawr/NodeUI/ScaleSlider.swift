import SwiftUI

// MARK: - ScaleSlider

/// A ruled scale, like the exposure scale on a camera. The bar grows from the neutral value,
/// so how far a setting has been pushed, and which way, reads at a glance.
struct ScaleSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let neutral: Double
    let label: String

    @FocusState private var isFocused: Bool
    @State private var isDragging = false

    private let inset: CGFloat = 2

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            Canvas { context, size in
                let baseline = size.height - 1

                for index in 0 ... intervals {
                    let x = position(CGFloat(index) / CGFloat(intervals), in: size.width)
                    let isMajor = index % 5 == 0
                    let height: CGFloat = isMajor ? 8 : 4
                    context.fill(
                        Path(CGRect(x: x - 0.5, y: baseline - height, width: 1, height: height)),
                        with: .color(.white.opacity(isMajor ? 0.45 : 0.22))
                    )
                }

                let origin = position(fraction(neutral), in: size.width)
                let pointer = position(fraction(value), in: size.width)
                context.fill(
                    Path(CGRect(x: min(origin, pointer), y: baseline - 3, width: abs(pointer - origin), height: 3)),
                    with: .style(.tint)
                )
                context.fill(
                    Path(roundedRect: CGRect(x: pointer - 1.5, y: 0, width: 3, height: size.height), cornerRadius: 1.5),
                    with: isDragging || isFocused ? .color(.white) : .style(.tint)
                )
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        // Without a width, mid-layout, any drag would read as the lowest value
                        guard width > inset * 2 else { return }
                        isDragging = true
                        isFocused = true
                        let fraction = (drag.location.x - inset) / (width - inset * 2)
                        set(range.lowerBound + Double(fraction) * (range.upperBound - range.lowerBound))
                    }
                    .onEnded { _ in isDragging = false }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { set(neutral) })
        }
        .frame(height: 18)
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onKeyPress(.leftArrow) { set(value - step); return .handled }
        .onKeyPress(.rightArrow) { set(value + step); return .handled }
        .help("Drag to adjust, double-click to reset")
        .accessibilityRepresentation {
            Slider(value: $value, in: range, step: step) { Text(label) }
        }
    }

    /// Whole steps when they fit, otherwise 25 even marks
    private var intervals: Int {
        let steps = Int(((range.upperBound - range.lowerBound) / step).rounded())
        return steps <= 25 ? steps : (steps % 20 == 0 ? 20 : 25)
    }

    private func fraction(_ value: Double) -> CGFloat {
        CGFloat((min(range.upperBound, max(range.lowerBound, value)) - range.lowerBound) / (range.upperBound - range.lowerBound))
    }

    private func position(_ fraction: CGFloat, in width: CGFloat) -> CGFloat {
        inset + fraction * (width - inset * 2)
    }

    private func set(_ newValue: Double) {
        let stepped = range.lowerBound + ((newValue - range.lowerBound) / step).rounded() * step
        // Clears binary noise such as 0.6000000000000001 before it reaches the document
        let clean = (min(range.upperBound, max(range.lowerBound, stepped)) * 1000).rounded() / 1000
        if clean != value { value = clean }
    }
}
