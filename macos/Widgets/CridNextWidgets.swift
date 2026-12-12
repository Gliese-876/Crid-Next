import SwiftUI
import WidgetKit

enum ScheduleWidgetMode: String, Sendable {
    case week, today, next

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

    func contentMode(for family: WidgetFamily) -> Self {
        self == .today && family == .systemLarge ? .week : self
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
            WeekWidgetView(week: week, now: entry.date, family: family)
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

struct WidgetCourseCard<Details: View>: View {
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.colorSchemeContrast) private var contrast

    let lesson: WidgetClass
    var isInClass = false
    var inset: CGFloat = 5
    var verticalInset: CGFloat = 2
    @ViewBuilder let details: () -> Details

    var body: some View {
        let fullColor = mode == .fullColor
        let tint = fullColor ? CourseColor.tint(lesson.color, position: lesson.id.courseIndex) : Color.primary
        let shape = RoundedRectangle(cornerRadius: 4)
        let backgroundOpacity = isInClass ? (fullColor ? CourseEmphasis.fillOpacity : 0.19)
            : (fullColor ? 0.10 : 0.07)
        HStack(spacing: inset < 2 ? 1 : 3) {
            // In Clear and Tinted the system maps every course to the same
            // color. Reserve the leading marker for classes happening now.
            if fullColor || isInClass {
                Capsule()
                    .fill(tint)
                    .frame(width: isInClass ? 4 : 2)
                    .widgetAccentable()
                    .accessibilityHidden(true)
            }
            details()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .padding(.horizontal, inset)
        .padding(.vertical, verticalInset)
        .background(shape.fill(tint.opacity(backgroundOpacity)))
        .overlay {
            if isInClass {
                shape
                    .strokeBorder(Color.primary.opacity(0.92), lineWidth: contrast == .increased ? 2 : CourseEmphasis.outline)
                    .widgetAccentable()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isInClass ? Text("In Class, \(lesson.accessibilityLabel)") : Text(verbatim: lesson.accessibilityLabel))
        .privacySensitive()
    }
}

private extension WidgetClass {
    var accessibilityLabel: String {
        [name, timeRange, location].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
