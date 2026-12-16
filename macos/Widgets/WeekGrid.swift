import Foundation

/// Days always run left to right. Align equal start times whenever the shared
/// rows are tall enough for a course name and a time. In a dense week only
/// the vertical gaps disappear, never the seven day columns.
struct WeekGrid {
    struct Tile: Identifiable {
        let lesson: WidgetClass
        let top: CGFloat
        let height: CGFloat
        var id: WidgetClass.ID { lesson.id }
    }

    // All seven days use this same width, including empty weekends.
    let columnWidth: CGFloat
    let columnSpacing: CGFloat
    let headerHeight: CGFloat = 30
    let rowSpacing: CGFloat = 2
    let rowHeight: CGFloat
    let capacity: Int
    private let available: CGFloat
    private let starts: [Int]?

    init(size: CGSize, days: [WidgetDay]) {
        let columns = CGFloat(max(1, days.count))
        columnSpacing = size.width >= 440 ? 5 : 2
        columnWidth = max(0, (size.width - columnSpacing * (columns - 1)) / columns)
        available = max(0, size.height - headerHeight - rowSpacing)
        let height = available + rowSpacing
        capacity = max(1, Int(height / (22 + rowSpacing)))
        starts = Self.sharedStarts(days, limit: Int(height / (28 + rowSpacing)))
        let busiest = days.lazy.map(\.classCount).max() ?? 0
        let rows = max(1, starts?.count ?? min(busiest, capacity))
        rowHeight = max(0, min(64, height / CGFloat(rows) - rowSpacing))
    }

    /// Merge the already sorted daily lists. Simultaneous classes in a
    /// single day need distinct slots, even when both start at the same time.
    private static func sharedStarts(_ days: [WidgetDay], limit: Int) -> [Int]? {
        var starts: [Int] = []
        for day in days {
            guard day.classCount <= limit else { return nil }
            var row = 0
            for lesson in day.classes {
                let minute = lesson.startMinute
                while row < starts.count && starts[row] < minute { row += 1 }
                if row == starts.count || starts[row] != minute {
                    guard starts.count < limit else { return nil }
                    starts.insert(minute, at: row)
                }
                row += 1
            }
        }
        return starts
    }

    func tiles(for day: WidgetDay, at now: Date) -> [Tile] {
        let visible = day.visibleClasses(maximum: capacity, at: now)
        var row = 0
        return visible.enumerated().map { index, lesson in
            if let starts {
                while row < starts.count && starts[row] < lesson.startMinute { row += 1 }
            }
            let top = CGFloat(row) * (rowHeight + rowSpacing)
            row += 1
            // A joined block can grow into an unused slot, but never push
            // the next class, cover an overlap, or cross the bottom edge.
            let next = index + 1
            let last = next == day.classCount
            let freeRow = starts.map { times in
                next < visible.count && row < times.count && times[row] < visible[next].startMinute
            } ?? false
            let extend = lesson.isLongBlock && (last || freeRow)
            let height = min(rowHeight * (extend ? 1.5 : 1), max(0, available - top))
            return Tile(lesson: lesson, top: top, height: height)
        }
    }

    /// Avoid an isolated level number or punctuation pushing a CJK character
    /// onto the next line. Only the narrow visual label uses this break.
    static func title(_ name: String, charactersPerLine count: Int) -> String {
        guard count >= 3 else { return name }
        let first = name.prefix(count)
        let rest = name.dropFirst(count)
        guard let next = rest.first,
              first.allSatisfy({ $0.unicodeScalars.first?.properties.isIdeographic == true })
        else { return name }
        if next.isNumber && rest.dropFirst().isEmpty {
            return String(first.dropLast(2)) + "\n" + String(name.suffix(3))
        }
        if "，：、".contains(next), !rest.dropFirst().isEmpty {
            return String(first) + "\n" + String(rest.dropFirst())
        }
        return name
    }
}
