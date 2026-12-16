import Foundation

enum ScheduleDate {
    static func calendar(in timeZone: TimeZone, weekStartsSunday: Bool = false) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.firstWeekday = weekStartsSunday ? 1 : 2
        return calendar
    }

    static func isValid(_ value: String) -> Bool {
        DateFields(value) != nil
    }

    static func parse(_ value: String, calendar: Calendar) -> Date? {
        guard let fields = DateFields(value) else { return nil }
        let components = DateComponents(era: fields.year > 0 ? 1 : 0,
                                        year: fields.year > 0 ? fields.year : 1 - fields.year,
                                        month: fields.month, day: fields.day, hour: 12)
        guard let noon = calendar.date(from: components) else { return nil }
        let resolved = calendar.dateComponents([.era, .year, .month, .day], from: noon)
        guard components.era == resolved.era, components.year == resolved.year,
              components.month == resolved.month, components.day == resolved.day else { return nil }
        return calendar.startOfDay(for: noon)
    }

    static func format(_ date: Date, calendar: Calendar) -> String {
        let fields = calendar.dateComponents([.era, .year, .month, .day], from: date)
        let year = fields.era == 0 ? 1 - (fields.year ?? 1) : (fields.year ?? 1)
        let sign = year < 0 ? "-" : year > 9_999 ? "+" : ""
        return sign + String(format: "%04ld-%02ld-%02ld", abs(year), fields.month ?? 1, fields.day ?? 1)
    }

    static func weekStart(containing date: Date, calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: day)
        let offset = (weekday - calendar.firstWeekday + 7) % 7
        let first = calendar.date(byAdding: .day, value: -offset, to: day) ?? day
        return calendar.startOfDay(for: first)
    }

    static func weekNumber(from first: Date, to date: Date, calendar: Calendar) -> Int {
        let anchor = weekStart(containing: first, calendar: calendar)
        return weekNumber(fromWeekStart: anchor, to: date, calendar: calendar)
    }

    static func days(from anchor: Date, to date: Date, calendar: Calendar) -> Int {
        // Use wall-clock noon on both dates to avoid short days that start after midnight.
        let anchorNoon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: anchor) ?? anchor
        let dateNoon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date
        return calendar.dateComponents([.day], from: anchorNoon, to: dateNoon).day ?? 0
    }

    static func weekNumber(fromWeekStart anchor: Date, to date: Date, calendar: Calendar) -> Int {
        days(from: anchor, to: date, calendar: calendar) / 7 + 1
    }

    private struct DateFields {
        let year: Int
        let month: Int
        let day: Int

        init?(_ value: String) {
            guard (10...17).contains(value.utf8.count) else { return nil }
            let bytes = Array(value.utf8)
            let yearEnd = bytes.count - 6
            guard bytes[yearEnd] == 0x2D, bytes[yearEnd + 3] == 0x2D else { return nil }
            let hasSign = bytes[0] == 0x2B || bytes[0] == 0x2D
            let digitStart = hasSign ? 1 : 0
            let yearDigits = yearEnd - digitStart
            guard bytes[0] == 0x2B ? yearDigits >= 5 : (hasSign ? yearDigits >= 4 : yearDigits == 4),
                  bytes[digitStart..<yearEnd].allSatisfy(isASCIIDigit),
                  let year = Int(String(decoding: bytes[..<yearEnd], as: UTF8.self)),
                  (-999_999_999...999_999_999).contains(year),
                  !(bytes[0] == 0x2D && year == 0),
                  let month = twoDigits(bytes[yearEnd + 1], bytes[yearEnd + 2]),
                  let day = twoDigits(bytes[yearEnd + 4], bytes[yearEnd + 5]),
                  (1...12).contains(month) else { return nil }
            let leapYear = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
            let monthLengths = [31, leapYear ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
            guard (1...monthLengths[month - 1]).contains(day) else { return nil }
            self.year = year
            self.month = month
            self.day = day
        }
    }
}

