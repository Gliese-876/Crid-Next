import Foundation

enum HolidayMode: String, Codable, CaseIterable, Sendable {
    case withMakeup, daysOff, statutoryOnly
}

struct HolidaySettings: Codable, Equatable, Sendable {
    var enabled = true
    var mode: HolidayMode = .daysOff
    var makeupDays: [MakeupDay] = []
    // Older indexes omit this field. Only normalized local days reach WidgetKit.
    var calendarDays: [String: HolidayDay]?

    func validate() throws {
        var seen: Set<String> = []
        for entry in makeupDays {
            guard ScheduleDate.isValid(entry.date), ScheduleDate.isValid(entry.follows),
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
    case holiday(HolidayDay)
    case makeup

    var holiday: HolidayDay? {
        if case .holiday(let holiday) = self { holiday } else { nil }
    }
}

struct HolidayDay: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case statutory, rest, work }
    let name: String
    let kind: Kind
}
