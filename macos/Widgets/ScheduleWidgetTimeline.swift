import Foundation
import WidgetKit

struct WidgetClass: Identifiable, ClassInterval {
    struct ID: Hashable {
        let courseIndex: Int
        let lessonIndex: Int
    }

    let id: ID
    let name: String
    let location: String
    let color: Int32
    let start: Date
    let end: Date
    let startMinute: Int
    let endMinute: Int

    var timeRange: String {
        "\(ScheduleTime.format(startMinute))–\(ScheduleTime.format(endMinute))"
    }

    // The widget projection contains only lessons that take place.
    var isCancelled: Bool { false }
}

extension WidgetClass {
    init(_ lesson: ScheduledLesson) {
        self.init(
            id: ID(courseIndex: lesson.courseIndex, lessonIndex: lesson.lessonIndex),
            name: lesson.courseName,
            location: String(lesson.lesson.location.prefix(160)),
            color: lesson.color,
            start: lesson.start,
            end: lesson.end,
            startMinute: lesson.startMinute,
            endMinute: lesson.endMinute
        )
    }
}

struct WidgetDay: Identifiable {
    let date: Date
    let classes: [WidgetClass]
    let classCount: Int
    var holiday: ChineseHoliday?

    var id: Date { date }

    func visibleClasses(maximum: Int, at now: Date) -> [WidgetClass] {
        guard maximum > 0 else { return [] }
        guard classes.count > maximum else { return classes }
        // Keep the first classes in chronological order but reserve space
        // for every running lesson, including overlaps late in the day.
        var spare = maximum
        for lesson in classes where lesson.isInClass(at: now) {
            spare -= 1
            if spare == 0 { break }
        }
        var visible: [WidgetClass] = []
        visible.reserveCapacity(maximum)
        for lesson in classes {
            if !lesson.isInClass(at: now) {
                guard spare > 0 else { continue }
                spare -= 1
            }
            visible.append(lesson)
            if visible.count == maximum { break }
        }
        return visible
    }
}

struct WidgetWeek {
    let name: String
    let number: Int?
    let days: [WidgetDay]
}

enum NextClassState {
    case inClass(WidgetClass)
    case upcoming(WidgetClass)
    case empty

    var lesson: WidgetClass? {
        switch self {
        case .inClass(let lesson), .upcoming(let lesson): lesson
        case .empty: nil
        }
    }

    var isInClass: Bool {
        if case .inClass = self { return true }
        return false
    }
}

struct ScheduleWidgetEntry: TimelineEntry {
    enum Content {
        case week(WidgetWeek)
        case today(WidgetDay)
        case next(NextClassState)
        case missingTimetable
        case unavailable
    }

    let date: Date
    let content: Content
}

struct ScheduleWidgetTimeline: TimelineProvider {
    let mode: ScheduleWidgetMode

    func placeholder(in context: Context) -> ScheduleWidgetEntry {
        .sample(for: mode.contentMode(for: context.family))
    }

    func getSnapshot(in context: Context, completion: @escaping (ScheduleWidgetEntry) -> Void) {
        let now = Date()
        let contentMode = mode.contentMode(for: context.family)
        do {
            guard let active = try TimetableStorage.loadActive() else {
                completion(context.isPreview ? .sample(for: contentMode, at: now)
                           : ScheduleWidgetEntry(date: now, content: .missingTimetable))
                return
            }
            let schedule = WidgetSchedule(timetable: active.timetable, holidays: active.holidays)
            completion(schedule.snapshot(for: contentMode, at: now))
        } catch {
            completion(context.isPreview ? .sample(for: contentMode, at: now)
                       : ScheduleWidgetEntry(date: now, content: .unavailable))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ScheduleWidgetEntry>) -> Void) {
        let now = Date()
        let contentMode = mode.contentMode(for: context.family)
        do {
            guard let active = try TimetableStorage.loadActive() else {
                // The app requests a reload after saving or activating a timetable.
                completion(Timeline(entries: [ScheduleWidgetEntry(date: now, content: .missingTimetable)], policy: .never))
                return
            }
            completion(WidgetSchedule(timetable: active.timetable, holidays: active.holidays).timeline(for: contentMode, at: now))
        } catch {
            let day = Calendar.current.startOfDay(for: now)
            let retry = Calendar.current.date(byAdding: .day, value: 1, to: day)
            completion(Timeline(
                entries: [ScheduleWidgetEntry(date: now, content: .unavailable)],
                policy: retry.map { .after($0) } ?? .never
            ))
        }
    }
}

