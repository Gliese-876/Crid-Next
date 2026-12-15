import Foundation

struct LessonReminder: Sendable, Equatable {
    let due: Date
    let lessons: [ScheduledLesson]

    /// Retain all simultaneous events in a single notification. The bound counts
    /// distinct delivery times, so a full last group is never silently split.
    static func upcoming(engine: ScheduleEngine, after now: Date, minutes: Int, limit: Int = 64) -> [Self] {
        guard limit > 0 else { return [] }
        let offset = Double(min(1440, max(0, minutes))) * 60
        var start = engine.calendar.startOfDay(for: now.addingTimeInterval(offset))
        var result: [Self] = []
        while result.count < limit, let first = engine.nextLesson(onOrAfterDay: start) {
            if Task.isCancelled { return [] }
            let lessons = engine.lessons(on: first.date).filter { $0.start.addingTimeInterval(-offset) > now }
            let groups = Dictionary(grouping: lessons, by: \.start)
            for time in groups.keys.sorted() where result.count < limit {
                guard let group = groups[time] else { continue }
                result.append(Self(due: time.addingTimeInterval(-offset), lessons: group.sorted { $0.isExam && !$1.isExam }))
            }
            guard let next = engine.calendar.date(byAdding: .day, value: 1, to: first.date), next > start else { break }
            start = next
        }
        return result
    }
}
