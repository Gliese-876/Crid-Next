import SwiftUI
import WidgetKit

struct WeekWidgetView: View {
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone

    let week: WidgetWeek
    let now: Date
    let family: WidgetFamily

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            GeometryReader { proxy in
                let layout = WeekLayout(size: proxy.size, days: week.days, family: family)
                let calendar = ScheduleDate.calendar(in: timeZone)
                HStack(alignment: .top, spacing: layout.columnSpacing) {
                    ForEach(week.days) { day in
                        WeekDayColumn(day: day, dayNumber: calendar.component(.day, from: day.date),
                                      isToday: calendar.isDate(now, inSameDayAs: day.date), now: now, layout: layout)
                            .frame(width: layout.columnWidth)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        let current = week.days.lazy.compactMap { day in
            day.classes.first { $0.isInClass(at: now) }
        }.first
        return VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 8) {
                Text(verbatim: week.name)
                    .font(.headline)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if current != nil {
                    InClassBadge().widgetAccentable()
                }
                if let number = week.number {
                    Text("Week \(number)")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.primary.opacity(0.10), in: .capsule)
                        .fixedSize()
                }
            }
            // A seven-column card can truncate the name to just a few letters.
            if let current {
                let room = current.location.isEmpty ? "" : "  ·  \(current.location)"
                Text(verbatim: "\(current.timeRange)  \(current.name)\(room)")
                    .font(.caption.weight(.medium).monospacedDigit())
                    .lineLimit(1)
                    .privacySensitive()
            } else if let start = week.days.first?.date, let end = week.days.last?.date {
                let format = Date.IntervalFormatStyle(locale: locale, timeZone: timeZone).month(.abbreviated).day()
                Text(verbatim: (start..<end).formatted(format))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

private struct WeekLayout {
    let wide: Bool
    let columnSpacing: CGFloat
    let columnWidth: CGFloat
    let headerHeight: CGFloat = 30
    let rowSpacing: CGFloat = 2
    let rowHeight: CGFloat
    let capacity: Int
    let alignment: WeekTimeRows?

    init(size: CGSize, days: [WidgetDay], family: WidgetFamily) {
        wide = size.width >= 440
        columnSpacing = wide ? 5 : 2
        let numberOfDays = max(1, days.count)
        columnWidth = max(0, (size.width - columnSpacing * CGFloat(numberOfDays - 1)) / CGFloat(numberOfDays))
        let heightForRows = max(0, size.height - headerHeight - rowSpacing)
        let tallestDay = days.map(\.classCount).max() ?? 0
        capacity = max(1, Int((heightForRows + rowSpacing) / (14 + rowSpacing)))
        let readableRows = Int((heightForRows + rowSpacing) / (26 + rowSpacing))
        alignment = family == .systemLarge ? WeekTimeRows(days: days, maximum: readableRows) : nil
        let rows = CGFloat(alignment?.count ?? max(1, min(tallestDay, capacity)))
        rowHeight = max(0, min(wide ? 46 : 66, (heightForRows + rowSpacing) / rows - rowSpacing))
    }

    var titleLines: Int {
        if !wide && rowHeight >= 53 { return 3 }
        return rowHeight >= 40 ? 2 : 1
    }

    var compact: Bool { !wide && titleLines == 1 }
}

/// Each start time gets enough consecutive rows for the busiest day at that time.
struct WeekTimeRows {
    private let starts: [Int]
    var count: Int { starts.count }

    init?(days: [WidgetDay], maximum: Int) {
        // ScheduleEngine orders each day by start minute. Merge the small
        // ordered lists directly, keeping duplicate slots for overlaps.
        var starts: [Int] = []
        for day in days {
            guard day.classCount <= maximum, day.classCount == day.classes.count else { return nil }
            var row = 0
            for lesson in day.classes {
                let minute = lesson.startMinute
                while row < starts.count && starts[row] < minute { row += 1 }
                if row == starts.count || starts[row] != minute {
                    guard starts.count < maximum else { return nil }
                    starts.insert(minute, at: row)
                }
                row += 1
            }
        }
        guard !starts.isEmpty else { return nil }
        self.starts = starts
    }

    func column(for day: WidgetDay) -> [WidgetClass?] {
        var index = 0
        return starts.map { minute in
            guard index < day.classes.count, day.classes[index].startMinute == minute else { return nil }
            defer { index += 1 }
            return day.classes[index]
        }
    }
}

private struct WeekDayColumn: View {
    @Environment(\.widgetRenderingMode) private var mode

    let day: WidgetDay
    let dayNumber: Int
    let isToday: Bool
    let now: Date
    let layout: WeekLayout

    var body: some View {
        VStack(spacing: layout.rowSpacing) {
            header
            if day.classCount == 0 {
                Text(day.holiday == nil ? LocalizedStringKey("—") : LocalizedStringKey("Day Off"))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 6)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .accessibilityLabel(day.holiday.map { Text($0.name) } ?? Text("No classes"))
            } else if let alignment = layout.alignment {
                let slots = alignment.column(for: day)
                ForEach(slots.indices, id: \.self) { row in
                    if let lesson = slots[row] {
                        classCard(lesson, isInClass: lesson.isInClass(at: now))
                    } else {
                        Spacer(minLength: 0).frame(height: layout.rowHeight)
                    }
                }
            } else {
                let shown = day.classCount > layout.capacity ? layout.capacity - 1 : layout.capacity
                let visible = isToday ? day.visibleClasses(maximum: shown, at: now) : Array(day.classes.prefix(shown))
                ForEach(visible) { lesson in
                    classCard(lesson, isInClass: lesson.isInClass(at: now))
                }
                let remaining = day.classCount - visible.count
                if remaining > 0 {
                    Text("+\(remaining)")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: layout.rowHeight)
                        .background(Color.primary.opacity(0.10), in: .rect(cornerRadius: 4))
                        .accessibilityLabel(Text("\(remaining) more classes"))
                }
            }
        }
        .padding(.horizontal, 1)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.primary.opacity(isToday ? 0.065 : 0.025), in: .rect(cornerRadius: 6))
    }

