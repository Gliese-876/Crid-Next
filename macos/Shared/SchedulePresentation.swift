import Foundation

protocol TimedMeeting {
    var startMinute: Int { get }
    var endMinute: Int { get }
}

extension ScheduledLesson: TimedMeeting {}

extension Array where Element: TimedMeeting {
    /// The input covers one day in chronological order. A meeting starting
    /// when the previous one ends belongs to the next band.
    var timeBands: [Range<Int>] {
        guard let first else { return [] }
        var bands: [Range<Int>] = []
        var start = 0, end = first.endMinute
        for i in indices.dropFirst() {
            if self[i].startMinute >= end {
                bands.append(start..<i)
                start = i
            }
            end = Swift.max(end, self[i].endMinute)
        }
        bands.append(start..<count)
        return bands
    }
}

enum BreakDisplay: String, CaseIterable, Sendable {
    case none, lunch, evening, both
}

struct TeachingBreak: Equatable, Sendable {
    let start: Int
    let end: Int
    let kind: BreakDisplay
}

extension ScheduleTerm {
    var weekCount: Int {
        let calendar = ScheduleDate.calendar(in: .gmt, weekStartsSunday: weekStartsSunday)
        guard let first = ScheduleDate.parse(startDate, calendar: calendar),
              let last = ScheduleDate.parse(endDate, calendar: calendar), last >= first else { return 0 }
        return ScheduleDate.weekNumber(from: first, to: last, calendar: calendar)
    }

    func breaks(_ display: BreakDisplay) -> [TeachingBreak] {
        guard display != .none else { return [] }
        let gaps = zip(periods, periods.dropFirst()).compactMap { before, after -> (Int, Int)? in
            guard let start = ScheduleTime.minutes(before.end), let end = ScheduleTime.minutes(after.start),
                  end - start >= 30 else { return nil }
            return (start, end)
        }
        let meals: [(BreakDisplay, Int)] = [(.lunch, 12 * 60 + 30), (.evening, 18 * 60)]
        return meals.compactMap { kind, target in
            guard display == .both || display == kind else { return nil }
            func distance(_ span: (Int, Int)) -> Int { abs((span.0 + span.1) / 2 - target) }
            guard let best = gaps.filter({ distance($0) <= 90 }).min(by: { first, second in
                let a = first.1 - first.0, b = second.1 - second.0
                return a != b ? a > b : distance(first) < distance(second)
            }) else { return nil }
            return TeachingBreak(start: best.0, end: best.1, kind: kind)
        }
    }
}

extension ScheduledLesson {
    var timeRange: String { "\(ScheduleTime.format(startMinute))–\(ScheduleTime.format(endMinute))" }

    func progress(at instant: Date) -> Double {
        min(1, max(0, instant.timeIntervalSince(start) / max(1, end.timeIntervalSince(start))))
    }

    private var usesPeriods: Bool {
        lesson.startTime == nil && lesson.endTime == nil && lesson.startPeriod != nil && lesson.endPeriod != nil
    }

    fileprivate func continues(_ previous: ScheduledLesson) -> Bool {
        guard usesPeriods, previous.usesPeriods, !isExam, !previous.isExam, date == previous.date,
              courseIndex == previous.courseIndex, previous.end <= start, let prior = previous.lesson.endPeriod,
              prior < Int.max, prior + 1 == lesson.startPeriod, status == previous.status,
              isOtherWeek == previous.isOtherWeek else { return false }
        return lesson.teacher == previous.lesson.teacher && lesson.location == previous.lesson.location
            && lesson.note == previous.lesson.note && lesson.date == previous.lesson.date
            && lesson.weekday == previous.lesson.weekday && Set(lesson.weeks) == Set(previous.lesson.weeks)
    }
}

extension ScheduleDay {
    /// The timetable joins adjacent periods but preserves the real intervals. This
    /// makes the break visible to live status without rewriting the stored lessons.
    func forDisplay() -> ScheduleDay {
        guard lessons.count > 1 else { return self }
        var result: [ScheduledLesson] = []
        var positions: [Int: [Int]] = [:]
        for item in lessons {
            let candidates = positions[item.courseIndex, default: []]
            if let i = candidates.last(where: { item.continues(result[$0]) }) {
                if result[i].teachingIntervals.isEmpty {
                    result[i].teachingIntervals = [DateInterval(start: result[i].start, end: result[i].end)]
                }
                result[i].teachingIntervals.append(DateInterval(start: item.start, end: item.end))
                result[i].end = item.end
                result[i].endMinute = item.endMinute
                result[i].lesson.endPeriod = item.lesson.endPeriod
            } else {
                positions[item.courseIndex, default: []].append(result.count)
                result.append(item)
            }
        }
        // A reference lesson from another week cannot displace an actual meeting
        // of the same course, extend its duration, or make it look current.
        let projected = result.filter { item in
            !item.isOtherWeek || !positions[item.courseIndex, default: []].contains { i in
                let visible = result[i]
                return !visible.isOtherWeek && visible.start < item.end && item.start < visible.end
            }
        }
        return ScheduleDay(date: date, week: week, status: status, lessons: projected)
    }
}

struct DayAgenda: Sendable {
    let day: ScheduleDay
    let current: [ScheduledLesson]
    let next: [ScheduledLesson]

