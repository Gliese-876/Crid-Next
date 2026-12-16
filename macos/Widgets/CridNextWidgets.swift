import SwiftUI
import WidgetKit
import AppIntents

extension ScheduleWidgetMode {
    var kind: String { "cn.crid.next.macos.\(rawValue)" }

    var title: LocalizedStringKey {
        switch self {
        case .week: "Week Timetable"
        case .glance: "Week at a Glance"
        case .outlook: "Today & Tomorrow"
        case .free: "Free Time"
        case .weeklyProgress: "Weekly Progress"
        case .month: "Class Calendar"
        case .exam: "Next Exam"
        case .today: "Today's Classes"
        case .next: "Next Class"
        }
    }

    var description: LocalizedStringKey {
        switch self {
        case .week: "See all seven days of your active timetable."
        case .glance: "Compare class counts and spot exam days."
        case .outlook: "Compare two days of classes side by side."
        case .free: "Find each day’s longest opening between 8 AM and 10 PM."
        case .weeklyProgress: "See this week’s progress through classes and exams."
        case .month: "Browse months and select a day to see its classes."
        case .exam: "Count down to the next exam in the coming 30 days."
        case .today: "See today's classes in order, with their times and rooms."
        case .next: "See the current or next class, including its time and room."
        }
    }

    var families: [WidgetFamily] {
        switch self {
        case .week, .month, .free: [.systemLarge, .systemExtraLarge]
        case .glance: [.systemMedium]
        case .outlook: [.systemMedium, .systemExtraLarge]
        case .today: [.systemSmall, .systemMedium, .systemLarge]
        case .next, .weeklyProgress, .exam: [.systemSmall, .systemMedium]
        }
    }
}

@main
struct CridNextWidgets: WidgetBundle {
    var body: some Widget {
        NextScheduleWidget()
        TodayScheduleWidget()
        OutlookScheduleWidget()
        GlanceScheduleWidget()
        WeekScheduleWidget()
        FreeScheduleWidget()
        MonthScheduleWidget()
        ProgressScheduleWidget()
        ExamScheduleWidget()
    }
}

private struct NextScheduleWidget: Widget {
    var body: some WidgetConfiguration { ScheduleWidgetMode.next.configuration(ScheduleConfiguration.self) }
}

private struct TodayScheduleWidget: Widget {
    var body: some WidgetConfiguration { ScheduleWidgetMode.today.configuration(ScheduleConfiguration.self) }
}

private struct OutlookScheduleWidget: Widget {
    var body: some WidgetConfiguration { ScheduleWidgetMode.outlook.configuration(DeskConfiguration.self) }
}

private struct GlanceScheduleWidget: Widget {
    var body: some WidgetConfiguration { ScheduleWidgetMode.glance.configuration(DeskConfiguration.self) }
}

private struct WeekScheduleWidget: Widget {
    var body: some WidgetConfiguration { ScheduleWidgetMode.week.configuration(ScheduleConfiguration.self) }
}

private struct FreeScheduleWidget: Widget {
    var body: some WidgetConfiguration { ScheduleWidgetMode.free.configuration(DeskConfiguration.self) }
}

private struct MonthScheduleWidget: Widget {
    var body: some WidgetConfiguration { ScheduleWidgetMode.month.configuration(DeskConfiguration.self) }
}

private struct ProgressScheduleWidget: Widget {
    var body: some WidgetConfiguration { ScheduleWidgetMode.weeklyProgress.configuration(DeskConfiguration.self) }
}

private struct ExamScheduleWidget: Widget {
    var body: some WidgetConfiguration { ScheduleWidgetMode.exam.configuration(DeskConfiguration.self) }
}

private extension ScheduleWidgetMode {
    @MainActor func configuration<Settings: WidgetPreferences>(_ settings: Settings.Type) -> some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: settings,
                               provider: ScheduleWidgetTimeline<Settings>(mode: self)) { entry in
            ScheduleWidgetView(mode: self, entry: entry)
        }
        .configurationDisplayName(title)
        .description(description)
        .supportedFamilies(families)
        .containerBackgroundRemovable(true)
    }
}

struct ScheduleWidgetTimeline<Settings: WidgetPreferences>: AppIntentTimelineProvider {
    let mode: ScheduleWidgetMode

