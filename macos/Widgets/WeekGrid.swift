import Foundation

/// Align matching starts when they fit. Otherwise each day uses its own
/// vertical space, so a busy day cannot hide times on the rest of the week.
struct WeekGrid {
    struct Tile: Identifiable {
        let lesson: WidgetClass
        let top: CGFloat
        let height: CGFloat
        var id: WidgetClass.ID { lesson.id }
        var showsTime: Bool { height >= WeekGrid.minimumTimedHeight }
    }

    static let compactColumnWidth: CGFloat = 40
    static let wideColumnWidth: CGFloat = 64
    private static let minimumTimedHeight: CGFloat = 28
    static let twoLineHeight: CGFloat = 42

    // All seven days use this same width, including empty weekends.
    let columnWidth: CGFloat
    let columnSpacing: CGFloat
    let headerHeight: CGFloat = 30
    let rowSpacing: CGFloat = 2
    let capacity: Int
    private let available: CGFloat
    private let starts: [Int]?

    init(size: CGSize, days: [WidgetDay]) {
        let columns = CGFloat(max(1, days.count))
        columnSpacing = size.width >= 440 ? 5 : 2
        columnWidth = max(0, (size.width - columnSpacing * (columns - 1)) / columns)
        available = max(0, size.height - headerHeight - rowSpacing)
        let height = available + rowSpacing
        capacity = max(1, Int(height / (Self.minimumTimedHeight + rowSpacing)))
        // On the smallest widgets even the time barely fits across a
        // column. Reclaim empty vertical slots before reducing title lines.
        let slotHeight = columnWidth < Self.compactColumnWidth ? Self.twoLineHeight : Self.minimumTimedHeight
        starts = Self.sharedStarts(days, limit: Int(height / (slotHeight + rowSpacing)))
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
        guard !visible.isEmpty else { return [] }
        let rows = starts?.count ?? visible.count
        let rowHeight = max(0, min(64, (available + rowSpacing) / CGFloat(rows) - rowSpacing))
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
        guard let next = rest.first else { return name }
        func isIdeograph(_ c: Character) -> Bool {
            c.unicodeScalars.first?.properties.isIdeographic == true
        }
        // Balance four ideographs as two pairs, including after a Latin prefix.
        if count == 3, name.suffix(4).allSatisfy(isIdeograph), name.dropLast(4).last?.isASCII ?? true {
            return String(name.dropLast(2)) + "\n" + String(name.suffix(2))
        }
        guard first.allSatisfy(isIdeograph) else { return name }
        let tail = rest.dropFirst()
        if next.isNumber && tail.isEmpty {
            let split = max(2, count - 2)
            return String(name.prefix(split)) + "\n" + String(name.dropFirst(split))
        }
        if count == 3, isIdeograph(next), tail.first?.isNumber == true, tail.dropFirst().isEmpty {
            return String(name.prefix(2)) + "\n" + String(name.dropFirst(2))
        }
        if "，：、".contains(next), !tail.isEmpty {
            return String(first) + "\n" + String(tail)
        }
        return name
    }
}
