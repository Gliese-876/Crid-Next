import Foundation

enum PlanImportMode: String, CaseIterable, Sendable { case new, merge, replace }

/// Compare normalized names within one subject type. A separately announced exam
/// is independent of a course even when both share a name and a start time.
struct PlanImport: Sendable {
    let result: SavedTimetable
    let duplicateCount: Int
    let conflictCount: Int
    let warnings: [String]

    private struct Identity: Hashable {
        let name: String
        let isExam: Bool
        init(_ course: Course) {
            name = CampusCourseIdentity.key(course.name)
            isExam = course.isExam
        }
    }

    init(source: PlanPackage, term: ScheduleTerm, mode: PlanImportMode,
         target: SavedTimetable?, name: String) throws {
        try term.validate()
        try PlanCodec.validate(source, term: term)
        if mode != .new {
            guard let target, target.term == term else { throw StorageError.changed }
            if mode == .replace && source.courses.allSatisfy(\.isExam) { throw PlanCodecError.invalidStructure }
        }
        var records: [Course] = []
        var known: [Identity: Set<Lesson>] = [:]
        var indices: [Identity: Int] = [:]
        var ids = Set<String>()
        var duplicates = 0
        var notes: [String] = []
        var total = 0

        func add(_ incoming: Course, imported: Bool) throws {
            let key = Identity(incoming)
            if indices[key] == nil {
                indices[key] = records.count
                var course = incoming
                if !ids.insert(course.id).inserted {
                    course.id = UUID().uuidString
                    ids.insert(course.id)
                }
                course.lessons = []
                records.append(course)
            }
            guard let index = indices[key] else { return }
            let previous = records[index].lessons.count
            for lesson in incoming.lessons {
                var normalized = lesson
                normalized.weeks = Array(Set(lesson.weeks)).sorted()
                if known[key, default: []].insert(normalized).inserted {
                    records[index].lessons.append(lesson)
                    total += 1
                    if total > 3_000 { throw PlanCodecError.lessonLimit }
                } else if imported {
                    duplicates += 1
                }
            }
            if imported && previous > 0 && records[index].lessons.count > previous {
                notes.append(String(crid: "Check the new meetings for \(incoming.name)."))
            }
            func preserve(_ label: String, _ value: String) {
                guard !value.isEmpty else { return }
                var field = label
                var suffix = 2
                while let existing = records[index].extra[field], existing != value {
                    field = "\(label)（\(suffix)）"
                    suffix += 1
                }
                records[index].extra[field] = value
            }
            for (label, value) in incoming.extra { preserve(label, value) }
            if records[index].credits.isEmpty { records[index].credits = incoming.credits }
            else if records[index].credits != incoming.credits { preserve("其他学分记录", incoming.credits) }
            if records[index].color == 0 { records[index].color = incoming.color }
        }
        if mode == .merge, let target {
            for course in target.plan.courses { try add(course, imported: false) }
        }
        for course in source.courses { try add(course, imported: true) }
        let plan = PlanPackage(name: name.trimmingCharacters(in: .whitespacesAndNewlines), courses: records)
        try PlanCodec.validate(plan, term: term)
        let saved = SavedTimetable(id: mode == .new ? UUID() : target?.id ?? UUID(), plan: plan, term: term)
        for course in records where notes.count < 50 {
            if course.lessons.contains(where: \.unscheduled) {
                notes.append(String(crid: "\(course.name) has meetings without times."))
            }
            if course.lessons.contains(where: { !$0.unscheduled && $0.location.isEmpty }) {
                notes.append(String(crid: "No room was provided for \(course.name)."))
            }
        }
        result = saved
        duplicateCount = duplicates
        conflictCount = Self.countConflicts(in: saved, notes: &notes)
        warnings = notes
    }

    /// Each pair of source meetings counts once, including recurrences that
    /// overlap on several dates. Limit pair comparisons on dense spreadsheets.
    private static func countConflicts(in timetable: SavedTimetable, notes: inout [String]) -> Int {
        let calendar = ScheduleDate.calendar(in: .gmt, weekStartsSunday: timetable.term.weekStartsSunday)
        guard let start = ScheduleDate.parse(timetable.term.startDate, calendar: calendar),
              let end = ScheduleDate.parse(timetable.term.endDate, calendar: calendar) else { return 0 }
        let anchor = ScheduleDate.weekStart(containing: start, calendar: calendar)
        struct Record {
            let course: Int
            let start: Int
            let end: Int
            let weeks: Set<Int>
        }
        let times = Dictionary(uniqueKeysWithValues: timetable.term.periods.map { ($0.number, $0) })
        var weekdays: [Int: [Record]] = [:]
        for (i, course) in timetable.plan.courses.enumerated() {
            for lesson in course.lessons where !lesson.unscheduled {
                guard let first = (lesson.startTime ?? lesson.startPeriod.flatMap { times[$0]?.start }).flatMap(ScheduleTime.minutes),
                      let last = (lesson.endTime ?? lesson.endPeriod.flatMap { times[$0]?.end }).flatMap(ScheduleTime.minutes) else { continue }
                let weekday: Int
                let weeks: Set<Int>
                if let date = lesson.date.flatMap({ ScheduleDate.parse($0, calendar: calendar) }) {
                    weekday = (calendar.component(.weekday, from: date) + 5) % 7 + 1
                    weeks = [ScheduleDate.weekNumber(fromWeekStart: anchor, to: date, calendar: calendar)]
                } else {
                    weekday = lesson.weekday
                    let offset = timetable.term.weekStartsSunday ? weekday % 7 : weekday - 1
                    let firstDay = calendar.date(byAdding: .day, value: offset, to: anchor) ?? start
                    let firstWeek = firstDay < start ? 2 : 1
                    let lastWeek = (calendar.dateComponents([.day], from: firstDay, to: end).day ?? 0) / 7 + 1
                    weeks = Set(lesson.weeks.filter { $0 >= firstWeek && $0 <= lastWeek })
                }
                weekdays[weekday, default: []].append(Record(course: i, start: first, end: last, weeks: weeks))
            }
        }
        var conflicts = 0
        var comparisons = 0
        for weekday in 1...7 {
            guard let sessions = weekdays[weekday]?.sorted(by: { $0.start < $1.start }) else { continue }
            for (i, a) in sessions.enumerated() {
                for b in sessions.dropFirst(i + 1) {
                    if b.start >= a.end { break }
                    if b.course == a.course { continue }
                    comparisons += 1
                    if comparisons > 100_000 {
                        notes.append(String(crid: "Only some overlaps could be checked. Review the timetable by date."))
                        return conflicts
                    }
                    if a.weeks.isDisjoint(with: b.weeks) { continue }
                    conflicts += 1
                    if conflicts <= 50 {
                        let first = timetable.plan.courses[a.course].name
                        let second = timetable.plan.courses[b.course].name
                        notes.append(String(crid: "\(first) and \(second) overlap."))
                    }
                }
            }
        }
        return conflicts
    }
}
