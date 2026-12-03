import Foundation

@main
struct CoreChecks {
    static func main() {
        var checks: [(String, () throws -> Void)] = [
            ("Upstream example and UTF-8 BOM", checkUpstreamExample),
            ("Android export fields and semantic round-trip", checkExchange),
            ("Invalid JSON, version and private fields", checkRejections),
            ("Term dates and period validation", checkTerm),
            ("Natural weeks, odd/even lessons and specific dates", checkWeeks),
            ("Next lesson, including gaps between teaching days", checkNext),
            ("Local wall-clock time across daylight saving", checkDaylightSaving)
        ]
        #if os(macOS)
        checks.append(("Local storage revisions and selection", checkStoredRevisions))
        checks.append(("Corruption preserves local files", checkCorruptStorage))
        #endif

        var failureCount = 0
        for (name, check) in checks {
            do {
                try check()
                print("PASS  \(name)")
            } catch {
                failureCount += 1
                print("FAIL  \(name) — \(error.localizedDescription)")
            }
        }
        print("\(checks.count - failureCount)/\(checks.count) checks passed")
        if failureCount > 0 { exit(1) }
    }

    private static let exampleURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "examples/timetable.json")

    private static func checkUpstreamExample() throws {
        let data = try Data(contentsOf: exampleURL)
        let example = try PlanCodec.decode(data)
        let bomExample = try PlanCodec.decode(Data([0xEF, 0xBB, 0xBF]) + data)
        try expect(example.name == "示例课表" && example.courses.count == 3, "Read Android's public sample")
        try expect(bomExample.courses.first?.lessons == example.courses.first?.lessons, "UTF-8 BOM is ignored")
        let friday = try unwrap(example.courses.first?.lessons.last)
        try expect(friday.weeks == [2, 4, 6, 8, 10, 12, 14, 16], "The sample's alternating weeks are retained")
        try expect(friday.startPeriod == 3 && friday.endPeriod == 4 && friday.startTime == nil,
                   "Optional fields default to nil")
        try expect(example.courses.last?.lessons.first?.unscheduled == true, "Read the sample's unscheduled record")
        try expect(PlanCodec.decode(PlanCodec.encode(example)) == example, "Export re-import preserves the whole sample")
    }

    private static func checkExchange() throws {
        let androidExport = #"""
        {"format":"crid-next","version":1,"name":"我的课表","courses":[
          {"id":"android-id","name":"数学 [1.0] \"实验\"","color":-2147483648,"credits":"3","extra":{"课程类别":"必修"},"lessons":[
            {"weeks":[5,1,3,1],"weekday":1,"startPeriod":1,"endPeriod":2,"date":null,"startTime":null,"endTime":null,
             "location":"A301","teacher":"张老师","note":"每段保留","unscheduled":false},
            {"weeks":[2],"weekday":7,"startPeriod":4,"endPeriod":4,"date":"2026-09-14","startTime":"10:55:00.000","endTime":"11:40:00"},
            {"weeks":[5,9,13],"weekday":0,"unscheduled":true,"location":"待定"}
          ]}
        ]}
        """#
        let plan = try PlanCodec.decode(Data(androidExport.utf8))
        let course = try unwrap(plan.courses.first)
        try expect(course.id == "android-id" && course.color == Int32.min && course.credits == "3", "Keep Android identity and signed ARGB")
        try expect(course.lessons[0].weeks == [5, 1, 3, 1], "Preserve recurrence order and repeated week entries")
        try expect(course.lessons[1].weekday == 7 && course.lessons[1].startTime == "10:55:00.000", "Keep original date and time fields")
        try expect(course.lessons[2].weekday == 0 && course.lessons[2].date == nil && course.lessons[2].unscheduled,
                   "Keep pending class metadata")
        let exported = try PlanCodec.encode(plan)
        let root = try unwrap(try JSONSerialization.jsonObject(with: exported) as? [String: Any])
        try expect(Set(root.keys) == ["format", "version", "name", "courses"], "Local term and preferences stay out of the exchange file")
        try expect(root["version"] as? Int == 1 && root["format"] as? String == "crid-next", "Export format identifiers")
        try expect(PlanCodec.decode(exported) == plan, "Round-trip full Android fields")

        var locallyEdited = plan
        locallyEdited.courses[0].extra["ＡＰＩ＿Ｋｅｙ"] = "private-value"
        let sanitized = try PlanCodec.decode(PlanCodec.encode(locallyEdited))
        try expect(sanitized == plan, "Strip only restricted extra fields from export")
    }

    private static func checkRejections() throws {
        let valid = #"{"format":"crid-next","version":1,"name":"Example","courses":[{"name":"Math","lessons":[{"weeks":[1],"startPeriod":1,"endPeriod":2}]}]}"#
        let replacements = [
            (#""version":1"#, #""version":"1""#),
            (#""version":1"#, #""version":1.0"#),
            (#""version":1"#, #""version":1e0"#),
            (#""version":1"#, #""version":2"#),
            (#""version":1,"#, ""),
            (#""courses":["#, #""semester":{},"courses":["#),
            (#""name":"Math"#, #""teacher":"unexpected","name":"Math"#),
            (#""weeks":[1]"#, #""weeks":[1],"unexpected":{"secret":"private-input"}"#),
            (#""weeks":[1]"#, #""weeks":null"#),
            (#""weeks":[1]"#, #""weeks":[true]"#),
            (#""weeks":[1]"#, #""weeks":[2147483648]"#),
            (#""weeks":[1]"#, #""weeks":[0]"#),
            (#""weeks":[1]"#, #""weeks":[1],"unscheduled":true"#),
            (#""weeks":[1]"#, #""weeks":[1],"date":"2026-02-29""#),
            (#""endPeriod":2"#, #""endPeriod":null"#),
            (#""endPeriod":2"#, #""endPeriod":2,"color":1"#)
        ]
        for (before, after) in replacements {
            try expect(valid.contains(before), "The corrupted field exists in the fixture")
            let input = valid.replacingOccurrences(of: before, with: after)
            try expectRejected { try PlanCodec.decode(Data(input.utf8)) }
        }
        let nested = String(repeating: "[", count: 65) + String(repeating: "]", count: 65)
        try expectRejected(.tooDeep) { try PlanCodec.decode(Data(nested.utf8)) }
        let restricted = valid.replacingOccurrences(of: #""name":"Math"#,
                                                    with: #""extra":{"password":"private-input"},"name":"Math"#)
        try expectRejected(.privateMetadata) { try PlanCodec.decode(Data(restricted.utf8)) }
        let exampleCourse = try unwrap(try PlanCodec.decode(Data(valid.utf8)).courses.first)
        try expectRejected(.courseLimit) {
            try PlanCodec.validate(PlanPackage(name: "Too many", courses: Array(repeating: exampleCourse, count: 501)))
        }
        var repeated = exampleCourse
        repeated.lessons = Array(repeating: try unwrap(exampleCourse.lessons.first), count: 3_001)
        try expectRejected(.lessonLimit) { try PlanCodec.validate(PlanPackage(name: "Too many", courses: [repeated])) }
        repeated.lessons = [Lesson(weeks: Array(repeating: 1, count: 367), startPeriod: 1, endPeriod: 1)]
        try expectRejected { try PlanCodec.validate(PlanPackage(name: "Too many", courses: [repeated])) }
        try expectRejected(.missingCourses) { try PlanCodec.encode(PlanPackage(name: "Empty", courses: [])) }
    }

    private static func checkTerm() throws {
        let term = ScheduleTerm(startDate: "2026-09-07", endDate: "2026-10-11")
        try term.validate()
        try expect(ScheduleTerm.defaultPeriods.count == 12 && ScheduleTerm.defaultPeriods[1].end == "09:40",
                   "Use the Android default bell times")
        var invalidTerm = term
        invalidTerm.startDate = "2026-02-29"
        try expectRejected(.invalidTermDates) { try invalidTerm.validate() }
        invalidTerm = term
        invalidTerm.periods[1].start = "08:40"
        try expectRejected(.invalidPeriods) { try invalidTerm.validate() }
        invalidTerm = term
        invalidTerm.periods.remove(at: 1)
        try expectRejected(.invalidPeriods) { try invalidTerm.validate() }

        var lesson = Lesson(weeks: [4], startPeriod: 1, endPeriod: 2, startTime: "08:00:00.000", endTime: "09:40")
        try PlanCodec.validate(plan(with: lesson), term: term)
        lesson.startTime = "08:01"
        try PlanCodec.validate(plan(with: lesson))
        try expectRejected { try PlanCodec.validate(plan(with: lesson), term: term) }
        lesson.startTime = nil
        lesson.endTime = nil
        lesson.endPeriod = 13
        try expectRejected { try PlanCodec.validate(plan(with: lesson), term: term) }
        lesson.endPeriod = 2
        lesson.weeks = [9]
        try expectRejected { try PlanCodec.validate(plan(with: lesson), term: term) }
        lesson.weeks = []
        lesson.date = "2026-09-01"
        try expectRejected { try PlanCodec.validate(plan(with: lesson), term: term) }
        try expect(ScheduleTime.minutes("23:59:00.000000000") == 1_439, "Accept zero seconds and nanoseconds")
        try expect(ScheduleTime.minutes("23:59:01") == nil && ScheduleTime.minutes("24:00") == nil, "Reject invalid clock times")
        try expect(ScheduleDate.isValid("2028-02-29") && !ScheduleDate.isValid("1900-02-29"), "Use Gregorian leap dates")
    }

    private static func checkWeeks() throws {
        let term = ScheduleTerm(startDate: "2026-09-02", endDate: "2026-10-13")
        let odd = Course(name: "Odd", lessons: [Lesson(weeks: [1, 3, 5, 7], weekday: 3, startPeriod: 1, endPeriod: 2)])
        let even = Course(name: "Even", lessons: [Lesson(weeks: [2, 4, 6], weekday: 1, startPeriod: 3, endPeriod: 4)])
        let sunday = Course(name: "Sunday", lessons: [Lesson(weeks: [2], weekday: 7, startTime: "16:00", endTime: "17:00")])
        let fixed = Course(name: "Fixed", lessons: [Lesson(weeks: [3], weekday: 7, date: "2026-09-08", startTime: "08:45", endTime: "09:30")])
        let pending = Course(name: "Pending", lessons: [Lesson(weeks: [1, 2, 3], weekday: 0, unscheduled: true)])
        var timetable = SavedTimetable(plan: PlanPackage(name: "Weeks", courses: [odd, even, sunday, fixed, pending]), term: term)
        let mondayStart = ScheduleEngine(timetable: timetable, timeZone: .gmt)
        try expect(mondayStart.weekStart(containing: day("2026-09-02")) == day("2026-08-31"), "Week 1 is anchored to Monday")
        try expect(mondayStart.weekNumber(on: day("2026-09-06")) == 1, "Sunday is still in the first Monday week")
        try expect(mondayStart.weekNumber(on: day("2026-09-07")) == 2, "Next Monday starts week 2")
        try expect(mondayStart.weekNumber(on: day("2026-10-13")) == 7, "Keep the partial final natural week")
        try expect(mondayStart.weekNumber(on: day("2026-10-14")) == nil, "Do not show an out-of-term week number")
        try expect(mondayStart.lessons(on: day("2026-09-01")).isEmpty, "No classes before the term starts")
        try expect(mondayStart.lessons(on: day("2026-09-09")).isEmpty, "Skip odd-week and pending classes on an even Wednesday")
        let firstOdd = try unwrap(try mondayStart.lessons(on: day("2026-09-02")).first)
        try expect(firstOdd.courseName == "Odd" && firstOdd.startMinute == 480 && firstOdd.endMinute == 580,
                   "Resolve multiple periods including the intermission")
        try expect(mondayStart.lessons(on: day("2026-09-07")).map(\.courseName) == ["Even"], "Schedule even-week classes")
        try expect(mondayStart.lessons(on: day("2026-09-08")).map(\.courseName) == ["Fixed"], "Use the actual fixed date")
        try expect(mondayStart.lessons(on: day("2026-09-13")).map(\.courseName) == ["Sunday"], "Find a weekend class")
        try expect(mondayStart.lessons(on: day("2026-09-15")).isEmpty, "A fixed date is not a repeating class")

        timetable.term.weekStartsSunday = true
        let sundayStart = ScheduleEngine(timetable: timetable, timeZone: .gmt)
        try expect(sundayStart.weekStart(containing: day("2026-09-02")) == day("2026-08-30"), "Optional Sunday week boundary")
        try expect(sundayStart.weekNumber(on: day("2026-09-06")) == 2, "First Sunday boundary starts week 2")
        try expect(sundayStart.lessons(on: day("2026-09-06")).map(\.courseName) == ["Sunday"], "ISO weekdays are independent of week start")
    }

    private static func checkNext() throws {
        let term = ScheduleTerm(startDate: "2026-09-07", endDate: "2027-04-04")
        let a = Lesson(weeks: [1], startTime: "08:00", endTime: "09:00")
        let b = Lesson(weeks: [1], startTime: "09:30", endTime: "10:00")
        let c = Lesson(weeks: [23], weekday: 1, startTime: "13:00", endTime: "14:00")
        let earlierDate = Lesson(date: "2026-10-31", startTime: "12:15", endTime: "13:00")
        let plan = PlanPackage(name: "Next", courses: [Course(name: "Class", lessons: [a, b, c, earlierDate])])
        let engine = ScheduleEngine(timetable: SavedTimetable(plan: plan, term: term), timeZone: .gmt)
        let early = try day("2026-09-06")
        let monday = try day("2026-09-07")
        try expect(engine.nextLesson(after: early)?.lesson == a, "Find a lesson before the term starts")
        try expect(engine.nextLesson(after: monday.addingTimeInterval(8 * 3_600))?.lesson == b, "Exclude a lesson at its start boundary")
        try expect(engine.nextLesson(after: monday.addingTimeInterval(10 * 3_600))?.lesson == earlierDate, "Prefer an earlier fixed date")
        try expect(engine.nextLesson(after: day("2026-11-01"))?.lesson == c, "Search across many unscheduled weeks")
        try expect(engine.nextLesson(after: day("2027-04-04")) == nil, "No next class after the final class")
    }

    private static func checkDaylightSaving() throws {
        let zone = try unwrap(TimeZone(identifier: "America/Los_Angeles"))
        let term = ScheduleTerm(startDate: "2026-03-02", endDate: "2026-03-15")
        let shift = Lesson(weekday: 7, date: "2026-03-08", startTime: "02:00", endTime: "03:00")
        let monday = Lesson(weeks: [2], startTime: "08:00", endTime: "09:00")
        let plan = PlanPackage(name: "Clock", courses: [Course(name: "Class", lessons: [shift, monday])])
        let engine = ScheduleEngine(timetable: SavedTimetable(plan: plan, term: term), timeZone: zone)
        let beforeSwitch = try day("2026-03-07", timeZone: zone)
        let occurrence = try unwrap(engine.nextLesson(after: beforeSwitch))
        try expect(occurrence.lesson == monday, "Skip a nonexistent local time range and continue looking")
        try expect(engine.calendar.component(.hour, from: occurrence.start) == 8, "Keep wall-clock time across DST")
        try expect(engine.weekNumber(on: occurrence.date) == 2, "Keep week numbering across DST")
    }

    #if os(macOS)
    private static func checkStoredRevisions() throws {
        try withTemporaryStorage { storage in
            let fresh = try storage.loadSelection()
            try expect(fresh.timetable == nil && fresh.index.timetables.isEmpty, "A fresh store has no selection")
            let plan = try PlanCodec.decode(Data(contentsOf: exampleURL))
            let term = ScheduleTerm(startDate: "2026-09-07", endDate: "2027-01-10")
            var first = SavedTimetable(plan: plan, term: term)
            let saved = try storage.save(first, replacing: nil)
            let initialReference = try unwrap(saved.index.active)
            let second = SavedTimetable(plan: PlanPackage(name: "Empty timetable", courses: []), term: term)
            let secondSelection = try storage.save(second, replacing: nil)
            let secondReference = try unwrap(secondSelection.index.active)
            try expect(storage.loadSelection().timetable == second, "An empty created timetable survives local storage")

            first.plan.name = "Renamed timetable"
            let updated = try storage.save(first, replacing: initialReference)
            let updatedReference = try unwrap(updated.index.active)
            try expect(updatedReference.revision != initialReference.revision, "Saving creates a new revision")
            let reopened = TimetableStorage(directory: storage.directory)
            try expect(reopened.loadSelection().timetable == first, "An independent reader sees the latest revision")
            do {
                _ = try storage.save(first, replacing: initialReference)
                throw CheckFailure("A stale save should be rejected")
            } catch StorageError.changed {}
            do {
                _ = try storage.delete(initialReference)
                throw CheckFailure("A stale deletion should be rejected")
            } catch StorageError.changed {}
            try expect(reopened.loadSelection().timetable == first, "Stale operations preserve the current revision")
            try expect(storage.select(second.id).timetable == second, "Switch active timetable")
            try expect(storage.delete(secondReference).timetable == first, "Deleting active timetable selects a remaining timetable")
            let empty = try storage.delete(updatedReference)
            try expect(empty.index.active == nil && empty.timetable == nil, "Deleting the last timetable clears the selection")
        }
    }

    private static func checkCorruptStorage() throws {
        try withTemporaryStorage { storage in
            let timetable = SavedTimetable(plan: plan(with: Lesson(weeks: [1], startPeriod: 1, endPeriod: 2)),
                                           term: ScheduleTerm(startDate: "2026-09-07", endDate: "2026-10-11"))
            let saved = try storage.save(timetable, replacing: nil)
            let reference = try unwrap(saved.index.active)
            let index = storage.directory.appending(path: "index.json")
            let revision = storage.directory.appending(path: reference.revision.uuidString).appendingPathExtension("json")
            let originalIndex = try Data(contentsOf: index)
            let damaged = Data("{truncated".utf8)

            try damaged.write(to: index, options: .atomic)
            do {
                _ = try storage.save(timetable, replacing: reference)
                throw CheckFailure("A damaged index should block writes")
            } catch StorageError.invalidData {}
            try expect(Data(contentsOf: index) == damaged, "Never replace a corrupt local index")
            try originalIndex.write(to: index, options: .atomic)

            try damaged.write(to: revision, options: .atomic)
            do {
                _ = try storage.loadSelection()
                throw CheckFailure("A damaged revision must be surfaced")
            } catch StorageError.invalidData {}
            try expect(Data(contentsOf: revision) == damaged, "Keep the damaged revision for recovery")
        }
    }

    private static func withTemporaryStorage(_ run: (TimetableStorage) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "crid-next-checks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try run(TimetableStorage(directory: directory))
    }
    #endif

    private static func day(_ value: String, timeZone: TimeZone = .gmt) throws -> Date {
        try unwrap(ScheduleDate.parse(value, calendar: ScheduleDate.calendar(in: timeZone)))
    }

    private static func plan(with lesson: Lesson) -> PlanPackage {
        PlanPackage(name: "Classes", courses: [Course(name: "Math", lessons: [lesson])])
    }

    private static func expect(
        _ condition: @autoclosure () throws -> Bool,
        _ description: String,
        line: UInt = #line
    ) throws {
        guard try condition() else { throw CheckFailure("Line \(line). \(description)") }
    }

    private static func unwrap<Value>(_ value: Value?, line: UInt = #line) throws -> Value {
        guard let value else { throw CheckFailure("Line \(line). Expected a value.") }
        return value
    }

    private static func expectRejected<Value>(_ expected: PlanCodecError? = nil, _ run: () throws -> Value, line: UInt = #line) throws {
        do {
            _ = try run()
        } catch let error as PlanCodecError {
            if let expected { try expect(error == expected, "Expected \(expected), got \(error)", line: line) }
            try expect(!error.localizedDescription.contains("private-input"), "The failure does not echo input", line: line)
            return
        }
        throw CheckFailure("Line \(line). Expected the plan to be rejected.")
    }

    private struct CheckFailure: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }
}