    // An empty day and a day whose last meeting ended have different history.
    var isFinished: Bool { !day.lessons.isEmpty && current.isEmpty && next.isEmpty }

    init(engine: ScheduleEngine, at instant: Date) {
        let source = engine.schedule(on: instant)
        let display = source.forDisplay()
        day = display
        current = display.lessons.filter { $0.isInProgress(at: instant) }.sorted { $0.isExam && !$1.isExam }
        // A joined meeting that is between periods can resume before the next course.
        let candidates = display.lessons.compactMap { item -> ScheduledLesson? in
            guard item.end > instant, !item.isInProgress(at: instant) else { return nil }
            if item.start > instant { return item }
            return source.lessons.first { $0.courseIndex == item.courseIndex && $0.start > instant && $0.start < item.end }
        }
        if let first = candidates.map(\.start).min() {
            next = candidates.filter { $0.start == first }.sorted { $0.isExam && !$1.isExam }
        } else {
            // The separate Next Class widget and reminders can look across days.
            next = []
        }
    }
}

/// Editing a week count retains the most recently chosen date. Importing or
/// opening a partial first/last week never normalizes its stored boundary.
struct TermDateEditor: Sendable {
    enum Field: Equatable, Sendable { case start, end, weeks }
    private var recent: [Field] = [.end, .start]

    mutating func update(_ term: inout ScheduleTerm, field: Field, date: Date? = nil, weeks: Int? = nil,
                         timeZone: TimeZone = .current) {
        let calendar = ScheduleDate.calendar(in: timeZone, weekStartsSunday: term.weekStartsSunday)
        let count = weeks ?? term.weekCount
        if let date, field == .start { term.startDate = ScheduleDate.format(date, calendar: calendar) }
        if let date, field == .end { term.endDate = ScheduleDate.format(date, calendar: calendar) }
        recent.removeAll { $0 == field }
        recent.append(field)
        recent = Array(recent.suffix(2))
        guard recent.contains(.weeks), (1...366).contains(count) else { return }
        if recent.contains(.start), let first = ScheduleDate.parse(term.startDate, calendar: calendar) {
            let anchor = ScheduleDate.weekStart(containing: first, calendar: calendar)
            if let value = calendar.date(byAdding: .day, value: 7 * count - 1, to: anchor) {
                term.endDate = ScheduleDate.format(value, calendar: calendar)
            }
        } else if let last = ScheduleDate.parse(term.endDate, calendar: calendar) {
            let anchor = ScheduleDate.weekStart(containing: last, calendar: calendar)
            if let value = calendar.date(byAdding: .day, value: -7 * (count - 1), to: anchor) {
                term.startDate = ScheduleDate.format(value, calendar: calendar)
            }
        }
    }
}

/// Allocate lanes independently for each group of connected meetings. If a day
/// is too narrow for the group, keep all its records in one selectable slot.
/// The engine supplies start-time order, including fixed exams and other weeks.
struct LessonPlacement {
    let lesson: ScheduledLesson
    let lane: Int
    let lanes: Int
    let startMinute: Int
    let endMinute: Int
    let choices: [ScheduledLesson]

    static func place(_ lessons: [ScheduledLesson], minimumMinutes: Int, maximumLanes: Int,
                      at now: Date) -> [LessonPlacement] {
        guard !lessons.isEmpty else { return [] }
        let limit = max(1, maximumLanes)
        var output: [LessonPlacement] = []
        output.reserveCapacity(lessons.count)
        var laneEnds: [Int] = []
        var assigned: [Int] = []
        var lower = 0, groupEnd = 0

        func finish(_ upper: Int) {
            guard upper > lower else { return }
            if laneEnds.count > limit {
                let group = Array(lessons[lower..<upper])
                let active = group.lazy.filter { $0.isInProgress(at: now) }
                let front = active.first(where: \.isExam) ?? active.first ??
                    group.first(where: { $0.isActual && $0.isExam }) ?? group.first(where: \.isActual) ?? group[0]
                output.append(LessonPlacement(lesson: front, lane: 0, lanes: 1,
                    startMinute: group[0].startMinute, endMinute: group.lazy.map(\.endMinute).max() ?? groupEnd,
                    choices: group))
            } else {
                for i in lower..<upper {
                    let item = lessons[i]
                    output.append(LessonPlacement(lesson: item, lane: assigned[i - lower], lanes: laneEnds.count,
                        startMinute: item.startMinute, endMinute: item.endMinute, choices: []))
                }
            }
        }

        for (i, lesson) in lessons.enumerated() {
            if lesson.startMinute >= groupEnd {
                finish(i)
                lower = i
                laneEnds.removeAll(keepingCapacity: true)
                assigned.removeAll(keepingCapacity: true)
            }
            let end = max(lesson.endMinute, lesson.startMinute + minimumMinutes)
            groupEnd = max(groupEnd, end)
            // Once the group needs a menu, only its last occupied minute matters.
            guard laneEnds.count <= limit else { continue }
            let lane = laneEnds.firstIndex(where: { $0 <= lesson.startMinute }) ?? laneEnds.count
            if lane == laneEnds.count { laneEnds.append(end) } else { laneEnds[lane] = end }
            assigned.append(lane)
        }
        finish(lessons.count)
        return output
    }
}
