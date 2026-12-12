import AppKit
import Foundation
import QuartzCore

@main
struct CoreChecks {
    static func main() {
        var checks: [(String, () throws -> Void)] = [
            ("Upstream example and UTF-8 BOM", checkUpstreamExample),
            ("Android export fields and semantic round-trip", checkExchange),
            ("Android's byte limit on timetable exports", checkExportSize),
            ("BNU exports match the six upstream fixtures", checkCampusExports),
            ("Compressed XLSX, shared strings and formula rejection", checkCampusXlsx),
            ("Chinese HTML encodings and empty grid fields", checkCampusHTML),
            ("Unrecognized campus exports are rejected", checkCampusRejections),
            ("Invalid JSON, version and private fields", checkRejections),
            ("Term dates and period validation", checkTerm),
            ("Natural weeks, odd/even lessons and specific dates", checkWeeks),
            ("One week per trackpad gesture, including delayed momentum", checkWeekSwipe),
            ("Light horizontal drags follow the native point deltas", checkLightSwipe),
            ("A release preserves recent finger velocity and forgets a held flick", checkReleaseVelocity),
            ("Week releases follow finger speed and reserve the edge spring for an overpull", checkWeekReleaseMotion),
            ("Fast swipes stay time-based from 60 to 360 Hz", checkSwipeSpeed),
            ("Strong pulls reach a fixed edge and reverse immediately", checkStrongPullLimit),
            ("Next lesson, including gaps between teaching days", checkNext),
            ("Current classes, overlaps and the next display change", checkClassIntervals),
            ("Calendar holiday labels, local days and private event filtering", checkHolidayCalendar),
            ("Optional Calendar exports are scoped and removable", checkReminders),
            ("Holiday modes, confirmed make-up dates, and upcoming classes", checkHolidays),
            ("Local wall-clock time across daylight saving", checkDaylightSaving),
            ("Local week boundaries and lesson clocks in five time zones", checkLocalDays)
        ]
        #if os(macOS)
        if #available(macOS 14.0, *) {
            checks.append(("Native week animations adapt to the current display", checkWeekAnimations))
        }
        checks.append(("Local storage revisions and selection", checkStoredRevisions))
        checks.append(("Course edits stay within the selected term", checkCourseEdits))
        checks.append(("Holiday settings survive timetable switches", checkStoredHolidays))
        checks.append(("Widget snapshot matches the app without personal metadata", checkWidgetSnapshot))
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

