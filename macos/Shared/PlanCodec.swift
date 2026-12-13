import Foundation

enum PlanCodecError: LocalizedError, Equatable {
    case fileTooLarge
    case exportTooLarge
    case tooDeep
    case invalidStructure
    case invalidFormat
    case unsupportedVersion
    case missingName
    case missingCourses
    case courseLimit
    case lessonLimit
    case textLimit
    case privateMetadata
    case invalidCourse(Int)
    case invalidLesson(Int, Int, String)
    case invalidTermDates
    case invalidPeriods

    var errorDescription: String? {
        switch self {
        case .fileTooLarge: String(localized: "The timetable file is too large.")
        case .exportTooLarge: String(localized: "The timetable exceeds the 15 MiB exchange limit. Split it into smaller timetables to export.")
        case .tooDeep: String(localized: "The timetable file is nested too deeply.")
        case .invalidStructure: String(localized: "The timetable file is invalid or contains unsupported fields.")
        case .invalidFormat: String(localized: "This is not a Crid Next timetable file.")
        case .unsupportedVersion: String(localized: "This version of Crid Next JSON is unsupported.")
        case .missingName: String(localized: "Enter a timetable name.")
        case .missingCourses: String(localized: "The timetable must contain at least one course.")
        case .courseLimit: String(localized: "A timetable can contain up to 500 courses.")
        case .lessonLimit: String(localized: "A timetable can contain up to 3,000 class meetings.")
        case .textLimit: String(localized: "Some course information is too long.")
        case .privateMetadata: String(localized: "The timetable contains a restricted metadata field.")
        case .invalidCourse(let course): String(localized: "Course \(course) needs a name and at least one meeting.")
        case .invalidLesson(let course, let lesson, let reason): String(localized: "Course \(course), meeting \(lesson). \(reason)")
        case .invalidTermDates: String(localized: "Enter valid term dates with the end date on or after the start date.")
        case .invalidPeriods: String(localized: "Use consecutive periods starting at 1, with valid times that do not overlap.")
        }
    }
}

enum PlanCodec {
    private static let maximumTextLength = 10_000_000
    private static let restrictedField = #"api[ _-]?key|password|secret|credential|token|authorization|^key$"#

    static func decode(_ data: Data) throws -> PlanPackage {
        try checkTextSize(data)
        let json = data.starts(with: [0xEF, 0xBB, 0xBF]) ? data.dropFirst(3) : data
        try checkJSONStructure(json)
        let plan: PlanPackage
        do {
            plan = try JSONDecoder().decode(PlanPackage.self, from: json)
        } catch let error as PlanCodecError {
            throw error
        } catch {
            // Foundation's failures can describe values and keys from the source file.
            throw PlanCodecError.invalidStructure
        }
        try validate(plan)
        return plan
    }

