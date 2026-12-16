import SwiftUI
import WidgetKit
import AppIntents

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
        case .today: "See today's classes in order, with their times and rooms."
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
    var body: some WidgetConfiguration { ScheduleWidgetMode.week.configuration(WeekConfiguration.self) }
}

private struct TodayScheduleWidget: Widget {
    var body: some WidgetConfiguration { ScheduleWidgetMode.today.configuration(ScheduleConfiguration.self) }
}

private struct NextScheduleWidget: Widget {
    var body: some WidgetConfiguration { ScheduleWidgetMode.next.configuration(ScheduleConfiguration.self) }
}

enum WidgetAppearance: String, AppEnum {
    case automatic, app, light, dark

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Appearance"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .automatic: "Follow System", .app: "Follow App", .light: "Light", .dark: "Dark"
    ]
}

protocol ScheduleOptions {
    var appearance: WidgetAppearance { get }
    var layout: WeekLayout { get }
}

struct ScheduleConfiguration: WidgetConfigurationIntent, ScheduleOptions {
    static let title: LocalizedStringResource = "Timetable Appearance"
    @Parameter(title: "Appearance", default: .automatic)
    var appearance: WidgetAppearance

    var layout: WeekLayout { .automatic }
}

// Today also supports .systemLarge, so the family alone cannot identify a week widget.
struct WeekConfiguration: WidgetConfigurationIntent, ScheduleOptions {
    static let title: LocalizedStringResource = "Week Timetable"
    @Parameter(title: "Appearance", default: .automatic)
    var appearance: WidgetAppearance
    @Parameter(title: "Layout", default: .automatic)
    var layout: WeekLayout
}

extension ScheduleOptions {
    func effective(_ source: WidgetInterface) -> WidgetInterface {
        var result = source
        switch appearance {
        case .automatic: result.appearance = .system
        case .app: break
        case .light: result.appearance = .light
        case .dark: result.appearance = .dark
        }
        return result
    }
}

struct ScheduleWidgetTimeline<Options: WidgetConfigurationIntent & ScheduleOptions>: AppIntentTimelineProvider {
    let mode: ScheduleWidgetMode

    func placeholder(in context: Context) -> ScheduleWidgetEntry {
        .sample(for: mode)
    }

    func snapshot(for configuration: Options, in context: Context) async -> ScheduleWidgetEntry {
        if context.isPreview {
            var entry = ScheduleWidgetEntry.sample(for: mode)
            entry.interface = configuration.effective(entry.interface)
            entry.weekLayout = configuration.layout
            return entry
        }
        let now = Date()
        do {
            guard let active = try TimetableStorage.loadActive() else {
                return ScheduleWidgetEntry(date: now, content: .missingTimetable)
            }
            let source = WidgetSchedule(timetable: active.timetable, holidays: active.holidays)
            var entry = source.snapshot(for: mode, at: now)
            entry.interface = configuration.effective(active.interface)
            entry.weekLayout = configuration.layout
            return entry
        } catch {
            return ScheduleWidgetEntry(date: now, content: .unavailable)
        }
    }

    func timeline(for configuration: Options, in context: Context) async -> Timeline<ScheduleWidgetEntry> {
        let now = Date()
        do {
            guard let active = try TimetableStorage.loadActive() else {
                return Timeline(entries: [ScheduleWidgetEntry(date: now, content: .missingTimetable)], policy: .never)
            }
            let source = WidgetSchedule(timetable: active.timetable, holidays: active.holidays)
            let timeline = source.timeline(for: mode, at: now)
            let settings = configuration.effective(active.interface)
            let layout = configuration.layout
            let entries = timeline.entries.map { item -> ScheduleWidgetEntry in
                var entry = item
                entry.interface = settings
                entry.weekLayout = layout
                return entry
            }
            return Timeline(entries: entries, policy: timeline.policy)
        } catch {
            let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now))
            return Timeline(entries: [ScheduleWidgetEntry(date: now, content: .unavailable)],
                            policy: tomorrow.map { .after($0) } ?? .never)
        }
    }
}

private extension ScheduleWidgetMode {
    @MainActor func configuration<Options: WidgetConfigurationIntent & ScheduleOptions>(
        _ intent: Options.Type
    ) -> some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: intent, provider: ScheduleWidgetTimeline<Options>(mode: self)) { entry in
            ScheduleWidgetView(mode: self, entry: entry)
        }
        .configurationDisplayName(title)
        .description(description)
        .supportedFamilies(families)
        .containerBackgroundRemovable(true)
    }
}