enum ScheduleTime {
    static func minutes(_ value: String) -> Int? {
        let count = value.utf8.count
        guard count == 5 || (8...18).contains(count) else { return nil }
        let bytes = Array(value.utf8)
        guard bytes[2] == 0x3A,
              let hour = twoDigits(bytes[0], bytes[1]), hour < 24,
              let minute = twoDigits(bytes[3], bytes[4]), minute < 60 else { return nil }
        // Android accepts LocalTime strings with seconds and fractions when both are zero.
        if count > 5 {
            guard bytes[5] == 0x3A, bytes[6] == 0x30, bytes[7] == 0x30 else { return nil }
        }
        if count > 8 {
            guard bytes[8] == 0x2E, bytes.dropFirst(9).allSatisfy({ $0 == 0x30 }) else { return nil }
        }
        return hour * 60 + minute
    }

    private static let padded = (0..<60).map { $0 < 10 ? "0" + String($0) : String($0) }

    static func format(_ minutes: Int) -> String {
        guard (0...1_440).contains(minutes) else {
            return String(format: "%02ld:%02ld", minutes / 60, minutes % 60)
        }
        return padded[minutes / 60] + ":" + padded[minutes % 60]
    }
}

private func isASCIIDigit(_ byte: UInt8) -> Bool {
    (0x30...0x39).contains(byte)
}

private func twoDigits(_ first: UInt8, _ second: UInt8) -> Int? {
    guard isASCIIDigit(first), isASCIIDigit(second) else { return nil }
    return Int(first - 0x30) * 10 + Int(second - 0x30)
}

struct ScheduledLesson: Equatable, Sendable {
    let courseName: String
    let courseIndex: Int
    let lessonIndex: Int
    let color: Int32
    var lesson: Lesson
    let date: Date
    let start: Date
    var end: Date
    let startMinute: Int
    var endMinute: Int
    var status: TeachingDayStatus = .regular
    var isExam = false
    var isOtherWeek = false
    var teachingIntervals: [DateInterval] = []

    var isActual: Bool { !isOtherWeek && status.holiday == nil }

    func isInProgress(at instant: Date) -> Bool {
        guard isActual, start <= instant, instant < end else { return false }
        return teachingIntervals.isEmpty || teachingIntervals.contains { $0.start <= instant && instant < $0.end }
    }
}

/// A single snapshot drives the board, open popovers and editors. Endpoints
/// are exclusive, so simultaneous starts and ends require just one refresh.
struct ScheduleActivity {
    let instant: Date
    var current: [ScheduledLesson] = []
    var nextChange: Date?

    var featured: ScheduledLesson? { current.first(where: \.isExam) ?? current.first }
}

struct ScheduleDay: Identifiable, Sendable {
    let date: Date
    let week: Int?
    let status: TeachingDayStatus
    let lessons: [ScheduledLesson]

    var id: Date { date }
}

/// One immutable index per timetable, holiday policy and time zone. A new
/// instance lets the week view detect edits without comparing the course list.
final class ScheduleEngine: Sendable {
    let calendar: Calendar
    private let term: TermRange?
    private let courses: [Course]
    private let periodTimes: [Int: (start: Int?, end: Int?)]
    private let recurring: [Int: [Record]]
    private let fixed: [Date: [Record]]
    private let holidayMode: HolidayMode?
    private let observances: TeachingHolidays
    private let makeupDays: [Date: Date]