    static func encode(_ plan: PlanPackage) throws -> Data {
        try validate(plan, term: nil, allowRestrictedFields: true)
        var safePlan = plan
        for index in safePlan.courses.indices {
            safePlan.courses[index].extra = safePlan.courses[index].extra.filter { !isRestricted($0.key) }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(safePlan)
        guard data.count <= 15 * 1024 * 1024 else { throw PlanCodecError.exportTooLarge }
        try checkTextSize(data)
        return data
    }

    static func validate(_ plan: PlanPackage, term: ScheduleTerm? = nil) throws {
        try validate(plan, term: term, allowRestrictedFields: false)
    }

    static func validate(_ course: Course, at index: Int, in term: ScheduleTerm) throws {
        try validate(course, at: index, limits: TermLimits(term), allowRestrictedFields: false)
    }

    private static func validate(_ plan: PlanPackage, term: ScheduleTerm?, allowRestrictedFields: Bool) throws {
        guard isNotBlank(plan.name) else { throw PlanCodecError.missingName }
        guard !plan.courses.isEmpty else { throw PlanCodecError.missingCourses }
        guard plan.courses.count <= 500 else { throw PlanCodecError.courseLimit }
        var meetingCount = 0
        let limits = try term.map(TermLimits.init)
        for (courseIndex, course) in plan.courses.enumerated() {
            meetingCount += course.lessons.count
            guard meetingCount <= 3_000 else { throw PlanCodecError.lessonLimit }
            try validate(course, at: courseIndex, limits: limits, allowRestrictedFields: allowRestrictedFields)
        }
    }

    private static func validate(_ course: Course, at index: Int, limits: TermLimits?, allowRestrictedFields: Bool) throws {
        guard isNotBlank(course.name), !course.lessons.isEmpty else { throw PlanCodecError.invalidCourse(index + 1) }
        guard course.name.utf16.count <= 300, course.credits.utf16.count <= 100,
              course.extra.count <= 100,
              course.extra.allSatisfy({ $0.key.utf16.count <= 100 && $0.value.utf16.count <= 8_000 }) else {
            throw PlanCodecError.textLimit
        }
        if !allowRestrictedFields && course.extra.keys.contains(where: isRestricted) { throw PlanCodecError.privateMetadata }
        for (lessonIndex, lesson) in course.lessons.enumerated() {
            if course.isExam && (lesson.unscheduled || lesson.date == nil || !lesson.weeks.isEmpty ||
                lesson.startPeriod != nil || lesson.endPeriod != nil || lesson.startTime == nil || lesson.endTime == nil) {
                throw PlanCodecError.invalidLesson(index + 1, lessonIndex + 1,
                                                   String(localized: "Each exam needs a date, a start time and an end time."))
            }
            guard lesson.location.utf16.count <= 1_000, lesson.teacher.utf16.count <= 1_000,
                  lesson.note.utf16.count <= 8_000 else { throw PlanCodecError.textLimit }
            if let failure = lessonFailure(lesson, limits: limits) {
                throw PlanCodecError.invalidLesson(index + 1, lessonIndex + 1, failure)
            }
        }
    }

    private static func lessonFailure(_ lesson: Lesson, limits: TermLimits?) -> String? {
        let hasPeriods = lesson.startPeriod != nil || lesson.endPeriod != nil
        let hasTimes = lesson.startTime != nil || lesson.endTime != nil
        if lesson.unscheduled {
            guard lesson.weekday == 0, lesson.date == nil, !hasPeriods, !hasTimes else {
                return String(localized: "An unscheduled meeting cannot specify a weekday, date, period or time.")
            }
        } else if !(1...7).contains(lesson.weekday) {
            return String(localized: "The weekday must be between 1 and 7.")
        }
        if lesson.date == nil && lesson.weeks.isEmpty {
            return String(localized: "Enter a date or one or more teaching weeks.")
        }
        if lesson.weeks.count > 366 || !lesson.weeks.allSatisfy({ (1...Int(Int32.max)).contains($0) }) {
            return String(localized: "Use up to 366 positive teaching week numbers.")
        }
        if let limits, lesson.weeks.contains(where: { $0 > limits.maximumWeek }) {
            return String(localized: "A teaching week falls outside the term. Adjust the term or the meeting.")
        }
        if let value = lesson.date {
            guard ScheduleDate.isValid(value) else { return String(localized: "The meeting date is invalid.") }
            if let limits {
                guard let date = ScheduleDate.parse(value, calendar: limits.calendar),
                      (limits.first...limits.last).contains(date) else {
                    return String(localized: "The meeting date falls outside the term.")
                }
            }
        }
        if lesson.unscheduled { return nil }
        if let limits, lesson.date == nil, !limits.canSchedule(weeks: lesson.weeks, weekday: lesson.weekday) {
            return String(localized: "No meeting falls within the term. Adjust the weekday or teaching weeks.")
        }
        if !hasPeriods && !hasTimes { return String(localized: "Enter periods or the start and end times.") }

        if hasPeriods {
            guard let start = lesson.startPeriod, let end = lesson.endPeriod,
                  start >= 1, start <= end, end <= Int(Int32.max) else {
                return String(localized: "The period range is invalid.")
            }
            if let limits, end > limits.periods.count {
                return String(localized: "The period range falls outside the term's bell times.")
            }
        }
        if hasTimes {
            guard let start = lesson.startTime.flatMap(ScheduleTime.minutes),
                  let end = lesson.endTime.flatMap(ScheduleTime.minutes), start < end else {
                return String(localized: "Enter valid start and end times.")
            }
            if let limits, let first = lesson.startPeriod, let last = lesson.endPeriod,
               start != limits.periods[first]?.start || end != limits.periods[last]?.end {
                return String(localized: "The explicit times must match the bell times when both are provided.")
            }
        }
        return nil
    }

    private static func isNotBlank(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func isRestricted(_ field: String) -> Bool {
        field.precomposedStringWithCompatibilityMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .range(of: restrictedField, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func checkTextSize(_ data: Data) throws {
        guard data.count <= maximumTextLength * 3 else { throw PlanCodecError.fileTooLarge }
        guard let text = String(data: data, encoding: .utf8) else { throw PlanCodecError.invalidStructure }
        guard data.count <= maximumTextLength || text.utf16.count <= maximumTextLength else {
            throw PlanCodecError.fileTooLarge
        }
    }

    private static func checkJSONStructure(_ data: Data) throws {
        var depth = 0
        var quoted = false
        var escaped = false
        var followsDigit = false
        for byte in data {
            if quoted {
                if escaped { escaped = false }
                else if byte == 0x5C { escaped = true } // Backslash
                else if byte == 0x22 { quoted = false }
                continue
            }
            switch byte {
            case 0x22: quoted = true
            case 0x7B, 0x5B: // Opening brace or bracket
                depth += 1
                if depth > 64 { throw PlanCodecError.tooDeep }
            case 0x7D, 0x5D:
                depth -= 1
                if depth < 0 { throw PlanCodecError.invalidStructure }
            case 0x2E, 0x45, 0x65:
                // All numeric fields are integer tokens. JSONDecoder also accepts 1.0 and 1e0 as Int.
                if followsDigit { throw PlanCodecError.invalidStructure }
            default: break
            }
            followsDigit = (0x30...0x39).contains(byte)
        }
    }
}

private struct TermLimits {
    let calendar: Calendar
    let first: Date
    let last: Date
    let maximumWeek: Int
    let periods: [Int: (start: Int?, end: Int?)]

    init(_ term: ScheduleTerm) throws {
        try term.validate()
        let calendar = ScheduleDate.calendar(in: .gmt, weekStartsSunday: term.weekStartsSunday)
        self.calendar = calendar
        guard let first = ScheduleDate.parse(term.startDate, calendar: calendar),
              let last = ScheduleDate.parse(term.endDate, calendar: calendar) else {
            throw PlanCodecError.invalidTermDates
        }
        self.first = first
        self.last = last
        maximumWeek = ScheduleDate.weekNumber(from: first, to: last, calendar: calendar)
        periods = Dictionary(uniqueKeysWithValues: term.periods.map {
            ($0.number, (ScheduleTime.minutes($0.start), ScheduleTime.minutes($0.end)))
        })
    }

    func canSchedule(weeks: [Int], weekday: Int) -> Bool {
        let offset = calendar.firstWeekday == 1 ? weekday % 7 : weekday - 1
        let firstOffset = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        let lastOffset = (calendar.component(.weekday, from: last) - calendar.firstWeekday + 7) % 7
        return weeks.contains { ($0 > 1 || offset >= firstOffset) && ($0 < maximumWeek || offset <= lastOffset) }
    }
}