struct ScheduleWidgetView: View {
    @Environment(\.widgetRenderingMode) private var modeStyle
    @Environment(\.colorScheme) private var scheme
    let mode: ScheduleWidgetMode
    let entry: ScheduleWidgetEntry

    private var appearance: ColorScheme {
        guard modeStyle == .fullColor else { return scheme }
        switch entry.interface.appearance {
        case .system: return scheme
        case .dark: return .dark
        case .light: return .light
        }
    }

    var body: some View {
        content
            .containerBackground(for: .widget) {
                if modeStyle == .fullColor, case .next(let state) = entry.content, let lesson = state.lesson {
                    Color(widgetRGB: lesson.tone(dark: appearance == .dark, active: state.isInClass).fill)
                } else {
                    Color(widgetRGB: appearance == .dark ? 0x1E2024 : 0xF9F9FB)
                }
            }
            .widgetURL(destination)
            .environment(\.colorScheme, appearance)
            .environment(\.locale, entry.interface.language.locale)
    }

    private var destination: URL? {
        switch entry.content {
        case .next(let state):
            if let start = state.lesson?.start { return WidgetDay.url(start) }
            return URL(string: "crid-next-mac://today")
        case .today: return URL(string: "crid-next-mac://today")
        default: return URL(string: "crid-next-mac://timetable")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch entry.content {
        case .week(let week):
            WeekWidgetView(week: week, now: entry.date, layout: entry.weekLayout)
        case .today(let day):
            TodayWidgetView(day: day, now: entry.date)
        case .next(let state):
            NextClassWidgetView(state: state)
        case .missingTimetable:
            WidgetMessage(title: mode.title, detail: "Add a timetable in Crid Next.",
                          symbol: "calendar.badge.plus")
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
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 25, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.tint)
                .widgetAccentable()
                .accessibilityHidden(true)
                .padding(.bottom, 3)
            Text(title).font(.headline)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

extension WidgetDay {
    static func url(_ date: Date) -> URL {
        let value = ScheduleDate.format(date, calendar: ScheduleDate.calendar(in: .current))
        return URL(string: "crid-next-mac://today?date=\(value)")!
    }
}

extension WidgetClass {
    private var spokenDetails: String {
        [name, timeRange, location].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    func tone(dark: Bool, active: Bool) -> CourseTone {
        CourseTone(color: color, index: id.courseIndex, exam: isExam, dark: dark, active: active)
    }

    func spoken(at now: Date) -> Text { spoken(active: isInClass(at: now)) }

    func spoken(active: Bool) -> Text {
        if isExam {
            return active ? Text("Exam in progress, \(spokenDetails)") : Text("Exam, \(spokenDetails)")
        }
        if active { return Text("In Class, \(spokenDetails)") }
        if isMakeup { return Text("Make-up, \(spokenDetails)") }
        return Text(verbatim: spokenDetails)
    }
}

extension Color {
    init(widgetRGB rgb: UInt32) {
        self.init(.sRGB, red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255,
                  blue: Double(rgb & 255) / 255)
    }
}

struct WidgetEventSymbol: View {
    let lesson: WidgetClass

    var body: some View {
        if lesson.isExam || lesson.isMakeup {
            Image(systemName: lesson.isExam ? "pencil.and.list.clipboard" : "arrow.triangle.2.circlepath")
                .imageScale(.small).accessibilityHidden(true)
        }
    }
}

struct WidgetEvent<Content: View>: View {
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.colorScheme) private var scheme
    @Environment(\.showsWidgetContainerBackground) private var backed
    let lesson: WidgetClass
    let now: Date
    let inset: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        let active = lesson.isInClass(at: now)
        let full = mode == .fullColor && backed
        let tone = lesson.tone(dark: scheme == .dark, active: active)
        let fill = full ? Color(widgetRGB: tone.fill) : Color.primary.opacity(active ? 0.22 : 0.07)
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, inset)
            .foregroundStyle(full ? Color(widgetRGB: tone.ink) : .primary)
            .background(fill, in: .rect(cornerRadius: inset + 2, style: .continuous))
            .widgetAccentable(active)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(lesson.spoken(at: now))
            .privacySensitive()
    }
}

struct WidgetTime: View {
    let lesson: WidgetClass

    var body: some View {
        Text(verbatim: lesson.timeRange).monospacedDigit().lineLimit(1).minimumScaleFactor(0.85)
    }
}

struct WidgetLiveState: View {
    let lesson: WidgetClass

    var body: some View {
        HStack(spacing: 4) {
            Circle().frame(width: 5, height: 5)
            Text(lesson.isExam ? LocalizedStringKey("In Progress") : "In Class")
                .font(.caption.weight(.semibold)).lineLimit(1)
        }
        .widgetAccentable()
    }
}
