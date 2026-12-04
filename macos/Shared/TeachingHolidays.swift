import Foundation

enum HolidayMode: String, Codable, CaseIterable, Sendable {
    case withMakeup, daysOff, statutoryOnly
}

struct HolidaySettings: Codable, Equatable, Sendable {
    var enabled = true
    var mode: HolidayMode = .daysOff
    var makeupDays: [MakeupDay] = []

    func validate() throws {
        var seen: Set<String> = []
        for entry in makeupDays {
            guard TeachingHolidays.workdays.contains(entry.date), ScheduleDate.isValid(entry.follows),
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

enum ChineseHoliday: Equatable, Sendable {
    case newYear, springFestival, qingming, laborDay, dragonBoat, midAutumn, nationalDay

    var name: String {
        switch self {
        case .newYear: String(localized: "New Year's Day")
        case .springFestival: String(localized: "Spring Festival")
        case .qingming: String(localized: "Qingming Festival")
        case .laborDay: String(localized: "Labor Day")
        case .dragonBoat: String(localized: "Dragon Boat Festival")
        case .midAutumn: String(localized: "Mid-Autumn Festival")
        case .nationalDay: String(localized: "National Day")
        }
    }
}

enum TeachingHolidays {
    static func rest(on date: String, mode: HolidayMode?) -> ChineseHoliday? {
        guard let mode, let day = days[date],
              day.statutory || mode != .statutoryOnly else { return nil }
        return day.holiday
    }

    static let workdays: Set<String> = [
        "2026-01-04", "2026-02-14", "2026-02-28", "2026-05-09", "2026-09-20", "2026-10-10",
        "2027-01-31", "2027-02-14", "2027-05-08", "2027-09-26", "2027-10-09"
    ]

    private struct Day {
        let holiday: ChineseHoliday
        let statutory: Bool
    }

    // State Council notices 国办发明电〔2025〕7号 and 〔2026〕10号.
    // Statutory days follow State Council Order No. 795.
    private static let days: [String: Day] = {
        var days: [String: Day] = [:]
        let calendar = ScheduleDate.calendar(in: .gmt)
        func add(_ holiday: ChineseHoliday, from start: String, through end: String, statutory: Set<String>) {
            guard var date = ScheduleDate.parse(start, calendar: calendar),
                  let last = ScheduleDate.parse(end, calendar: calendar) else { return }
            while date <= last {
                let key = ScheduleDate.format(date, calendar: calendar)
                days[key] = Day(holiday: holiday, statutory: statutory.contains(key))
                guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: date) else { break }
                date = tomorrow
            }
        }
        add(.newYear, from: "2026-01-01", through: "2026-01-03", statutory: ["2026-01-01"])
        add(.springFestival, from: "2026-02-15", through: "2026-02-23",
            statutory: ["2026-02-16", "2026-02-17", "2026-02-18", "2026-02-19"])
        add(.qingming, from: "2026-04-04", through: "2026-04-06", statutory: ["2026-04-05"])
        add(.laborDay, from: "2026-05-01", through: "2026-05-05", statutory: ["2026-05-01", "2026-05-02"])
        add(.dragonBoat, from: "2026-06-19", through: "2026-06-21", statutory: ["2026-06-19"])
        add(.midAutumn, from: "2026-09-25", through: "2026-09-27", statutory: ["2026-09-25"])
        add(.nationalDay, from: "2026-10-01", through: "2026-10-07",
            statutory: ["2026-10-01", "2026-10-02", "2026-10-03"])
        add(.newYear, from: "2027-01-01", through: "2027-01-03", statutory: ["2027-01-01"])
        add(.springFestival, from: "2027-02-05", through: "2027-02-13",
            statutory: ["2027-02-05", "2027-02-06", "2027-02-07", "2027-02-08"])
        add(.qingming, from: "2027-04-03", through: "2027-04-05", statutory: ["2027-04-05"])
        add(.laborDay, from: "2027-05-01", through: "2027-05-05", statutory: ["2027-05-01", "2027-05-02"])
        add(.dragonBoat, from: "2027-06-09", through: "2027-06-09", statutory: ["2027-06-09"])
        add(.midAutumn, from: "2027-09-15", through: "2027-09-15", statutory: ["2027-09-15"])
        add(.nationalDay, from: "2027-10-01", through: "2027-10-07",
            statutory: ["2027-10-01", "2027-10-02", "2027-10-03"])
        return days
    }()
}
