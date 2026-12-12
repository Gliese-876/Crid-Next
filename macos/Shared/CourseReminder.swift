import Foundation

struct CourseReminder: Equatable, Sendable {
    let title: String
    let location: String
    let start: Date
    let end: Date
}

/// A private receipt for one user-confirmed export. No event titles, course
/// details or account information are needed to identify its members.
struct ReminderBatch: Codable, Equatable, Sendable, Identifiable {
    var id = UUID()
    let calendarID: String
    let from: Date
    let until: Date
    let minutes: Int
    let count: Int
    var eventIDs: [String] = []

    func marker(at index: Int) -> URL {
        URL(string: "crid-next-mac://timetable/reminders/\(id.uuidString)/\(index)")!
    }

    func owns(_ url: URL?) -> Bool {
        guard let url, let index = Int(url.lastPathComponent), index >= 0, index < count else { return false }
        return url.absoluteString == marker(at: index).absoluteString
    }
}

extension ScheduleEngine {
    func courseReminders(after now: Date) throws -> [CourseReminder] {
        guard let range = termInterval, now < range.end else { return [] }
        var day = max(calendar.startOfDay(for: now), range.start)
        guard range.end.timeIntervalSince(day) <= 3_660 * 86_400 else { throw ReminderLimit() }
        var result: [CourseReminder] = []
        while day < range.end {
            try Task.checkCancellation()
            for lesson in lessons(on: day) where lesson.start > now {
                guard result.count < 2_000 else { throw ReminderLimit() }
                result.append(CourseReminder(title: lesson.courseName, location: lesson.lesson.location,
                                             start: lesson.start, end: lesson.end))
            }
            guard let next = calendar.dateInterval(of: .day, for: day)?.end, next > day else { throw ReminderLimit() }
            day = next
        }
        return result
    }

    private struct ReminderLimit: LocalizedError {
        var errorDescription: String? {
            String(localized: "This timetable is too large to add to Calendar in one batch.")
        }
    }
}
