import Foundation

enum ExportScope: String, CaseIterable, Sendable {
    case day, week, month, semester
    var title: String {
        switch self {
        case .day: String(crid: "Daily Timetable")
        case .week: String(crid: "Weekly Timetable")
        case .month: String(crid: "Monthly Timetable")
        case .semester: String(crid: "Semester Timetable")
        }
    }
}

enum ExportFailure: LocalizedError {
    case dates, size, write, empty

    var errorDescription: String? {
        switch self {
        case .dates: String(crid: "Choose a shorter range with the start date before the end date.")
        case .size: String(crid: "The image is too large. Choose a lower resolution or a PDF.")
        case .write: String(crid: "The document couldn’t be written. Check the folder and available space.")
        case .empty: String(crid: "Choose a timetable for each selected semester.")
        }
    }
}

/// Each page belongs to exactly one calendar unit. Dates that fall outside the
/// academic term or outside the requested month remain empty cells.
struct ExportUnit: Sendable {
    let scope: ExportScope
    let first: Date
    let last: Date
    let semesterName: String
    let timetable: SavedTimetable
    let engine: ScheduleEngine
    let otherWeeks: Bool
    let today: Date

    static func pages(scope: ExportScope, from: Date, through: Date, semesterName: String,
                      timetable: SavedTimetable, holidays: HolidaySettings, otherWeeks: Bool,
                      timeZone: TimeZone = .current, asOf: Date = .now) throws -> [ExportUnit] {
        let engine = ScheduleEngine(timetable: timetable, timeZone: timeZone, holidays: holidays)
        let calendar = engine.calendar
        let today = calendar.startOfDay(for: asOf)
        guard let first = ScheduleDate.parse(timetable.term.startDate, calendar: calendar),
              let last = ScheduleDate.parse(timetable.term.endDate, calendar: calendar) else { throw ExportFailure.dates }
        let low = scope == .semester ? first : calendar.startOfDay(for: from)
        let high = scope == .semester ? last : calendar.startOfDay(for: through)
        guard low <= high, (calendar.dateComponents([.day], from: low, to: high).day ?? 732) < 732 else {
            throw ExportFailure.dates
        }
        var result: [ExportUnit] = []
        var date = low
        repeat {
            let a: Date, b: Date
            switch scope {
            case .day: a = date; b = date
            case .week:
                a = engine.weekStart(containing: date)
                guard let end = calendar.date(byAdding: .day, value: 6, to: a) else { throw ExportFailure.dates }
                b = end
            case .month:
                guard let interval = calendar.dateInterval(of: .month, for: date),
                      let end = calendar.date(byAdding: .day, value: -1, to: interval.end) else { throw ExportFailure.dates }
                a = interval.start
                b = end
            case .semester: a = first; b = last
            }
            result.append(ExportUnit(scope: scope, first: a, last: b, semesterName: semesterName,
                                     timetable: timetable, engine: engine, otherWeeks: otherWeeks, today: today))
            guard let following = calendar.date(byAdding: .day, value: 1, to: b), following > date else {
                throw ExportFailure.dates
            }
            date = following
        } while date <= high
        return result
    }

    var weeks: [[ScheduleDay?]] {
        if scope == .day { return [[engine.schedule(on: first).forDisplay()]] }
        var groups: [[ScheduleDay?]] = []
        let calendar = engine.calendar
        var start = engine.weekStart(containing: first)
        while start <= last {
            let days = (0...6).map { index -> ScheduleDay? in
                guard let date = calendar.date(byAdding: .day, value: index, to: start),
                      first <= date, date <= last, engine.weekNumber(on: date) != nil else { return nil }
                return engine.schedule(on: date, includingCancelled: true, includingOtherWeeks: otherWeeks).forDisplay()
            }
            groups.append(days)
            guard let next = calendar.date(byAdding: .day, value: 7, to: start) else { break }
            start = next
        }
        return groups
    }

    func pending(in weeks: [[ScheduleDay?]]) -> Int {
        let numbers = Set(weeks.joined().compactMap { $0?.week })
        return timetable.plan.courses.reduce(0) { count, course in
            count + course.lessons.filter { $0.unscheduled && !numbers.isDisjoint(with: $0.weeks) }.count
        }
    }
}