        let week = sundayStart.teachingWeek(starting: try day("2026-08-30"))
        try expect(week.count == 7 && week.first?.week == nil && week.first?.lessons.isEmpty == true,
                   "The week projection keeps dates before the start of a partial teaching week")
        try expect(week.flatMap(\.lessons).map(\.courseName) == ["Odd"],
                   "The partial week shows only its in-term odd-week lesson")
        let secondWeek = sundayStart.teachingWeek(starting: try day("2026-09-06"))
        try expect(secondWeek.flatMap(\.lessons).map(\.courseName) == ["Sunday", "Even", "Fixed"],
                   "The week projection keeps Sunday-based parity and fixed dates in order")
    }


    private static func checkWeekSwipe() throws {
        func event(_ phase: WeekSwipeGesture.Phase, _ x: CGFloat = 0, _ y: CGFloat = 0,
                   at time: TimeInterval) -> WeekSwipeGesture.Event {
            WeekSwipeGesture.Event(phase: phase, x: x, y: y, timestamp: time)
        }

        let width: CGFloat = 1_120
        for turn in WeekTurn.allCases {
            let sign = -CGFloat(turn.rawValue)
            var gesture = WeekSwipeGesture()
            func deliver(_ sample: WeekSwipeGesture.Event) -> WeekSwipeGesture.Update {
                gesture.update(sample, width: width, inside: true)
            }

            try expect(deliver(event(.began, at: 1)) == .passThrough, "A touch starts without moving the page")
            let initialMove = deliver(event(.changed, sign * 120, 6, at: 1.01))
            if case .move(let position) = initialMove {
                try expect(position * sign > 0 && abs(position) < 1, "Follow a partial drag continuously")
            } else {
                throw CheckFailure("Expected a partial drag position.")
            }
            let longDrag = deliver(event(.changed, sign * 9_000, at: 1.02))
            guard case .move(let longPosition) = longDrag else { throw CheckFailure("Expected a resisted drag.") }
            try expect(abs(longPosition * sign * width - 24) < 0.001,
                       "A large packet cannot send the sheet straight to the neighboring page")
            try expect(deliver(event(.mayBegin, at: 1.03)) == .passThrough, "An anticipatory event does not reset the drag")
            let continued = deliver(event(.changed, sign * 9_000, at: 1.08))
            guard case .move(let continuedPosition) = continued else { throw CheckFailure("Expected more movement.") }
            try expect(abs((continuedPosition - longPosition) * sign * width - 40) < 0.001,
                       "A paused input stream cannot bank travel for the next event")
            let reversal = deliver(event(.changed, -sign * 12, at: 1.095))
            guard case .move(let reversePosition) = reversal else { throw CheckFailure("Expected immediate reversal.") }
            try expect(abs(reversePosition - (continuedPosition - sign * 12 / width)) < 0.0001,
                       "A small reversal moves immediately even after a long outward pull")
            try expect(deliver(event(.ended, at: 1.11)) == .finish(turn), "Release commits the adjacent week once")
            try expect(deliver(event(.ended, at: 1.12)) == .passThrough, "A duplicate release cannot commit")
            try expect(deliver(event(.changed, sign * 2_500, at: 1.13)) == .consume, "An orphaned change cannot start a new turn")
            for i in 1...8 {
                try expect(deliver(event(.momentum, sign * 8_000, at: 1.07 + 0.6 * Double(i))) == .consume,
                           "Even a long momentum train cannot turn a second page")
            }
            try expect(deliver(event(.began, sign * 200, at: 7)) != .passThrough,
                       "A later finger contact can drag again")
            try expect(deliver(event(.ended, at: 7.1)) == .finish(turn), "The next contact may turn one page")
        }

        var gesture = WeekSwipeGesture()
        func send(_ phase: WeekSwipeGesture.Phase, _ x: CGFloat, _ y: CGFloat = 0, at time: TimeInterval,
                  inside: Bool = true) -> WeekSwipeGesture.Update {
            gesture.update(event(phase, x, y, at: time), width: width, inside: inside)
        }

        try expect(send(.began, 6, at: 10) != .passThrough, "A small horizontal gesture is tracked")
        try expect(send(.ended, 0, at: 10.1) == .finish(nil), "A short movement returns to the same week")
        _ = send(.began, -3_000, at: 11)
        try expect(send(.cancelled, 0, at: 11.1) == .finish(nil), "Cancellation cannot commit a week")
        try expect(send(.began, 8, 150, at: 12) == .passThrough, "Vertical scrolling passes through")
        try expect(send(.changed, 300, 5, at: 12.1) == .passThrough, "The gesture cannot switch axes mid-drag")
        try expect(send(.ended, 0, at: 12.2) == .passThrough, "Ending a vertical scroll leaves the week alone")
        try expect(send(.began, -200, at: 13, inside: false) == .passThrough, "A drag must start over the board")
        try expect(send(.changed, -500, at: 13.1) == .passThrough, "Entering the board cannot start an existing contact")
        _ = send(.began, -600, at: 15)
        gesture.interrupt()
        try expect(send(.ended, 0, at: 15.1) == .passThrough, "A navigation button supersedes a held drag")

        try expect(send(.wheel, 20, at: 16) == .finish(.previous), "A legacy horizontal wheel can turn once")
        for i in 1...12 {
            try expect(send(.wheel, 50, at: 16 + 0.1 * Double(i)) == .consume, "A wheel burst does not repeat")
        }
        try expect(send(.wheel, -70, at: 18) == .finish(.next), "A separate wheel burst can turn again")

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

    private static func checkLightSwipe() throws {
        for width: CGFloat in [725, 920, 1_120, 1_600] {
            for turn in WeekTurn.allCases {
                let sign = -CGFloat(turn.rawValue)
                var gesture = WeekSwipeGesture()
                func send(_ phase: WeekSwipeGesture.Phase, _ x: CGFloat, y: CGFloat = 0,
                          at time: TimeInterval) -> WeekSwipeGesture.Update {
                    gesture.update(.init(phase: phase, x: sign * x, y: y, timestamp: time),
                                   width: width, inside: true)
                }
                func expectOffset(_ update: WeekSwipeGesture.Update, _ points: CGFloat) throws {
                    guard case .move(let position) = update else {
                        throw CheckFailure("Expected motion from the native point delta.")
                    }
                    try expect(abs(position * width * sign - points) < 0.000_001,
                               "A light drag follows every point in either direction")
                }

                _ = send(.began, 0, at: 0)
                try expect(send(.changed, 0.5, at: 0.02) == .passThrough, "Sub-point noise can accumulate")
                try expectOffset(send(.changed, 0.5, at: 0.04), 1)
                try expectOffset(send(.changed, 10, at: 0.06), 11)
                try expect(send(.ended, 0, at: 0.08) == .finish(nil), "An 11-point nudge returns to its week")

                _ = send(.began, 0, at: 1)
                try expectOffset(send(.changed, 12, at: 1.02), 12)
                try expect(send(.ended, 0, at: 1.03) == .finish(turn), "A 12-point drag selects the adjacent week")

                _ = send(.began, 0, at: 1.1)
                for i in 1...12 {
                    try expectOffset(send(.changed, 1, at: 1.1 + Double(i) / 60), CGFloat(i))
                }
                try expect(send(.ended, 0, at: 1.32) == .finish(turn), "Small samples reach the same 12-point boundary")

                _ = send(.began, 1, y: 1, at: 2)
                try expectOffset(send(.changed, 2, y: 0, at: 2.02), 3)
                try expectOffset(send(.changed, -2, at: 2.04), 1)
                try expect(send(.ended, 0, at: 2.06) == .finish(nil), "A brief direction change can return home")
                _ = send(.began, 1, y: 1, at: 3)
                try expect(send(.changed, 0, y: 6, at: 3.02) == .passThrough, "Vertical movement can claim a diagonal start")
                try expect(send(.changed, 12, at: 3.04) == .passThrough, "Vertical scrolling stays with the timetable")
                _ = send(.ended, 0, at: 3.06)

                try expectOffset(send(.began, 1, at: 3.2), 1)
                try expect(send(.changed, 0, y: 2, at: 3.22) == .passThrough, "Allow the first vertical movement through")
                try expect(send(.changed, 2, y: 6, at: 3.24) == .yieldToVertical,
                           "The timetable reclaims a vertical scroll after initial sideways jitter")
                try expect(send(.changed, 4, y: 11, at: 3.26) == .passThrough, "Keep the vertical scroll after handing it back")
                try expect(send(.changed, 5, y: 14, at: 3.28) == .passThrough, "Later horizontal noise cannot turn the week")
                try expect(send(.ended, 0, at: 3.3) == .passThrough, "Releasing a vertical drag keeps the current week")
                try expect(send(.momentum, 0, y: 18, at: 3.32) == .passThrough, "Vertical momentum stays in the timetable")

                for hz in refreshRates {
                    for rate: CGFloat in [80, 240, 480, 720, 1_000] {
                        let delta = rate / CGFloat(hz)
                        let samples = hz / 5
                        _ = send(.began, 0, at: 4)
                        for i in 1...samples {
                            let update = send(.changed, delta, at: 4 + Double(i) / Double(hz))
                            if delta * CGFloat(i) >= 1 {
                                try expectOffset(update, delta * CGFloat(i))
                            }
                        }
                        try expectOffset(send(.changed, -delta, at: 4 + Double(samples + 1) / Double(hz)),
                                         delta * CGFloat(samples - 1))
                        _ = send(.ended, 0, at: 4.3)
                    }
                }
            }
        }
    }

    private static func checkReleaseVelocity() throws {
        for hz in refreshRates {
            for sign: CGFloat in [-1, 1] {
                func speed(at rate: CGFloat, after pause: TimeInterval, reverse: Bool = false,
                           cancelled: Bool = false) -> CGFloat {
                    var gesture = WeekSwipeGesture()
                    var time = 0.0
                    func send(_ phase: WeekSwipeGesture.Phase, _ points: CGFloat) {
                        _ = gesture.update(.init(phase: phase, x: points, y: 0, timestamp: time),
                                           width: 1_120, inside: true)
                    }
                    send(.began, 0)
                    for sample in 1...(hz / 5) {
                        time = Double(sample) / Double(hz)
                        send(.changed, sign * rate / CGFloat(hz))
                    }
                    if reverse {
                        time += 1 / Double(hz)
                        send(.changed, -sign * 240 / CGFloat(hz))
                    }
                    time += pause
                    send(cancelled ? .cancelled : .ended, 0)
                    return gesture.releaseVelocity * sign
                }

                try expect(abs(speed(at: 480, after: 0.01) - 480) < 0.001, "A moving release retains its direction and speed")
                try expect(abs(speed(at: 480, after: 0.08) - 240) < 0.001, "The release fades continuously while the finger pauses")
                try expect(speed(at: 1_200, after: 0.15) == 0, "Holding before lift removes the previous velocity")
                try expect(abs(speed(at: 12_000, after: 0.01) - 1_200) < 0.001, "A strong flick retains the same bounded release")
                try expect(abs(speed(at: 720, after: 0.01, reverse: true) + 240) < 0.001,
                           "A reversal immediately uses the finger's new direction")
                try expect(speed(at: 480, after: 0, cancelled: true) == 0, "Cancellation has no release impulse")
            }
        }
    }

    private static func checkWeekReleaseMotion() throws {
        let width: CGFloat = 1_120
        func motion(_ source: WeekReleaseMotion.Source, _ remaining: CGFloat,
                    crossed: WeekTurn? = nil, speed: CGFloat = 0) -> WeekReleaseMotion {
            WeekReleaseMotion.resolve(for: source, remainingPages: remaining, width: width, crossedEdge: crossed,
                                      velocity: speed)
        }

        for turn in WeekTurn.allCases {
            let sign = CGFloat(turn.rawValue)
            let opposite: WeekTurn = turn == .next ? .previous : .next
            guard case .turn(let held) = motion(.drag(turn), sign),
                  case .turn(let medium) = motion(.drag(turn), sign, speed: -sign * 450),
                  case .turn(let fast) = motion(.drag(turn), sign, speed: -sign * 1_200),
                  case .turn(let reversed) = motion(.drag(turn), sign, speed: sign * 600) else {
                throw CheckFailure("Expected normal page travel for a committed gesture within its page boundary.")
            }
            try expect(held.overshoot == 0 && reversed.overshoot == 0,
                       "Only recent velocity towards the destination can carry a week beyond alignment")
            try expect(medium.overshoot > 0 && medium.overshoot < fast.overshoot && fast.overshoot <= 5,
                       "Ordinary release momentum grows smoothly to a small limit")
            try expect(motion(.drag(turn), sign, speed: -sign * 12_000) == .turn(fast),
                       "Input beyond the cap has exactly the same release profile")
            for sample in [held, medium, fast] {
                let total = sample.duration + sample.settlingDuration
                try expect((0.40...0.60).contains(total), "A full-page release stays between a rushed snap and a long tail")
            }
            try expect(motion(.navigation, sign) == .easeInOut(0.26), "Arrow and Today navigation settle without a spring")
            try expect(motion(.drag(nil), sign * 8 / width) == .easeOut(0.14), "A small nudge returns promptly")
            let beyond = -sign * 32 / width
            try expect(motion(.drag(turn), beyond, crossed: turn) == .edgeSpring, "A physical overpull uses the edge spring")
            try expect(motion(.drag(turn), beyond) != .edgeSpring, "An interrupted presentation alone cannot create a bounce")
            try expect(motion(.drag(turn), beyond, crossed: opposite) != .edgeSpring, "Reversing direction clears the original edge")
            try expect(motion(.drag(turn), sign * 0.1, crossed: turn) != .edgeSpring, "Dragging back inside the page ends the overpull")
            try expect(motion(.drag(nil), beyond, crossed: turn) != .edgeSpring, "Cancelling a gesture does not bounce")
            guard case .turn(let longer) = motion(.drag(turn), sign * 1.8, speed: -sign * 1_200) else {
                throw CheckFailure("Expected a smooth finish for two overlapping week turns.")
            }
            try expect(longer.duration >= fast.duration * 1.8 - 0.000_001 && longer.overshoot <= 5,
                       "A long residual distance cannot multiply the release speed or its overshoot")
        }
    }

    @available(macOS 14.0, *)
    private static func checkWeekAnimations() throws {
        let width: CGFloat = 1_120
        let turn = WeekReleaseMotion.resolve(for: .drag(.next), remainingPages: 1, width: width, velocity: -950)
        let held = WeekReleaseMotion.resolve(for: .drag(.previous), remainingPages: -1, width: width)
        for motion in [turn, held, .edgeSpring, .easeOut(0.14), .easeInOut(0.26)] {
            let baseline = motion.animation(from: width, to: 0, maximumFramesPerSecond: nil)
            try expect(baseline.preferredFrameRateRange == .default, "Use system pacing without an attached display")
            for hz in [0, 48] + refreshRates {
                let animation = motion.animation(from: width, to: 0, maximumFramesPerSecond: hz)
                let range = animation.preferredFrameRateRange
                if hz > 60 {
                    try expect(range.minimum == 60 && range.maximum == Float(hz) && range.preferred == Float(hz),
                               "Prefer the current display's maximum while allowing a lower refresh rate")
                } else {
                    try expect(range == .default, "Standard and unknown displays keep system pacing")
                }
                try expect(animation.keyPath == "position.x" && animation.duration == baseline.duration,
                           "Changing displays keeps the same duration and moves only the sheet")
                if let travel = animation as? CAKeyframeAnimation {
                    let values = try unwrap(travel.values as? [CGFloat])
                    try expect(values.first == width && values.last == 0 && (2...3).contains(values.count),
                               "Core Animation interpolates the same endpoints with at most one overshoot")
                    try expect(travel.keyTimes == (baseline as? CAKeyframeAnimation)?.keyTimes,
                               "The turn and settling phases use the same fraction of time on every display")
                } else if motion == .edgeSpring {
                    try expect(animation is CASpringAnimation, "Overpull uses a native spring")
                }
            }
        }
    }

    private static func checkSwipeSpeed() throws {
        for width: CGFloat in [920, 1_600] {
            for turn in WeekTurn.allCases {
                let sign = -CGFloat(turn.rawValue)
                for hz in refreshRates {
                    var contact = WeekSwipeGesture()
                    let first = WeekSwipeGesture.Event(phase: .began, x: sign * 4_000, y: 0, timestamp: 0,
                                                       firstSampleInterval: 1 / Double(hz))
                    guard case .move(let initial) = contact.update(first, width: width, inside: true) else {
                        throw CheckFailure("Expected movement in the initial finger-down packet.")
                    }
                    try expect(abs(initial * sign * width - 1_200 / CGFloat(hz)) < 0.001,
                               "The first packet can move no further than one refresh interval")

                    for points: CGFloat in [480, 12_000] {
                        var drag = WeekSwipeGesture()
                        func send(_ phase: WeekSwipeGesture.Phase, _ amount: CGFloat, at time: TimeInterval) -> WeekSwipeGesture.Update {
                            drag.update(.init(phase: phase, x: sign * amount, y: 0, timestamp: time),
                                        width: width, inside: true)
                        }
                        _ = send(.began, 0, at: 0)
                        for sample in 1...(hz / 10) {
                            let time = Double(sample) / Double(hz)
                            guard case .move(let position) = send(.changed, points, at: time) else {
                                throw CheckFailure("Expected a rate-limited drag.")
                            }
                            try expect(abs(position * sign * width - 1_200 * time) < 0.001,
                                       "Faster input gives the same position at the same elapsed time")
                            try expect(send(.changed, points, at: time) == .consume,
                                       "Coalesced packets with equal timestamps add no displacement")
                        }
                        try expect(send(.ended, 0, at: 0.1) == .finish(turn), "A fast release advances one week")
                        try expect(send(.momentum, 12_000, at: 0.2) == .consume, "Momentum after a fling is discarded")
                    }
                }
                var adaptive = WeekSwipeGesture()
                _ = adaptive.update(.init(phase: .began, x: 0, y: 0, timestamp: 0, firstSampleInterval: 1 / 120),
                                    width: width, inside: true)
                var elapsed = 0.0
                for hz in [120, 60, 240, 90, 144, 360, 165] {
                    elapsed += 1 / Double(hz)
                    let sample = WeekSwipeGesture.Event(phase: .changed, x: sign * 4_000, y: 0, timestamp: elapsed)
                    guard case .move(let position) = adaptive.update(sample, width: width, inside: false) else {
                        throw CheckFailure("An active drag must survive a change of cadence.")
                    }
                    try expect(abs(position * sign * width - 1_200 * elapsed) < 0.001,
                               "A changing sample interval uses elapsed time even after leaving the board")
                }
                var flick = WeekSwipeGesture()
                func input(_ phase: WeekSwipeGesture.Phase, _ amount: CGFloat, at time: TimeInterval) -> WeekSwipeGesture.Update {
                    flick.update(.init(phase: phase, x: sign * amount, y: 0, timestamp: time),
                                 width: width, inside: true)
                }
                _ = input(.began, 0, at: 1)
                try expect(input(.changed, 4_000, at: 1) == .consume, "A zero-time flick cannot jump visually")
                try expect(input(.ended, 0, at: 1) == .finish(turn), "A brief intentional flick can still turn a week")
                _ = input(.began, 0, at: 2)
                _ = input(.changed, 4_000, at: 2.008)
                _ = input(.changed, -9, at: 2.024)
                try expect(input(.ended, 0, at: 2.025) == .finish(nil), "Reversing a small visible drag cancels the flick")
            }
        }
    }

    private static func checkStrongPullLimit() throws {
        for width: CGFloat in [720, 1_120, 1_600] {
            for turn in WeekTurn.allCases {
                let sign = -CGFloat(turn.rawValue)
                func stretch(after pulls: [CGFloat], interval: TimeInterval) throws -> CGFloat {
                    var gesture = WeekSwipeGesture()
                    var timestamp: TimeInterval = 0
                    func send(_ phase: WeekSwipeGesture.Phase, _ points: CGFloat, elapsed: TimeInterval? = nil) -> WeekSwipeGesture.Update {
                        timestamp += elapsed ?? interval
                        return gesture.update(.init(phase: phase, x: sign * points, y: 0, timestamp: timestamp),
                                              width: width, inside: true)
                    }
                    _ = send(.began, 0)
                    var position: CGFloat = 0
                    let steps = Int(ceil(width / 12))
                    for _ in 0..<steps {
                        guard case .move(let updated) = send(.changed, width / CGFloat(steps), elapsed: 1.0 / 60) else {
                            throw CheckFailure("Expected movement towards the edge.")
                        }
                        position = updated
                    }
                    try expect(abs(position * sign - 1) < 0.000_001, "A sustained drag reaches the adjacent page edge")
                    for pull in pulls {
                        switch send(.changed, pull) {
                        case .move(let updated): position = updated
                        case .consume: break
                        default: throw CheckFailure("Unexpected loss of the active drag.")
                        }
                    }
                    try expect(send(.ended, 0) == .finish(turn), "Release commits only the adjacent week")
                    try expect(send(.momentum, 5_000) == .consume, "Momentum cannot change the release")
                    return (position * sign - 1) * width
                }

                let tolerance: CGFloat = 0.000_001
                try expect(abs(try stretch(after: [32], interval: 0.03) - 24) < tolerance,
                           "A pull below the limit has progressive resistance")
                for pulls: [CGFloat] in [[64], [16, 16, 16, 16], [32, 32, 4_000], [9_400]] {
                    for interval in [0.03, 0.15] {
                        try expect(abs(try stretch(after: pulls, interval: interval) - 32) < tolerance,
                                   "At and beyond 64 points, every release starts exactly 32 points from alignment")
                    }
                }
                let sustained = Array(repeating: CGFloat(400), count: 48)
                try expect(abs(try stretch(after: sustained + [-8], interval: 0.01) - 24) < tolerance,
                           "The first reverse movement after a sustained pull acts on the visible edge")
                try expect(abs(try stretch(after: sustained + [-8, 100], interval: 0.01) - 32) < tolerance,
                           "Changing direction again restores the same maximum stretch")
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

    private static func checkClassIntervals() throws {
        let term = ScheduleTerm(startDate: "2026-09-07", endDate: "2026-09-13")
        let plan = PlanPackage(name: "Overlaps", courses: [
            Course(name: "A", lessons: [Lesson(weeks: [1], startTime: "08:00", endTime: "09:00")]),
            Course(name: "B", lessons: [Lesson(date: "2026-09-07", startTime: "08:30", endTime: "09:15")]),
            Course(name: "C", lessons: [Lesson(weeks: [1], startTime: "09:00", endTime: "09:15")])
        ])
        let engine = ScheduleEngine(timetable: SavedTimetable(plan: plan, term: term), timeZone: .gmt)
        let dayStart = try day("2026-09-07")
        let lessons = engine.lessons(on: dayStart)
        func at(_ minute: Int) -> Date { dayStart.addingTimeInterval(Double(minute * 60)) }
        for (minute, expected, next) in [(479, [], 480), (480, [0], 510), (510, [0, 1], 540),
                                          (540, [1, 2], 555), (555, [], 1440)] {
            let active = lessons.filter { $0.isInClass(at: at(minute)) }.map(\.courseIndex)
            try expect(active == expected, "Emphasize all and only active lessons at minute \(minute)")
            try expect(engine.nextChange(after: at(minute)) == at(next), "Next change at minute \(next)")
        }
        try expect(engine.nextChange(after: at(1440)) == at(2880), "An empty day needs only midnight")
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

        func archive(_ name: String, formula: String = "", historyState: String = "hidden", grid: String? = nil) throws -> Data {
            try """
            <workbook xmlns="\(ns)" xmlns:r="\(rel)"><sheets>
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
            if let grid {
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
        func schedule(_ settings: HolidaySettings = HolidaySettings()) -> ScheduleEngine {
            ScheduleEngine(timetable: timetable, timeZone: .gmt, holidays: settings)
        }
        let ordinary = schedule()
        try expect(ordinary.lessons(on: publicHoliday).map(\.lesson) == [thursday] &&
                   ordinary.lessons(on: additionalRest).map(\.lesson) == [sunday] &&
                   ordinary.dayStatus(on: day("2027-01-01")) == .regular,
                   "Without a selected calendar no date has a built-in suspension")
        let holiday = HolidayDay(name: "国庆节", kind: .statutory)
        let rest = HolidayDay(name: "国庆节", kind: .rest)
        let days = ["2026-10-01": holiday, "2026-10-04": rest,
                    "2026-10-10": HolidayDay(name: "国庆节", kind: .work)]
        let makeup = MakeupDay(date: "2026-10-10", follows: "2026-10-01")
        let noMakeup = schedule(HolidaySettings(mode: .daysOff, makeupDays: [makeup], calendarDays: days))
        try expect(noMakeup.dayStatus(on: publicHoliday) == .holiday(holiday), "Identify the named holiday")
        try expect(noMakeup.lessons(on: publicHoliday, includingCancelled: true).first?.status == .holiday(holiday),
                   "Mark the original occurrence as cancelled in the week view")
        try expect(noMakeup.lessons(on: publicHoliday).isEmpty && noMakeup.lessons(on: additionalRest).isEmpty,
                   "Default mode suspends all announced days off")
        try expect(noMakeup.nextLesson(after: publicHoliday)?.lesson == fixed, "Next class skips both kinds of holiday")
        try expect(noMakeup.lessons(on: workday).map(\.lesson) == [fixed], "A national workday adds no classes by itself")
        let unconfirmed = schedule(HolidaySettings(mode: .withMakeup, calendarDays: days))
        try expect(unconfirmed.dayStatus(on: workday) == .regular && unconfirmed.lessons(on: workday).map(\.lesson) == [fixed],
                   "A calendar workday never chooses a source teaching date")
        let statutory = schedule(HolidaySettings(mode: .statutoryOnly, calendarDays: days))
        try expect(statutory.lessons(on: additionalRest).map(\.lesson) == [sunday] && statutory.lessons(on: publicHoliday).isEmpty,
                   "Statutory-only mode preserves lessons on extra rest days")
        let disabled = schedule(HolidaySettings(enabled: false, mode: .withMakeup, makeupDays: [makeup], calendarDays: days))
        try expect(disabled.lessons(on: publicHoliday).map(\.lesson) == [thursday] &&
                   disabled.lessons(on: workday).map(\.lesson) == [fixed], "Disabling holidays also disables confirmed mappings")
        let confirmed = schedule(HolidaySettings(mode: .withMakeup, makeupDays: [makeup], calendarDays: days))
        let meetings = confirmed.lessons(on: workday)
        let cancelled = try unwrap(noMakeup.lessons(on: publicHoliday, includingCancelled: true).first)
        try expect(!cancelled.isInClass(at: cancelled.start), "Never emphasize a cancelled class")
        let makeupLesson = try unwrap(meetings.first)
        try expect(makeupLesson.isInClass(at: makeupLesson.start), "Emphasize a confirmed make-up class")
        try expect(meetings.map(\.lesson) == [thursday, fixed], "A confirmed make-up date uses the source weekday and week number")
        try expect(meetings.map(\.status) == [.makeup, .regular], "Keep fixed-date classes on the date specified in JSON")
        let projected = try unwrap(confirmed.teachingWeek(starting: confirmed.weekStart(containing: workday))
            .first { $0.date == workday })
        try expect(projected.week == 5 && projected.status == .makeup && projected.lessons == meetings,
                   "The week retains the display week and the source day's make-up courses")
        try expect(confirmed.nextLesson(after: publicHoliday)?.lesson == thursday, "Next class finds the confirmed make-up")
        let manual = HolidaySettings(mode: .withMakeup,
                                     makeupDays: [MakeupDay(date: "2026-10-09", follows: "2026-10-01")])
        try manual.validate()
        try expect(schedule(manual).lessons(on: day("2026-10-09")).map(\.lesson) == [thursday],
                   "An explicitly confirmed date need not be a calendar workday")
        let overlap = schedule(HolidaySettings(mode: .withMakeup,
                                                makeupDays: [MakeupDay(date: "2026-10-04", follows: "2026-10-01")],
                                                calendarDays: days))
        try expect(overlap.dayStatus(on: additionalRest) == .holiday(rest) && overlap.lessons(on: additionalRest).isEmpty,
                   "A day off overrides a conflicting mapping")
        try expect(overlap.lessons(on: additionalRest, includingCancelled: true).map(\.lesson) == [sunday],
                   "The cancelled day still shows its own original classes")
        let outside = schedule(HolidaySettings(mode: .withMakeup,
                                                makeupDays: [MakeupDay(date: "2026-10-10", follows: "2027-02-01")]))
        try expect(outside.dayStatus(on: workday) == .regular, "A make-up cannot draw from another term")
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
        let shortDay = try day("2026-03-08", timeZone: zone)
        try expect(engine.nextChange(after: shortDay) == shortDay.addingTimeInterval(23 * 3600),
                   "Use local midnight across a short day")
        try expect(occurrence.lesson == monday, "Skip a nonexistent local time range and continue looking")
        try expect(engine.calendar.component(.hour, from: occurrence.start) == 8, "Keep wall-clock time across DST")
        try expect(engine.weekNumber(on: occurrence.date) == 2, "Keep week numbering across DST")
    }

    private static func checkLocalDays() throws {
        // Include dates before the reference epoch, 30-minute changes, a midnight
        // transition, a non-integral UTC offset and both possible week starts.
        for (id, start) in [("Asia/Shanghai", "2000-02-21"), ("Asia/Kathmandu", "2026-12-28"),
                            ("America/Los_Angeles", "2026-10-26"), ("Australia/Lord_Howe", "2026-09-28"),
                            ("America/Sao_Paulo", "2018-10-29")] {
            let zone = try unwrap(TimeZone(identifier: id))
            let first = try day(start, timeZone: zone)
            for sunday in [false, true] {
                let cal = ScheduleDate.calendar(in: zone, weekStartsSunday: sunday)
                let end = try unwrap(cal.date(byAdding: .day, value: 20, to: first))
                let term = ScheduleTerm(startDate: start, endDate: ScheduleDate.format(end, calendar: cal),
                                        weekStartsSunday: sunday)
                let lessons = (1...7).map { Lesson(weeks: [1, 2, 3, 4], weekday: $0, startTime: "01:30", endTime: "09:45") }
                let table = PlanPackage(name: "Time", courses: [Course(name: "Class", lessons: lessons)])
                let engine = ScheduleEngine(timetable: SavedTimetable(plan: table, term: term), timeZone: zone,
                                            holidays: HolidaySettings(enabled: false))
                for offset in 0...20 {
                    let date = try unwrap(cal.date(byAdding: .day, value: offset, to: first))
                    let localDay = cal.startOfDay(for: date)
                    let number = (offset + (sunday ? 1 : 0)) / 7 + 1
                    let evening = try unwrap(cal.date(bySettingHour: 23, minute: 59, second: 59, of: date))
                    try expect(engine.weekNumber(on: localDay) == number && engine.weekNumber(on: evening) == number,
                               "A local day has one week number in \(id)")
                    let actual = try unwrap(engine.lessons(on: localDay).first)
                    let startTime = cal.date(bySettingHour: 1, minute: 30, second: 0, of: localDay,
                                             matchingPolicy: .nextTime, repeatedTimePolicy: .first)
                    let endTime = cal.date(bySettingHour: 9, minute: 45, second: 0, of: localDay)
                    try expect(actual.start == startTime && actual.end == endTime, "Match local lesson times in \(id)")
                }
            }
        }
    }

    #if os(macOS)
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

    private static func checkStoredHolidays() throws {
        let old = Data(#"""
        {"timetables":[],"holidaySettings":{"enabled":true,"mode":"withMakeup","makeupDays":[
          {"id":"0B51F072-076F-4400-86B4-757728903808","date":"2026-10-10","follows":"2026-10-01"}
        ]}}
        """#.utf8)
        let legacy = try JSONDecoder().decode(TimetableIndex.self, from: old).holidays
        try expect(legacy.mode == .withMakeup && legacy.calendarDays == nil && legacy.makeupDays.first?.follows == "2026-10-01",
                   "Indexes written before calendar support keep their confirmed mappings")
        try legacy.validate()
        try withTemporaryStorage { storage in
            let first = SavedTimetable(plan: plan(with: Lesson(weeks: [4], weekday: 4, startPeriod: 1, endPeriod: 2)),
                                       term: ScheduleTerm(startDate: "2026-09-07", endDate: "2027-01-10"))
            let second = SavedTimetable(plan: plan(with: Lesson(weeks: [2], weekday: 1, startPeriod: 1, endPeriod: 2)),
                                        term: ScheduleTerm(startDate: "2027-02-01", endDate: "2027-06-06"))
            _ = try storage.save(first, replacing: nil)
            try expect(storage.loadSelection().index.holidays == HolidaySettings(), "An index without holiday settings uses defaults")
            let fall = HolidayDay(name: "国庆节", kind: .statutory)
            let spring = HolidayDay(name: "春节", kind: .rest)
            let settings = HolidaySettings(calendarDays: ["2026-10-01": fall, "2027-02-08": spring])
            _ = try storage.saveHolidays(settings)
            _ = try storage.save(second, replacing: nil)
            for (timetable, key, holiday) in [(second, "2027-02-08", spring), (first, "2026-10-01", fall)] {
                _ = try storage.select(timetable.id)
                let selection = try storage.loadSelection()
                try expect(selection.index.holidays == settings, "Switching terms retains the other term's cached dates")
                let active = try unwrap(selection.timetable)
                let engine = ScheduleEngine(timetable: active, timeZone: .gmt, holidays: selection.index.holidays)
                let date = try day(key)
                try expect(engine.dayStatus(on: date) == .holiday(holiday) && engine.lessons(on: date).isEmpty,
                           "A fresh reader applies the active term's holidays")
                let exported = try PlanCodec.encode(active.plan)
                let restored = SavedTimetable(plan: try PlanCodec.decode(exported), term: active.term)
                try expect(restored.plan == timetable.plan &&
                           ScheduleEngine(timetable: restored, timeZone: .gmt).lessons(on: date).count == 1,
                           "Android JSON v1 retains suspended courses and excludes local calendar settings")
            }
            let disabled = HolidaySettings(enabled: false, mode: .statutoryOnly)
            _ = try storage.saveHolidays(disabled)
            try expect(storage.loadSelection().index.holidays == disabled, "Preserve the mode when removing cached dates")
        }
    }

    private static func checkWidgetSnapshot() throws {
        try withTemporaryStorage { storage in
            let snapshot = storage.directory.appending(path: "active.json")
            let term = ScheduleTerm(startDate: "2026-09-07", endDate: "2026-10-04", weekStartsSunday: true)
            let sample = Course(name: "Lab", color: -321, extra: ["custom": "private-input"], lessons: [
                Lesson(weeks: [1, 3], weekday: 1, startPeriod: 1, endPeriod: 2, location: "A1",
                       teacher: "private-input", note: "private-input"),
                Lesson(weeks: [2, 4], weekday: 4, startTime: "13:15", endTime: "14:30", location: "A2"),
                Lesson(date: "2026-10-02", startTime: "16:00", endTime: "17:15", location: "A3"),
                Lesson(weekday: 0, unscheduled: true)
            ])
            let table = SavedTimetable(plan: PlanPackage(name: "Test", courses: [sample]), term: term)
            let selected = try storage.save(table, replacing: nil)
            try expect(storage.publishSnapshot(to: snapshot), "Publish the first sanitized snapshot")
            let initial = try Data(contentsOf: snapshot)
            try expect(!String(decoding: initial, as: UTF8.self).contains("private-input"), "Remove private fields")
            try expect(WidgetSnapshot.decode(initial).holidays == HolidaySettings(), "Legacy settings remain optional")
            try expect(!storage.publishSnapshot(to: snapshot), "Unchanged snapshots are not written again")
            let holiday = HolidayDay(name: "休假", kind: .rest)
            for mode in HolidayMode.allCases {
                let settings = HolidaySettings(mode: mode,
                    makeupDays: [MakeupDay(date: "2026-09-12", follows: "2026-09-07")],
                    calendarDays: ["2026-09-07": holiday])
                _ = try storage.saveHolidays(settings)
                try expect(storage.publishSnapshot(to: snapshot), "Republish a calendar-only change")
                let saved = try WidgetSnapshot.decode(Data(contentsOf: snapshot))
                try expect(saved.timetable.term == term && saved.timetable.plan.name == table.plan.name,
                           "Keep term and timetable name")
                for zone in [TimeZone.gmt, TimeZone(identifier: "Asia/Shanghai")!] {
                    let app = ScheduleEngine(timetable: table, timeZone: zone, holidays: settings)
                    let widget = ScheduleEngine(timetable: saved.timetable, timeZone: zone, holidays: saved.holidays)
                    let start = try day(term.startDate, timeZone: zone)
                    for offset in 0..<28 {
                        let date = try unwrap(app.calendar.date(byAdding: .day, value: offset, to: start))
                        try expect(app.dayStatus(on: date) == widget.dayStatus(on: date), "Keep holidays and make-ups")
                        let meetings = app.lessons(on: date)
                        let visible = widget.lessons(on: date)
                        try expect(meetings.map(\.start) == visible.map(\.start) && meetings.map(\.end) == visible.map(\.end) &&
                                   meetings.map(\.color) == visible.map(\.color) &&
                                   meetings.map(\.lesson.location) == visible.map(\.lesson.location),
                                   "The app and widget show the same times, colors and rooms")
                    }
                }
            }
            _ = try storage.delete(try unwrap(selected.index.active))
            try expect(storage.publishSnapshot(to: snapshot) && !FileManager.default.fileExists(atPath: snapshot.path),
                       "Deleting the last timetable clears the widget snapshot")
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
