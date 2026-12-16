import Foundation
import WidgetKit

enum ScheduleWidgetMode: String, CaseIterable, Sendable {
    case next, today, outlook, glance, week, free, month, exam
    // WidgetKit persists the kind, so retain it when upgrading an existing placement.
    case weeklyProgress = "semester"
}

enum WeekLayout: String, CaseIterable {
    case automatic, rows, columns

    func usesColumns(width: CGFloat) -> Bool {
        switch self {
        case .automatic: width >= 440
        case .rows: false
        case .columns: true
        }
    }
}

struct WidgetClass: Identifiable, TimedMeeting {
    struct ID: Hashable, Codable {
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
    var isLongBlock = false
    var teachingIntervals: [DateInterval] = []

    var timeRange: String {
        "\(ScheduleTime.format(startMinute))–\(ScheduleTime.format(endMinute))"
    }

    var clockQuarters: [ClosedRange<Date>] {
        let duration = end.timeIntervalSince(start) / 4
        return (0..<4).map { index in
            let from = start.addingTimeInterval(Double(index) * duration)
            let to = start.addingTimeInterval(Double(index + 1) * duration)
            return from...to
        }
    }

    func isInClass(at date: Date) -> Bool {
        start <= date && date < end && (teachingIntervals.isEmpty ||
            teachingIntervals.contains { $0.start <= date && date < $0.end })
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
            teachingIntervals: lesson.teachingIntervals
        )
        if !lesson.isExam, let first = lesson.lesson.startPeriod, let last = lesson.lesson.endPeriod {
            isLongBlock = first > 0 && last >= first && last - first >= 2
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

    struct Band {
        let startMinute: Int
        let items: [WidgetClass]
    }

    // Limit time slots before limiting courses in a slot. Two simultaneous
    // exams must not consume the space reserved for the following class.
    func visibleBands(maximumRows: Int, columns: Int, at now: Date) -> [Band] {
        guard maximumRows > 0, columns > 0 else { return [] }
        let bands = classes.timeBands
        let selected: Set<WidgetClass.ID>?
        if bands.count > maximumRows {
            let fronts = bands.map { range -> WidgetClass in
                let group = classes[range]
                return group.first { $0.isExam && $0.isInClass(at: now) }
                    ?? group.first { $0.isInClass(at: now) }
                    ?? group.first { $0.end > now } ?? classes[range.lowerBound]
            }
            let day = WidgetDay(date: date, classes: fronts)
            selected = Set(day.visibleClasses(maximum: maximumRows, at: now).map(\.id))
        } else {
            selected = nil
        }
        return bands.compactMap { range in
            let group = classes[range]
            if let selected, !group.contains(where: { selected.contains($0.id) }) { return nil }
            let items = WidgetDay(date: date, classes: Array(group)).visibleClasses(maximum: columns, at: now)
            return Band(startMinute: classes[range.lowerBound].startMinute, items: items)
        }
    }

    func isFinished(at instant: Date) -> Bool {
        !classes.isEmpty && classes.allSatisfy { $0.end <= instant }
    }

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
        for index in classes.indices where classes[index].end > now {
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
    let classTime: WeeklyClassTime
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
        case outlook(WidgetDay, WidgetDay)
        case month(WidgetMonth)
        case exam(WidgetClass?, daysUntil: Int)
        case missingTimetable
        case unavailable
    }

    let date: Date
    let content: Content
    var interface = WidgetInterface()
    var weekLayout: WeekLayout = .automatic
}

/// The projection keeps display fields only. A full course graph never becomes a timeline entry.
struct WidgetSchedule {
    private let name: String
    private let engine: ScheduleEngine
    var selection: MonthSelection?

    init(timetable: SavedTimetable, timeZone: TimeZone = .current, holidays: HolidaySettings = HolidaySettings()) {
        name = timetable.plan.name
        engine = ScheduleEngine(timetable: timetable, timeZone: timeZone, holidays: holidays)
    }

    func snapshot(for mode: ScheduleWidgetMode, at now: Date) -> ScheduleWidgetEntry {
        let content: ScheduleWidgetEntry.Content = switch mode {
        case .week, .glance, .free, .weeklyProgress:
            .week(week(containing: now))
        case .outlook:
            .outlook(day(engine.schedule(on: now)), day(engine.schedule(on: addingDays(1, to: now) ?? now)))
        case .month:
            month(at: now)
        case .exam:
            exam(at: now)
        case .today: .today(day(engine.schedule(on: now)))
        case .next: .next(nextClass(at: now, among: engine.lessons(on: now)) {
            addingDays(1, to: now).flatMap(engine.nextLesson(onOrAfterDay:))
        })
        }
        return ScheduleWidgetEntry(date: now, content: content)
    }

