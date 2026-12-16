import AppKit
import AppIntents
import Foundation
import QuartzCore
import PDFKit
import ImageIO

@main
struct CoreChecks {
    static func main() {
        let checks: [(String, () throws -> Void)] = [
            ("Upstream example and UTF-8 BOM", checkUpstreamExample),
            ("Android export fields and semantic round-trip", checkExchange),
            ("Android's byte limit on timetable exports", checkExportSize),
            ("Campus semester checks across academic years", checkCampusTerm),
            ("BNU exports match the six upstream fixtures", checkCampusExports),
            ("Compressed XLSX, shared strings and formula rejection", checkCampusXlsx),
            ("Chinese HTML encodings and empty grid fields", checkCampusHTML),
            ("Exams stay distinct across import, holidays and Android exchange", checkExams),
            ("Zhuhai exam rounds, repeated headers and seats", checkZhuhaiExamTable),
            ("Unrecognized campus exports are rejected", checkCampusRejections),
            ("Invalid JSON, version and private fields", checkRejections),
            ("Term dates and period validation", checkTerm),
            ("Natural weeks, odd/even lessons and specific dates", checkWeeks),
            ("Ordering of fixed exams, dated classes and regular classes", checkMergedDays),
            ("One week per trackpad gesture, including delayed momentum", checkWeekSwipe),
            ("Touch cadence, release velocity and edge resistance at 60–360 Hz", checkSwipeCadence),
            ("Release timing and display changes", checkWeekReleaseMotion),
            ("Next lesson, including gaps between teaching days", checkNext),
            ("Verified holiday notices and amendments", checkHolidayUpdates),
            ("On-device fallback and confirmed make-up dates", checkCalendarFallback),
            ("Holiday modes, confirmed make-up dates, and upcoming classes", checkHolidays),
            ("Upgrading appearance-only widgets and choosing a week layout", checkWeekConfiguration),
            ("Week widget compact titles", checkWeekTitles),
            ("Week widget layout choices, alignment and dense days", checkWeekGrid),
            ("Widget transitions for make-up days, exams and midnight", checkWidgetTimelines),
            ("Week grid batches keep progress ticks and upcoming bells", checkWeekGridBatches),
            ("Widget calendar selection and month boundaries", checkWidgetCalendar),
            ("Widget timetable, exam, and semester rollovers", checkDesktopWidgets),
            ("Live clock quadrants cover the lesson without gaps", checkClockQuarters),
            ("Free slots across simultaneous classes and recesses", checkFreeSlots),
            ("Local wall-clock time across daylight saving", checkDaylightSaving),
            ("Local storage revisions and selection", checkStoredRevisions),
            ("Semester changes, legacy migration and atomic rollback", checkSemesters),
            ("Weekly time excludes recesses and counts overlapping exams once", checkWeeklyProgress),
            ("Collision lanes and selectable meetings in narrow windows", checkLanes),
            ("Schedule display, live breaks and other weeks", checkPresentation),
            ("Today ends at the last session and resets at local midnight", checkDayEnd),
            ("Import merge, replacement and conflicts", checkPlanImports),
            ("Full date ranges, PNG strips and searchable PDF", checkExports),
            ("Course contrast in light and dark appearances", checkTones),
            ("Stable local date across export pages", checkExportCalendar),
            ("Optical centering for date numbers, widgets and exported labels", checkOptics),
            ("Course edits stay within the selected term", checkCourseEdits),
            ("Corruption preserves local files", checkCorruptStorage)
        ]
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

    private static func checkExportSize() throws {
        let lesson = Lesson(weeks: [1], startPeriod: 1, endPeriod: 1, note: String(repeating: "课", count: 7_500))
        var plan = PlanPackage(name: "课表", courses: [Course(name: "物理", lessons: Array(repeating: lesson, count: 670))])
        let below = try PlanCodec.encode(plan)
        try expect(below.count < 15 * 1024 * 1024 && below.count > 14 * 1024 * 1024, "Export within the Android byte limit")
        plan.courses[0].lessons.append(contentsOf: Array(repeating: lesson, count: 50))
        try expectRejected(.exportTooLarge) { try PlanCodec.encode(plan) }
        let legacy = try JSONEncoder().encode(plan)
        try expect(legacy.count > 15 * 1024 * 1024 && (try PlanCodec.decode(legacy)) == plan,
                   "Existing Mac files over the exchange limit remain readable")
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
        for minute in 0...1_440 {
            let expected = String(format: "%02ld:%02ld", minute / 60, minute % 60)
            try expect(ScheduleTime.format(minute) == expected, "Keep both digits for the full-day time axis")
        }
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


    private static func checkMergedDays() throws {
        let term = ScheduleTerm(startDate: "2026-09-07", endDate: "2026-09-27")
        let weekly = Lesson(weeks: [2, 1, 2], weekday: 1, startTime: "09:00", endTime: "09:45")
        let fixed = Lesson(date: "2026-09-07", startTime: "09:00", endTime: "09:45")
        let exam = Lesson(date: "2026-09-07", startTime: "09:00", endTime: "11:00")
        let early = Lesson(date: "2026-09-07", startTime: "08:00", endTime: "08:30")
        let late = Lesson(weeks: [1], weekday: 1, startTime: "13:00", endTime: "14:00")
        let midnight = Lesson(date: "2026-09-09", startTime: "00:00", endTime: "00:30")
        let courses = [
            Course(name: "Ｂ", lessons: [weekly, early]),
            Course(name: "b", lessons: [fixed]),
            Course(name: "A", lessons: [weekly, late]),
            Course(name: "b", lessons: [exam], isExam: true),
            Course(name: "Midnight", lessons: [midnight])
        ]
        var table = SavedTimetable(plan: PlanPackage(name: "Mixed", courses: courses), term: term)
        let engine = ScheduleEngine(timetable: table, timeZone: .gmt, holidays: HolidaySettings(enabled: false))
        table.plan.courses.removeAll()
        let monday = try day(term.startDate)
        let scheduled = engine.lessons(on: monday)
        try expect(scheduled.map(\.courseIndex) == [0, 3, 2, 0, 1, 2],
                   "Equal starts put exams first, then sort by time, normalized name and source order")
        try expect(scheduled.map(\.lesson) == [early, exam, weekly, weekly, fixed, late],
                   "Resolving a saved snapshot keeps the original course and meeting indices")
        let rollover = try day("2026-09-09")
        try expect(engine.nextLesson(onOrAfterDay: rollover)?.start == rollover, "Include a midnight start")
        try expect(engine.nextLesson(after: rollover)?.start == day("2026-09-14").addingTimeInterval(9 * 3_600),
                   "A query strictly after midnight must skip the meeting at midnight")
        try expect(engine.nextLesson(onOrAfterDay: day("2026-09-15")) == nil, "Stop at the last scheduled week")
    }

    /// Replay a contact in points, with positive travel always aimed at the requested week.
    private struct Drag {
        let width: CGFloat
        let sign: CGFloat
        var gesture = WeekSwipeGesture()
        var time = 0.0

        init(_ turn: WeekTurn = .next, width: CGFloat = 1_120) {
            self.width = width
            sign = -CGFloat(turn.rawValue)
        }

        @discardableResult
        mutating func send(_ phase: WeekSwipeGesture.Phase, _ x: CGFloat = 0, _ y: CGFloat = 0,
                           after seconds: Double = 1 / 60, inside: Bool = true) -> WeekSwipeGesture.Update {
            time += seconds
            let event = WeekSwipeGesture.Event(phase: phase, x: sign * x, y: y, timestamp: time,
                                               firstSampleInterval: phase == .began ? seconds : nil)
            return gesture.update(event, width: width, inside: inside)
        }

        func points(_ change: WeekSwipeGesture.Update, line: UInt = #line) throws -> CGFloat {
            guard case .move(let offset) = change else { throw CheckFailure("Line \(line). Expected motion, got \(change)") }
            return offset * sign * width
        }

        mutating func move(_ x: CGFloat, to target: CGFloat, after seconds: Double = 1 / 60,
                           inside: Bool = true, line: UInt = #line) throws {
            let update = send(.changed, x, after: seconds, inside: inside)
            let actual = try points(update, line: line)
            try expect(abs(actual - target) < 0.001, "\(width) wide, expected \(target) points, got \(actual)", line: line)
        }
    }

    private static func checkWeekSwipe() throws {
        var drag = Drag()
        try expect(drag.send(.began, 50, inside: false) == .passThrough, "A contact outside the board stays outside")
        try expect(drag.send(.changed, 500) == .passThrough, "Moving onto the board cannot capture that contact")
        drag.send(.began, 6)
        drag.gesture.interrupt()
        try expect(drag.send(.ended) == .passThrough, "A navigation command supersedes the previous drag")
        for x: CGFloat in [0, 1] {
            drag.send(.began, x)
            try expect(drag.send(.changed, 0, 2) == .passThrough, "Pass vertical motion to the scroll view")
            try expect(drag.send(.changed, 1, 6) == (x == 0 ? .passThrough : .yieldToVertical), "Return a diagonal start")
            for phase: WeekSwipeGesture.Phase in [.changed, .ended, .momentum] {
                try expect(drag.send(phase, 300, 5) == .passThrough, "A vertical scroll keeps its axis")
            }
        }
        try expect(drag.send(.wheel, 20, after: 1) == .finish(.next), "A horizontal wheel can flip one week")
        for _ in 1...12 { try expect(drag.send(.wheel, 50, after: 0.1) == .consume, "Ignore wheel bursts") }
        try expect(drag.send(.wheel, -70, after: 0.8) == .finish(.previous), "Accept a new wheel burst")

        for turn in WeekTurn.allCases {
            var touch = Drag(turn)
            try expect(touch.send(.began) == .passThrough, "A stationary touch is silent")
            try expect(touch.send(.changed, 0.5) == .passThrough, "Accumulate sub-point input")
            try touch.move(0.5, to: 1)
            try touch.move(10, to: 11)
            try expect(touch.send(.ended) == .finish(nil), "A short nudge returns home")
            touch.send(.began)
            for i in 1...12 { try touch.move(1, to: CGFloat(i)) }
            try expect(touch.send(.ended) == .finish(turn), "Twelve points is sufficient")
            try expect(touch.send(.ended) == .passThrough && touch.send(.changed, 300) == .consume, "No orphan release")
            for _ in 1...8 { try expect(touch.send(.momentum, 8_000, after: 0.6) == .consume, "Ignore delayed momentum") }
            touch.send(.began)
            try touch.move(4_000, to: 12, after: 0.01)
            try expect(touch.send(.mayBegin) == .passThrough, "Tentative contacts do not interrupt a drag")
            try touch.move(4_000, to: 52, after: 0.3)
            try touch.move(-12, to: 40)
            try expect(touch.send(.cancelled) == .finish(nil), "Cancel even a long drag")
            touch.send(.began)
            try expect(touch.send(.changed, 4_000, after: 0) == .consume, "Zero-time input cannot jump visually")
            try expect(touch.send(.ended) == .finish(turn), "A short flick can still turn")
            touch.send(.began)
            try touch.move(4_000, to: 9.6, after: 0.008)
            try touch.move(-9, to: 0.6)
            try expect(touch.send(.ended) == .finish(nil), "Reversing a flick cancels its intent")
        }

        let width = drag.width
        var native = WeekSwipeGesture()
        var nativeTime: CGEventTimestamp = 1_000_000_000
        func receive(_ x: Int32, phase: Int64 = 0, momentum: Int64 = 0,
                     units: CGScrollEventUnit = .pixel) throws -> WeekSwipeGesture.Update {
            let scroll = try unwrap(CGEvent(scrollWheelEvent2Source: nil, units: units, wheelCount: 2,
                                            wheel1: 0, wheel2: x, wheel3: 0))
            scroll.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
            scroll.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
            nativeTime += 8_333_333
            scroll.timestamp = nativeTime
            let sample = WeekSwipeGesture.Event(scroll: try unwrap(NSEvent(cgEvent: scroll)))
            return native.update(sample, width: width, inside: true)
        }
        try expect(receive(-2_000) == .passThrough, "An unphased precise event cannot start a page turn")
        try expect(receive(-120, phase: 1) != .passThrough, "Decode the native finger-down event")
        let nativeDrag = try receive(-2_000, phase: 2)
        guard case .move(let nativePosition) = nativeDrag else { throw CheckFailure("Expected a native drag.") }
        try expect(abs(nativePosition * width + 20) < 0.001, "Use native event timestamps to limit displayed travel")
        try expect(receive(0, phase: 4) == .finish(.next), "Decode the native release")
        try expect(receive(-3_000, momentum: 1) == .consume, "Decode and suppress native momentum")
        try expect(receive(-3_000) == .consume, "An unphased tail still cannot turn twice")
    }

    private static let refreshRates = [60, 90, 120, 144, 165, 240, 360]

    private static func checkSwipeCadence() throws {
        for width: CGFloat in [725, 920, 1_120, 1_600] {
            for turn in WeekTurn.allCases {
                var drag = Drag(turn, width: width)
                for hz in refreshRates {
                    let step = 1 / Double(hz)
                    let first = drag.send(.began, 4_000, after: step)
                    try expect(abs(try drag.points(first) - 1_200 * step) < 0.001, "The first packet respects refresh cadence")
                    for speed: CGFloat in [80, 240, 480, 720, 1_000, 12_000] {
                        let delta = speed * step
                        let distance = min(1_200, speed) * step
                        drag.send(.began)
                        for i in 1...(hz / 5) {
                            let target = distance * CGFloat(i)
                            if target >= 1 { try drag.move(delta, to: target, after: step) }
                            else { drag.send(.changed, delta, after: step) }
                            if speed > 1_200 {
                                try expect(drag.send(.changed, delta, after: 0) == .consume, "Coalesced samples cannot move twice")
                            }
                        }
                        try expect(drag.send(.ended, after: 0.01) == .finish(turn), "Commit once at \(hz) Hz")
                        let velocity = drag.gesture.releaseVelocity * drag.sign
                        try expect(abs(velocity - min(1_200, speed)) < (delta < 1 ? 0.2 : 0.001),
                                   "At \(hz) Hz the release for \(speed) points/s was \(velocity)")
                    }
                    // The same motion fades while held, changes direction immediately and cancels without inertia.
                    for (pause, reverse, cancelled, expected) in [(0.08, false, false, 240.0), (0.15, false, false, 0),
                                                                  (0.01, true, false, -240), (0, false, true, 0)] {
                        drag.send(.began)
                        let samples = hz / 5
                        for _ in 1...samples { drag.send(.changed, 480 * step, after: step) }
                        if reverse { try drag.move(-240 * step, to: (CGFloat(samples) * 480 - 240) * step, after: step) }
                        drag.send(cancelled ? .cancelled : .ended, after: pause)
                        try expect(abs(drag.gesture.releaseVelocity * drag.sign - expected) < 0.001, "Release after \(pause) s at \(hz) Hz")
                    }
                }
                drag.send(.began)
                var elapsed = 0.0
                for hz in [120, 60, 240, 90, 144, 360, 165] {
                    elapsed += 1 / Double(hz)
                    try drag.move(4_000, to: 1_200 * elapsed, after: 1 / Double(hz), inside: false)
                }
                let steps = Int(ceil(width / 12))
                for interval in [0.03, 0.15] {
                    for pulls: [CGFloat] in [[64], [16, 16, 16, 16], [32, 32], [9_400]] {
                        drag.send(.began)
                        for i in 1...steps { try drag.move(width / CGFloat(steps), to: width * CGFloat(i) / CGFloat(steps)) }
                        var last: WeekSwipeGesture.Update = .consume
                        for pull in pulls { last = drag.send(.changed, pull, after: interval) }
                        try expect(abs(try drag.points(last) - width - 32) < 0.001, "The resisted edge stays 32 points beyond the page")
                        for _ in 1...8 { drag.send(.changed, 400) }
                        try drag.move(-8, to: width + 24)
                        try drag.move(100, to: width + 32)
                        try expect(drag.send(.ended) == .finish(turn), "A sustained pull still advances only one week")
                    }
                }
            }
        }
    }

    private static func checkWeekReleaseMotion() throws {
        let width: CGFloat = 1_120
        for turn in WeekTurn.allCases {
            let sign = CGFloat(turn.rawValue)
            func motion(_ speed: CGFloat, pages: CGFloat = 1, edge: WeekTurn? = nil) -> WeekReleaseMotion {
                .resolve(for: .drag(turn), remainingPages: sign * pages, width: width, crossedEdge: edge, velocity: -sign * speed)
            }
            let held = motion(0)
            let fast = motion(1_200)
            guard case .turn(let a) = held, case .turn(let b) = motion(450), case .turn(let c) = fast,
                  case .turn(let long) = motion(1_200, pages: 1.8) else { throw CheckFailure("Expected a committed turn") }
            try expect(a.overshoot == 0 && motion(-600) == held && motion(12_000) == fast, "Ignore opposing or excessive velocity")
            try expect(0 < b.overshoot && b.overshoot < c.overshoot && c.overshoot <= 5, "Only faster lifts carry further")
            try expect([a, b, c].allSatisfy { (0.40...0.60).contains($0.duration + $0.settlingDuration) }, "Bound travel time")
            try expect(long.duration >= c.duration * 1.8 - 0.000_001 && long.overshoot <= 5, "Keep overlapping turns bounded")
            let beyond = -32 / width
            let opposite: WeekTurn = turn == .next ? .previous : .next
            try expect(motion(0, pages: beyond, edge: turn) == .edgeSpring && motion(0, pages: beyond) != .edgeSpring &&
                       motion(0, pages: beyond, edge: opposite) != .edgeSpring && motion(0, pages: 0.1, edge: turn) != .edgeSpring,
                       "Only physical overpull in the current direction triggers the edge spring")
            let nudge = WeekReleaseMotion.resolve(for: .drag(nil), remainingPages: beyond, width: width, crossedEdge: turn)
            let button = WeekReleaseMotion.resolve(for: .navigation, remainingPages: sign, width: width)
            try expect(nudge == .easeOut(0.14) && button == .easeInOut(0.26), "Cancellation and arrows settle without a spring")
            if #available(macOS 14.0, *) {
                for profile in [held, fast, nudge, button, .edgeSpring] {
                    let reference = profile.animation(from: width, to: 0, maximumFramesPerSecond: nil)
                    try expect(reference.preferredFrameRateRange == .default, "Use system timing without an attached display")
                    for hz in [0, 48] + refreshRates {
                        let animation = profile.animation(from: width, to: 0, maximumFramesPerSecond: hz)
                        let rate = Float(hz)
                        let range = hz > 60 ? CAFrameRateRange(minimum: 60, maximum: rate, preferred: rate) : .default
                        try expect(animation.preferredFrameRateRange == range && animation.keyPath == "position.x" &&
                                   animation.duration == reference.duration, "Adapt pacing without changing duration at \(hz) Hz")
                        if let travel = animation as? CAKeyframeAnimation {
                            let values = try unwrap(travel.values as? [CGFloat])
                            try expect(values.first == width && values.last == 0 && (2...3).contains(values.count) &&
                                       travel.keyTimes == (reference as? CAKeyframeAnimation)?.keyTimes, "Keep endpoints and overshoot")
                        } else if profile == .edgeSpring { try expect(animation is CASpringAnimation, "Use a native edge spring") }
                    }
                }
            }
        }
    }

    private static func checkNext() throws {
        let term = ScheduleTerm(startDate: "2026-09-07", endDate: "2027-04-04")
        let a = Lesson(weeks: [1], startTime: "08:00", endTime: "09:00")
        let b = Lesson(weeks: [1], startTime: "09:30", endTime: "10:00")
        let c = Lesson(weeks: [23], weekday: 1, startTime: "13:00", endTime: "14:00")
        let earlierDate = Lesson(date: "2026-10-31", startTime: "12:15", endTime: "13:00")
        let plan = PlanPackage(name: "Next", courses: [Course(name: "Class", lessons: [a, b, c, earlierDate])])
        let engine = ScheduleEngine(timetable: SavedTimetable(plan: plan, term: term), timeZone: .gmt,
                                    holidays: HolidaySettings(enabled: false))
        let early = try day("2026-09-06")
        let monday = try day("2026-09-07")
        try expect(engine.nextLesson(after: early)?.lesson == a, "Find a lesson before the term starts")
        try expect(engine.nextLesson(after: monday.addingTimeInterval(8 * 3_600))?.lesson == b, "Exclude a lesson at its start boundary")
        try expect(engine.nextLesson(after: monday.addingTimeInterval(10 * 3_600))?.lesson == earlierDate, "Prefer an earlier fixed date")
        try expect(engine.nextLesson(after: day("2026-11-01"))?.lesson == c, "Search across many unscheduled weeks")
        try expect(engine.nextLesson(after: day("2027-04-04")) == nil, "No next class after the final class")
    }

    private static func checkCampusExports() throws {
        struct Fixture: Decodable {
            let source: String
            let sourceSemester: String?
            let courses: [Course]
        }
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let tests = repo.appending(path: "tests")
        let expected = try FileManager.default.contentsOfDirectory(at: tests.appending(path: "expected"), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        try expect(expected.count == 6, "Run the six anonymized Beijing and Zhuhai exports")
        for path in expected {
            let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: path))
            let source = tests.appending(path: "测试用例").appending(path: fixture.source)
            let imported: CampusImport
            do {
                imported = try CampusTimetableParser.parse(Data(contentsOf: source), filename: source.deletingPathExtension().lastPathComponent)
            } catch {
                throw CheckFailure("\(source.lastPathComponent): \(error.localizedDescription)")
            }
            try expect(imported.semester == fixture.sourceSemester, "\(fixture.source): semester heading")
            try expect(imported.plan.courses.count == fixture.courses.count, "\(fixture.source): course count")
            for (actual, expected) in zip(imported.plan.courses, fixture.courses) {
                var compared = actual
                compared.id = expected.id
                try expect(compared == expected,
                           "\(fixture.source): \(expected.name) differs (\(compared.name), credits \(compared.credits)/\(expected.credits), metadata \(compared.extra == expected.extra), lessons \(compared.lessons == expected.lessons))")
            }
            try expect(PlanCodec.decode(PlanCodec.encode(imported.plan)) == imported.plan, "\(fixture.source): preserve the parsed export in JSON v1")
        }
    }