/// The projection keeps display fields only. A full course graph never becomes a timeline entry.
struct WidgetSchedule {
    private let name: String
    private let engine: ScheduleEngine

    init(timetable: SavedTimetable, timeZone: TimeZone = .current, holidays: HolidaySettings = HolidaySettings()) {
        name = timetable.plan.name
        engine = ScheduleEngine(timetable: timetable, timeZone: timeZone, holidays: holidays)
    }

    func snapshot(for mode: ScheduleWidgetMode, at now: Date) -> ScheduleWidgetEntry {
        let content: ScheduleWidgetEntry.Content = switch mode {
        case .week: .week(week(starting: engine.weekStart(containing: now)))
        case .today: .today(day(engine.calendar.startOfDay(for: now)))
        case .next: .next(nextClass(at: now, among: engine.lessons(on: now)) { engine.nextLesson(after: now) })
        }
        return ScheduleWidgetEntry(date: now, content: content)
    }

    func timeline(for mode: ScheduleWidgetMode, at now: Date) -> Timeline<ScheduleWidgetEntry> {
        switch mode {
        case .week: weekTimeline(at: now)
        case .today: todayTimeline(at: now)
        case .next: nextTimeline(at: now)
        }
    }

    private func day(_ date: Date) -> WidgetDay {
        let all = engine.lessons(on: date)
        return WidgetDay(date: date, classes: all.map(WidgetClass.init), classCount: all.count,
                         holiday: engine.dayStatus(on: date).holiday)
    }

    private func week(starting start: Date) -> WidgetWeek {
        let days = (0..<7).compactMap { addingDays($0, to: start) }
        let number = days.lazy.compactMap { engine.weekNumber(on: $0) }.first
        // Keep every lightweight weekly record so a running lesson can take a visible slot on a packed day.
        return WidgetWeek(name: name, number: number, days: days.map(day))
    }

    private func weekTimeline(at now: Date) -> Timeline<ScheduleWidgetEntry> {
        guard let window = boundaryWindow(at: now) else {
            return Timeline(entries: [snapshot(for: .week, at: now)], policy: .never)
        }
        var weeks: [Date: WidgetWeek] = [:]
        let entries = window.entryDates.map { date in
            let start = engine.weekStart(containing: date)
            let schedule = weeks[start] ?? week(starting: start)
            weeks[start] = schedule
            return ScheduleWidgetEntry(date: date, content: .week(schedule))
        }
        return Timeline(entries: entries, policy: .after(window.reload))
    }

    private func todayTimeline(at now: Date) -> Timeline<ScheduleWidgetEntry> {
        guard let window = boundaryWindow(at: now) else {
            return Timeline(entries: [snapshot(for: .today, at: now)], policy: .never)
        }
        var days: [Date: WidgetDay] = [:]
        let entries = window.entryDates.map { date in
            let start = engine.calendar.startOfDay(for: date)
            let schedule = days[start] ?? day(start)
            days[start] = schedule
            return ScheduleWidgetEntry(date: date, content: .today(schedule))
        }
        return Timeline(entries: entries, policy: .after(window.reload))
    }

    private func nextTimeline(at now: Date) -> Timeline<ScheduleWidgetEntry> {
        guard let window = boundaryWindow(at: now) else {
            return Timeline(entries: [snapshot(for: .next, at: now)], policy: .never)
        }
        // Resolve the first later lesson once, including one starting exactly at the rollover.
        let following = engine.nextLesson(after: window.rollover.addingTimeInterval(-1))
        let entries = window.entryDates.map { date in
            let state = nextClass(at: date, among: window.lessons) { following }
            return ScheduleWidgetEntry(date: date, content: .next(state))
        }
        let finished = !window.isTruncated && following == nil
        return Timeline(entries: entries, policy: finished ? .never : .after(window.reload))
    }

