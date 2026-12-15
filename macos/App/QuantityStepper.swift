import SwiftUI

/// The form positions the label and the whole control. The value, unit and
/// arrows stay together even when the form has extra horizontal space.
struct QuantityStepper: View {
    let title: LocalizedStringKey
    @Binding var value: Int
    let range: ClosedRange<Int>
    let unit: LocalizedStringKey

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                TextField(title, value: $value, format: .number.grouping(.never))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: 54)
                    .accessibilityLabel(Text("\(Text(title)) (\(Text(unit)))"))
                Text(unit).foregroundStyle(.secondary).accessibilityHidden(true)
                Stepper(title, value: $value, in: range)
                    .labelsHidden()
                    .accessibilityValue(Text("\(value) \(Text(unit))"))
            }
            .fixedSize()
        }
    }
}
