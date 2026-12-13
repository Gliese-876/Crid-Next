import Foundation

enum HolidayMode: String, Codable, CaseIterable, Sendable {
    case withMakeup, daysOff, statutoryOnly
}

struct HolidaySettings: Codable, Equatable, Sendable {
    var enabled = true
    var mode: HolidayMode = .daysOff
    var makeupDays: [MakeupDay] = []
    // Nil keeps older indexes readable with their original defaults.
    var automaticUpdates: Bool?
    var calendarFallback: Bool?
    var archive: HolidayArchive?

    var automatic: Bool {
        get { automaticUpdates ?? true }
        set { automaticUpdates = newValue }
    }

    var useCalendar: Bool {
        get { calendarFallback ?? false }
        set { calendarFallback = newValue }
    }

    var schedule: TeachingHolidays {
        archive?.schedule(useCalendar: useCalendar) ?? .bundled
    }

    func validate(preserving previous: [MakeupDay] = []) throws {
        let workdays = schedule.workdays
        var seen: Set<String> = []
        for entry in makeupDays {
            guard workdays.contains(entry.date) || previous.contains(entry), ScheduleDate.isValid(entry.follows),
                  entry.date != entry.follows, seen.insert(entry.date).inserted else {
                throw HolidaySettingsError.invalidMapping
            }
        }
    }
}

enum HolidaySettingsError: LocalizedError {
    case invalidMapping

    var errorDescription: String? {
        String(localized: "Choose a different teaching date for each confirmed make-up day.")
    }
}

struct MakeupDay: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var date: String
    var follows: String
}

enum TeachingDayStatus: Equatable, Sendable {
    case regular
    case holiday(ChineseHoliday)
    case makeup

    var holiday: ChineseHoliday? {
        if case .holiday(let holiday) = self { holiday } else { nil }
    }
}

enum ChineseHoliday: String, CaseIterable, Codable, Sendable {
    case newYear = "元旦", springFestival = "春节", qingming = "清明节", laborDay = "劳动节"
    case dragonBoat = "端午节", midAutumn = "中秋节", nationalDay = "国庆节", adjustment = "调休"

    var name: String {
        switch self {
        case .newYear: String(localized: "New Year's Day")
        case .springFestival: String(localized: "Spring Festival")
        case .qingming: String(localized: "Qingming Festival")
        case .laborDay: String(localized: "Labor Day")
        case .dragonBoat: String(localized: "Dragon Boat Festival")
        case .midAutumn: String(localized: "Mid-Autumn Festival")
        case .nationalDay: String(localized: "National Day")
        case .adjustment: String(localized: "Day Off")
        }
    }
}

struct HolidayEntry: Hashable, Codable, Sendable {
    enum Kind: String, Codable, Sendable { case statutory, extraRest, workday }
    let date: String
    let holiday: ChineseHoliday
    let kind: Kind
    var follows: String?
}

struct TeachingHolidays: Sendable {
    var days: [String: HolidayEntry]
    var inferred: [HolidayEntry] = []

    var workdays: Set<String> { Set(days.values.lazy.filter { $0.kind == .workday }.map(\.date)) }

    func rest(on date: String, mode: HolidayMode?) -> ChineseHoliday? {
        guard let mode, let entry = days[date], entry.kind != .workday,
              entry.kind == .statutory || mode != .statutoryOnly else { return nil }
        return entry.holiday
    }

    static let bundled = TeachingHolidays(days: Dictionary(uniqueKeysWithValues:
        notices.values.flatMap { $0 }.map { ($0.date, $0) }))

    // State Council notices 国办发明电〔2025〕7号 and 〔2026〕10号.
    static let notices: [Int: [HolidayEntry]] = {
        var years: [Int: [HolidayEntry]] = [:]
        for year in [2026, 2027] {
            let legal = statutory(year: year)
            func add(_ holiday: ChineseHoliday, _ start: String, _ count: Int, _ work: String...) {
                guard let first = date("\(year)-\(start)") else { return }
                for offset in 0..<count {
                    let key = format(first.addingTimeInterval(Double(offset * 86_400)))
                    let kind: HolidayEntry.Kind = legal[holiday]?.contains(key) == true ? .statutory : .extraRest
                    years[year, default: []].append(HolidayEntry(date: key, holiday: holiday, kind: kind))
                }
                for day in work {
                    years[year, default: []].append(HolidayEntry(date: "\(year)-\(day)", holiday: holiday, kind: .workday))
                }
            }
            if year == 2026 {
                add(.newYear, "01-01", 3, "01-04")
                add(.springFestival, "02-15", 9, "02-14", "02-28")
                add(.qingming, "04-04", 3)
                add(.laborDay, "05-01", 5, "05-09")
                add(.dragonBoat, "06-19", 3)
                add(.midAutumn, "09-25", 3)
                add(.nationalDay, "10-01", 7, "09-20", "10-10")
            } else {
                add(.newYear, "01-01", 3)
                add(.springFestival, "02-05", 9, "01-31", "02-14")
                add(.qingming, "04-03", 3)
                add(.laborDay, "05-01", 5, "05-08")
                add(.dragonBoat, "06-09", 1)
                add(.midAutumn, "09-15", 1)
                add(.nationalDay, "10-01", 7, "09-26", "10-09")
            }
            years[year]?.sort { $0.date < $1.date }
        }
        return years
    }()

