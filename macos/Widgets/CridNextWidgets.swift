import SwiftUI
import WidgetKit

extension ScheduleWidgetMode {
    var kind: String { "cn.crid.next.macos.\(rawValue)" }

    var title: LocalizedStringKey {
        switch self {
        case .week: "Week Timetable"
        case .today: "Today's Classes"
        case .next: "Next Class"
        }
    }

    var description: LocalizedStringKey {
        switch self {
        case .week: "See all seven days of your active timetable."
        case .today: "Medium shows today's classes. Large shows the full week."
        case .next: "See the current or next class, including its time and room."
        }
    }

    var families: [WidgetFamily] {
        switch self {
        case .week: [.systemLarge, .systemExtraLarge]
        case .today: [.systemMedium, .systemLarge]
        case .next: [.systemSmall, .systemMedium]
        }
    }
}

@main
struct CridNextWidgets: WidgetBundle {
    var body: some Widget {
        WeekScheduleWidget()
        TodayScheduleWidget()
        NextScheduleWidget()
    }
}

private struct WeekScheduleWidget: Widget {
    var body: some WidgetConfiguration { ScheduleWidgetMode.week.configuration }
}

private struct TodayScheduleWidget: Widget {
    var body: some WidgetConfiguration { ScheduleWidgetMode.today.configuration }
}

private struct NextScheduleWidget: Widget {
    var body: some WidgetConfiguration { ScheduleWidgetMode.next.configuration }
}

private extension ScheduleWidgetMode {
    @MainActor var configuration: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ScheduleWidgetTimeline(mode: self)) { entry in
            ScheduleWidgetView(mode: self, entry: entry)
        }
        .configurationDisplayName(title)
        .description(description)
        .supportedFamilies(families)
        .containerBackgroundRemovable(true)
    }
}

struct ScheduleWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let mode: ScheduleWidgetMode
    let entry: ScheduleWidgetEntry

    var body: some View {
        content
            .containerBackground(for: .widget) {
                Color(nsColor: .windowBackgroundColor)
            }
            .widgetURL(URL(string: "crid-next-mac://timetable"))
    }

    @ViewBuilder
    private var content: some View {
        switch entry.content {
        case .week(let week):
            WeekWidgetView(week: week, now: entry.date)
        case .today(let day):
            TodayWidgetView(day: day, now: entry.date)
        case .next(let state):
            NextClassWidgetView(state: state)
        case .missingTimetable:
            WidgetMessage(title: mode.contentMode(for: family).title, detail: "Add a timetable in Crid Next.", symbol: "calendar.badge.plus")
        case .unavailable:
            WidgetMessage(title: "Timetable Unavailable", detail: "Open Crid Next to check your timetable.", symbol: "calendar.badge.exclamationmark")
        }
    }
}

struct WidgetMessage: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Image(systemName: symbol)
                .font(.title3)
                .widgetAccentable()
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct WidgetBadge: View {
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.accessibilityShowBorders) private var showBorders
    @Environment(\.colorSchemeContrast) private var contrast
    let title: LocalizedStringKey

    var body: some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background {
                if mode == .fullColor { Capsule().fill(Color.accentColor.opacity(0.14)) }
            }
            .overlay {
                if mode != .fullColor || showBorders || contrast == .increased {
                    Capsule().strokeBorder(.primary, lineWidth: 1)
                }
            }
            .widgetAccentable()
    }
}

struct WidgetEventBadge: View {
    @Environment(\.widgetRenderingMode) private var mode
    let exam: Bool
    var compact = false

    private var label: LocalizedStringKey { exam ? "Exam" : "Make-up" }
    private var shortLabel: LocalizedStringKey { exam ? "EX" : "↪" }

