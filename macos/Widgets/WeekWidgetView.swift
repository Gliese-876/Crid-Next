import SwiftUI
import WidgetKit

struct WeekWidgetView: View {
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone

    let week: WidgetWeek
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            GeometryReader { proxy in
                let layout = WeekLayout(size: proxy.size, days: week.days)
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
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: week.name)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                if let start = week.days.first?.date, let end = week.days.last?.date {
                    let format = Date.IntervalFormatStyle(locale: locale, timeZone: timeZone).month(.abbreviated).day()
                    Text(verbatim: (start..<end).formatted(format))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if let number = week.number {
                Text("Week \(number)")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.10), in: .capsule)
                    .fixedSize()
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

    init(size: CGSize, days: [WidgetDay]) {
        wide = size.width >= 440
        columnSpacing = wide ? 5 : 2
        let numberOfDays = max(1, days.count)
        columnWidth = max(0, (size.width - columnSpacing * CGFloat(numberOfDays - 1)) / CGFloat(numberOfDays))
        let heightForRows = max(0, size.height - headerHeight - rowSpacing)
        let tallestDay = days.map(\.classCount).max() ?? 0
        capacity = max(1, Int((heightForRows + rowSpacing) / (14 + rowSpacing)))
        let rows = CGFloat(max(1, min(tallestDay, capacity)))
        rowHeight = max(0, min(wide ? 46 : 42, (heightForRows + rowSpacing) / rows - rowSpacing))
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
                Text("—")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 6)
                    .accessibilityLabel(Text("No classes"))
            } else {
                let shown = day.classCount > layout.capacity ? layout.capacity - 1 : layout.capacity
                let visible = visibleClasses(maximum: shown)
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
                            .fill(mode == .fullColor ? Color.indigo : Color.primary.opacity(0.18))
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

    private func visibleClasses(maximum: Int) -> [WidgetClass] {
        guard isToday, day.classes.count > maximum else { return Array(day.classes.prefix(maximum)) }
        let indices = day.classes.indices
        var selected = Set(indices.lazy.filter { day.classes[$0].isInClass(at: now) }.prefix(maximum))
        for index in indices {
            if selected.count == maximum { break }
            selected.insert(index)
        }
        return selected.sorted().map { day.classes[$0] }
    }

    private func classCard(_ lesson: WidgetClass, isInClass: Bool) -> some View {
        WidgetCourseCard(lesson: lesson, isInClass: isInClass, inset: layout.wide ? 4 : 2,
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
            .font(.system(size: layout.rowHeight < 17 ? 10 : 11, weight: isInClass ? .bold : .semibold))
            .lineLimit(layout.rowHeight >= 40 ? 2 : 1)
            .minimumScaleFactor(0.87)
            .truncationMode(.tail)
    }

    private func detail(for lesson: WidgetClass) -> String {
        let start = ScheduleTime.format(lesson.startMinute)
        guard layout.wide else { return start }
        return lesson.location.isEmpty ? lesson.timeRange : "\(start) · \(lesson.location)"
    }
}