    private func source(_ timetable: SavedTimetable, _ holidays: HolidaySettings, in context: Context) -> WidgetSchedule {
        var source = WidgetSchedule(timetable: timetable, holidays: holidays)
        if mode == .month {
            let key = BrowseMonth.key(wide: context.family == .systemExtraLarge)
            source.selection = MonthSelection(stored: UserDefaults.standard.string(forKey: key))
        }
        return source
    }

    func placeholder(in context: Context) -> ScheduleWidgetEntry {
        .sample(for: mode)
    }

    func snapshot(for configuration: Settings, in context: Context) async -> ScheduleWidgetEntry {
        if context.isPreview {
            var entry = ScheduleWidgetEntry.sample(for: mode)
            entry.interface = configuration.effective(entry.interface)
            entry.weekLayout = configuration.weekLayout(for: mode)
            return entry
        }
        let now = Date()
        do {
            guard let active = try TimetableStorage.loadActive() else {
                return ScheduleWidgetEntry(date: now, content: .missingTimetable)
            }
            let source = source(active.timetable, active.holidays, in: context)
            var entry = source.snapshot(for: mode, at: now)
            entry.interface = configuration.effective(active.interface)
            entry.weekLayout = configuration.weekLayout(for: mode)
            return entry
        } catch {
            return ScheduleWidgetEntry(date: now, content: .unavailable)
        }
    }

    func timeline(for configuration: Settings, in context: Context) async -> Timeline<ScheduleWidgetEntry> {
        let now = Date()
        do {
            guard let active = try TimetableStorage.loadActive() else {
                return Timeline(entries: [ScheduleWidgetEntry(date: now, content: .missingTimetable)], policy: .never)
            }
            let source = source(active.timetable, active.holidays, in: context)
            let timeline = source.timeline(for: mode, at: now)
            let settings = configuration.effective(active.interface)
            let layout = configuration.weekLayout(for: mode)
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

struct ScheduleWidgetView: View {
    @Environment(\.widgetRenderingMode) private var modeStyle
    @Environment(\.colorScheme) private var scheme
    @Environment(\.showsWidgetContainerBackground) private var backed
    @Environment(\.colorSchemeContrast) private var contrast
    let mode: ScheduleWidgetMode
    let entry: ScheduleWidgetEntry

    private var appearance: ColorScheme {
        guard modeStyle == .fullColor && backed else { return scheme }
        switch entry.interface.appearance {
        case .system: return scheme
        case .dark: return .dark
        case .light: return .light
        }
    }

    var body: some View {
        content
            .containerBackground(for: .widget) {
                WidgetSurface(mode: mode, entry: entry, dark: appearance == .dark)
            }
            .widgetURL(destination)
            .environment(\.deskInk, DeskInk(full: modeStyle == .fullColor && backed,
                                            dark: appearance == .dark, contrast: contrast == .increased))
            .environment(\.colorScheme, appearance)
            .environment(\.locale, entry.interface.language.locale)
    }

    private var destination: URL? {
        switch entry.content {
        case .next(let state):
            if let start = state.lesson?.start { return WidgetDay.url(start) }
            return URL(string: "crid-next-mac://today")
        case .month(let page): return WidgetDay.url(page.selected.date)
        case .exam(let lesson, _): return lesson.map { WidgetDay.url($0.start) } ?? URL(string: "crid-next-mac://timetable")
        case .today, .outlook: return URL(string: "crid-next-mac://today")
        default: return URL(string: "crid-next-mac://timetable")
        }
    }

    @ViewBuilder
    var content: some View {
        switch entry.content {
        case .week(let week):
            switch mode {
            case .weeklyProgress: WeeklyProgressWidgetView(week: week, now: entry.date)
            case .glance: WeekGlanceView(week: week, now: entry.date)
            case .free: FreeTimeView(week: week, now: entry.date)
            default: WeekWidgetView(week: week, now: entry.date, layout: entry.weekLayout)
            }
        case .month(let month):
            MonthWidgetView(page: month, now: entry.date)
        case .outlook(let today, let tomorrow):
            OutlookWidgetView(today: today, tomorrow: tomorrow, now: entry.date)
        case .exam(let exam, let days):
            if let exam {
                ExamWidgetView(exam: exam, daysUntil: days, now: entry.date)
            } else {
                WidgetMessage(title: "Next Exam", detail: "No exams in the next 30 days.", symbol: "checkmark.seal")
            }
        case .today(let day):
            TodayWidgetView(day: day, now: entry.date)
        case .next(let state):
            NextClassWidgetView(state: state, now: entry.date)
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