    var body: some View {
        let ink = exam ? Color(red: 0.28, green: 0.15, blue: 0) : Color(red: 0, green: 0.22, blue: 0.18)
        let fill = exam ? Color(red: 1, green: 0.88, blue: 0.64) : Color(red: 0.73, green: 0.93, blue: 0.87)
        Text(compact ? shortLabel : label)
            .font(.system(size: compact ? 8 : 10, weight: .bold))
            .fixedSize()
            .padding(.horizontal, compact ? 2 : 4)
            .padding(.vertical, 1)
            .foregroundStyle(mode == .fullColor ? ink : Color.primary)
            .background {
                if mode == .fullColor {
                    Capsule().fill(fill)
                } else {
                    Capsule().strokeBorder(.primary, lineWidth: 1)
                }
            }
            .accessibilityLabel(Text(label))
            .widgetAccentable()
    }
}

struct WidgetExamDots: View {
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        let ink = mode == .fullColor ? Color(red: 0.71, green: 0.41, blue: 0) : .primary
        Canvas { context, size in
            var pattern = Path()
            for row in 0..<Int(ceil(size.height / 9)) {
                for column in 0..<Int(ceil(size.width / 11)) {
                    let x = CGFloat(column * 11) + (row.isMultiple(of: 2) ? 2 : 7.5)
                    let y = CGFloat(row * 9) + 3
                    pattern.addEllipse(in: CGRect(x: x, y: y, width: 2.2, height: 2.2))
                }
            }
            context.fill(pattern, with: .color(ink.opacity(0.26)))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct WidgetCourseCard<Details: View>: View {
    enum Badge { case regular, compact, inline }

    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityShowBorders) private var showBorders

    let lesson: WidgetClass
    var isInClass = false
    var inset: CGFloat = 5
    var verticalInset: CGFloat = 2
    var badge: Badge = .regular
    @ViewBuilder let details: () -> Details

    var body: some View {
        let tint = mode == .fullColor ? lesson.swatch : Color.primary
        let shape = RoundedRectangle(cornerRadius: inset + 2, style: .continuous)
        let needsBorder = showBorders || contrast == .increased
        HStack(spacing: badge == .regular ? 3 : 2) {
            if lesson.isExam || lesson.isMakeup {
                if badge != .inline { WidgetEventBadge(exam: lesson.isExam, compact: badge == .compact) }
            } else if mode == .fullColor || isInClass {
                Capsule()
                    .fill(tint)
                    .frame(width: isInClass && badge == .regular ? 4 : 2)
                    .widgetAccentable()
                    .accessibilityHidden(true)
            }
            details()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .padding(.horizontal, inset)
        .padding(.vertical, verticalInset)
        .background {
            // In clear and tinted appearances the system supplies the glass behind the text.
            if mode == .fullColor {
                shape.fill(tint.opacity(isInClass ? 0.24 : 0.12))
            }
            if lesson.isExam { WidgetExamDots().clipShape(shape) }
        }
        .overlay {
            if isInClass || needsBorder {
                shape
                    .strokeBorder(Color.primary.opacity(isInClass ? 1 : 0.62), lineWidth: isInClass ? (needsBorder ? 2.5 : 1.5) : 0.75)
                    .widgetAccentable()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .privacySensitive()
    }

    private var accessibilityLabel: Text {
        if !isInClass { return Text(verbatim: lesson.accessibilityLabel) }
        return lesson.isExam ? Text("In Progress, \(lesson.accessibilityLabel)") : Text("In Class, \(lesson.accessibilityLabel)")
    }
}

private extension WidgetClass {
    static let defaultSwatches: [Color] = [.blue, .teal, .indigo, .orange, .purple, .mint, .pink, .cyan]

    var accessibilityLabel: String {
        let status = isExam ? String(localized: "Exam") : isMakeup ? String(localized: "Make-up") : ""
        return [status, name, timeRange, location]
            .filter { !$0.isEmpty }.joined(separator: ", ")
    }

    var swatch: Color {
        guard color != 0 else { return Self.defaultSwatches[id.courseIndex % Self.defaultSwatches.count] }
        let argb = UInt32(bitPattern: color)
        return Color(red: Double((argb >> 16) & 255) / 255, green: Double((argb >> 8) & 255) / 255,
                     blue: Double(argb & 255) / 255)
    }
}
