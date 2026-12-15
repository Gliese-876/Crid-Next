import Foundation

struct PlanPackage: Codable, Equatable, Sendable {
    var name: String
    var courses: [Course]

    init(name: String, courses: [Course]) {
        self.name = name
        self.courses = courses
    }

    private enum CodingKeys: String, CodingKey {
        case format, version, name, courses
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.strictContainer(keyedBy: CodingKeys.self)
        guard try values.decodeIfPresent(String.self, forKey: .format) == "crid-next" else {
            throw PlanCodecError.invalidFormat
        }
        guard try values.decodeIfPresent(Int.self, forKey: .version) == 1 else {
            throw PlanCodecError.unsupportedVersion
        }
        name = try values.decode(String.self, forKey: .name)
        courses = try values.decode([Course].self, forKey: .courses)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode("crid-next", forKey: .format)
        try values.encode(1, forKey: .version)
        try values.encode(name, forKey: .name)
        try values.encode(courses, forKey: .courses)
    }
}

struct Course: Codable, Equatable, Sendable {
    var id = UUID().uuidString
    var name: String
    var color: Int32 = 0
    var credits = ""
    var extra: [String: String] = [:]
    var lessons: [Lesson]
    var isExam = false

    private enum CodingKeys: String, CodingKey {
        case id, name, color, credits, extra, lessons, isExam
    }
}

extension Course {
    init(from decoder: Decoder) throws {
        let values = try decoder.strictContainer(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id, default: UUID().uuidString)
        name = try values.decode(String.self, forKey: .name)
        color = try values.decode(Int32.self, forKey: .color, default: 0)
        credits = try values.decode(String.self, forKey: .credits, default: "")
        extra = try values.decode([String: String].self, forKey: .extra, default: [:])
        lessons = try values.decode([Lesson].self, forKey: .lessons)
        isExam = try values.decode(Bool.self, forKey: .isExam, default: false)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(name, forKey: .name)
        try values.encode(color, forKey: .color)
        try values.encode(credits, forKey: .credits)
        try values.encode(extra, forKey: .extra)
        try values.encode(lessons, forKey: .lessons)
        if isExam { try values.encode(true, forKey: .isExam) }
    }
}

struct Lesson: Codable, Hashable, Sendable {
    var weeks: [Int] = []
    var weekday = 1
    var startPeriod: Int?
    var endPeriod: Int?
    var date: String?
    var startTime: String?
    var endTime: String?
    var location = ""
    var teacher = ""
    var note = ""
    var unscheduled = false

    private enum CodingKeys: String, CodingKey {
        case weeks, weekday, startPeriod, endPeriod, date, startTime, endTime
        case location, teacher, note, unscheduled
    }
}

extension Lesson {
    init(from decoder: Decoder) throws {
        let values = try decoder.strictContainer(keyedBy: CodingKeys.self)
        weeks = try values.decode([Int].self, forKey: .weeks, default: [])
        weekday = try values.decode(Int.self, forKey: .weekday, default: 1)
        startPeriod = try values.decodeIfPresent(Int.self, forKey: .startPeriod)
        endPeriod = try values.decodeIfPresent(Int.self, forKey: .endPeriod)
        date = try values.decodeIfPresent(String.self, forKey: .date)
        startTime = try values.decodeIfPresent(String.self, forKey: .startTime)
        endTime = try values.decodeIfPresent(String.self, forKey: .endTime)
        location = try values.decode(String.self, forKey: .location, default: "")
        teacher = try values.decode(String.self, forKey: .teacher, default: "")
        note = try values.decode(String.self, forKey: .note, default: "")
        unscheduled = try values.decode(Bool.self, forKey: .unscheduled, default: false)
    }
}

extension Lesson {
    var examSeat: String {
        guard note.hasPrefix("座位号：") else { return "" }
        return String(note.dropFirst(4).prefix { !$0.isNewline }).trimmingCharacters(in: .whitespaces)
    }

    var examNotes: String {
        guard !examSeat.isEmpty else { return note }
        return note.firstIndex(of: "\n").map { String(note[note.index(after: $0)...]) } ?? ""
    }
}

struct TeachingPeriod: Codable, Equatable, Sendable {
    var number: Int
    var start: String
    var end: String
}

struct ScheduleTerm: Codable, Equatable, Sendable {
    var startDate: String
    var endDate: String
    var periods = Self.defaultPeriods
    var weekStartsSunday = false

    static let defaultPeriods = [
        ("08:00", "08:45"), ("08:55", "09:40"), ("10:00", "10:45"), ("10:55", "11:40"),
        ("13:30", "14:15"), ("14:25", "15:10"), ("15:30", "16:15"), ("16:25", "17:10"),
        ("18:00", "18:45"), ("18:55", "19:40"), ("19:50", "20:35"), ("20:45", "21:30")
    ].enumerated().map { index, time in
        TeachingPeriod(number: index + 1, start: time.0, end: time.1)
    }

    func validate() throws {
        let calendar = ScheduleDate.calendar(in: .gmt)
        guard let first = ScheduleDate.parse(startDate, calendar: calendar),
              let last = ScheduleDate.parse(endDate, calendar: calendar), first <= last else {
            throw PlanCodecError.invalidTermDates
        }
        guard !periods.isEmpty else { throw PlanCodecError.invalidPeriods }
        var previousEnd = 0
        for (index, period) in periods.sorted(by: { $0.number < $1.number }).enumerated() {
            guard period.number == index + 1,
                  let start = ScheduleTime.minutes(period.start),
                  let end = ScheduleTime.minutes(period.end),
                  previousEnd <= start, start < end else {
                throw PlanCodecError.invalidPeriods
            }
            previousEnd = end
        }
    }
}

struct SavedTimetable: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var plan: PlanPackage
    var term: ScheduleTerm
}

private struct JSONField: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }

    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}

private extension Decoder {
    func strictContainer<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
        let fields = try container(keyedBy: JSONField.self).allKeys
        guard fields.allSatisfy({ Key(stringValue: $0.stringValue) != nil }) else {
            throw PlanCodecError.invalidStructure
        }
        return try container(keyedBy: type)
    }
}

private extension KeyedDecodingContainer {
    func decode<T: Decodable>(_ type: T.Type, forKey key: Key, default fallback: @autoclosure () -> T) throws -> T {
        try contains(key) ? decode(type, forKey: key) : fallback()
    }
}