    func timeline(for mode: ScheduleWidgetMode, at now: Date) -> Timeline<ScheduleWidgetEntry> {
        guard let window = boundaryWindow(at: now) else {
            return Timeline(entries: [snapshot(for: mode, at: now)], policy: .never)
        }
        switch mode {
        case .free:
            let entries = [now, window.tomorrow, window.rollover].map { snapshot(for: mode, at: $0) }
            return Timeline(entries: entries, policy: .after(window.rollover))
        case .month, .exam, .outlook:
            // Reuse each local day's projection. Only the selected date or
            // the upcoming exam can change a calendar or countdown in place.
            var current: ScheduleWidgetEntry.Content?
            var entries: [ScheduleWidgetEntry] = []
            for date in window.entryDates {
                if date == window.tomorrow || date == window.rollover { current = nil }
                switch current {
                case .month(let page):
                    if page.selected.date != window.startOfDay(for: date) { continue }
                case .exam(let item, _):
                    guard let item else { continue }
                    if item.end <= date { current = nil }
                    else if item.start != date { continue }
                default: break
                }
                let content = current ?? snapshot(for: mode, at: date).content
                current = content
                entries.append(ScheduleWidgetEntry(date: date, content: content))
            }
            return Timeline(entries: entries, policy: .after(window.reload))
        case .week, .glance, .weeklyProgress:
            return weekTimeline(window, mode: mode)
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
        WidgetDay(date: schedule.date, classes: schedule.forDisplay().lessons.map(WidgetClass.init),
                  weekNumber: schedule.week, holiday: schedule.status.holiday)
    }

    private func week(containing date: Date, knownDays: [Date: ScheduleDay] = [:]) -> WidgetWeek {
        let source = engine.weekDays(containing: date, knownDays: knownDays)
        let days = source.map(day)
        return WidgetWeek(name: name, number: days.lazy.compactMap(\.weekNumber).first, days: days,
                          classTime: engine.weeklyClassTime(in: source))
    }

    private func weekTimeline(_ window: BoundaryWindow, mode: ScheduleWidgetMode) -> Timeline<ScheduleWidgetEntry> {
        let first = week(containing: window.today, knownDays: window.days)
        let next = addingDays(7, to: engine.weekStart(containing: window.today)) ?? .distantFuture
        let second = next <= window.reload ? week(containing: next, knownDays: window.days) : nil
        let now = window.entryDates[0]
        var dates = Set(window.entryDates)
        var occupied: [DateInterval] = []
        for week in [first, second].compactMap({ $0 }) {
            for interval in week.classTime.intervals where interval.end > now && interval.start < window.reload {
                let start = max(now, interval.start)
                let end = min(window.reload, interval.end)
                dates.insert(start)
                dates.insert(end)
                occupied.append(DateInterval(start: start, end: end))
            }
        }

        // Reserve every class and recess boundary before spacing intermediate
        // updates across the time actually spent in class. Never tick in a gap.
        let boundaries = dates
        let remaining = Self.timelineLimit - dates.count
        if remaining > 0 {
            let seconds = occupied.reduce(0) { $0 + $1.duration }
            let step = max(5, ceil(seconds / 60 / Double(remaining))) * 60
            for interval in occupied {
                var tick = interval.start.addingTimeInterval(step)
                while tick < interval.end {
                    dates.insert(tick)
                    tick = tick.addingTimeInterval(step)
                }
            }
        }
        var batch = Array(dates.sorted().prefix(Self.timelineLimit))
        var reload = batch.last ?? window.reload
        if mode == .week {
            // WidgetKit archives the whole rendered grid for every date. The
            // 63-entry extra-large grid reached 17 MB and was rejected by macOS.
            // Limit both complete grids and repeated course tiles in one batch.
            let cards = [first, second].compactMap { $0 }.map { week in
                week.days.reduce(0) { $0 + $1.classCount }
            }.max() ?? 0
            let limit = min(16, max(4, 256 / max(1, cards)))
            if batch.count > limit {
                // Keep nearby ticks at their original cadence. If the system
                // delays the next batch, still change state at the next bells.
                batch = Array(batch.prefix(limit - limit / 4))
                reload = batch[batch.count - 1]
                batch += boundaries.sorted().lazy.filter { $0 > reload }.prefix(limit - batch.count)
            }
        }
        let entries = batch.map { date in
            let page = date < next ? first : (second ?? first)
            return ScheduleWidgetEntry(date: date, content: .week(page))
        }
        return Timeline(entries: entries, policy: .after(reload))
    }

    private func month(at date: Date) -> ScheduleWidgetEntry.Content {
        let selected = selection?.selected(at: date, calendar: engine.calendar) ?? date
        guard let page = WidgetMonth(date: selected, calendar: engine.calendar, schedule: {
            day(engine.schedule(on: $0))
        }) else { return .unavailable }
        return .month(page)
    }

    private func exam(at date: Date) -> ScheduleWidgetEntry.Content {
        for offset in 0..<30 {
            guard let target = addingDays(offset, to: date) else { break }
            if let exam = engine.lessons(on: target).first(where: { $0.isExam && $0.end > date }) {
                return .exam(WidgetClass(exam), daysUntil: offset)
            }
        }
        return .exam(nil, daysUntil: 0)
    }

    private func nextTimeline(_ window: BoundaryWindow) -> Timeline<ScheduleWidgetEntry> {
        // Resolve the first later lesson once, including one starting exactly at the rollover.
        let following = engine.nextLesson(onOrAfterDay: window.rollover)
        let lessons = window.days.values.sorted { $0.date < $1.date }.flatMap(\.lessons)
        let entries = window.entryDates.map { date in
            let state = nextClass(at: date, among: lessons) { following }
            return ScheduleWidgetEntry(date: date, content: .next(state))
        }
        let finished = !window.isTruncated && following == nil
        return Timeline(entries: entries, policy: finished ? .never : .after(window.reload))
    }

    private func nextClass(at date: Date, among lessons: [ScheduledLesson],
                           fallback: () -> ScheduledLesson?) -> NextClassState {
        // The engine emits lessons in start order. A later overlapping exam
        // outranks an earlier class, but a future exam never displaces it.
        var current: ScheduledLesson?
        for item in lessons {
            if item.start > date {
                if let current { return .inClass(WidgetClass(current)) }
                return .upcoming(WidgetClass(item))
            }
            guard date < item.end else { continue }
            if item.isExam { return .inClass(WidgetClass(item)) }
            if current == nil { current = item }
        }
        if let current { return .inClass(WidgetClass(current)) }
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

    private static let timelineLimit = 64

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
        let capacity = Self.timelineLimit - 1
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

        let slots = [[0, 1, 3], [2, 4], [3, 2, 5], [1, 0], [4, 5, 2], [], [4]]
        func sampleDay(_ day: Date) -> WidgetDay {
            let offset = (calendar.component(.weekday, from: day) + 5) % 7
            let classes = slots[offset].enumerated().map { sampleClass($1, minute: 480 + 135 * $0, date: day) }
            return WidgetDay(date: day, classes: classes, weekNumber: 5)
        }
        let name = String(localized: "Sample Timetable")
        func adding(_ offset: Int) -> Date {
            calendar.date(byAdding: .day, value: offset, to: today) ?? today
        }
        let content: Content
        switch mode {
        case .week, .glance, .free, .weeklyProgress:
            let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: weekStart) }.map(sampleDay)
            let intervals = days.flatMap(\.classes).map { DateInterval(start: $0.start, end: $0.end) }
            content = .week(WidgetWeek(name: name, number: 5, days: days, classTime: WeeklyClassTime(intervals: intervals)))
        case .today, .outlook:
            let classes = [sampleClass(0, minute: 480, date: today), sampleClass(1, minute: 615, date: today),
                           sampleClass(2, minute: 810, date: today), sampleClass(5, minute: 925, date: today)]
            let day = WidgetDay(date: today, classes: classes, weekNumber: 5)
            content = mode == .today ? .today(day) : .outlook(day, sampleDay(adding(1)))
        case .next:
            content = .next(.upcoming(sampleClass(2, minute: 600, date: adding(1))))
        case .exam:
            var exam = sampleClass(3, minute: 540, date: adding(3))
            exam.isExam = true
            content = .exam(exam, daysUntil: 3)
        case .month:
            content = WidgetMonth(date: today, calendar: calendar, schedule: sampleDay).map(Content.month) ?? .unavailable
        }
        return ScheduleWidgetEntry(date: date, content: content)
    }
}
