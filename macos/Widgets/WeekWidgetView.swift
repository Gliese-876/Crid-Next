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
                let days = layout.dayRows
                    ? AnyLayout(VStackLayout(spacing: layout.daySpacing))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: layout.daySpacing))
                days {
                    ForEach(week.days) { day in
                        WeekDayView(day: day, dayNumber: calendar.component(.day, from: day.date),
                                    isToday: calendar.isDate(now, inSameDayAs: day.date), now: now, layout: layout)
                            .frame(width: layout.dayRows ? nil : layout.columnWidth,
                                   height: layout.dayRows ? layout.rowHeight : nil)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        // The days are chronological. Look only at the current day, and give
        // the time and room the full second line even when both badges show.
        let active = week.days.last(where: { $0.date <= now })?.activeClass(at: now)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: week.name)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if let active {
                    WidgetBadge(title: active.isExam ? "In Progress" : "In Class")
                        .fixedSize()
                }
                if let number = week.number {
                    WidgetBadge(title: "Week \(number)")
                        .fixedSize()
                }
            }
            if let active {
                let room = active.location.isEmpty ? "" : " · \(active.location)"
                Text(verbatim: "\(active.timeRange) · \(active.name)\(room)")
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .minimumScaleFactor(0.85)
                    .privacySensitive()
            } else if let start = week.days.first?.date, let end = week.days.last?.date {
                let format = Date.IntervalFormatStyle(locale: locale, timeZone: timeZone).month(.abbreviated).day()
                Text(verbatim: (start..<end).formatted(format))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct WeekLayout {
    let wide: Bool
    let dayRows: Bool
    let daySpacing: CGFloat
    let columnWidth: CGFloat
    let headerHeight: CGFloat = 30
    let rowSpacing: CGFloat
    let rowHeight: CGFloat
    let capacity: Int
    let cardSpace: CGFloat

    init(size: CGSize, days: [WidgetDay]) {
        let numberOfDays = max(1, days.count)
        let tallestDay = days.lazy.map(\.classCount).max() ?? 0
        // On a square widget, rotate the grid when all classes still fit in seven rows.
        let rowSpace = (size.height + 4) / CGFloat(numberOfDays) - 4
        dayRows = size.width < 440 && rowSpace >= headerHeight && size.width >= 36 + CGFloat(tallestDay) * 64
        wide = size.width >= 440 || dayRows
        daySpacing = dayRows ? 4 : (wide ? 5 : 2)
        rowSpacing = dayRows ? 4 : 2
        columnWidth = max(0, (size.width - daySpacing * CGFloat(numberOfDays - 1)) / CGFloat(numberOfDays))
        if dayRows {
            capacity = tallestDay
            rowHeight = rowSpace
            cardSpace = max(0, size.width - 32 - 2)
            return
        }
        let heightForRows = max(0, size.height - headerHeight - rowSpacing)
        cardSpace = heightForRows
        capacity = max(1, Int((heightForRows + rowSpacing) / (14 + rowSpacing)))
        let rows = CGFloat(max(1, min(tallestDay, capacity)))
        rowHeight = max(0, min(wide ? 46 : 42, (heightForRows + rowSpacing) / rows - rowSpacing))
    }

    // Give three-period classes up to 50% more space without displacing
    // other classes or changing which ones fit in a dense day.
    func cardLengths(for day: WidgetDay) -> (normal: CGFloat, long: CGFloat) {
        let count = CGFloat(max(1, day.classCount))
        let longCount = CGFloat(day.classes.count(where: \.isLongBlock))
        let gaps = dayRows ? count : count - 1
        let available = max(0, cardSpace - gaps * rowSpacing)
        if dayRows {
            let normal = min(available / count, max(60, available / (count + 0.5 * longCount)))
            let bonus = max(0, available - normal * count) / max(1, longCount)
            return (normal, normal + bonus)
        }
        let bonus = max(0, available - rowHeight * count) / max(1, longCount)
        return (rowHeight, rowHeight + min(rowHeight / 2, bonus))
    }
}

private struct WeekDayView: View {
    @Environment(\.widgetRenderingMode) private var mode

    let day: WidgetDay
    let dayNumber: Int
    let isToday: Bool
    let now: Date
    let layout: WeekLayout

    var body: some View {
        let cells = layout.dayRows
            ? AnyLayout(HStackLayout(spacing: layout.rowSpacing))
            : AnyLayout(VStackLayout(spacing: layout.rowSpacing))
        cells {
            header.frame(width: layout.dayRows ? 32 : nil)
            if day.classCount == 0 {
                Text(day.holiday == nil ? LocalizedStringKey("—") : LocalizedStringKey("Day Off"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, layout.dayRows ? 0 : 6)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .frame(maxWidth: .infinity, alignment: layout.dayRows ? .leading : .center)
                    .accessibilityLabel(day.holiday.map { Text($0.name) } ?? Text("No classes"))
            } else {
                let shown = day.classCount > layout.capacity ? max(1, layout.capacity - 1) : layout.capacity
                let visible = isToday ? day.visibleClasses(maximum: shown, at: now) : Array(day.classes.prefix(shown))
                let lengths = layout.cardLengths(for: day)
                ForEach(visible) { lesson in
                    let length = lesson.isLongBlock ? lengths.long : lengths.normal
                    classCard(lesson, isInClass: lesson.isInClass(at: now))
                        .frame(width: layout.dayRows ? length : nil,
                               height: layout.dayRows ? layout.rowHeight : length)
                }
                let remaining = day.classCount - visible.count
                if remaining > 0 && shown < layout.capacity {
                    Text("+\(remaining)")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: layout.rowHeight)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(Text("\(remaining) more classes"))
                }
            }
        }
        .padding(.horizontal, 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            if isToday && mode == .fullColor {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.accentColor.opacity(0.08))
            }
        }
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
                        if mode == .fullColor {
                            Capsule().fill(Color.indigo)
                        } else {
                            Capsule().strokeBorder(.primary, lineWidth: 1.25)
                                .widgetAccentable()
                        }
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
        WidgetCourseCard(lesson: lesson, isInClass: isInClass, inset: layout.wide ? 4 : 2,
                         verticalInset: layout.rowHeight < 24 ? 0.5 : 2,
                         compactBadge: !layout.dayRows || day.classCount > 1) {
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
    }

    private func className(_ lesson: WidgetClass, isInClass: Bool) -> some View {
        let nameOnly = !layout.wide && (21..<24).contains(layout.rowHeight)
        let size: CGFloat = nameOnly ? 9 : (layout.rowHeight < 17 ? 10 : 11)
        return Text(verbatim: lesson.name)
            .font(.system(size: size, weight: isInClass ? .bold : .semibold))
            .lineLimit(layout.rowHeight >= 40 || nameOnly ? 2 : 1)
            .minimumScaleFactor(0.87)
            .truncationMode(.tail)
    }

    private func detail(for lesson: WidgetClass) -> String {
        let start = ScheduleTime.format(lesson.startMinute)
        if lesson.isLongBlock && layout.wide { return lesson.timeRange }
        guard layout.wide else { return start }
        return lesson.location.isEmpty ? lesson.timeRange : "\(start) · \(lesson.location)"
    }
}
