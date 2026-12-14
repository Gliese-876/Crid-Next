import Foundation
import WidgetKit

enum ScheduleWidgetMode: String, Sendable {
    case week, today, next

    // Resizing an existing Today widget keeps its kind and desktop position.
    func contentMode(for family: WidgetFamily) -> Self {
        self == .today && family == .systemLarge ? .week : self
    }
}

struct WidgetClass: Identifiable {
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
    var isExam = false
    var isMakeup = false
    var breaks: [Range<Date>] = []
    var isLongBlock = false

    var timeRange: String {
        "\(ScheduleTime.format(startMinute))–\(ScheduleTime.format(endMinute))"
    }

    func isInClass(at date: Date) -> Bool {
        start <= date && date < end && !breaks.contains { $0.contains(date) }
    }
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
            endMinute: lesson.endMinute,
            isExam: lesson.isExam,
            isMakeup: !lesson.isExam && lesson.status == .makeup,
            breaks: lesson.breaks
        )
        if !lesson.isExam, let first = lesson.lesson.startPeriod,
           let last = lesson.joinedThroughPeriod ?? lesson.lesson.endPeriod {
            isLongBlock = last - first >= 2
        }
    }
}

struct WidgetDay: Identifiable {
    let date: Date
    let classes: [WidgetClass]
    var weekNumber: Int?
    var holiday: ChineseHoliday?

    var id: Date { date }
    var classCount: Int { classes.count }

    func activeClass(at now: Date) -> WidgetClass? {
        let active = classes.lazy.filter { $0.isInClass(at: now) }
        return active.first(where: \.isExam) ?? active.first
    }

    func visibleClasses(maximum: Int, at now: Date) -> [WidgetClass] {
        guard classes.count > maximum else { return classes }
        let active = classes.indices.lazy.filter { classes[$0].isInClass(at: now) }
        var selected = Set(active.filter { classes[$0].isExam }.prefix(maximum))
        for index in active {
            if selected.count == maximum { break }
            selected.insert(index)
        }
        for index in classes.indices {
            if selected.count == maximum { break }
            selected.insert(index)
        }
        return selected.sorted().map { classes[$0] }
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
        let mode = self.mode.contentMode(for: context.family)
        do {
            guard let active = try TimetableStorage.loadActive() else {
                completion(context.isPreview ? .sample(for: mode, at: now)
                           : ScheduleWidgetEntry(date: now, content: .missingTimetable))
                return
            }
            let schedule = WidgetSchedule(timetable: active.timetable, holidays: active.holidays)
            completion(schedule.snapshot(for: mode, at: now))
        } catch {
            completion(context.isPreview ? .sample(for: mode, at: now)
                       : ScheduleWidgetEntry(date: now, content: .unavailable))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ScheduleWidgetEntry>) -> Void) {
        let now = Date()
        let mode = self.mode.contentMode(for: context.family)
        do {
            guard let active = try TimetableStorage.loadActive() else {
                // The app requests a reload after saving or activating a timetable.
                completion(Timeline(entries: [ScheduleWidgetEntry(date: now, content: .missingTimetable)], policy: .never))
                return
            }
            completion(WidgetSchedule(timetable: active.timetable, holidays: active.holidays).timeline(for: mode, at: now))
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
        case .today: .today(day(engine.schedule(on: now)))
        case .next: .next(nextSnapshot(at: now))
        }
        return ScheduleWidgetEntry(date: now, content: content)
    }

    func timeline(for mode: ScheduleWidgetMode, at now: Date) -> Timeline<ScheduleWidgetEntry> {
        guard let window = boundaryWindow(at: now) else {
            return Timeline(entries: [snapshot(for: mode, at: now)], policy: .never)
        }
        switch mode {
        case .week:
            // Each entry already has its own date for the live highlight.
            // Only crossing a week boundary changes the seven daily projections.
            let start = engine.weekStart(containing: now)
            let next = addingDays(7, to: start)
            let first = week(starting: start, knownDays: window.days)
            var following: WidgetWeek?
            return window.timeline { date in
                guard let next, date >= next else { return .week(first) }
                if let following { return .week(following) }
                let second = week(starting: next, knownDays: window.days)
                following = second
                return .week(second)
            }
        case .today:
            var projected: WidgetDay?
            return window.timeline { date in
                let start = window.startOfDay(for: date)
                if let projected, projected.date == start { return .today(projected) }
                let current = day(window.days[start] ?? engine.schedule(on: start))
                projected = current
                return .today(current)
            }
        case .next:
            return nextTimeline(window)
        }
    }

    private func day(_ schedule: ScheduleDay) -> WidgetDay {
        WidgetDay(date: schedule.date, classes: schedule.displayLessons.map(WidgetClass.init),
                  weekNumber: schedule.week, holiday: schedule.status.holiday)
    }

    private func week(starting start: Date, knownDays: [Date: ScheduleDay] = [:]) -> WidgetWeek {
        let days = (0..<7).compactMap { addingDays($0, to: start) }.map { date in
            day(knownDays[date] ?? engine.schedule(on: date))
        }
        return WidgetWeek(name: name, number: days.lazy.compactMap(\.weekNumber).first, days: days)
    }