    static let utc = ScheduleDate.calendar(in: .gmt)
    static func date(_ key: String) -> Date? { ScheduleDate.parse(key, calendar: utc) }
    static func format(_ day: Date) -> String { ScheduleDate.format(day, calendar: utc) }

    // Lunar New Year's Eve, Qingming, Dragon Boat and Mid-Autumn. Only the official notice determines days off.
    // https://www.hko.gov.hk/tc/gts/time/conversion1_text.htm and State Council Order No. 795.
    private static let festivals = [
        2025: "01-28 04-04 05-31 10-06", 2026: "02-16 04-05 06-19 09-25",
        2027: "02-05 04-05 06-09 09-15", 2028: "01-25 04-04 05-28 10-03",
        2029: "02-12 04-04 06-16 09-22", 2030: "02-02 04-05 06-05 09-12",
        2031: "01-22 04-05 06-24 10-01", 2032: "02-10 04-04 06-12 09-19",
        2033: "01-30 04-04 06-01 09-08", 2034: "02-18 04-05 06-20 09-27",
        2035: "02-07 04-05 06-10 09-16", 2036: "01-27 04-04 05-30 10-04"
    ]

    static func statutory(year: Int) -> [ChineseHoliday: Set<String>] {
        guard let fields = festivals[year]?.split(separator: " ").map({ "\(year)-\($0)" }),
              let eve = date(fields[0]) else { return [:] }
        return [
            .newYear: ["\(year)-01-01"],
            .springFestival: Set((0..<4).map { format(eve.addingTimeInterval(Double($0 * 86_400))) }),
            .qingming: [fields[1]], .laborDay: ["\(year)-05-01", "\(year)-05-02"],
            .dragonBoat: [fields[2]], .midAutumn: [fields[3]],
            .nationalDay: ["\(year)-10-01", "\(year)-10-02", "\(year)-10-03"]
        ]
    }
}

/// The widget receives the same normalized dates as the main app, without access to calendar events.
struct HolidayArchive: Codable, Equatable, Sendable {
    var official: [Int: [HolidayEntry]] = [:]
    var inferred: [HolidayEntry] = []

    mutating func apply(year: Int, notice: [HolidayEntry]?, fallback: [HolidayEntry]?) {
        if let notice, !notice.isEmpty {
            official[year] = notice == TeachingHolidays.notices[year] ? nil : notice
            inferred.removeAll { $0.date.hasPrefix("\(year)-") }
        } else if let fallback {
            inferred.removeAll { $0.date.hasPrefix("\(year)-") }
            inferred.append(contentsOf: fallback.filter { $0.date.hasPrefix("\(year)-") })
            inferred.sort { $0.date < $1.date }
        }
    }

    func schedule(useCalendar: Bool) -> TeachingHolidays {
        if official.isEmpty && (!useCalendar || inferred.isEmpty) { return .bundled }
        let years = TeachingHolidays.notices.merging(official) { _, latest in latest }
        var days = Dictionary(years.values.flatMap { $0 }.map { ($0.date, $0) }, uniquingKeysWith: { first, _ in first })
        var used: [HolidayEntry] = []
        if useCalendar {
            for entry in inferred {
                if let previous = days[entry.date] {
                    guard previous.kind == .workday, let follows = entry.follows else { continue }
                    days[entry.date]?.follows = follows
                } else {
                    guard let year = Int(entry.date.prefix(4)), years[year] == nil || entry.follows != nil else { continue }
                    days[entry.date] = entry
                }
                if let day = days[entry.date] { used.append(day) }
            }
        }
        return TeachingHolidays(days: days, inferred: used)
    }
}
