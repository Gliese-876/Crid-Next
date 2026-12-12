import SwiftUI

enum CourseColor {
    private static let standard: [Color] = [.blue, .teal, .indigo, .orange, .purple, .mint, .pink, .cyan]

    static func tint(_ argb: Int32, position: Int) -> Color {
        guard argb != 0 else { return standard[position % standard.count] }
        let bits = UInt32(bitPattern: argb)
        return Color(red: Double((bits >> 16) & 255) / 255,
                     green: Double((bits >> 8) & 255) / 255, blue: Double(bits & 255) / 255)
    }
}

/// Keep the outline visible even when the system removes the course colors.
enum CourseEmphasis {
    static let outline: CGFloat = 1.5
    static let fillOpacity = 0.30
}

struct InClassBadge: View {
    var body: some View {
        Label("In Class", systemImage: "book.fill")
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(.primary.opacity(0.10), in: .capsule)
    }
}