    private var header: some View {
        VStack(spacing: 1) {
            Text(day.date, format: .dateTime.weekday(.abbreviated))
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(dayNumber, format: .number)
                .font(.system(size: 11, weight: isToday ? .bold : .regular).monospacedDigit())
                .foregroundStyle(isToday && mode == .fullColor ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .frame(width: 20, height: 16)
                .background {
                    if isToday {
                        Capsule()
                            .fill(mode == .fullColor ? Color.accentColor : Color.primary.opacity(0.18))
                            .widgetAccentable()
                    }
                }
        }
        .frame(maxWidth: .infinity)
        .frame(height: layout.headerHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(day.date, format: .dateTime.weekday(.wide).month().day()))
        .accessibilityAddTraits(.isHeader)
        .accessibilityAddTraits(isToday ? .isSelected : [])
    }

    private func classCard(_ lesson: WidgetClass, isInClass: Bool) -> some View {
        let inset: CGFloat = layout.compact && !isInClass ? 1 : (layout.wide ? 4 : 2)
        return WidgetCourseCard(lesson: lesson, isInClass: isInClass, inset: inset,
                                verticalInset: layout.rowHeight < 18 ? 0.5 : 2) {
            if layout.rowHeight >= 24 {
                VStack(alignment: .leading, spacing: 1) {
                    className(lesson, isInClass: isInClass)
                    Text(verbatim: detail(for: lesson))
                        .font(.system(size: layout.wide ? 9 : 8).monospacedDigit())
                        .foregroundStyle(isInClass ? Color.primary : Color.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            } else if layout.wide {
                HStack(spacing: 2) {
                    className(lesson, isInClass: isInClass)
                    Spacer(minLength: 0)
                    Text(verbatim: ScheduleTime.format(lesson.startMinute))
                        .font(.system(size: 8).monospacedDigit())
                        .foregroundStyle(isInClass ? Color.primary : Color.secondary)
                        .fixedSize()
                }
            } else {
                className(lesson, isInClass: isInClass)
            }
        }
        .frame(height: layout.rowHeight)
    }

    private func className(_ lesson: WidgetClass, isInClass: Bool) -> some View {
        Text(verbatim: lesson.name)
            .font(.system(size: layout.compact || layout.rowHeight < 17 ? 10 : 11, weight: isInClass ? .bold : .semibold))
            .lineLimit(layout.titleLines)
            .minimumScaleFactor(0.87)
            .truncationMode(.tail)
    }

    private func detail(for lesson: WidgetClass) -> String {
        let start = ScheduleTime.format(lesson.startMinute)
        guard layout.wide else { return start }
        return lesson.location.isEmpty ? lesson.timeRange : "\(start) · \(lesson.location)"
    }
}