    private func nextSnapshot(at now: Date) -> NextClassState {
        let today = engine.schedule(on: now)
        return nextClass(at: now, among: today.lessons, blocks: today.displayLessons) {
            addingDays(1, to: now).flatMap(nextBlock)
        }
    }

    private func nextBlock(onOrAfter date: Date) -> ScheduledLesson? {
        guard let next = engine.nextLesson(onOrAfterDay: date) else { return nil }
        if next.isExam { return next }
        return engine.schedule(on: next.date).displayLessons.first ?? next
    }

    private func nextTimeline(_ window: BoundaryWindow) -> Timeline<ScheduleWidgetEntry> {
        // Resolve the first later lesson once, including one starting exactly at the rollover.
        let following = nextBlock(onOrAfter: window.rollover)
        let days = window.days.values.sorted { $0.date < $1.date }
        let lessons = days.flatMap(\.lessons)
        let blocks = days.flatMap(\.displayLessons)
        let entries = window.entryDates.map { date in
            let state = nextClass(at: date, among: lessons, blocks: blocks) { following }
            return ScheduleWidgetEntry(date: date, content: .next(state))
        }
        let finished = !window.isTruncated && following == nil
        return Timeline(entries: entries, policy: finished ? .never : .after(window.reload))
    }

    private func nextClass(at date: Date, among lessons: [ScheduledLesson], blocks: [ScheduledLesson],
                           fallback: () -> ScheduledLesson?) -> NextClassState {
        // Select by the original bell times. Use the whole block while in class
        // or before its first bell, and the actual restart time during a break.
        func display(_ item: ScheduledLesson) -> WidgetClass {
            guard blocks.count != lessons.count, !item.isExam else { return WidgetClass(item) }
            let block = blocks.first {
                $0.courseIndex == item.courseIndex && $0.start <= item.start && item.end <= $0.end &&
                    ($0.start == item.start || date >= item.start)
            }
            return WidgetClass(block ?? item)
        }
        // The engine emits lessons in start order. A later overlapping exam
        // outranks an earlier class, but a future exam never displaces it.
        var current: ScheduledLesson?
        for item in lessons {
            if item.start > date {
                if let current { return .inClass(display(current)) }
                return .upcoming(display(item))
            }
            guard date < item.end else { continue }
            if item.isExam { return .inClass(WidgetClass(item)) }
            if current == nil { current = item }
        }
        if let current { return .inClass(display(current)) }
        guard let next = fallback() else { return .empty }
        let lesson = WidgetClass(next)
        return lesson.isInClass(at: date) ? .inClass(lesson) : .upcoming(lesson)
    }

    private struct BoundaryWindow {
        let days: [Date: ScheduleDay]
        let today: Date
        let tomorrow: Date
        let entryDates: [Date]
        let rollover: Date
        let reload: Date
        let isTruncated: Bool

        func startOfDay(for date: Date) -> Date {
            if date < tomorrow { return today }
            return date < rollover ? tomorrow : rollover
        }

        func timeline(_ content: (Date) -> ScheduleWidgetEntry.Content) -> Timeline<ScheduleWidgetEntry> {
            let entries = entryDates.map { ScheduleWidgetEntry(date: $0, content: content($0)) }
            return Timeline(entries: entries, policy: .after(reload))
        }
    }

    private func boundaryWindow(at now: Date) -> BoundaryWindow? {
        let today = engine.calendar.startOfDay(for: now)
        guard let tomorrow = addingDays(1, to: today), let rollover = addingDays(2, to: today) else { return nil }
        let days = [today: engine.schedule(on: today), tomorrow: engine.schedule(on: tomorrow)]
        var dates: Set<Date> = [tomorrow, rollover]
        for lesson in days.values.lazy.flatMap(\.lessons) {
            if lesson.start > now { dates.insert(lesson.start) }
            if lesson.end > now { dates.insert(lesson.end) }
        }
        // Most timetables fit two complete days. Reload at the last retained boundary on a very dense day.
        let capacity = 63
        let entryDates = [now] + dates.sorted().prefix(capacity)
        let isTruncated = dates.count > capacity
        let reload = isTruncated ? (entryDates.last ?? rollover) : rollover
        return BoundaryWindow(days: days, today: today, tomorrow: tomorrow, entryDates: entryDates, rollover: rollover,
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
                return WidgetDay(date: day, classes: classes)
            }
            content = .week(WidgetWeek(name: String(localized: "Sample Timetable"), number: 5, days: days))
        case .today:
            let classes = [sampleClass(0, minute: 480, date: today), sampleClass(1, minute: 615, date: today),
                           sampleClass(2, minute: 810, date: today), sampleClass(5, minute: 925, date: today)]
            content = .today(WidgetDay(date: today, classes: classes))
        case .next:
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
            content = .next(.upcoming(sampleClass(2, minute: 600, date: tomorrow)))
        }
        return ScheduleWidgetEntry(date: date, content: content)
    }
}
