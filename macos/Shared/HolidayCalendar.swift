import Foundation

enum HolidayCalendar {
    struct Entry: Sendable {
        let title: String
        let start: Date
        let end: Date
        let isAllDay: Bool
    }

    /// All-day events cover local calendar dates, with an exclusive end.
    /// Clip after classification so a one-day query cannot make a break statutory.
    static func days(from entries: [Entry], in range: DateInterval, calendar: Calendar) -> [String: HolidayDay] {
        guard range.start < range.end else { return [:] }
        let calendar = ScheduleDate.calendar(in: calendar.timeZone)
        let first = calendar.startOfDay(for: range.start)
        var days: [String: HolidayDay] = [:]
        for entry in entries where entry.isAllDay && entry.start < entry.end {
            let start = calendar.startOfDay(for: entry.start)
            let end = calendar.startOfDay(for: entry.end)
            var day = max(first, start)
            let limit = min(range.end, end)
            guard day < limit else { continue }
            let singleDay = calendar.dateInterval(of: .day, for: start)?.end == end
            guard let value = classify(entry.title, singleDay: singleDay) else { continue }
            while day < limit {
                let key = ScheduleDate.format(day, calendar: calendar)
                if let other = days[key] {
                    days[key] = preferred(value, other)
                } else {
                    days[key] = value
                }
                guard let next = calendar.dateInterval(of: .day, for: day)?.end, next > day else { break }
                day = next
            }
        }
        return days
    }

    // A workday overrides an overlapping break. Resolve all ties independently
    // of the order in which the calendars returned their events.
    private static func preferred(_ a: HolidayDay, _ b: HolidayDay) -> HolidayDay {
        if a.kind != b.kind {
            if a.kind == .work || b.kind == .work { return a.kind == .work ? a : b }
            return a.kind == .statutory ? a : b
        }
        if a.name == genericName(a.kind) { return b }
        if b.name == genericName(b.kind) { return a }
        return a.name < b.name ? a : b
    }

    private static func genericName(_ kind: HolidayDay.Kind) -> String {
        switch kind {
        case .statutory: "法定假日"
        case .rest: "休假"
        case .work: "补班"
        }
    }

    // Only controlled labels leave this parser. Never store raw event titles
    // or accept a holiday word embedded in an otherwise unrelated appointment.
    private static func classify(_ title: String, singleDay: Bool) -> HolidayDay? {
        guard title.utf8.count <= 256 else { return nil }
        let token = title.lowercased().filter { !$0.isWhitespace && !"()（）[]【】:：-–—‘’'".contains($0) }
        if let name = holiday(token) {
            return HolidayDay(name: name, kind: singleDay ? .statutory : .rest)
        }
        for (kind, labels) in markers {
            for label in labels {
                if token == label { return HolidayDay(name: genericName(kind), kind: kind) }
                if token.hasSuffix(label), let name = holiday(String(token.dropLast(label.count))) {
                    return HolidayDay(name: name, kind: kind)
                }
                if token.hasPrefix(label) {
                    var subject = token.dropFirst(label.count)
                    if subject.hasPrefix("for") { subject = subject.dropFirst(3) }
                    if let name = holiday(String(subject)) { return HolidayDay(name: name, kind: kind) }
                }
            }
        }
        return nil
    }

    private static let markers: [(HolidayDay.Kind, [String])] = [
        (.work, ["班", "补班", "補班", "上班", "调班", "調班", "调休上班", "調休上班", "工作日",
                 "workday", "workingday", "makeupworkday", "makeupworkingday", "adjustedworkday", "adjustedworkingday"]),
        (.statutory, ["法定", "法定假日", "法定节假日", "法定節假日", "法定假期", "statutory", "statutoryholiday"]),
        (.rest, ["休", "休假", "休息", "休息日", "放假", "假期", "调休", "調休", "补休", "補休", "放假调休",
                 "dayoff", "holiday", "publicholiday", "observed"])
    ]

    private static func holiday(_ token: String) -> String? {
        switch token {
        case "元旦", "元旦节", "元旦節", "newyearsday": "元旦"
        case "春节", "春節", "农历新年", "農曆新年", "springfestival", "chinesenewyear", "lunarnewyear": "春节"
        case "除夕", "chinesenewyearseve", "lunarnewyearseve": "除夕"
        case "清明", "清明节", "清明節", "qingmingfestival", "tombsweepingday": "清明节"
        case "劳动节", "勞動節", "五一劳动节", "laborday", "labourday", "mayday": "劳动节"
        case "端午", "端午节", "端午節", "dragonboatfestival": "端午节"
        case "中秋", "中秋节", "中秋節", "midautumnfestival": "中秋节"
        case "国庆", "國慶", "国庆节", "國慶節", "nationalday", "chinanationalday", "chinesenationalday": "国庆节"
        default: nil
        }
    }
}
