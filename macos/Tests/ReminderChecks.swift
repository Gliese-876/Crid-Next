import Foundation

private struct ReminderCheckError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

func checkReminders() throws {
    func check(_ condition: Bool, _ message: String) throws {
        if !condition { throw ReminderCheckError(message: message) }
    }

    let calendar = ScheduleDate.calendar(in: TimeZone(identifier: "Asia/Shanghai")!)
    func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour, minute: minute))!
    }
    let term = ScheduleTerm(startDate: "2026-09-07", endDate: "2026-09-27")
    let plan = PlanPackage(name: "Calendar test", courses: [
        Course(name: "Earlier", lessons: [
            Lesson(weeks: [1], weekday: 1, startPeriod: 1, endPeriod: 2),
            Lesson(weeks: [1], weekday: 2, startTime: "08:30", endTime: "09:30"),
            Lesson(weeks: [1], weekday: 2, startTime: "09:00", endTime: "10:00")
        ]),
        Course(name: "Lab", lessons: [
            Lesson(weeks: [1], weekday: 2, startTime: "09:01", endTime: "09:45", location: "A1"),
            Lesson(unscheduled: true)
        ]),
        Course(name: "Seminar", lessons: [
            Lesson(weeks: [1], weekday: 2, startTime: "09:15", endTime: "11:00", location: "A2")
        ]),
        Course(name: "Lecture", lessons: [
            Lesson(weeks: [1], weekday: 3, startPeriod: 1, endPeriod: 2, location: "B1")
        ]),
        Course(name: "Exam", lessons: [
            Lesson(date: "2026-09-27", startTime: "15:20", endTime: "17:00", location: "C1 座位 7")
        ])
    ])
    let settings = HolidaySettings(mode: .withMakeup,
                                   makeupDays: [MakeupDay(date: "2026-09-12", follows: "2026-09-09")],
                                   calendarDays: ["2026-09-09": HolidayDay(name: "休假", kind: .rest)])
    let engine = ScheduleEngine(timetable: SavedTimetable(plan: plan, term: term),
                                timeZone: calendar.timeZone, holidays: settings)
    let now = at(8, 9)
    let events = try engine.courseReminders(after: now)
    try check(events == [
        CourseReminder(title: "Lab", location: "A1", start: at(8, 9, 1), end: at(8, 9, 45)),
        CourseReminder(title: "Seminar", location: "A2", start: at(8, 9, 15), end: at(8, 11)),
        CourseReminder(title: "Lecture", location: "B1", start: at(12, 8), end: at(12, 9, 40)),
        CourseReminder(title: "Exam", location: "C1 座位 7", start: at(27, 15, 20), end: at(27, 17))
    ], "Keep future overlaps, confirmed make-ups and final-day exams, skipping cancelled and already started classes")
    try check(try engine.courseReminders(after: at(27, 15, 20)).isEmpty,
              "The start boundary is exclusive even for a fixed-date exam")
    try check(try engine.courseReminders(after: at(28, 0)).isEmpty, "An expired term adds nothing")

    func batch() -> ReminderBatch {
        ReminderBatch(calendarID: "test-calendar", from: now, until: at(28, 0), minutes: 15, count: events.count)
    }
    var receipt = batch()
    let other = batch()
    let markers = events.indices.map { receipt.marker(at: $0) }
    try check(Set(markers).count == events.count && markers.allSatisfy { receipt.owns($0) && !other.owns($0) },
              "Repeated exports of the same courses have disjoint markers")
    try check(!receipt.owns(nil) && !receipt.owns(receipt.marker(at: -1)) && !receipt.owns(receipt.marker(at: events.count)),
              "Missing and out-of-range indexes never identify an event")
    let invalid = ReminderBatch(calendarID: "test-calendar", from: now, until: at(28, 0), minutes: 15, count: -1)
    try check(!invalid.owns(invalid.marker(at: 0)), "A damaged receipt cannot identify any events")
    let first = markers[0].absoluteString
    for changed in [first + "0", first + "/0", first + "?copy", first + "#other", String(first.dropLast()) + "%30",
                    first.replacingOccurrences(of: "crid-next-mac:", with: "https:"),
                    first.replacingOccurrences(of: "/reminders/", with: "/other/")] {
        guard let url = URL(string: changed) else { throw ReminderCheckError(message: "Invalid test URL") }
        try check(!receipt.owns(url), "A noncanonical URL cannot authorize removing a Calendar event")
    }
    for ids in [[], ["event-A", "", "event-C", "event-D"]] {
        receipt.eventIDs = ids
        let encoded = try JSONEncoder().encode(receipt)
        let restored = try JSONDecoder().decode(ReminderBatch.self, from: encoded)
        try check(restored == receipt && markers.allSatisfy { restored.owns($0) } && !restored.owns(other.marker(at: 0)),
                  "Pending and saved receipts retain ownership even when Calendar omits an identifier")
    }
}
