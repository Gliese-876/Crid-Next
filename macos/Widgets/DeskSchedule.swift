import Foundation

/// Both columns of Today & Tomorrow align to the course rows, excluding the overflow label.
struct AgendaLayout {
    let rows: [WidgetDay.Band]
    let more: Int
    let spacing: CGFloat
    let rowHeight: CGFloat
    let rowsHeight: CGFloat

    init(day: WidgetDay, now: Date, size: CGSize, tall: Bool) {
        spacing = tall ? 7 : 4
        let capacity = max(1, Int((size.height + spacing) / (tall ? 48 : 31)))
        rows = day.visibleBands(maximumRows: capacity, columns: size.width >= 265 ? 2 : 1, at: now)
        more = day.classCount - rows.reduce(0) { $0 + $1.items.count }
        let available = size.height - (more > 0 ? 15 : 0)
        rowHeight = max(1, min(tall ? 74 : 54, (available + spacing) / CGFloat(max(1, rows.count)) - spacing))
        rowsHeight = rows.isEmpty ? size.height : CGFloat(rows.count) * (rowHeight + spacing) - spacing
    }
}

/// Gaps use wall-clock minutes. A recess inside a joined display block is
/// free time, while simultaneous classes occupy just one interval.
struct DayAvailability {
    static let window = 480..<1320
    let busy: [Range<Int>]
    let longestGap: Range<Int>?

    init(day: WidgetDay, calendar: Calendar) {
        let window = Self.window
        func minute(_ date: Date) -> Int {
            calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        }
        let intervals = day.classes.flatMap { item -> [Range<Int>] in
            guard !item.teachingIntervals.isEmpty else { return [item.startMinute..<item.endMinute] }
            return item.teachingIntervals.compactMap { interval in
                let start = minute(interval.start), end = minute(interval.end)
                return start < end ? start..<end : nil
            }
        }
        var merged: [Range<Int>] = []
        for interval in intervals.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            let clipped = interval.clamped(to: window)
            guard !clipped.isEmpty else { continue }
            if let last = merged.last, last.upperBound >= clipped.lowerBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, clipped.upperBound)
            } else {
                merged.append(clipped)
            }
        }
        busy = merged
        var cursor = window.lowerBound
        var longest: Range<Int>?
        for interval in merged + [window.upperBound..<window.upperBound] {
            let gap = cursor..<interval.lowerBound
            if gap.count > (longest?.count ?? 0) { longest = gap }
            cursor = interval.upperBound
        }
        longestGap = longest
    }
}

/// Only the inspected day needs titles and rooms. Other dates carry just
/// enough information for calendar marks, including exams on holidays.
struct WidgetMonth {
    struct Day: Identifiable {
        let date: Date
        let count: Int
        let hasExam: Bool
        var id: Date { date }
    }

    let days: [Day]
    let selected: WidgetDay
    let previous: Date
    let next: Date
    let leadingBlanks: Int

    var rows: Int { (days.count + leadingBlanks + 6) / 7 }

    init?(date: Date, calendar: Calendar, schedule: (Date) -> WidgetDay) {
        guard let month = calendar.dateInterval(of: .month, for: date),
              let length = calendar.range(of: .day, in: .month, for: date)?.count,
              let previous = calendar.date(byAdding: .month, value: -1, to: month.start) else { return nil }
        self.previous = previous
        next = month.end
        leadingBlanks = (calendar.component(.weekday, from: month.start) - calendar.firstWeekday + 7) % 7
        let selected = schedule(calendar.startOfDay(for: date))
        self.selected = selected
        days = (0..<length).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: month.start) else { return nil }
            let data = calendar.isDate(day, inSameDayAs: date) ? selected : schedule(day)
            return Day(date: data.date, count: data.classCount, hasExam: data.classes.contains(where: \.isExam))
        }
    }
}

/// A calendar turns back to today at local midnight. Persist only the two
/// date strings in the extension's own sandbox, never the timetable.
struct MonthSelection {
    let savedOn: String
    let target: String

    init?(stored: String?) {
        guard let parts = stored?.split(separator: "/"), parts.count == 2 else { return nil }
        savedOn = String(parts[0])
        target = String(parts[1])
    }

    init(on now: Date, target: Date, calendar: Calendar) {
        savedOn = ScheduleDate.format(now, calendar: calendar)
        self.target = ScheduleDate.format(target, calendar: calendar)
    }

    var stored: String { savedOn + "/" + target }

    func selected(at date: Date, calendar: Calendar) -> Date? {
        guard savedOn == ScheduleDate.format(date, calendar: calendar) else { return nil }
        return ScheduleDate.parse(target, calendar: calendar)
    }
}