    private func nextClass(at date: Date, among lessons: [ScheduledLesson],
                           fallback: () -> ScheduledLesson?) -> NextClassState {
        if let current = lessons.first(where: { $0.isInClass(at: date) }) {
            return .inClass(WidgetClass(current))
        }
        guard let next = lessons.first(where: { $0.start > date }) ?? fallback() else { return .empty }
        let lesson = WidgetClass(next)
        return lesson.isInClass(at: date) ? .inClass(lesson) : .upcoming(lesson)
    }

    private struct BoundaryWindow {
        let lessons: [ScheduledLesson]
        let entryDates: [Date]
        let rollover: Date
        let reload: Date
        let isTruncated: Bool
    }

    private func boundaryWindow(at now: Date) -> BoundaryWindow? {
        let today = engine.calendar.startOfDay(for: now)
        guard let tomorrow = addingDays(1, to: today), let rollover = addingDays(2, to: today) else { return nil }
        let lessons = engine.lessons(on: today) + engine.lessons(on: tomorrow)
        var dates: Set<Date> = [tomorrow, rollover]
        for lesson in lessons {
            if lesson.start > now { dates.insert(lesson.start) }
            if lesson.end > now { dates.insert(lesson.end) }
        }
        // Most timetables fit two complete days. Reload at the last retained boundary on a very dense day.
        let capacity = 63
        let entryDates = [now] + dates.sorted().prefix(capacity)
        let isTruncated = dates.count > capacity
        let reload = isTruncated ? (entryDates.last ?? rollover) : rollover
        return BoundaryWindow(lessons: lessons, entryDates: entryDates, rollover: rollover,
                              reload: reload, isTruncated: isTruncated)
    }

    private func addingDays(_ count: Int, to date: Date) -> Date? {
        let calendar = engine.calendar
        let midnight = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: count, to: midnight).map(calendar.startOfDay(for:))
    }
}

extension ScheduleWidgetEntry {
    static func sample(for mode: ScheduleWidgetMode, at date: Date = .now) -> ScheduleWidgetEntry {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        let today = calendar.startOfDay(for: date)
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? today

        let subjects: [String] = [
            String(localized: "Mathematics"), String(localized: "Design Studio"),
            String(localized: "Physics"), String(localized: "Computer Science"),
            String(localized: "Reading Seminar"), String(localized: "History")
        ]
        func sampleClass(_ index: Int, minute: Int, date: Date) -> WidgetClass {
            let start = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: date) ?? date
            return WidgetClass(
                id: .init(courseIndex: index, lessonIndex: 0), name: subjects[index], location: "B\(201 + index)",
                color: 0, start: start, end: start.addingTimeInterval(45 * 60),
                startMinute: minute, endMinute: minute + 45
            )
        }

        let content: Content
        switch mode {
        case .week:
            let slots = [[0, 1, 3], [2, 4], [3, 2, 5], [1, 0], [4, 5, 2], [], [4]]
            let days = slots.enumerated().compactMap { index, subjects -> WidgetDay? in
                guard let day = calendar.date(byAdding: .day, value: index, to: weekStart) else { return nil }
                let classes = subjects.enumerated().map { sampleClass($1, minute: 480 + 135 * $0, date: day) }
                return WidgetDay(date: day, classes: classes, classCount: classes.count)
            }
            content = .week(WidgetWeek(name: String(localized: "Sample Timetable"), number: 5, days: days))
        case .today:
            let classes = [sampleClass(0, minute: 480, date: today), sampleClass(1, minute: 615, date: today),
                           sampleClass(2, minute: 810, date: today), sampleClass(5, minute: 925, date: today)]
            content = .today(WidgetDay(date: today, classes: classes, classCount: classes.count))
        case .next:
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
            content = .next(.upcoming(sampleClass(2, minute: 600, date: tomorrow)))
        }
        return ScheduleWidgetEntry(date: date, content: content)
    }
}