    init(timetable: SavedTimetable, timeZone: TimeZone = .current, holidays: HolidaySettings = HolidaySettings()) {
        let calendar = ScheduleDate.calendar(in: timeZone, weekStartsSunday: timetable.term.weekStartsSunday)
        self.calendar = calendar
        courses = timetable.plan.courses
        let periods = Dictionary(timetable.term.periods.map {
            ($0.number, (start: ScheduleTime.minutes($0.start), end: ScheduleTime.minutes($0.end)))
        }, uniquingKeysWith: { first, _ in first })
        periodTimes = periods
        holidayMode = holidays.enabled ? holidays.mode : nil
        let schedule = holidays.enabled ? holidays.schedule : TeachingHolidays(days: [:])
        observances = schedule
        guard let first = ScheduleDate.parse(timetable.term.startDate, calendar: calendar),
              let last = ScheduleDate.parse(timetable.term.endDate, calendar: calendar), first <= last else {
            term = nil
            recurring = [:]
            fixed = [:]
            makeupDays = [:]
            return
        }
        let anchor = ScheduleDate.weekStart(containing: first, calendar: calendar)
        term = TermRange(first: first, last: last, anchor: anchor,
                         lastWeek: ScheduleDate.weekNumber(fromWeekStart: anchor, to: last, calendar: calendar))
        var mappings: [(date: String, follows: String)] = []
        if holidayMode == .withMakeup {
            // A manually confirmed school timetable wins over a calendar hint.
            mappings = holidays.makeupDays.map { ($0.date, $0.follows) }
            for day in schedule.days.values {
                if let source = day.follows { mappings.append((day.date, source)) }
            }
        }
        makeupDays = Dictionary(mappings.compactMap { mapping -> (Date, Date)? in
            guard schedule.days[mapping.date]?.kind == .workday,
                  let date = ScheduleDate.parse(mapping.date, calendar: calendar),
                  let source = ScheduleDate.parse(mapping.follows, calendar: calendar),
                  (first...last).contains(date), (first...last).contains(source), date != source else { return nil }
            return (date, source)
        }, uniquingKeysWith: { first, _ in first })
        var recurring: [Int: [Record]] = [:]
        var fixed: [Date: [Record]] = [:]
        var parsedDays: [String: Date] = [:]
        for (courseIndex, course) in courses.enumerated() {
            let nameKey = course.name.precomposedStringWithCompatibilityMapping
                .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            for (lessonIndex, lesson) in course.lessons.enumerated() where !lesson.unscheduled {
                let start = lesson.startTime.flatMap(ScheduleTime.minutes) ?? lesson.startPeriod.flatMap { periods[$0]?.start }
                let end = lesson.endTime.flatMap(ScheduleTime.minutes) ?? lesson.endPeriod.flatMap { periods[$0]?.end }
                guard let start, let end, start < end else { continue }
                let record = Record(nameKey: nameKey, courseIndex: courseIndex, lessonIndex: lessonIndex,
                                    startMinute: start, endMinute: end, isExam: course.isExam)
                if let value = lesson.date {
                    if let day = parsedDays[value] ?? ScheduleDate.parse(value, calendar: calendar), (first...last).contains(day) {
                        parsedDays[value] = day
                        fixed[day, default: []].append(record)
                    }
                } else if (1...7).contains(lesson.weekday) {
                    recurring[lesson.weekday, default: []].append(record)
                }
            }
        }
        self.recurring = recurring.mapValues { $0.sorted(by: Record.precedes) }
        self.fixed = fixed.mapValues { $0.sorted(by: Record.precedes) }
    }

    func weekStart(containing date: Date) -> Date {
        ScheduleDate.weekStart(containing: date, calendar: calendar)
    }

    func weekDays(containing date: Date, knownDays: [Date: ScheduleDay] = [:]) -> [ScheduleDay] {
        let first = weekStart(containing: date)
        return (0..<7).compactMap { offset in
            guard let next = calendar.date(byAdding: .day, value: offset, to: first) else { return nil }
            let day = calendar.startOfDay(for: next)
            return knownDays[day] ?? schedule(on: day)
        }
    }

    /// Use the raw meetings before joining adjacent periods for display.
    func weeklyClassTime(in days: [ScheduleDay]) -> WeeklyClassTime {
        var intervals = Set<DateInterval>()
        for day in days {
            let ordinary = calendar.dateInterval(of: .day, for: day.date)?.duration == 86_400
            for item in day.lessons where item.isActual {
                let lesson = item.lesson
                if lesson.startTime == nil, lesson.endTime == nil,
                   let first = lesson.startPeriod, let last = lesson.endPeriod, first < last {
                    for (number, period) in periodTimes where (first...last).contains(number) {
                        guard let from = period.start, let to = period.end,
                              let start = time(from, on: day.date, ordinaryDay: ordinary),
                              let end = time(to, on: day.date, ordinaryDay: ordinary), start < end else { continue }
                        intervals.insert(DateInterval(start: start, end: end))
                    }
                } else {
                    intervals.insert(DateInterval(start: item.start, end: item.end))
                }
            }
        }
        return WeeklyClassTime(intervals: Array(intervals))
    }