    private static func checkCampusRejections() throws {
        let html = "<html><table><tr><th>课程名称</th><th>上课时间地点</th></tr><tr><td>示例</td><td>0周 []</td></tr></table></html>"
        let header = Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1])
        let zip = Data([0x50, 0x4B, 0x03, 0x04])
        for (data, name) in [(Data(html.utf8), "Invalid weeks"), (Data("<html>login</html>".utf8), "Login page"),
                             (header, "Damaged OLE"), (zip, "Damaged XLSX")] {
            do {
                _ = try CampusTimetableParser.parse(data, filename: name)
                throw CheckFailure("\(name) should be rejected.")
            } catch is CampusFileError {}
        }
    }

    private static func checkCampusHTML() throws {
        let table = "<table><tr><th>课程名称</th><th>上课时间地点</th></tr><tr><td>物理</td><td>1周 一[1-2] A</td></tr></table>"
        for meta in ["", "<meta charset='utf-8'>", "<meta http-equiv='Content-Type' content='text/html; charset=utf-8'>"] {
            let html = "<!doctype html><html><head>\(meta)</head><body>\(table)</body></html>"
            let plan = try CampusTimetableParser.parse(Data(html.utf8), filename: "课表").plan
            try expect(plan.courses.first?.name == "物理" && plan.courses.first?.lessons.first?.location == "A", "Read Chinese HTML")
        }
        func grid(_ record: String) throws -> Course {
            let days = "一二三四五六日".map { "<th>星期\($0)</th>" }.joined()
            let html = "<html><table><tr>\(days)</tr><tr><td><span class='xkinfo'><div>\(record)</div></span></td></tr></table></html>"
            return try unwrap(CampusTimetableParser.parse(Data(html.utf8), filename: "课表").plan.courses.first)
        }
        let valid = try grid("物理<br><br>1-3[1-2]<br>教室A")
        try expect(valid.name == "物理" && valid.lessons.first?.teacher == "" && valid.lessons.first?.location == "教室A",
                   "Keep an empty teacher field in place")
        do {
            _ = try grid("<br>甲老师<br>1-3[1-2]<br>教室A")
            throw CheckFailure("A teacher must not become the missing course name")
        } catch CampusFileError.invalidTimetable {}
    }

    private static func checkZhuhaiExamTable() throws {
        let header = ["序号", "考试轮次名称", "课程", "学分", "类别", "考核方式", "考试时间", "考试地点", "座位号"]
        let round = "2026-2027学年秋季学期期末考试（17-18周）轮次"
        let first = ["1", round, "[ABC12345]测试课程Ⅲ", "3.0", "专业类别", "考试",
                     "2027-01-04(18周 星期一)10:00-11:40", "示例楼 示例楼A301", "12"]
        func parse(_ rows: [[String]]) throws -> CampusImport {
            let html = ([header] + rows).map { row in
                "<tr>" + row.map { "<td>\($0)</td>" }.joined() + "</tr>"
            }.joined()
            return try CampusTimetableParser.parse(Data("<table>\(html)</table>".utf8), filename: "学生个人考试安排")
        }
        let imported = try parse([header, first, header])
        let course = try unwrap(imported.plan.courses.first)
        let sitting = Lesson(weekday: 1, date: "2027-01-04", startTime: "10:00", endTime: "11:40",
                             location: "示例楼 示例楼A301", note: "座位号：12")
        try expect(course.name == "测试课程Ⅲ" && course.credits == "3.0" && course.isExam && course.lessons == [sitting],
                   "A repeated header must not create an extra appointment or change the course title")
        try expect(course.extra == ["课程代码": "ABC12345", "考试轮次名称": round, "类别": "专业类别", "考核方式": "考试"],
                   "Keep the exam round and separate course code")
        var pending = first
        pending[7] = ""
        pending[8] = ""
        let noRoom = try parse([pending])
        try expect(noRoom.warnings.count == 1 && noRoom.plan.courses.first?.lessons.first?.note == "",
                   "An unannounced room or seat does not invent data")
        pending[6] = ""
        let mixed = try parse([first, pending])
        try expect(mixed.warnings.count == 1 && mixed.plan.courses.first?.lessons == [sitting],
                   "An undated exam alongside a valid one is reported without a made-up appointment")
        do {
            _ = try parse([pending])
            throw CheckFailure("A table without any scheduled exams is not importable")
        } catch CampusFileError.invalidTimetable {}
        var textRow = first
        textRow[7] = ""
        let copied = [header, header, textRow].map { $0.joined(separator: "\t") }.joined(separator: "\r\n")
        let pasted = try CampusTimetableParser.parsePastedExams(copied)
        let appointment = try unwrap(pasted.plan.courses.first?.lessons.first)
        try expect(appointment.location.isEmpty && appointment.note == "座位号：12" && appointment.date == sitting.date,
                   "Pasting a tab-separated table preserves empty columns and repeated headers")
        do {
            _ = try CampusTimetableParser.parsePastedExams("课程名称\t上课时间地点\n物理\t1周 一[1-2] A")
            throw CheckFailure("Pasting an ordinary timetable must not create exams")
        } catch CampusFileError.unsupported {}
    }

    private static func checkExams() throws {
        let events = """
        <table><tr><th>[课程号]课程名</th><th>考试时间</th><th>考试校区</th><th>考场</th>
          <th>座位号</th><th>备注</th><th>考试方式</th><th>学号</th></tr>
        <tr><td>[A101]物理</td><td>2027年1月1日（星期五） 8：30—10：30</td><td>北京</td>
          <td>教室 A</td><td>03</td><td>带计算器</td><td>闭卷</td><td>unused</td></tr>
        <tr><td>[A101]物理</td><td>2027/01/04 13:00~15:00</td></tr>
        <tr><td>[A101]物理</td><td>2027/01/04 13:00~15:00</td></tr></table>
        """
        let classes = """
        <table><tr><th>课程名称</th><th>上课时间地点</th></tr>
        <tr><td>物理</td><td>1周 五[1-2] 教室 B</td></tr></table>
        """
        let imported = try CampusTimetableParser.parse(Data((classes + events).utf8), filename: "考试安排")
        let plan = imported.plan
        try expect(plan.courses.map(\.name) == ["物理", "物理"] && plan.courses.map(\.isExam) == [false, true],
                   "An exam cannot merge into a class with the same name")
        let exam = plan.courses[1]
        try expect(exam.lessons.count == 2 && exam.lessons[1].date == "2027-01-04",
                   "Keep separate exam appointments while suppressing repeated rows")
        let first = Lesson(weekday: 5, date: "2027-01-01", startTime: "08:30", endTime: "10:30",
                           location: "北京 教室 A", note: "座位号：03\n带计算器")
        try expect(exam.lessons[0] == first && exam.extra == ["课程代码": "A101", "考试方式": "闭卷"],
                   "Keep room, seat, notes and approved academic fields without the student identifier")
        let examOnly = try CampusTimetableParser.parse(Data(events.utf8), filename: "考试安排")
        try expect(examOnly.warnings.count == 1, "A missing room prompts one warning but does not discard the appointment")
        let encoded = try PlanCodec.encode(plan)
        let root = try unwrap(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let rows = try unwrap(root["courses"] as? [[String: Any]])
        try expect(rows[0]["isExam"] == nil && rows[1]["isExam"] as? Bool == true,
                   "Keep ordinary exports compatible while marking exams")
        try expect(PlanCodec.decode(encoded) == plan, "Exchange preserves the exam designation")
        let term = ScheduleTerm(startDate: "2026-12-28", endDate: "2027-01-10")
        let current = SavedTimetable(plan: PlanPackage(name: "Autumn", courses: [plan.courses[0]]), term: term)
        let adding = try ExamImport(examOnly.plan, addingTo: current)
        let timetable = adding.timetable
        try expect(adding.additions == 2 && timetable.id == current.id && timetable.plan.courses[0] == current.plan.courses[0],
                   "Appending exam appointments leaves the current class and timetable identity intact")
        let repeated = try ExamImport(examOnly.plan, addingTo: timetable)
        try expect(repeated.additions == 0 && repeated.timetable == timetable, "Reimporting identical exams changes nothing")
        var revised = examOnly.plan
        revised.courses[0].lessons[0].location = "教室 C"
        let changed = try ExamImport(revised, addingTo: timetable)
        try expect(changed.additions == 1 && !changed.warnings.isEmpty &&
                   changed.timetable.plan.courses.last?.lessons == exam.lessons + [revised.courses[0].lessons[0]],
                   "A room change keeps both appointments for review and warns about the conflict")
        revised.courses[0].lessons[0].date = "2027-02-01"
        try expectRejected { try ExamImport(revised, addingTo: current) }
        revised = examOnly.plan
        revised.courses[0].lessons[0].weeks = [1]
        try expectRejected { try PlanCodec.validate(revised) }
        revised = examOnly.plan
        revised.courses[0].lessons[0].startPeriod = 1
        revised.courses[0].lessons[0].endPeriod = 2
        try expectRejected { try PlanCodec.validate(revised) }
        let engine = ScheduleEngine(timetable: timetable, timeZone: .gmt)
        let holiday = try day("2027-01-01")
        try expect(engine.lessons(on: holiday).map(\.lesson) == [first],
                   "A dated exam remains visible on a holiday when the recurring class is cancelled")
        let scheduled = try unwrap(engine.nextLesson(after: holiday))
        try expect(scheduled.isExam && scheduled.status == .regular && scheduled.lesson == first,
                   "The next appointment includes an exam on a holiday")
        try withTemporaryStorage { storage in
            _ = try storage.save(timetable, replacing: nil)
            try expect(storage.loadSelection().timetable == timetable, "Reload the class and the exam as separate records")
        }
        func table(_ date: String, _ clock: String, weekday: String = "五") -> Data {
            Data("""
            <table><tr><th>考试科目</th><th>考试日期</th><th>星期</th><th>考试时段</th></tr>
            <tr><td>物理</td><td>\(date)</td><td>\(weekday)</td><td>\(clock)</td></tr></table>
            """.utf8)
        }
        let separate = try CampusTimetableParser.parse(table("2027.1.1", "08:30:00 至 10:30:00"), filename: "考试")
        try expect(separate.plan.courses.first?.lessons.first?.startTime == "08:30", "Read separate date and time columns")
        for invalid in [table("2027-02-29", "08:30-10:30"), table("", "08:30-10:30"), table("2027-01-01", "待定"),
                        table("2027-01-01", "10:30-08:30"), table("2027-01-01", "08:30-10:30", weekday: "周一"),
                        table("2027-01-01", "2027-01-02 08:30-10:30"), table("2027-01-01", "08:30-10:30 11:30-12:30")] {
            do {
                _ = try CampusTimetableParser.parse(invalid, filename: "考试")
                throw CheckFailure("Do not guess an exam date or time")
            } catch CampusFileError.invalidTimetable {}
        }
    }

    private static func checkCampusXlsx() throws {
        let temp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let files = temp.appending(path: "source")
        let workbook = files.appending(path: "xl")
        let sheets = workbook.appending(path: "worksheets")
        try FileManager.default.createDirectory(at: sheets, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let ns = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
        let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        let rels = workbook.appending(path: "_rels")
        try FileManager.default.createDirectory(at: rels, withIntermediateDirectories: true)
        try """
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="main" Type="\(rel)/worksheet" Target="/xl/worksheets/current.xml"/>
          <Relationship Id="old" Type="\(rel)/worksheet" Target="worksheets/history.xml"/>
          <Relationship Id="other" Type="\(rel)/worksheet" Target="worksheets/sheet3.xml"/>
        </Relationships>
        """.write(to: rels.appending(path: "workbook.xml.rels"), atomically: true, encoding: .utf8)
        try """
        <sst xmlns="\(ns)">
          <si><t>课程名称</t></si><si><t>上课时间地点</t></si>
          <si><r><t>示例</t></r><r><t>课程</t></r></si>
        </sst>
        """.write(to: workbook.appending(path: "sharedStrings.xml"), atomically: true, encoding: .utf8)

        func archive(_ name: String, formula: String = "", historyState: String = "hidden",
                     grid: String? = nil, exam: Bool = false, date1904: Bool = false) throws -> Data {
            try """
            <workbook xmlns="\(ns)" xmlns:r="\(rel)"><workbookPr date1904="\(date1904 ? 1 : 0)"/><sheets>
              <sheet name="当期" sheetId="2" r:id="main"/>
              <sheet name="历史" sheetId="1" r:id="old" state="\(historyState)"/>
              <sheet name="内部" sheetId="3" r:id="other" state="veryHidden"/>
            </sheets></workbook>
            """.write(to: workbook.appending(path: "workbook.xml"), atomically: true, encoding: .utf8)
            let list = """
            <worksheet xmlns="\(ns)"><sheetData>
              <row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c></row>
              <row r="2"><c r="A2" t="s"><v>2</v></c>
                <c r="B2" t="inlineStr">\(formula)<is><t>1-5单周 一[1-2] 示例教室</t></is></c>
              </row></sheetData>
            </worksheet>
            """
            let current: String
            if exam {
                current = """
                <worksheet xmlns="\(ns)"><sheetData>
                  <row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="inlineStr"><is><t>考试日期</t></is></c>
                    <c r="C1" t="inlineStr"><is><t>开考时间</t></is></c><c r="D1" t="inlineStr"><is><t>结束时间</t></is></c></row>
                  <row r="2"><c r="A2" t="s"><v>2</v></c><c r="B2"><v>\(date1904 ? 44929 : 46391)</v></c>
                    <c r="C2"><v>0.375</v></c><c r="D2"><v>0.4583333333333333</v></c></row>
                </sheetData></worksheet>
                """
            } else if let grid {
                let headings = zip("ABCDEFG", "一二三四五六日").map { "<c r=\"\($0)1\" t=\"inlineStr\"><is><t>星期\($1)</t></is></c>" }.joined()
                current = """
                <worksheet xmlns="\(ns)"><sheetData><row r="1">\(headings)</row>
                <row r="2"><c r="A2" t="inlineStr"><is><t xml:space="preserve">\(grid)</t></is></c></row>
                </sheetData></worksheet>
                """
            } else { current = list }
            try current.write(to: sheets.appending(path: "current.xml"), atomically: true, encoding: .utf8)
            let history = list.replacingOccurrences(of: "示例教室", with: "旧教室")
            try history.write(to: sheets.appending(path: "history.xml"), atomically: true, encoding: .utf8)
            for unused in ["sheet1.xml", "sheet3.xml"] {
                try "unused".write(to: sheets.appending(path: unused), atomically: true, encoding: .utf8)
            }
            let output = temp.appending(path: name).appendingPathExtension("xlsx")
            let zip = Process()
            zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
            // Info-ZIP treats ZIP and ZIPOPT as arguments. A parent's environment
            // must never redirect fixture output outside the temporary directory.
            zip.environment = ["PATH": "/usr/bin:/bin"]
            zip.currentDirectoryURL = files
            zip.arguments = ["-q", "-r", output.path, "xl"]
            try zip.run()
            zip.waitUntilExit()
            try expect(zip.terminationStatus == 0, "Create the compressed workbook fixture")
            return try Data(contentsOf: output)
        }

        let imported = try CampusTimetableParser.parse(archive("Values", formula: ""), filename: "Example")
        try expect(imported.plan.courses.first?.name == "示例课程", "Read Excel shared strings and rich text runs")
        try expect(imported.plan.courses.first?.lessons.first?.weeks == [1, 3, 5], "Parse alternating weeks from an XLSX inline string")
        try expect(imported.plan.courses.first?.lessons.map(\.location) == ["示例教室"], "Ignore hidden, very hidden and undeclared sheets")
        let exams = try CampusTimetableParser.parse(archive("Exams", exam: true), filename: "Exams")
        let sitting = Lesson(weekday: 1, date: "2027-01-04", startTime: "09:00", endTime: "11:00")
        try expect(exams.plan.courses.first?.isExam == true && exams.plan.courses.first?.lessons == [sitting],
                   "Read Excel's numeric date and minute-precision clock cells")
        let macExams = try CampusTimetableParser.parse(archive("MacExams", exam: true, date1904: true), filename: "Exams")
        try expect(macExams.plan.courses.first?.lessons == [sitting], "The 1904 Excel calendar yields the same exam date")
        let multiple = try archive("Multiple", historyState: "visible")
        do {
            _ = try CampusTimetableParser.parse(multiple, filename: "Example")
            throw CheckFailure("Visible worksheets need a selection")
        } catch CampusFileError.chooseWorksheet(let names) {
            try expect(names == ["当期", "历史"], "Offer visible worksheets in workbook order")
        }
        for (name, room) in [("历史", "旧教室"), ("当期", "示例教室")] {
            let course = try unwrap(CampusTimetableParser.parse(multiple, filename: "Example", worksheet: name).plan.courses.first)
            try expect(course.lessons.map(\.location) == [room], "Import only the selected worksheet")
        }
        let pair = "物理\n甲老师\n乙老师\n1-3[1-2]\nA101"
        let two = try CampusTimetableParser.parse(archive("Grid", grid: pair + "\n\n化学\n\n1-3[3-4]\nB201"), filename: "Grid")
        try expect(two.plan.courses.map(\.name) == ["物理", "化学"] &&
                   two.plan.courses.map { $0.lessons[0].teacher } == ["甲老师；乙老师", ""] &&
                   two.plan.courses.map { $0.lessons[0].location } == ["A101", "B201"], "Keep both teachers and an empty teacher field")
        for (name, grid) in [("MissingName", "\n甲老师\n1-3[1-2]\nA101"),
                             ("Ambiguous", pair + "\n化学\n1-3[3-4]\nB201")] {
            do {
                _ = try CampusTimetableParser.parse(archive(name, grid: grid), filename: "Grid")
                throw CheckFailure("Reject a grid with ambiguous course names")
            } catch CampusFileError.invalidTimetable {}
        }
        do {
            _ = try CampusTimetableParser.parse(archive("Formula", formula: "<f>1+1</f>"), filename: "Formula")
            throw CheckFailure("XLSX formulas should be rejected.")
        } catch CampusFileError.formula {}
    }

    private static func checkHolidayUpdates() throws {
        let notice = """
        国务院办公厅关于2027年部分节假日安排的通知 国办发明电〔2026〕10号
        一、元旦：1月1日至3日放假，共3天。
        二、春节：2月5日至13日放假调休，共9天。1月31日、2月14日上班。
        三、清明节：4月3日至5日放假，共3天。
        四、劳动节：5月1日至5日放假调休，共5天。5月8日上班。
        五、端午节：6月9日（周三）放假，共1天。
        六、中秋节：9月15日放假，共1天。
        七、国庆节：10月1日至7日放假调休，共7天。9月26日、10月9日上班。
        国务院办公厅 2026年11月5日
        """
        let entries = try unwrap(HolidayNotice.parse(notice, year: 2027))
        try expect(entries == TeachingHolidays.notices[2027], "Parse single days as well as holiday ranges")
        try expect(entries.filter { $0.kind == .statutory }.count == 13, "Keep statutory days separate")
        try expect(HolidayNotice.parse(notice, year: 2026) == nil, "Reject a mismatched year")
        for (original, changed) in [("周三", "周四"), ("共9天", "共8天"), ("1月31日", "2月5日"),
                                    ("10号", "9号"), ("9月15日", "9月16日")] {
            try expect(HolidayNotice.parse(notice.replacingOccurrences(of: original, with: changed), year: 2027) == nil,
                       "Incomplete or inconsistent notices must not replace the cache")
        }
        try expect(HolidayNotice.parse("<script>" + notice + "</script>", year: 2027) == nil, "Ignore script contents")
        let paper = "https://www.gov.cn/zhengce/zhengceku/202611/content_7085102.htm"
        let listing = "<a href='\(paper)' target='_blank'>国务院办公厅关于2027年部分节假日安排的通知</a>"
        try expect(HolidayNotice.governmentListing(listing, year: 2027) == paper, "Use a matching government listing")
        try expect(HolidayNotice.governmentListing(listing, year: 2028) == nil, "Do not reuse a different year's paper")
        let wrongHost = listing.replacingOccurrences(of: "gov.cn", with: "gov.cn.example")
        try expect(HolidayNotice.governmentListing(wrongHost, year: 2027) == nil, "Reject links outside the official directory")
        let index = try JSONSerialization.data(withJSONObject: ["year": 2027, "papers": [
            paper, paper, "https://www.gov.cn.example/x", paper + "?query=1", "http://www.gov.cn/page"
        ]])
        try expect(HolidayNotice.papers(index, year: 2027) == [paper], "Only a pinned government host can supply a notice")
        try expect(HolidayNotice.papers(index, year: 2028).isEmpty, "The annual locator must match the requested year")
        let combined = """
        国务院办公厅关于2025年部分节假日安排的通知 国办发明电〔2024〕12号
        一、元旦：1月1日放假1天，不调休。
        二、春节：1月28日至2月4日放假调休，共8天。1月26日、2月8日上班。
        三、清明节：4月4日至6日放假，共3天。
        四、劳动节：5月1日至5日放假调休，共5天。4月27日上班。
        五、端午节：5月31日至6月2日放假，共3天。
        六、国庆节、中秋节：10月1日至8日放假调休，共8天。9月28日、10月11日上班。
        国务院办公厅 2024年11月12日
        """
        let previousYear = try unwrap(HolidayNotice.parse(combined, year: 2025))
        try expect(previousYear.count == 33 && previousYear.filter { $0.kind == .statutory }.count == 13,
                   "Accept the alternative single-day format, cross-month breaks and a combined National Day notice")
        try expect(previousYear.first { $0.date == "2025-10-06" }?.holiday == .midAutumn,
                   "Keep the Mid-Autumn date when a notice combines the two holidays")
        let amended = try unwrap(HolidayNotice.parse(notice.replacingOccurrences(of: "10月9日", with: "10月10日"), year: 2027))
        var archive = HolidayArchive()
        archive.apply(year: 2027, notice: amended, fallback: nil)
        let saved = archive.schedule(useCalendar: true)
        try expect(saved.days["2027-10-09"] == nil && saved.days["2027-10-10"]?.kind == .workday,
                   "Replace only the affected year on amendment")
        try expect(saved.days["2026-10-01"]?.kind == .statutory, "Retain the previous term")
        let previous = try JSONDecoder().decode(HolidaySettings.self,
            from: Data(#"{"enabled":true,"mode":"daysOff","makeupDays":[]}"#.utf8))
        try expect(previous.automatic && !previous.useCalendar, "Upgrade without requesting private calendar access")
    }

    private static func checkCalendarFallback() throws {
        var input = HolidayInference(year: 2026)
        input.add(title: "春節（放假）", start: "2026-02-15", endExclusive: "2026-02-24")
        input.add(title: "【班】国庆节", start: "2026-10-10", endExclusive: "2026-10-11")
        input.add(title: "补10月6日（星期二）的课", start: "2026-10-10", endExclusive: "2026-10-11")
        input.add(title: "班", start: "2026-01-04", endExclusive: "2026-01-05", calendarName: "中国大陆节假日")
        input.add(title: "申请调休", start: "2026-09-11", endExclusive: "2026-09-12")
        input.add(title: "休", start: "2026-10-07", endExclusive: "2026-10-08", calendarName: "Personal")
        input.add(title: "国庆节聚餐", start: "2026-10-03", endExclusive: "2026-10-04")
        input.add(title: "按10月5日课表上课", start: "2026-09-20", endExclusive: "2026-09-21")
        input.add(title: "补10月6日的课", start: "2026-09-20", endExclusive: "2026-09-21")
        input.add(title: "劳动节补班", start: "2026-05-09", endExclusive: "2026-05-10")
        input.add(title: "劳动节假期", start: "2026-05-09", endExclusive: "2026-05-10")
        try expect(input.days.count == 11 && input.days.last?.follows == "2026-10-06", "Ignore personal and conflicting titles")
        try expect(input.days.filter { $0.kind == .statutory }.count == 4, "Expand an exclusive all-day range")
        var archive = HolidayArchive()
        archive.apply(year: 2026, notice: nil, fallback: input.days)
        archive.apply(year: 2026, notice: nil, fallback: nil)
        try expect(archive.schedule(useCalendar: true).inferred.count == 1, "Calendar hints only fill missing information")
        try expect(archive.schedule(useCalendar: false).inferred.count == 0, "Respect removal of calendar access")
        let term = ScheduleTerm(startDate: "2026-10-05", endDate: "2026-10-11")
        let weekly = Lesson(weeks: [1], weekday: 2, startTime: "09:00", endTime: "09:45")
        let table = SavedTimetable(plan: plan(with: weekly), term: term)
        var settings = HolidaySettings(mode: .withMakeup, calendarFallback: true, archive: archive)
        let saturday = try day("2026-10-10")
        let engine = ScheduleEngine(timetable: table, timeZone: .gmt, holidays: settings)
        try expect(engine.lessons(on: saturday).first?.status == .makeup, "Show a dated make-up class after a fallback")
        settings.makeupDays = [MakeupDay(date: "2026-10-10", follows: "2026-10-05")]
        try expect(ScheduleEngine(timetable: table, timeZone: .gmt, holidays: settings).lessons(on: saturday).isEmpty,
                   "A confirmed make-up mapping overrides calendar inference")
        let saved = try JSONEncoder().encode(settings)
        try expect(!String(decoding: saved, as: UTF8.self).contains("星期二"), "Never store a calendar title")
        try expect(JSONDecoder().decode(HolidaySettings.self, from: saved) == settings, "Widget snapshot round-trip")
        archive.apply(year: 2026, notice: TeachingHolidays.notices[2026], fallback: nil)
        try expect(archive.inferred.isEmpty, "A fresh notice retires the same year's fallback")
    }

    private static func checkHolidays() throws {
        let term = ScheduleTerm(startDate: "2026-09-07", endDate: "2027-01-10")
        let thursday = Lesson(weeks: [4], weekday: 4, startPeriod: 1, endPeriod: 2)
        let sunday = Lesson(weeks: [4], weekday: 7, startPeriod: 3, endPeriod: 4)
        let fixed = Lesson(date: "2026-10-10", startTime: "10:00", endTime: "11:00")
        let plan = PlanPackage(name: "Holidays", courses: [Course(name: "Class", lessons: [thursday, sunday, fixed])])
        let timetable = SavedTimetable(plan: plan, term: term)
        let publicHoliday = try day("2026-10-01")
        let additionalRest = try day("2026-10-04")
        let workday = try day("2026-10-10")
        let noMakeup = ScheduleEngine(timetable: timetable, timeZone: .gmt)
        try expect(noMakeup.dayStatus(on: publicHoliday) == .holiday(.nationalDay), "Identify the named holiday")
        try expect(noMakeup.lessons(on: publicHoliday, includingCancelled: true).first?.status == .holiday(.nationalDay),
                   "Mark the original occurrence as cancelled in the week view")
        try expect(noMakeup.lessons(on: publicHoliday).isEmpty && noMakeup.lessons(on: additionalRest).isEmpty,
                   "Default mode suspends all announced days off")
        try expect(noMakeup.nextLesson(after: publicHoliday)?.lesson == fixed, "Next class skips both kinds of holiday")
        try expect(noMakeup.lessons(on: workday).map(\.lesson) == [fixed], "A national workday adds no classes by itself")
        let statutory = ScheduleEngine(timetable: timetable, timeZone: .gmt, holidays: HolidaySettings(mode: .statutoryOnly))
        try expect(statutory.lessons(on: additionalRest).map(\.lesson) == [sunday] && statutory.lessons(on: publicHoliday).isEmpty,
                   "Statutory-only mode preserves lessons on extra rest days")
        let disabled = ScheduleEngine(timetable: timetable, timeZone: .gmt, holidays: HolidaySettings(enabled: false))
        try expect(disabled.lessons(on: publicHoliday).map(\.lesson) == [thursday], "The main toggle retains the ordinary timetable")
        let makeup = MakeupDay(date: "2026-10-10", follows: "2026-10-01")
        let confirmed = ScheduleEngine(timetable: timetable, timeZone: .gmt,
                                       holidays: HolidaySettings(mode: .withMakeup, makeupDays: [makeup]))
        let meetings = confirmed.lessons(on: workday)
        try expect(meetings.map(\.lesson) == [thursday, fixed], "A confirmed make-up date uses the source weekday and week number")
        try expect(meetings.map(\.status) == [.makeup, .regular], "Keep fixed-date classes on the date specified in JSON")
        let view = confirmed.schedule(on: workday.addingTimeInterval(38_400), includingCancelled: true)
        try expect(view.date == workday && view.week == 5 && view.status == .makeup && view.lessons == meetings,
                   "A make-up day keeps the displayed date and week, even when classes are from an earlier week")
        let cancelled = confirmed.schedule(on: publicHoliday)
        try expect(cancelled.week == 4 && cancelled.status == .holiday(.nationalDay) && cancelled.lessons.isEmpty,
                   "A day with no classes still has its holiday and teaching week")
        try expect(confirmed.nextLesson(after: publicHoliday)?.lesson == thursday, "Next class finds the confirmed make-up")
        try expect(noMakeup.dayStatus(on: day("2027-01-01")) == .holiday(.newYear), "2027 dates remain available offline")
    }

    private static func checkWeekConfiguration() throws {
        guard #available(macOS 26, *) else { return }
        try expect(ScheduleConfiguration.persistentIdentifier == "ScheduleConfiguration",
                   "Keep the configuration identifier used by all 2.3.0 widgets")
        let preferences = ScheduleConfiguration()
        try expect(preferences.weekLayout(for: .week) == .automatic, "A new week widget uses the automatic layout")
        preferences.layout = nil
        try expect(preferences.appearance == "automatic" &&
                   WidgetAppearance.allCases.map(\.rawValue) == ["automatic", "app", "light", "dark"],
                   "The editor retains the stored appearance identifiers and default")
        for app in [AppAppearance.system, .light, .dark] {
            let source = WidgetInterface(appearance: app, language: .simplified)
            let appearances: [(String, AppAppearance)] = [
                ("automatic", .system), ("app", app), ("light", .light), ("dark", .dark), ("unknown", .system)
            ]
            for (saved, expected) in appearances {
                preferences.appearance = saved
                try expect(preferences.weekLayout(for: .week) == .automatic &&
                           preferences.effective(source) == WidgetInterface(appearance: expected, language: .simplified),
                           "A 2.3.0 widget with no layout keeps its appearance and language")
            }
        }
        let second = ScheduleConfiguration()
        second.layout = "rows"
        let choices: [(String, WeekLayout)] = [
            ("columns", .columns), ("rows", .rows), ("automatic", .automatic), ("unknown", .automatic)
        ]
        for (stored, layout) in choices {
            preferences.layout = stored
            try expect(preferences.weekLayout(for: .week) == layout, "Read the saved layout identifier \(stored)")
            try expect(second.weekLayout(for: .week) == .rows, "Each week widget keeps its own layout")
            try expect(preferences.weekLayout(for: .today) == .automatic && preferences.weekLayout(for: .next) == .automatic,
                       "Only the week widget uses a saved week layout")
        }
    }

    private static func checkWeekTitles() throws {
        try expect(WeekGrid.title("大学物理实验 B", charactersPerLine: 6) == "大学物理\n实验 B",
                   "Keep a course suffix with the subject in a wide column")
        try expect(WeekGrid.title("外国史学名著导读", charactersPerLine: 7) == "外国史学\n名著导读",
                   "Balance a second line with a single trailing ideograph")
        try expect(WeekGrid.title("数据结构", charactersPerLine: 3) == "数据\n结构",
                   "Balance four ideographs when only three fit per line")
        try expect(WeekGrid.title("Web应用开发", charactersPerLine: 3) == "Web应用\n开发",
                   "Keep the last two characters of a mixed title together")
        try expect(WeekGrid.title("基础物理Ⅱ", charactersPerLine: 3) == "基础\n物理Ⅱ",
                   "A compact column keeps the level with the course name")
        try expect(WeekGrid.title("基础物理Ⅱ", charactersPerLine: 4) == "基础\n物理Ⅱ",
                   "A level marker should not be left on a line of its own")
        try expect(WeekGrid.title("基础物理Ⅱ", charactersPerLine: 6) == "基础物理Ⅱ", "Short names remain intact")
        try expect(WeekGrid.title("设计导论：实践", charactersPerLine: 4) == "设计导论\n实践", "Break at punctuation")
        try expect(WeekGrid.title("Design 2", charactersPerLine: 4) == "Design 2", "Let SwiftUI wrap Latin text")
    }

    private static func checkWeekGrid() throws {
        try expect(!WeekLayout.automatic.usesColumns(width: 439.99) && WeekLayout.automatic.usesColumns(width: 440),
                   "Automatic preserves the previous breakpoint")
        for width in [266.0, 308, 439, 440, 684] {
            try expect(!WeekLayout.rows.usesColumns(width: width) && WeekLayout.columns.usesColumns(width: width),
                       "Explicit choices survive resizing")
        }
        let monday = Date(timeIntervalSinceReferenceDate: 0)
        func day(_ index: Int, _ minutes: [Int], longAt: Int? = nil) -> WidgetDay {
            let date = monday.addingTimeInterval(Double(index * 86_400))
            return WidgetDay(date: date, classes: minutes.enumerated().map { i, minute in
                let start = date.addingTimeInterval(Double(minute * 60))
                return WidgetClass(id: .init(courseIndex: index, lessonIndex: i), name: "Course", location: "",
                                   color: 0, start: start, end: start.addingTimeInterval(900),
                                   startMinute: minute, endMinute: minute + 15, isLongBlock: i == longAt)
            })
        }
        let days = [day(0, [480, 780, 900]), day(1, [900]), day(2, [480, 600, 780], longAt: 2),
                    day(3, [780, 1050], longAt: 0), day(4, [480, 600, 900, 1050]), day(5, []), day(6, [600])]
        let column = CGSize(width: 142, height: 102)
        for (index, hidden) in [(2, 0), (4, 1)] {
            let agenda = AgendaLayout(day: days[index], now: monday, size: column, tall: false)
            let middle = agenda.rowHeight * 1.5 + agenda.spacing
            try expect(agenda.rows.count == 3 && agenda.more == hidden &&
                       abs(agenda.rowsHeight / 2 - middle) < 0.01 &&
                       agenda.rowsHeight == column.height - (hidden > 0 ? 15 : 0),
                       "Finished aligns with the middle class whether or not tomorrow has an overflow label")
        }
        let empty = AgendaLayout(day: days[5], now: monday, size: column, tall: false)
        try expect(empty.rowsHeight == column.height, "An empty neighboring day reserves no footer")
        for width in [266.0, 308, 439, 440, 684] {
            let size = CGSize(width: width, height: 265)
            let grid = WeekGrid(size: size, days: days)
            let columns = days.map { grid.tiles(for: $0, at: monday) }
            try expect(abs(7 * grid.columnWidth + 6 * grid.columnSpacing - width) < 0.001,
                       "All seven columns always fit across the widget")
            try expect(columns.map(\.count) == days.map(\.classCount) && columns[5].isEmpty,
                       "Sparse and empty days retain their positions")
            try expect(columns[1][0].top > 0 && columns[1][0].top == columns[4][2].top &&
                       columns[2][2].top == columns[3][0].top,
                       "An afternoon-only class lines up with afternoon classes on busy days")
            let cardsHeight = size.height - grid.headerHeight - grid.rowSpacing
            for tiles in columns {
                try expect(tiles.allSatisfy { $0.top >= 0 && $0.height > 0 && $0.top + $0.height <= cardsHeight + 0.001 },
                           "Every tile fits in its day")
            }
            try expect(columns[3][0].height > columns[3][1].height &&
                       columns[3][0].top + columns[3][0].height < columns[3][1].top &&
                       columns[3][1].top == columns[4][3].top,
                       "Joined classes use free space without moving evening classes")
        }

        let square = CGSize(width: 312, height: 268)
        let weekdays = Array(days.prefix(5)) + [day(5, []), day(6, [])]
        let emptyWeekend = WeekGrid(size: square, days: weekdays)
        let weekendClasses = WeekGrid(size: square, days: days)
        try expect(emptyWeekend.columnWidth == weekendClasses.columnWidth &&
                   abs(7 * emptyWeekend.columnWidth + 6 * emptyWeekend.columnSpacing - square.width) < 0.001,
                   "Weekends keep the same share of the grid even without classes")

        let compact = WeekGrid(size: CGSize(width: 266, height: 226), days: weekdays)
        let compactTiles = compact.tiles(for: weekdays[4], at: monday)
        try expect(compactTiles.count == 4 && compactTiles.allSatisfy { $0.height >= WeekGrid.twoLineHeight },
                   "Use empty time slots for wrapping before hiding classes on a small square widget")

        let overlap = day(0, [480, 480, 900], longAt: 0)
        let conflict = WeekGrid(size: CGSize(width: 308, height: 264), days: [overlap] + days.dropFirst())
        let tiles = conflict.tiles(for: overlap, at: monday)
        try expect(tiles.count == 2 && tiles[1].top == conflict.tiles(for: days[1], at: monday)[0].top,
                   "A narrow column counts a collision once and retains later time slots")
        let roomy = WeekGrid(size: CGSize(width: 700, height: 264), days: [overlap] + days.dropFirst())
        let split = roomy.tiles(for: overlap, at: monday)
        try expect(split.count == 3 && split[0].top == split[1].top &&
                   split[0].left + split[0].width < split[1].left &&
                   split[1].left + split[1].width <= roomy.columnWidth + 0.001,
                   "Simultaneous classes share a horizontal band")
        let partial = day(0, [480, 490, 505])
        let staggered = WeekGrid(size: square, days: [partial] + days.dropFirst())
        let ongoing = staggered.tiles(for: partial, at: partial.classes[1].start.addingTimeInterval(360))
        try expect(ongoing.count == 2 && ongoing[0].id == partial.classes[1].id,
                   "Overlapping classes favor the one still in progress and touching boundaries stay separate")
        let pair = partial.visibleBands(maximumRows: 2, columns: 2, at: monday)
        try expect(pair.map { $0.items.count } == [2, 1] && pair[1].startMinute == 505,
                   "Both concurrent agenda items fit without displacing the next one")

        let busy = day(0, (0..<24).map { 420 + 30 * $0 })
        let short = CGSize(width: 308, height: 216)
        let dense = WeekGrid(size: short, days: [busy] + days.dropFirst())
        let final = try unwrap(busy.classes.last)
        let visible = dense.tiles(for: busy, at: final.start)
        try expect(visible.count == dense.capacity && visible.last?.lesson.id == final.id &&
                   visible.allSatisfy { $0.showsTime && dense.headerHeight + dense.rowSpacing + $0.top + $0.height <= short.height + 0.001 },
                   "The current class fits, with the overflow count in the header")

        let nine = day(0, [480, 535, 600, 655, 840, 895, 960, 1015, 1140])
        let tuesday = day(1, [960])
        let mixed = [nine, tuesday] + days.dropFirst(2)
        for width in [266.0, 308, 684] {
            let grid = WeekGrid(size: CGSize(width: width, height: 277), days: mixed)
            let full = grid.tiles(for: nine, at: monday)
            let single = try unwrap(grid.tiles(for: tuesday, at: monday).first)
            try expect(full.count == 8 && full.allSatisfy(\.showsTime) && single.showsTime &&
                       single.height > full[0].height && single.lesson.startMinute == 960,
                       "Nine Monday classes leave room for Tuesday's start time in its own column")
            let exact = WeekGrid(size: CGSize(width: width, height: 300), days: mixed)
            let all = exact.tiles(for: nine, at: monday)
            try expect(all.count == 9 && all.allSatisfy(\.showsTime),
                       "Keep the last start time when nine rows fit exactly")
        }
    }

    private static func checkWeekGridBatches() throws {
        let term = ScheduleTerm(startDate: "2026-09-07", endDate: "2026-09-20")
        let start = try day(term.startDate).addingTimeInterval(8 * 3600)
        func schedule(days: Int, slots: Int) -> WidgetSchedule {
            let courses = (0..<slots).map { slot in
                let lessons = (1...days).map { weekday in
                    Lesson(weeks: [1], weekday: weekday, startTime: ScheduleTime.format(480 + slot * 60),
                           endTime: ScheduleTime.format(525 + slot * 60))
                }
                return Course(name: "Course \(slot)", lessons: lessons)
            }
            let table = SavedTimetable(plan: PlanPackage(name: "Full week", courses: courses), term: term)
            return WidgetSchedule(timetable: table, timeZone: .gmt, holidays: HolidaySettings(enabled: false))
        }

        let regular = schedule(days: 5, slots: 3)
        let grid = regular.timeline(for: .week, at: start)
        let dates = grid.entries.map(\.date)
        let progress = regular.timeline(for: .weeklyProgress, at: start).entries.map(\.date)
        try expect(dates.count <= 16 && progress.count > 16 && dates == Set(dates).sorted(),
                   "Only the full grid needs short batches of uniquely dated entries")
        let reload = try unwrap(dates.first { grid.policy == .after($0) })
        try expect(reload > start && dates.filter { $0 <= reload } == progress.filter { $0 <= reload },
                   "Keep the normal tick frequency up to the next batch")
        let bells = [45, 60, 105, 120, 165].map { start.addingTimeInterval(Double($0 * 60)) }
        try expect(bells.allSatisfy(dates.contains) && bells.contains { $0 > reload },
                   "Include recesses and future class changes even if the reload arrives late")
        let next = regular.timeline(for: .week, at: reload)
        try expect(next.entries.first?.date == reload && next.entries.contains { $0.date > reload && $0.date < bells[2] },
                   "The next batch resumes in-class updates without a gap")

        let dense = schedule(days: 7, slots: 10).timeline(for: .week, at: start)
        let denseDates = dense.entries.map(\.date)
        let denseReload = try unwrap(denseDates.first { dense.policy == .after($0) })
        try expect(denseDates.count <= 4 && denseDates.contains(bells[0]) && denseReload > start &&
                   denseDates.contains { $0 > denseReload && bells.contains($0) },
                   "A crowded grid reduces the number of archived copies and retains the next bell")
    }

    private static func checkWidgetTimelines() throws {
        let semester = ScheduleTerm(startDate: "2026-10-05", endDate: "2026-10-18")
        let course = Lesson(weeks: [1], weekday: 2, startTime: "08:00", endTime: "10:00")
        let exam = Lesson(weekday: 6, date: "2026-10-10", startTime: "08:30", endTime: "09:00")
        let midnight = Lesson(weekday: 7, date: "2026-10-11", startTime: "00:00", endTime: "00:30")
        let plan = PlanPackage(name: "Week", courses: [
            Course(name: "Math", lessons: [course]), Course(name: "Math", lessons: [exam], isExam: true),
            Course(name: "Sunday", lessons: [midnight])
        ])
        let table = SavedTimetable(plan: plan, term: semester)
        let calendar = HolidayArchive(inferred: [
            HolidayEntry(date: "2026-10-10", holiday: .adjustment, kind: .workday, follows: "2026-10-06")
        ])
        let settings = HolidaySettings(mode: .withMakeup, calendarFallback: true, archive: calendar)
        let widget = WidgetSchedule(timetable: table, timeZone: .gmt, holidays: settings)
        let saturday = try day("2026-10-10")
        let sunday = try day("2026-10-11")
        let saturdayExam = saturday.addingTimeInterval(8.5 * 3_600)
        let engine = ScheduleEngine(timetable: table, timeZone: .gmt, holidays: settings)
        let hours = engine.weeklyClassTime(in: engine.weekDays(containing: saturday))
        let makeupProgress = hours.progress(at: saturdayExam)
        try expect(makeupProgress.elapsedMinutes == 30 && makeupProgress.totalMinutes == 150,
                   "Count the make-up day, its overlapping exam once and the Sunday class, excluding the holiday")
        let before = engine.activity(at: saturday)
        let overlapping = engine.activity(at: saturdayExam)
        let afterExam = engine.activity(at: saturdayExam.addingTimeInterval(1800))
        try expect(before.current.isEmpty && before.nextChange == saturday.addingTimeInterval(8 * 3600),
                   "An idle week waits for the first real class")
        try expect(overlapping.current.count == 2 && overlapping.featured?.isExam == true &&
                   overlapping.nextChange == afterExam.instant, "Keep both the exam and the make-up live")
        try expect(afterExam.current.count == 1 && afterExam.featured?.status == .makeup,
                   "The exam stops at its end even if the class continues")
        let holiday = try day("2026-10-06").addingTimeInterval(8 * 3600)
        try expect(engine.activity(at: holiday).current.isEmpty, "A cancelled class is never in progress")
        let now = saturday.addingTimeInterval(-60)
        for mode in [ScheduleWidgetMode.week, .today, .next] {
            let entries = widget.timeline(for: mode, at: now).entries
            let dates = entries.map(\.date)
            try expect(dates.first == now && dates.last == sunday && dates.contains(saturdayExam),
                       "Include the initial state, exam boundary and the two-day rollover")
            try expect(dates == Set(dates).sorted(), "One widget entry per unique time")
            for entry in entries {
                let date = entry.date
                switch (entry.content, widget.snapshot(for: mode, at: date).content) {
                case (.week(let week), .week(let snapshot)):
                    try expect(week.days.map(\.classCount) == snapshot.days.map(\.classCount), "Week projection agrees")
                    try expect(week.days[1].classes.isEmpty && week.days[5].classCount == 2, "Move only the regular class")
                    try expect(week.days[5].classes.map(\.isMakeup) == [true, false], "Keep class and exam labels separate")
                case (.today(let today), .today(let snapshot)):
                    try expect(today.date == snapshot.date && today.classes.map(\.id) == snapshot.classes.map(\.id),
                               "Today reflects the actual date")
                    if date == saturdayExam {
                        try expect(today.visibleClasses(maximum: 1, at: date).first?.isExam == true, "A running exam wins the compact slot")
                    }
                case (.next(let next), .next(let snapshot)):
                    try expect(next.lesson?.id == snapshot.lesson?.id && next.isInClass == snapshot.isInClass,
                               "A cached timeline entry matches an independent lookup")
                    if date == saturdayExam { try expect(next.lesson?.isExam == true && next.isInClass, "Show the exam in progress") }
                    if date == sunday { try expect(next.lesson?.name == "Sunday" && next.isInClass, "Include midnight in the next day") }
                default: throw CheckFailure("Unexpected widget state")
                }
            }
        }
    }

    private static func checkWidgetCalendar() throws {
        let zone = try unwrap(TimeZone(identifier: "America/Los_Angeles"))
        let calendar = ScheduleDate.calendar(in: zone, weekStartsSunday: true)
        let instant = try day("2024-03-10", timeZone: zone)
        let leap = try day("2024-02-29", timeZone: zone)
        let table = SavedTimetable(plan: PlanPackage(name: "Spring", courses: [
            Course(name: "Exam", lessons: [Lesson(date: "2024-02-29", startTime: "09:00", endTime: "10:00")],
                   isExam: true)
        ]), term: ScheduleTerm(startDate: "2024-02-01", endDate: "2024-04-30", weekStartsSunday: true))
        var source = WidgetSchedule(timetable: table, timeZone: zone, holidays: HolidaySettings(enabled: false))
        let selection = MonthSelection(on: instant, target: leap, calendar: calendar)
        source.selection = MonthSelection(stored: selection.stored)
        let entries = source.timeline(for: .month, at: instant).entries
        guard case .month(let feb) = entries[0].content, case .month(let march) = entries[1].content else {
            throw CheckFailure("Calendar pages unavailable")
        }
        try expect(feb.days.count == 29 && feb.leadingBlanks == 4 && feb.rows == 5, "Sunday-start leap February")
        try expect(feb.days.last?.hasExam == true && feb.selected.classes.first?.name == "Exam", "Exam in month and detail")
        try expect(feb.next == day("2024-03-01", timeZone: zone) && feb.previous == day("2024-01-01", timeZone: zone),
                   "Page from the first of the month, including after selecting day 29")
        try expect(march.days.count == 31 && march.rows == 6 && march.selected.date == day("2024-03-11", timeZone: zone),
                   "Midnight clears selection even on a 23-hour day")
        try expect(MonthSelection(stored: "bad") == nil, "Ignore invalid cached dates")
        if #available(macOS 26, *) {
            try expect(BrowseMonth.key(wide: false) != BrowseMonth.key(wide: true), "Size-specific calendar navigation")
        }
    }

    private static func checkClockQuarters() throws {
        let start = try day("2026-12-16").addingTimeInterval(10 * 3600)
        for minutes in [1, 45, 100, 135] {
            let end = start.addingTimeInterval(TimeInterval(minutes * 60))
            let lesson = WidgetClass(id: .init(courseIndex: 0, lessonIndex: 0), name: "A", location: "",
                                     color: 0, start: start, end: end, startMinute: 600, endMinute: 600 + minutes)
            let parts = lesson.clockQuarters
            try expect(parts.count == 4 && parts.first?.lowerBound == start && parts.last?.upperBound == end,
                       "The clock starts and ends at the lesson boundaries")
            try expect(zip(parts, parts.dropFirst()).allSatisfy { $0.upperBound == $1.lowerBound },
                       "The next corner begins exactly when the previous one finishes")
            try expect(parts.allSatisfy { $0.upperBound.timeIntervalSince($0.lowerBound) == Double(minutes * 15) },
                       "Odd lesson durations preserve fractions of a minute")
        }
    }

    private static func checkDesktopWidgets() throws {
        let term = ScheduleTerm(startDate: "2026-12-14", endDate: "2027-01-31")
        let lessons = [
            Lesson(date: "2026-12-20", startTime: "23:00", endTime: "23:30"),
            Lesson(date: "2026-12-21", startTime: "08:00", endTime: "09:00"),
            Lesson(date: "2027-01-20", startTime: "08:00", endTime: "09:00")
        ]
        let table = SavedTimetable(plan: PlanPackage(name: "Term", courses: [
            Course(name: "Math", lessons: lessons, isExam: true)
        ]), term: term)
        let start = try day("2026-12-20").addingTimeInterval(22 * 3600)
        let monday = try day("2026-12-21")
        let source = WidgetSchedule(timetable: table, timeZone: .gmt, holidays: HolidaySettings(enabled: false))
        for mode in ScheduleWidgetMode.allCases {
            let entries = source.timeline(for: mode, at: start).entries
            try expect(entries.first?.date == start && entries.count <= 64, "Every widget has a bounded timeline")
            let entry = try unwrap(entries.first(where: { $0.date == monday }))
            switch entry.content {
            case .week(let week):
                let progress = week.classTime.progress(at: monday)
                try expect(week.number == 2 && week.days.first?.date == monday &&
                           progress.elapsedMinutes == 0 && progress.totalMinutes == 60,
                           "The week boundary resets the progress ring and advances the grid together")
            case .outlook(let first, let next):
                try expect(first.date == monday && first.classCount == 1 && next.classCount == 0, "Two days advance together")
            case .exam(let exam, let days):
                try expect(days == 0 && exam?.startMinute == 480, "The next exam becomes today's exam")
            case .month(let month):
                try expect(month.selected.date == monday, "The month follows today")
            case .today, .next: break
            default: throw CheckFailure("Missing schedule for \(mode.rawValue)")
            }
        }
        let exams = source.timeline(for: .exam, at: start).entries
        let next = try unwrap(exams.first { $0.date == start.addingTimeInterval(5400) })
        guard case .exam(let exam, let remaining) = next.content,
              case .exam(let later, _) = source.snapshot(for: .exam, at: monday.addingTimeInterval(9 * 3600)).content else {
            throw CheckFailure("Missing exam projection")
        }
        try expect(exam?.startMinute == 480 && remaining == 1 && later == nil, "Advance at the end and bound lookahead to 30 days")
    }

    private static func checkFreeSlots() throws {
        let start = try day("2026-12-16")
        func instant(_ minute: Int) -> Date { start.addingTimeInterval(Double(minute * 60)) }
        func item(_ first: Int, _ last: Int) -> WidgetClass {
            WidgetClass(id: .init(courseIndex: first, lessonIndex: last), name: "A", location: "", color: 0,
                        start: instant(first), end: instant(last), startMinute: first, endMinute: last)
        }
        func availability(_ lessons: [WidgetClass]) -> DayAvailability {
            DayAvailability(day: WidgetDay(date: start, classes: lessons), calendar: ScheduleDate.calendar(in: .gmt))
        }
        let day = availability([item(350, 500), item(480, 600), item(550, 720), item(960, 1330)])
        try expect(day.busy == [480..<720, 960..<1320] && day.longestGap == 720..<960, "Clip and merge occupied times")
        try expect(availability([]).longestGap == DayAvailability.window &&
                   availability([item(420, 1380)]).longestGap == nil, "Free day and fully booked day")
        var joined = item(480, 1320)
        joined.teachingIntervals = [DateInterval(start: instant(480), end: instant(730)),
                                    DateInterval(start: instant(745), end: instant(1320))]
        try expect(availability([joined]).longestGap == 730..<745, "Joining two classes preserves the break")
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

        let fall = ScheduleTerm(startDate: "2026-10-26", endDate: "2026-11-08")
        let repeated = Lesson(weeks: [1, 2], weekday: 7, startTime: "01:30", endTime: "02:30")
        let autumn = ScheduleEngine(timetable: SavedTimetable(plan: Self.plan(with: repeated), term: fall), timeZone: zone)
        let longDay = try unwrap(try autumn.lessons(on: day("2026-11-01", timeZone: zone)).first)
        let regular = try unwrap(try autumn.lessons(on: day("2026-11-08", timeZone: zone)).first)
        try expect(longDay.end.timeIntervalSince(longDay.start) == 7_200,
                   "A class from the first repeated hour to the next hour spans two elapsed hours")
        try expect(regular.end.timeIntervalSince(regular.start) == 3_600,
                   "The same wall-clock interval on an ordinary day lasts one hour")
    }

    private static func checkCourseEdits() throws {
        let term = ScheduleTerm(startDate: "2026-09-07", endDate: "2026-12-27")
        let outside = Lesson(weeks: [20], weekday: 1, startPeriod: 1, endPeriod: 2)
        let imported = Course(name: "Later", lessons: [outside])
        var timetable = SavedTimetable(plan: PlanPackage(name: "Autumn", courses: [imported]), term: term)
        let valid = Course(name: "Physics", lessons: [Lesson(weeks: [1, 16], weekday: 1, startPeriod: 1, endPeriod: 2)])
        try timetable.setCourse(valid, at: nil)
        try expect(timetable.plan.courses == [imported, valid], "An explicitly retained import does not block an unrelated edit")
        for week in [17, 20] {
            var edited = valid
            edited.lessons[0].weeks = [week]
            try expectRejected { try timetable.setCourse(edited, at: 1) }
            try expectRejected { try timetable.setCourse(edited, at: nil) }
        }
        var dated = valid
        dated.lessons[0].date = "2026-12-28"
        try expectRejected { try timetable.setCourse(dated, at: 1) }
        try expect(timetable.plan.courses == [imported, valid], "Reject before changing the timetable")
        try timetable.setCourse(valid, at: 0)

        var short = SavedTimetable(plan: PlanPackage(name: "Short", courses: []),
                                   term: ScheduleTerm(startDate: "2026-09-09", endDate: "2026-09-11"))
        var single = valid
        single.lessons[0].weeks = [1]
        try expectRejected { try short.setCourse(single, at: nil) }
        single.lessons[0].weekday = 3
        try short.setCourse(single, at: nil)
    }

    private static func checkStoredRevisions() throws {
        try withTemporaryStorage { storage in
            let fresh = try storage.loadSelection()
            try expect(fresh.timetable == nil && fresh.index.timetables.isEmpty, "A fresh store has no selection")
            let plan = try PlanCodec.decode(Data(contentsOf: exampleURL))
            let term = ScheduleTerm(startDate: "2026-09-07", endDate: "2027-01-10")
            var first = SavedTimetable(plan: plan, term: term)
            let saved = try storage.save(first, replacing: nil)
            try expect(saved.index.holidays == HolidaySettings(), "An old index uses the Android defaults")
            let settings = HolidaySettings(enabled: false, mode: .statutoryOnly)
            _ = try storage.saveHolidays(settings)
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
            let selected = try storage.select(second.id)
            try expect(selected.timetable == second && selected.index.holidays == settings, "Changing plans preserves the global choices")
            try expect(reopened.loadSelection().index.holidays == settings, "Reload the last mode even when its switch is off")
            try expect(storage.delete(secondReference).timetable == first, "Deleting active timetable selects a remaining timetable")
            let empty = try storage.delete(updatedReference)
            try expect(empty.index.active == nil && empty.timetable == nil, "Deleting the last timetable clears the selection")
        }
    }

    private static func checkSemesters() throws {
        try withTemporaryStorage { storage in
            let term = ScheduleTerm(startDate: "2026-09-07", endDate: "2027-01-10")
            let first = SavedTimetable(plan: try PlanCodec.decode(Data(contentsOf: exampleURL)), term: term)
            let reference = TimetableReference(id: first.id, revision: UUID(), name: first.plan.name)
            let indexURL = storage.directory.appending(path: "index.json")
            try FileManager.default.createDirectory(at: storage.directory, withIntermediateDirectories: true)
            let legacy = try JSONEncoder().encode(TimetableIndex(timetables: [reference], activeID: first.id))
            try legacy.write(to: indexURL)
            try JSONEncoder().encode(first).write(to: storage.directory.appending(path: reference.revision.uuidString + ".json"))
            let previous = try storage.loadSelection()
            try expect(Data(contentsOf: indexURL) == legacy, "Reading an independent plan does not rewrite the index")
            let shared = try unwrap(previous.index.selectedTerm)
            let second = SavedTimetable(plan: PlanPackage(name: "Alternative", courses: []), term: term)
            let added = try storage.save(second, replacing: nil, semester: shared)
            try expect(added.index.terms.count == 1 && added.index.plans(in: shared.id).count == 2, "Two plans share a term")
            var updated = shared
            updated.schedule.periods[0].start = "07:50"
            let changed = try storage.saveSemester(updated, replacing: shared)
            for item in changed.index.timetables {
                try expect(storage.load(item).term == updated.schedule, "All plans use the new bell times")
            }
            let before = try Data(contentsOf: indexURL)
            var broken = updated
            broken.schedule.periods.removeLast(11)
            try expectRejected { try storage.saveSemester(broken, replacing: updated) }
            try expect(Data(contentsOf: indexURL) == before, "A mismatched period cannot partially replace a term")
            do {
                _ = try storage.deleteSemester(shared, plans: added.index.timetables)
                throw CheckFailure("An old term cannot delete a newer plan")
            } catch StorageError.changed {}
            let extra = AcademicTerm(name: "New", schedule: term)
            let empty = try storage.saveSemester(extra, replacing: nil)
            try expect(empty.timetable == nil && empty.index.selectedTerm == extra, "Terms can be created without a plan")
            try expect(storage.loadSelection().index.selectedTerm == extra, "An empty term survives reopening")
            let selected = try storage.selectSemester(shared.id)
            try expect(selected.timetable?.id == first.id, "Selecting a term loads its first plan")
            let remaining = try storage.deleteSemester(updated, plans: changed.index.plans(in: shared.id))
            try expect(remaining.timetable == nil && remaining.index.selectedTerm == extra, "Removing a term removes only its own plans")
        }
    }

    private static func checkWeeklyProgress() throws {
        let term = ScheduleTerm(startDate: "2026-09-07", endDate: "2026-10-04",
            periods: [TeachingPeriod(number: 1, start: "08:00", end: "08:45"),
                      TeachingPeriod(number: 2, start: "09:00", end: "09:45")])
        let monday = try day(term.startDate)
        let subjects = [
            Course(name: "Class", lessons: [Lesson(weeks: [1], weekday: 1, startPeriod: 1, endPeriod: 2)]),
            Course(name: "Exam", lessons: [
                Lesson(date: term.startDate, startTime: "09:15", endTime: "10:00"),
                Lesson(date: "2026-09-09", startTime: "14:00", endTime: "14:45")], isExam: true),
            Course(name: "Overlap", lessons: [Lesson(date: term.startDate, startTime: "09:30", endTime: "09:55")]),
            Course(name: "Other", lessons: [Lesson(weeks: [2], weekday: 2, startPeriod: 1, endPeriod: 2)]),
            Course(name: "Pending", lessons: [Lesson(unscheduled: true)])
        ]
        let table = SavedTimetable(plan: PlanPackage(name: "Fall", courses: subjects), term: term)
        let holidays = HolidaySettings(enabled: false)
        let engine = ScheduleEngine(timetable: table, timeZone: .gmt, holidays: holidays)
        let week = engine.weeklyClassTime(in: engine.weekDays(containing: monday.addingTimeInterval(3 * 86400)))
        let start = monday.addingTimeInterval(8 * 3600)
        let wednesday = monday.addingTimeInterval(2 * 86400 + 14 * 3600)
        func check(_ date: Date, _ elapsed: Int) throws {
            let p = week.progress(at: date)
            try expect(p.totalMinutes == 150 && p.elapsedMinutes == elapsed && p.percent == elapsed * 100 / 150 &&
                       p.fraction == Double(elapsed) / 150, "Weekly class time at \(date)")
        }
        try check(monday, 0)
        for (minute, expected) in [(0,0), (45,45), (59,45), (90,75), (115,100), (120,105), (1500,105)] {
            try check(start.addingTimeInterval(Double(minute * 60)), expected)
        }
        try check(wednesday.addingTimeInterval(30 * 60), 135)
        try check(wednesday.addingTimeInterval(45 * 60), 150)
        try check(wednesday.addingTimeInterval(86400), 150)
        let emptyWeek = engine.weeklyClassTime(in: engine.weekDays(containing: monday.addingTimeInterval(14 * 86400)))
        try expect(emptyWeek.progress(at: monday).percent == 0 && emptyWeek.progress(at: monday).fraction == 0,
                   "No events means a finite zero")
        let widget = WidgetSchedule(timetable: table, timeZone: .gmt, holidays: holidays)
        try expect(ScheduleWidgetMode.weeklyProgress.rawValue == "semester", "Upgrades keep the widget identifier")
        for mode in [ScheduleWidgetMode.week, .glance, .weeklyProgress] {
            let entries = widget.timeline(for: mode, at: start).entries
            let dates = entries.map(\.date)
            let pause = start.addingTimeInterval(45 * 60), resume = start.addingTimeInterval(60 * 60)
            try expect(dates.contains(pause) && dates.contains(resume) && !dates.contains { pause < $0 && $0 < resume },
                       "A two-period tile stops at the recess and resumes with the second period")
            try expect(dates.contains(start.addingTimeInterval(15 * 60)) && dates.count <= 64, "Bounded in-class ticks")
            for entry in entries {
                guard case .week(let page) = entry.content else { throw CheckFailure("Missing widget week") }
                try expect(page.classTime.progress(at: entry.date) == week.progress(at: entry.date),
                           "Each widget uses the same elapsed time as the app")
            }
        }
        var covered = table
        covered.plan.courses.append(Course(name: "Quiz", lessons: [
            Lesson(date: term.startDate, startTime: "08:45", endTime: "09:00")
        ], isExam: true))
        let withQuiz = ScheduleEngine(timetable: covered, timeZone: .gmt, holidays: holidays)
        let quizTime = withQuiz.weeklyClassTime(in: withQuiz.weekDays(containing: monday))
        let quiz = quizTime.progress(at: start.addingTimeInterval(50 * 60))
        try expect(quiz.totalMinutes == 165 && quiz.elapsedMinutes == 50, "An exam during the recess fills that gap")

        let daily = ["2026-09-07", "2026-09-08"].map { Lesson(date: $0, startTime: "07:00", endTime: "20:00") }
        let full = SavedTimetable(plan: PlanPackage(name: "Dense", courses: [
            Course(name: "Studio", lessons: daily)
        ]), term: term)
        let dense = WidgetSchedule(timetable: full, timeZone: .gmt, holidays: holidays)
        let dates = dense.timeline(for: .weeklyProgress, at: monday).entries.map(\.date)
        try expect(dates.count <= 64 && dates.contains(monday.addingTimeInterval(20 * 3600)) &&
                   dates.contains(monday.addingTimeInterval(44 * 3600)) &&
                   dates.last == monday.addingTimeInterval(48 * 3600), "Extra ticks cannot crowd out the end of a busy day")

        let dstZone = try unwrap(TimeZone(identifier: "America/New_York"))
        let dstStart = try day("2026-03-08", timeZone: dstZone)
        let dstTable = SavedTimetable(plan: PlanPackage(name: "DST", courses: [
            Course(name: "Exam", lessons: [Lesson(date: "2026-03-08", startTime: "01:30", endTime: "03:30")], isExam: true),
            Course(name: "Previous", lessons: [Lesson(date: "2026-03-07", startTime: "13:30", endTime: "14:30")])
        ]), term: ScheduleTerm(startDate: "2026-03-01", endDate: "2026-03-31", weekStartsSunday: true))
        let dst = ScheduleEngine(timetable: dstTable, timeZone: dstZone, holidays: holidays)
        let spring = dst.weeklyClassTime(in: dst.weekDays(containing: dstStart))
        try expect(spring.totalSeconds == 3600 && spring.progress(at: dstStart.addingTimeInterval(7200)).percent == 50,
                   "Use elapsed seconds within the Sunday-start week, including a skipped hour")
    }

    private static func checkLanes() throws {
        let term = ScheduleTerm(startDate: "2026-09-07", endDate: "2026-09-20")
        let courses = [("Math", "08:00", "09:35"), ("Art", "08:30", "09:00"),
                       ("Test", "08:45", "10:00"), ("Music", "10:00", "11:00")].map { name, start, end in
            Course(name: name, lessons: [Lesson(date: term.startDate, startTime: start, endTime: end)], isExam: name == "Test")
        }
        let plan = SavedTimetable(plan: PlanPackage(name: "Overlap", courses: courses), term: term)
        let engine = ScheduleEngine(timetable: plan, timeZone: .gmt, holidays: HolidaySettings(enabled: false))
        let date = try unwrap(ScheduleDate.parse(term.startDate, calendar: engine.calendar))
        let day = engine.schedule(on: date)
        let now = date.addingTimeInterval(8 * 3600 + 50 * 60)
        try expect(day.lessons.timeBands == [0..<3, 3..<4], "Touching intervals stay out of the preceding collision")
        let wide = LessonPlacement.place(day.lessons, minimumMinutes: 20, maximumLanes: 3, at: now)
        try expect(wide.map(\.lanes) == [3, 3, 3, 1] && wide.map(\.lane) == [0, 1, 2, 0], "Wide columns leave each meeting selectable")
        let narrow = LessonPlacement.place(day.lessons, minimumMinutes: 20, maximumLanes: 2, at: now)
        try expect(narrow.count == 2 && narrow[0].choices.count == 3 && narrow[0].lesson.isExam,
                   "The popover retains all three meetings and gives the ongoing exam priority")
        try expect(narrow[0].startMinute == 480 && narrow[0].endMinute == 600 && narrow[1].choices.isEmpty,
                   "The group's full occupied time excludes the next course")
    }

    private static func checkPresentation() throws {
        let term = ScheduleTerm(startDate: "2026-09-07", endDate: "2026-09-20")
        var editable = term
        var editor = TermDateEditor()
        editor.update(&editable, field: .weeks, weeks: 3, timeZone: .gmt)
        try expect(editable.endDate == "2026-09-27", "The start anchors a change to the week count")
        let end = try unwrap(ScheduleDate.parse("2026-10-04", calendar: ScheduleDate.calendar(in: .gmt)))
        editor.update(&editable, field: .end, date: end, timeZone: .gmt)
        try expect(editable.startDate == "2026-09-14" && editable.weekCount == 3, "The last two manual values win")
        editor.update(&editable, field: .weeks, weeks: 4, timeZone: .gmt)
        try expect(editable.startDate == term.startDate, "An end date can also anchor a week-count edit")
        let course = Course(name: "Mechanics", lessons: [
            Lesson(weeks: [1], weekday: 1, startPeriod: 1, endPeriod: 1),
            Lesson(weeks: [1], weekday: 1, startPeriod: 2, endPeriod: 2),
            Lesson(weeks: [2], weekday: 1, startPeriod: 3, endPeriod: 3)
        ])
        let plan = SavedTimetable(plan: PlanPackage(name: "Test", courses: [course]), term: term)
        let engine = ScheduleEngine(timetable: plan, timeZone: .gmt, holidays: HolidaySettings(enabled: false))
        let date = try unwrap(ScheduleDate.parse(term.startDate, calendar: engine.calendar))
        let day = engine.schedule(on: date, includingOtherWeeks: true).forDisplay()
        try expect(term.weekCount == 2 && term.breaks(.both).count == 2, "Term dates and lunch and evening breaks")
        try expect(day.lessons.count == 2 && day.lessons[1].isOtherWeek, "Reference meetings remain visible separately")
        let joined = day.lessons[0]
        try expect(joined.timeRange == "08:00–09:40" && joined.teachingIntervals.count == 2, "Adjacent period projection")
        try expect(!WidgetClass(joined).isLongBlock, "An ordinary pair of periods takes one row")
        let pause = date.addingTimeInterval(8 * 3600 + 45 * 60)
        var triple = course
        triple.lessons[2].weeks = [1]
        let longPlan = SavedTimetable(plan: PlanPackage(name: "Test", courses: [triple]), term: term)
        let week = WidgetSchedule(timetable: longPlan, timeZone: .gmt, holidays: HolidaySettings(enabled: false))
        let entry = week.snapshot(for: .week, at: date)
        guard case .week(let projected) = entry.content, let block = projected.days.first?.classes.first else {
            throw CheckFailure("Missing joined class in week widget")
        }
        try expect(entry.weekLayout == .automatic && projected.days[0].classCount == 1 && block.isLongBlock &&
                   block.isInClass(at: joined.start) && !block.isInClass(at: pause) && !block.isInClass(at: block.end),
                   "Joined periods stay in one tall tile with real breaks and a half-open highlight")
        let agenda = DayAgenda(engine: engine, at: pause)
        let alerts = LessonReminder.upcoming(engine: engine, after: date, minutes: 15)
        try expect(alerts.count == 3 && alerts.first?.due == joined.start.addingTimeInterval(-900),
                   "Reminder planning respects the selected lead time and ignores inactive weeks")
        try expect(LessonReminder.upcoming(engine: engine, after: pause, minutes: 0).first?.lessons.first?.startMinute == 535,
                   "The following period still has an independent reminder")
        try expect(!joined.isInProgress(at: pause) && agenda.current.isEmpty && agenda.next.first?.startMinute == 535,
                   "A real break points to the next period")
        try expect(agenda.day.lessons.count == 1 && !day.lessons[1].isInProgress(at: day.lessons[1].start),
                   "Reference courses cannot appear as live events")
        try expect(DayAgenda(engine: engine, at: joined.start).current.first?.end == joined.end, "Live agenda follows the full class")
    }

    private static func checkDayEnd() throws {
        let zone = try unwrap(TimeZone(identifier: "Asia/Shanghai"))
        let term = ScheduleTerm(startDate: "2026-09-07", endDate: "2026-09-13")
        let today = try day("2026-09-08", timeZone: zone)
        let tomorrow = try day("2026-09-09", timeZone: zone)
        let last = Course(name: "Studio", lessons: [
            Lesson(date: "2026-09-08", startTime: "13:30", endTime: "15:10"),
            Lesson(date: "2026-09-08", startTime: "15:30", endTime: "17:10")
        ])
        let next = Course(name: "Seminar", lessons: [
            Lesson(date: "2026-09-09", startTime: "08:00", endTime: "09:40")
        ])
        let table = SavedTimetable(plan: PlanPackage(name: "Week", courses: [last, next]), term: term)
        let settings = HolidaySettings(enabled: false)
        let engine = ScheduleEngine(timetable: table, timeZone: zone, holidays: settings)
        let widget = WidgetSchedule(timetable: table, timeZone: zone, holidays: settings)
        let end = today.addingTimeInterval((17 * 60 + 10) * 60)
        let empty = DayAgenda(engine: engine, at: today.addingTimeInterval(-1))
        try expect(empty.day.lessons.isEmpty && !empty.isFinished && empty.next.isEmpty, "An empty day never advertises tomorrow")
        let pause = DayAgenda(engine: engine, at: today.addingTimeInterval((15 * 60 + 10) * 60))
        try expect(!pause.isFinished && pause.current.isEmpty && pause.next.first?.startMinute == 930,
                   "A break still points to this afternoon's class")
        let live = DayAgenda(engine: engine, at: end.addingTimeInterval(-1))
        try expect(live.current.count == 1 && live.next.isEmpty && !live.isFinished, "The last class is active until its end")
        try expect(engine.activity(at: end.addingTimeInterval(-1)).nextChange == end &&
                   engine.activity(at: end).nextChange == tomorrow, "The view refreshes at the bell and midnight")
        for instant in [end, tomorrow.addingTimeInterval(-1)] {
            let done = DayAgenda(engine: engine, at: instant)
            try expect(done.isFinished && done.current.isEmpty && done.next.isEmpty && done.day.lessons.count == 2,
                       "History is retained without promoting a meeting on another date")
            guard case .today(let day) = widget.snapshot(for: .today, at: instant).content,
                  case .next(.upcoming(let upcoming)) = widget.snapshot(for: .next, at: instant).content else {
                throw CheckFailure("Missing widget projections")
            }
            try expect(day.isFinished(at: instant) && upcoming.name == "Seminar", "Only Next Class looks past midnight")
        }
        let morning = DayAgenda(engine: engine, at: tomorrow)
        try expect(!morning.isFinished && morning.next.first?.courseName == "Seminar", "Show tomorrow at local midnight")
        try expect(LessonReminder.upcoming(engine: engine, after: end, minutes: 15).first?.lessons.first?.courseName == "Seminar",
                   "Future reminders survive the end of today's agenda")

        let exam = Course(name: "Exam", lessons: [
            Lesson(date: "2026-09-08", startTime: "16:00", endTime: "16:45")
        ], isExam: true)
        let overlap = SavedTimetable(plan: PlanPackage(name: "Overlap", courses: [last, exam, next]), term: term)
        let mixed = ScheduleEngine(timetable: overlap, timeZone: zone, holidays: settings)
        let afterExam = today.addingTimeInterval((16 * 60 + 45) * 60)
        try expect(DayAgenda(engine: mixed, at: afterExam).current.first?.courseName == "Studio",
                   "The last meeting to start need not be the last one to end")
        let entries = WidgetSchedule(timetable: overlap, timeZone: zone, holidays: settings)
            .timeline(for: .today, at: afterExam).entries
        for (instant, expected) in [(afterExam, false), (end, true), (tomorrow, false)] {
            guard let entry = entries.first(where: { $0.date == instant }), case .today(let day) = entry.content else {
                throw CheckFailure("Missing Today timeline boundary")
            }
            try expect(day.isFinished(at: instant) == expected && DayAgenda(engine: mixed, at: instant).isFinished == expected,
                       "The app and Today widget agree at each boundary")
        }
    }

    private static func checkPlanImports() throws {
        let term = ScheduleTerm(startDate: "2026-09-07", endDate: "2026-09-20")
        let original = Course(name: "Math", color: -42, credits: "3", extra: ["Group": "A"],
                              lessons: [Lesson(weeks: [1, 2], weekday: 1, startPeriod: 1, endPeriod: 2)])
        let target = SavedTimetable(plan: PlanPackage(name: "Fall", courses: [original]), term: term)
        var duplicate = original
        duplicate.name = "ＭＡＴＨ"
        duplicate.lessons[0].weeks = [2, 1]
        duplicate.extra["Group"] = "B"
        let exam = Course(name: "Math", lessons: [Lesson(date: "2026-09-07", startTime: "08:30", endTime: "09:00")], isExam: true)
        let source = PlanPackage(name: "Transfer", courses: [duplicate, exam])
        let merge = try PlanImport(source: source, term: term, mode: .merge, target: target, name: "Fall")
        try expect(merge.result.id == target.id && merge.conflictCount == 1 && merge.duplicateCount == 1, "Conflict and duplicate count")
        try expect(merge.result.plan.courses.count == 2 && merge.result.plan.courses[1].isExam, "Exam retains its identity")
        try expect(merge.result.plan.courses[0].extra.values.sorted() == ["A", "B"], "Conflicting metadata is retained")
        let replacement = try PlanImport(source: .init(name: "New", courses: [original]), term: term,
                                         mode: .replace, target: target, name: "Revised")
        try expect(replacement.result.id == target.id && replacement.result.plan.name == "Revised", "Replacement retains the plan ID")
        try expectRejected { try PlanImport(source: .init(name: "Exam", courses: [exam]), term: term,
                                           mode: .replace, target: target, name: "Revised") }
    }

    private static func checkCampusTerm() throws {
        let spring = try unwrap(CampusTerm("2026-2027 学年春季学期"))
        let autumn = try unwrap(CampusTerm("2026-2027学年第一学期"))
        try expect(spring.year == 2027 && !spring.autumn, "Spring occurs in the second calendar year")
        try expect(autumn.year == 2026 && autumn.autumn, "Autumn occurs in the first calendar year")
        try expect(CampusTerm("2026–2027 學年 第二學期") == spring, "Traditional Chinese academic term")
        try expect(CampusTerm("Autumn 2026") == autumn, "English academic term")
        let term = AcademicTerm(name: "Timetable", schedule: ScheduleTerm(startDate: "2026-09-07", endDate: "2027-01-10"))
        try expect(autumn.matches(term) && !spring.matches(term), "Use dates when the title is not a semester")
        try expect(CampusTerm("2026-2027") == nil, "A school year alone must not rule out either semester")
    }

    private static func checkExportCalendar() throws {
        let term = ScheduleTerm(startDate: "2026-12-14", endDate: "2026-12-27")
        let plan = SavedTimetable(plan: PlanPackage(name: "Test", courses: []), term: term)
        let calendar = ScheduleDate.calendar(in: .gmt)
        let first = try unwrap(ScheduleDate.parse("2026-12-14", calendar: calendar))
        let instant = first.addingTimeInterval(36*3600)
        let pages = try ExportUnit.pages(scope: .week, from: first, through: first.addingTimeInterval(8*86400),
            semesterName: "Winter", timetable: plan, holidays: HolidaySettings(enabled: false), otherWeeks: false,
            timeZone: .gmt, asOf: instant)
        try expect(pages.count == 2 && pages.allSatisfy { $0.today == calendar.startOfDay(for: instant) },
                   "Preview and all pages share the same local day across a long export")
        let all = pages.flatMap { $0.weeks.joined().compactMap { $0?.date } }
        try expect(all.filter { $0 == pages[0].today }.count == 1, "A single date is marked in the exported range")
    }

    private static func checkOptics() throws {
        for size: CGFloat in [10, 13, 17, 34] {
            let font = NSFont.systemFont(ofSize: size, weight: .semibold)
            let positions = (1...31).map { OpticalAlignment.shift(String($0), font: font) }
            try expect(positions.allSatisfy { $0.isFinite && abs($0) <= size * 0.085 + 0.001 },
                       "Every date stays within its original slot")
            try expect(positions[14] < 0, "The heavier right digit of 15 moves towards the center")
            try expect(abs(positions[7]) < size * 0.02, "A balanced glyph such as 8 needs little correction")
            try expect(OpticalAlignment.shift("11:10", font: font) == 0, "Clocks keep their fixed columns")
            try expect(OpticalAlignment.shift("15", font: font) == positions[14], "Cached positions are deterministic")
        }
    }

    private static func checkTones() throws {
        for red in stride(from: UInt32(0), through: 255, by: 51) {
            for green in stride(from: UInt32(0), through: 255, by: 51) {
                for blue in stride(from: UInt32(0), through: 255, by: 51) {
                    let color = Int32(bitPattern: 0xFF000000 | red << 16 | green << 8 | blue)
                    for dark in [false, true] {
                        for live in [false, true] {
                            for exam in [false, true] {
                                let tone = CourseTone(color: color, index: 0, exam: exam, dark: dark, active: live)
                                try expect(CourseTone.ratio(tone.ink, tone.fill) >= 4.5, "Legible custom course tones")
                            }
                        }
                    }
                }
            }
        }
    }

    private static func checkExports() throws {
        let term = ScheduleTerm(startDate: "2026-09-07", endDate: "2027-01-10")
        let hidden = "SENSITIVE_0123456789"
        let course = Course(name: "Algebra", lessons: [
            Lesson(weeks: Array(1...18), weekday: 1, startPeriod: 1, endPeriod: 2, location: "A101", teacher: "Teacher", note: hidden),
            Lesson(weeks: [2], weekday: 0, note: hidden, unscheduled: true)
        ])
        let exam = Course(name: "Algebra", lessons: [
            Lesson(weekday: 1, date: term.startDate, startTime: "08:00", endTime: "09:10", location: "B202", note: "座位号：9876\n" + hidden)
        ], isExam: true)
        let timetable = SavedTimetable(plan: PlanPackage(name: "Demo", courses: [course, exam]), term: term)
        let calendar = ScheduleDate.calendar(in: .gmt)
        let first = try unwrap(ScheduleDate.parse(term.startDate, calendar: calendar))
        let through = first.addingTimeInterval(8 * 86400)
        func pages(_ scope: ExportScope) throws -> [ExportUnit] {
            try ExportUnit.pages(scope: scope, from: first, through: through, semesterName: "Autumn",
                                 timetable: timetable, holidays: HolidaySettings(enabled: false), otherWeeks: true, timeZone: .gmt)
        }
        try expect(pages(.day).count == 9 && pages(.week).count == 2, "Inclusive days and weeks")
        try expect(pages(.month).count == 1 && pages(.semester)[0].weeks.count == 18, "Month and semester pagination")
        let documents = try pages(.week)
        try expect(documents[0].pending(in: documents[0].weeks) == 0 && documents[1].pending(in: documents[1].weeks) == 1,
                   "Pending meetings are counted in the selected range")
        for scope in ExportScope.allCases {
            let unit = try pages(scope)[0]
            let page = try TimetablePage(unit: unit, index: 0, count: 1, dark: false)
            try expect(page.examCount == 1 && page.courseBounds.count >= 2, "Each view keeps simultaneous lessons distinct")
            let a = page.courseBounds[0], b = page.courseBounds[1]
            try expect(a.minY == b.minY && a.maxX < b.minX, "Concurrent courses export side by side")
            for (index, bounds) in page.courseBounds.enumerated() {
                try expect(CGRect(origin: .zero, size: page.size).contains(bounds), "Course bounds must stay inside the page")
                try expect(!page.courseBounds.dropFirst(index + 1).contains(where: {
                    $0.intersects(bounds.insetBy(dx: 0.1, dy: 0.1))
                }), "Overlapping events must have independent paper rows")
            }
        }
        try withTemporaryStorage { storage in
            try FileManager.default.createDirectory(at: storage.directory, withIntermediateDirectories: true)
            let pdfURL = storage.directory.appending(path: "Test.pdf")
            try TimetablePage.writePDF(documents, dark: true, to: pdfURL, symbol: nil)
            let pdf = try unwrap(PDFDocument(url: pdfURL))
            let text = pdf.string ?? ""
            try expect(pdf.pageCount == 2 && text.contains("Algebra") && text.contains("A101") && text.contains("B202"),
                       "PDF text remains searchable across dates")
            try expect(!text.contains(hidden) && !text.contains("9876"), "No seat or private notes in shared documents")
            let urls = try TimetablePage.writeImages(documents, dark: false, scale: 2, to: storage.directory, symbol: nil)
            let second = try TimetablePage.writeImages(documents, dark: false, scale: 1, to: storage.directory, symbol: nil)
            try expect(urls.count == 2 && Set(urls).isDisjoint(with: second), "Exporting again preserves existing images")
            let source = try unwrap(CGImageSourceCreateWithURL(urls[0] as CFURL, nil))
            let image = try unwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            let page = try TimetablePage(unit: documents[0], index: 0, count: documents.count, dark: false)
            let preview = try page.preview(maximum: max(page.size.width, page.size.height) * 2, symbol: nil)
            try expect(image.width == preview.width && image.height == preview.height, "Scaled PNG dimensions match preview")
            func bytes(_ image: CGImage) throws -> Data {
                let ctx = try unwrap(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                               bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                return Data(bytes: try unwrap(ctx.data), count: ctx.bytesPerRow * ctx.height)
            }
            let a = try bytes(image), b = try bytes(preview)
            try expect(a == b, "Streamed PNG rows match the single-pass preview")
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
