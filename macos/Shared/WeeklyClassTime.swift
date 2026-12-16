import Foundation

struct WeeklyProgress: Equatable, Sendable {
    let elapsedSeconds: Int
    let totalSeconds: Int

    var fraction: Double { totalSeconds == 0 ? 0 : Double(elapsedSeconds) / Double(totalSeconds) }
    var percent: Int { totalSeconds == 0 ? 0 : elapsedSeconds * 100 / totalSeconds }
    var elapsedMinutes: Int { elapsedSeconds / 60 }
    var totalMinutes: Int { totalSeconds / 60 }
}

/// Resolve the union before measuring time. An exam can fill a recess or
/// extend a class, but a minute shared by both is still a single minute.
struct WeeklyClassTime: Sendable {
    let intervals: [DateInterval]
    let totalSeconds: Int

    init(intervals: [DateInterval]) {
        var merged: [DateInterval] = []
        for interval in intervals.sorted(by: { $0.start < $1.start }) where interval.duration > 0 {
            if let last = merged.last, last.end >= interval.start {
                if interval.end > last.end { merged[merged.count - 1].end = interval.end }
            } else {
                merged.append(interval)
            }
        }
        self.intervals = merged
        totalSeconds = merged.reduce(0) { $0 + Int($1.duration) }
    }

    func progress(at instant: Date) -> WeeklyProgress {
        var elapsed = 0
        for interval in intervals {
            if instant <= interval.start { break }
            elapsed += Int(min(instant, interval.end).timeIntervalSince(interval.start))
        }
        return WeeklyProgress(elapsedSeconds: elapsed, totalSeconds: totalSeconds)
    }
}
