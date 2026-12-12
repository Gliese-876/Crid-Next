import Foundation

private struct HolidayCalendarCheckError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

func checkHolidayCalendar() throws {
    typealias Entry = HolidayCalendar.Entry
    func check(_ condition: Bool, _ message: String) throws {
        if !condition { throw HolidayCalendarCheckError(message: message) }
    }
    guard let shanghai = TimeZone(identifier: "Asia/Shanghai"),
          let eastern = TimeZone(identifier: "America/New_York") else {
        throw HolidayCalendarCheckError(message: "Missing test time zones")
    }
    let calendar = ScheduleDate.calendar(in: shanghai)
    let start = calendar.date(from: DateComponents(year: 2035, month: 7, day: 12))!
    func date(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: start)!
    }
    let range = DateInterval(start: start, end: date(6))
    func event(_ title: String, _ offset: Int = 0, length: Int = 1, allDay: Bool = true) -> Entry {
        Entry(title: title, start: date(offset), end: date(offset + length), isAllDay: allDay)
    }
    func project(_ entries: [Entry]) -> [String: HolidayDay] {
        HolidayCalendar.days(from: entries, in: range, calendar: calendar)
    }
    let expected: [(String, String, HolidayDay.Kind)] = [
        ("国庆节（休）", "国庆节", .rest), ("国庆节（班）", "国庆节", .work),
        ("国庆节（调休上班）", "国庆节", .work), ("劳动节（放假）", "劳动节", .rest),
        ("中秋节 休", "中秋节", .rest), ("春节", "春节", .statutory), ("元旦", "元旦", .statutory),
        ("【补班】清明", "清明节", .work), ("端午節（法定節假日）", "端午节", .statutory),
        ("New Year’s Day", "元旦", .statutory), ("LABOUR DAY (observed)", "劳动节", .rest),
        ("Mid-Autumn Festival (day off)", "中秋节", .rest), ("Day off for Dragon Boat Festival", "端午节", .rest),
        ("National Day - make-up workday", "国庆节", .work), ("Adjusted working day for Spring Festival", "春节", .work),
        ("Spring Festival (Statutory Holiday)", "春节", .statutory),
        ("调休", "休假", .rest), ("补班", "补班", .work), ("法定假日", "法定假日", .statutory)
    ]
    for (title, name, kind) in expected {
        try check(project([event(title)]) == ["2035-07-12": HolidayDay(name: name, kind: kind)],
                  "Unexpected holiday classification for \(title)")
    }
    let ignored = ["", "教师节", "七夕", "重阳节", "母亲节", "儿童节", "元旦前夜", "秋分", "开学",
                   "班会", "国庆节聚餐", "春节（休）家宴", "李同学（休）", "中秋节不放假", "复习班",
                   "National Day dinner", "Labor Day Sale", "Birthday", "Christmas", "Meeting (day off)"]
    try check(project(ignored.map { event($0) }).isEmpty, "Unrelated titles must not affect teaching")
    let course = Entry(title: "国庆节（休）", start: start.addingTimeInterval(8 * 3600),
                       end: start.addingTimeInterval(9 * 3600), isAllDay: false)
    try check(project([course, event("元旦", allDay: false), event("春节", length: 0), event("放假", length: -1),
                       event("补班", -1), event("清明节", 6)]).isEmpty, "Ignore timed, invalid or disjoint events")

    let events = [event("春节", -1, length: 4), event("春节", 1), event("法定假日", 1),
                  event("调休", 0), event("班", 2), event("春节", 2), event("春节（班）", 2),
                  event("国庆节（休）", 5, length: 3)]
    let result = project(events)
    try check(result == project(events.reversed()), "Holiday results must be independent of event order")
    try check(result == [
        "2035-07-12": HolidayDay(name: "春节", kind: .rest),
        "2035-07-13": HolidayDay(name: "春节", kind: .statutory),
        "2035-07-14": HolidayDay(name: "春节", kind: .work),
        "2035-07-17": HolidayDay(name: "国庆节", kind: .rest)
    ], "Respect local boundaries, explicit overrides and exclusive ends")

    let clipped = DateInterval(start: date(1), end: date(2))
    try check(HolidayCalendar.days(from: [event("春节", length: 4)], in: clipped, calendar: calendar)
              == ["2035-07-13": HolidayDay(name: "春节", kind: .rest)], "Never infer statutory days from a long break")
    let shifted = Entry(title: "元旦", start: date(0).addingTimeInterval(8 * 3600),
                        end: date(1).addingTimeInterval(8 * 3600), isAllDay: true)
    try check(project([shifted]).keys.sorted() == ["2035-07-12"], "A UTC midnight interval must not create a second day")

    let us = ScheduleDate.calendar(in: eastern)
    for month in [3, 11] {
        let first = us.date(from: DateComponents(year: 2035, month: month, day: 1))!
        let last = us.date(byAdding: .day, value: 16, to: first)!
        let entry = Entry(title: "休", start: first, end: last, isAllDay: true)
        let days = HolidayCalendar.days(from: [entry], in: DateInterval(start: first, end: last), calendar: us)
        try check(days.count == 16 && days[ScheduleDate.format(last, calendar: us)] == nil,
                  "Daylight saving must not lose or add a teaching day")
    }
}
