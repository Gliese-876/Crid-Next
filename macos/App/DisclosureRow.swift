import SwiftUI

/// The disclosure label, chevron and intervening space are one keyboard-focusable button.
/// Controls in the expanded content remain independent targets.
struct DisclosureRow<Label: View>: View {
    @Binding var expanded: Bool
    var symbolWidth: CGFloat = 12
    var symbolColor: Color = .secondary
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button { update(!expanded) } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(symbolColor)
                    .frame(width: symbolWidth, height: 18)
                    .rotationEffect(.degrees(expanded ? 90 : 0))
                    .accessibilityHidden(true)
                label()
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(expanded ? Text("Expanded") : Text("Collapsed"))
        .onKeyPress(.rightArrow) { update(true); return .handled }
        .onKeyPress(.leftArrow) { update(false); return .handled }
    }

    private func update(_ value: Bool) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) { expanded = value }
    }
}

struct FullRowDisclosureStyle: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            DisclosureRow(expanded: configuration.$isExpanded) { configuration.label }
            if configuration.isExpanded {
                configuration.content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 20)
            }
        }
    }
}
