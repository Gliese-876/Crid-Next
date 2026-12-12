import Foundation

/// Read only the active, sanitized projection published by the app. The widget
/// never follows a filename from the library index or opens an imported plan.
enum WidgetSnapshot {
    static func url() throws -> URL? {
        if let group = Bundle.main.object(forInfoDictionaryKey: "CridNextAppGroup") as? String,
           !group.isEmpty {
            guard let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
                throw CocoaError(.fileReadNoPermission)
            }
            return folder.appending(path: "Crid Next/active.json")
        }
        guard let path = Bundle.main.object(forInfoDictionaryKey: "CridNextLocalWidgetSnapshot") as? String,
              path.hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: path, isDirectory: false)
    }

    #if CRID_WIDGET || SWIFT_PACKAGE
    typealias Selection = (timetable: SavedTimetable, holidays: HolidaySettings)
    private typealias Object = [String: Any]

    static func loadActive() throws -> Selection? {
        guard let file = try url() else { return nil }
        do { return try decode(Data(contentsOf: file, options: .mappedIfSafe)) }
        catch CocoaError.fileReadNoSuchFile { return nil }
    }

    /// The snapshot is produced locally by JSONEncoder. Keep the standalone
    /// v1 snapshot readable, without shipping its export or editing code.
    static func decode(_ data: Data) throws -> Selection {
        let corrupt = CocoaError(.fileReadCorruptFile)
        guard let root = try JSONSerialization.jsonObject(with: data) as? Object,
              let table = root["timetable"] as? Object, let plan = table["plan"] as? Object,
              plan["format"] as? String == "crid-next", plan["version"] as? Int == 1,
              let name = plan["name"] as? String, let courses = plan["courses"] as? [Object],
              let term = table["term"] as? Object, let start = term["startDate"] as? String,
              let end = term["endDate"] as? String, let slots = term["periods"] as? [Object],
              let sunday = term["weekStartsSunday"] as? Bool else { throw corrupt }
        let periods = try slots.map { slot in
            guard let number = slot["number"] as? Int, let from = slot["start"] as? String,
                  let to = slot["end"] as? String else { throw corrupt }
            return TeachingPeriod(number: number, start: from, end: to)
        }
        let schedule = ScheduleTerm(startDate: start, endDate: end, periods: periods, weekStartsSunday: sunday)
        let visible = try courses.map { item in
            guard let title = item["name"] as? String, let color = item["color"] as? Int32,
                  let meetings = item["lessons"] as? [Object] else { throw corrupt }
            let lessons = try meetings.map { meeting in
                guard let weeks = meeting["weeks"] as? [Int], let weekday = meeting["weekday"] as? Int,
                      let room = meeting["location"] as? String else { throw corrupt }
                return Lesson(weeks: weeks, weekday: weekday,
                              startPeriod: meeting["startPeriod"] as? Int, endPeriod: meeting["endPeriod"] as? Int,
                              date: meeting["date"] as? String, startTime: meeting["startTime"] as? String,
                              endTime: meeting["endTime"] as? String, location: room)
            }
            return Course(id: item["id"] as? String ?? "", name: title, color: color, lessons: lessons)
        }
        let active = SavedTimetable(plan: PlanPackage(name: name, courses: visible), term: schedule)
        guard let settings = root["holidaySettings"] as? Object else { return (active, HolidaySettings()) }
        guard let enabled = settings["enabled"] as? Bool, let mode = settings["mode"] as? String,
              let rule = HolidayMode(rawValue: mode), let mappings = settings["makeupDays"] as? [[String: String]]
        else { throw corrupt }
        let makeup = try mappings.map { mapping in
            guard let date = mapping["date"], let follows = mapping["follows"] else { throw corrupt }
            return MakeupDay(date: date, follows: follows)
        }
        let days = try (settings["calendarDays"] as? [String: [String: String]])?.mapValues { entry in
            guard let name = entry["name"], let value = entry["kind"], let kind = HolidayDay.Kind(rawValue: value)
            else { throw corrupt }
            return HolidayDay(name: name, kind: kind)
        }
        return (active, HolidaySettings(enabled: enabled, mode: rule, makeupDays: makeup, calendarDays: days))
    }
    #endif
}