    func weekNumber(on date: Date) -> Int? {
        weekNumber(forDay: calendar.startOfDay(for: date))
    }

    private func weekNumber(forDay day: Date) -> Int? {
        guard let term, (term.first...term.last).contains(day) else { return nil }
        return ScheduleDate.weekNumber(fromWeekStart: term.anchor, to: day, calendar: calendar)
    }

    func dayStatus(on date: Date) -> TeachingDayStatus {
        status(forDay: calendar.startOfDay(for: date))
    }

    private func status(forDay day: Date) -> TeachingDayStatus {
        guard let holidayMode else { return .regular }
        if let holiday = observances.rest(on: ScheduleDate.format(day, calendar: calendar), mode: holidayMode) {
            return .holiday(holiday)
        }
        return makeupDays[day] == nil ? .regular : .makeup
    }

    func lessons(on date: Date, includingCancelled: Bool = false) -> [ScheduledLesson] {
        schedule(on: date, includingCancelled: includingCancelled).lessons
    }

    private func time(_ minute: Int, on day: Date, ordinaryDay: Bool) -> Date? {
        if ordinaryDay { return day.addingTimeInterval(TimeInterval(minute * 60)) }
        guard let value = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0,
                                        of: day, matchingPolicy: .nextTime, repeatedTimePolicy: .first),
              calendar.isDate(value, inSameDayAs: day) else { return nil }
        return value
    }

    func schedule(on date: Date, includingCancelled: Bool = false, includingOtherWeeks: Bool = false) -> ScheduleDay {
        let day = calendar.startOfDay(for: date)
        let status = status(forDay: day)
        let week = weekNumber(forDay: day)
        guard let week else {
            return ScheduleDay(date: day, week: week, status: status, lessons: [])
        }
        let source = makeupDays[day] ?? day
        let teachingWeek = source == day ? week : weekNumber(forDay: source) ?? week
        let weekday = (calendar.component(.weekday, from: source) + 5) % 7 + 1
        let fixedStatus = status.holiday == nil ? .regular : status
        let includeClasses = status.holiday == nil || includingCancelled
        let dated = fixed[day] ?? []
        let weekly = includeClasses ? recurring[weekday] ?? [] : []
        // Most days have a fixed offset. Let Calendar resolve skipped or repeated hours on transition days.
        let ordinaryDay = (!dated.isEmpty || !weekly.isEmpty) && calendar.dateInterval(of: .day, for: day)?.duration == 86_400
        var lessons: [ScheduledLesson] = []
        func append(_ record: Record, status: TeachingDayStatus, otherWeek: Bool = false) {
            guard let start = time(record.startMinute, on: day, ordinaryDay: ordinaryDay),
                  let end = time(record.endMinute, on: day, ordinaryDay: ordinaryDay),
                  start < end else { return }
            let course = courses[record.courseIndex]
            lessons.append(ScheduledLesson(courseName: course.name, courseIndex: record.courseIndex,
                                           lessonIndex: record.lessonIndex, color: course.color, lesson: course.lessons[record.lessonIndex],
                                           date: day, start: start, end: end, startMinute: record.startMinute,
                                           endMinute: record.endMinute, status: status, isExam: record.isExam,
                                           isOtherWeek: otherWeek))
        }
        // Merge the two sorted sources directly into the display list. Fixed exams
        // keep their original date and remain active during a class cancellation.
        var index = 0
        func appendDated() {
            let record = dated[index]
            index += 1
            if record.isExam || includeClasses { append(record, status: record.isExam ? .regular : fixedStatus) }
        }
        for record in weekly {
            let actual = courses[record.courseIndex].lessons[record.lessonIndex].weeks.contains(teachingWeek)
            guard actual || includingOtherWeeks else { continue }
            while index < dated.count && Record.precedes(dated[index], record) { appendDated() }
            append(record, status: status, otherWeek: !actual)
        }
        while index < dated.count { appendDated() }
        return ScheduleDay(date: day, week: week, status: status, lessons: lessons)
    }

    func activity(at instant: Date) -> ScheduleActivity {
        var activity = ScheduleActivity(instant: instant,
            nextChange: addingDay(to: calendar.startOfDay(for: instant)))
        for lesson in lessons(on: instant) where lesson.end > instant {
            let active = lesson.isInProgress(at: instant)
            if active { activity.current.append(lesson) }
            let change = active ? lesson.end : lesson.start
            activity.nextChange = min(activity.nextChange ?? change, change)
        }
        return activity
    }

    func nextLesson(after date: Date) -> ScheduledLesson? {
        let today = schedule(on: date)
        if let later = today.lessons.first(where: { $0.start > date }) { return later }
        guard let tomorrow = addingDay(to: today.date) else { return nil }
        return nextLesson(onOrAfterDay: tomorrow)
    }

    /// Widget timelines already hold the preceding days. Start at the next
    /// local midnight so an event at exactly 00:00 is still eligible.
    func nextLesson(onOrAfterDay date: Date) -> ScheduledLesson? {
        guard let term else { return nil }
        var cursor: Date? = max(term.first, calendar.startOfDay(for: date))
        while let minimumDay = cursor, minimumDay <= term.last,
              let nextDay = firstTeachingDay(onOrAfter: minimumDay, in: term) {
            if let lesson = lessons(on: nextDay).first { return lesson }
            // A local clock change can eliminate all the usable times on one teaching date.
            cursor = addingDay(to: nextDay)
        }
        return nil
    }

    private func firstTeachingDay(onOrAfter day: Date, in term: TermRange) -> Date? {
        let minimumWeek = ScheduleDate.weekNumber(fromWeekStart: term.anchor, to: day, calendar: calendar)
        let minimumOffset = (calendar.component(.weekday, from: day) - calendar.firstWeekday + 7) % 7
        var result = fixed.keys.lazy.filter { $0 >= day }.min()
        if let makeup = makeupDays.keys.lazy.filter({ $0 >= day }).min() {
            result = min(result ?? makeup, makeup)
        }
        if result == day { return day }
        for (weekday, records) in recurring {
            let offset = calendar.firstWeekday == 1 ? weekday % 7 : weekday - 1
            let firstWeek = offset < minimumOffset ? minimumWeek + 1 : minimumWeek
            guard firstWeek <= term.lastWeek else { continue }
            var earliest: Int?
            search: for record in records {
                for week in courses[record.courseIndex].lessons[record.lessonIndex].weeks where week >= firstWeek && week <= term.lastWeek {
                    earliest = min(earliest ?? week, week)
                    if week == firstWeek { break search }
                }
            }
            guard let week = earliest,
                  let date = calendar.date(byAdding: .day, value: (week - 1) * 7 + offset, to: term.anchor) else { continue }
            let candidate = calendar.startOfDay(for: date)
            if candidate == day { return candidate }
            if candidate >= day, candidate <= term.last, result.map({ candidate < $0 }) ?? true {
                result = candidate
            }
        }
        return result
    }

    private func addingDay(to day: Date) -> Date? {
        calendar.date(byAdding: .day, value: 1, to: day).map { calendar.startOfDay(for: $0) }
    }

    private struct TermRange: Sendable {
        let first: Date
        let last: Date
        let anchor: Date
        let lastWeek: Int
    }

    private struct Record: Sendable {
        let nameKey: String
        let courseIndex: Int
        let lessonIndex: Int
        let startMinute: Int
        let endMinute: Int
        let isExam: Bool

        static func precedes(_ lhs: Record, _ rhs: Record) -> Bool {
            if lhs.startMinute != rhs.startMinute { return lhs.startMinute < rhs.startMinute }
            if lhs.isExam != rhs.isExam { return lhs.isExam }
            return (lhs.endMinute, lhs.nameKey, lhs.courseIndex, lhs.lessonIndex)
                < (rhs.endMinute, rhs.nameKey, rhs.courseIndex, rhs.lessonIndex)
        }
    }
}
