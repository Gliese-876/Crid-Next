import Foundation

/// All-day events are reduced to date rules on this device. Conflicting rules for one date cancel each other.
struct HolidayInference {
    let year: Int
    private let statutory: [ChineseHoliday: Set<String>]
    private var candidates: [String: Set<HolidayEntry>] = [:]

    init(year: Int) {
        self.year = year
        statutory = TeachingHolidays.statutory(year: year)
    }

    private static let aliases: [(String, ChineseHoliday)] =
        ChineseHoliday.allCases.filter { $0 != .adjustment }.map { ($0.rawValue, $0) } +
        [("除夕", .springFestival), ("清明", .qingming), ("五一", .laborDay), ("国庆", .nationalDay),
         ("中秋", .midAutumn), ("端午", .dragonBoat)]
    private static let calendars: Set<String> = ["中国节假日", "中国大陆节假日", "中国法定节假日", "中国节日",
                                                 "节假日安排", "holidaysinchina", "chinaholidays", "chinesepublicholidays"]
    private static let work: Set<String> = ["班", "上班", "补班", "调班", "调休上班", "调休补班", "工作日"]
    private static let rest: Set<String> = ["休", "休息", "放假", "假期", "休假", "放假调休", "调休放假", "调休", "休息日"]
    private static let mapping = "^(?:" + aliases.map(\.0).joined(separator: "|") +
        #")?(?:学校|教学)?(?:补课|调休补课|补班|调课|调休)?(?:按|执行|补上|补|上|改上)"# +
        #"(?:(\d{4})[年./-])?(\d{1,2})[月./-](\d{1,2})日?(周[一二三四五六日])?(?:的)?(?:课|课表|课程|课表上课|课程上课|教学安排)$"#

    /// Keys are local civil dates. Interpret them in a fixed zone to avoid 23/25-hour days during expansion.
    mutating func add(title: String, start: String, endExclusive: String, calendarName: String = "") {
        guard !title.isEmpty, title.utf8.count <= 384 else { return }
        let value = HolidayText.canonical(title).filter { !"【】[]():·,".contains($0) }
            .replacingOccurrences(of: "星期", with: "周").replacingOccurrences(of: "周天", with: "周日")
        let mapped = value.contains("课") || value.contains("教学") ? HolidayText.match(Self.mapping, in: value) : nil
        let alias = Self.aliases.first { value.hasPrefix($0.0) || value.hasSuffix($0.0) }
        let marker = alias.map { String(value.hasPrefix($0.0) ? value.dropFirst($0.0.count) : value.dropLast($0.0.count)) } ?? value
        let work = Self.work.contains(marker)
        let rest = Self.rest.contains(marker)
        guard mapped != nil || ((work || rest || (marker.isEmpty && alias != nil)) &&
            (alias != nil || Self.calendars.contains(HolidayText.canonical(calendarName).lowercased()))),
              let first = TeachingHolidays.date(start), let last = TeachingHolidays.date(endExclusive),
              first < last, last.timeIntervalSince(first) <= 16 * 86_400 else { return }
        if let mapped {
            guard start.hasPrefix("\(year)-"), last.timeIntervalSince(first) == 86_400,
                  let month = Int(mapped[2]), let d = Int(mapped[3]),
                  let source = HolidayText.date(Int(mapped[1]) ?? year, month, d, mapped[4]),
                  first != source, abs(source.timeIntervalSince(first)) <= 31 * 86_400 else { return }
            candidates[start, default: []].insert(HolidayEntry(date: start, holiday: .adjustment,
                kind: .workday, follows: TeachingHolidays.format(source)))
            return
        }
        if work && last.timeIntervalSince(first) != 86_400 { return }
        var date = first
        while date < last {
            defer { date.addTimeInterval(86_400) }
            let key = TeachingHolidays.format(date)
            guard key.hasPrefix("\(year)-") else { continue }
            let legal = ChineseHoliday.allCases.first { statutory[$0]?.contains(key) == true }
            let holiday = alias?.1 ?? legal ?? .adjustment
            if let anchors = statutory[holiday], !anchors.contains(where: { day in
                guard let anchor = TeachingHolidays.date(day) else { return false }
                return abs(anchor.timeIntervalSince(date)) <= 31 * 86_400
            }) { continue }
            guard !(work && legal != nil), work || rest || legal != nil else { continue }
            candidates[key, default: []].insert(HolidayEntry(date: key, holiday: legal ?? holiday,
                kind: legal != nil ? .statutory : work ? .workday : .extraRest))
        }
    }

    var days: [HolidayEntry] {
        candidates.values.compactMap { entries -> HolidayEntry? in
            let names = Set(entries.map(\.holiday)).subtracting([.adjustment])
            let sources = Set(entries.compactMap(\.follows))
            guard let first = entries.first, names.count <= 1, sources.count <= 1,
                  entries.allSatisfy({ $0.kind == first.kind }) else { return nil }
            return HolidayEntry(date: first.date, holiday: names.first ?? .adjustment,
                                kind: first.kind, follows: sources.first)
        }.sorted { $0.date < $1.date }
    }
}
