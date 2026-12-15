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
                let grid = WeekGrid(size: proxy.size, days: week.days)
                let calendar = ScheduleDate.calendar(in: timeZone)
                HStack(alignment: .top, spacing: grid.columnSpacing) {
                    ForEach(week.days) { day in
                        WeekDayColumn(day: day, dayNumber: calendar.component(.day, from: day.date),
                                      isToday: calendar.isDate(now, inSameDayAs: day.date), now: now, grid: grid)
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
                    .lineLimit(1)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct WeekDayColumn: View {
    @Environment(\.widgetRenderingMode) private var mode

    let day: WidgetDay
    let dayNumber: Int
    let isToday: Bool
    let now: Date
    let grid: WeekGrid

    var body: some View {
        VStack(spacing: grid.rowSpacing) {
            header
            if day.classes.isEmpty {
                Text(day.holiday == nil ? LocalizedStringKey("—") : LocalizedStringKey("Day Off"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .accessibilityLabel(day.holiday.map { Text($0.name) } ?? Text("No classes"))
            } else {
                let tiles = grid.tiles(for: day, at: now)
                ZStack(alignment: .topLeading) {
                    ForEach(tiles) { tile in
                        classCard(tile)
                            .frame(height: tile.height)
                            .offset(y: tile.top)
                    }
                    let remaining = day.classCount - tiles.count
                    if remaining > 0 && tiles.count < grid.capacity {
                        Text("+\(remaining)")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: grid.rowHeight)
                            .offset(y: CGFloat(tiles.count) * (grid.rowHeight + grid.rowSpacing))
                            .accessibilityLabel(Text("\(remaining) more classes"))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(.horizontal, 1)
        .frame(width: grid.columnWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background {
            if mode == .fullColor {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isToday ? Color.accentColor.opacity(0.085) : Color.primary.opacity(0.026))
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
        .frame(height: grid.headerHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(day.date, format: .dateTime.weekday(.wide).month().day()))
        .accessibilityAddTraits(.isHeader)
        .accessibilityAddTraits(isToday ? .isSelected : [])
    }

    private func classCard(_ tile: WeekGrid.Tile) -> some View {
        let lesson = tile.lesson
        let active = lesson.isInClass(at: now)
        let wide = grid.columnWidth >= 64
        let showTime = tile.height >= 25
        let inlineBadge = !wide && showTime && (lesson.isExam || lesson.isMakeup)
        let showRoom = wide && !lesson.location.isEmpty && tile.height >= 42
            && (tile.height >= 50 || lesson.name.count <= 8)
        let stackedTime = !wide && lesson.isLongBlock && tile.height >= 62 && !inlineBadge
        let detail = wide ? lesson.timeRange : ScheduleTime.format(lesson.startMinute)
        let time = stackedTime ? "\(detail)–\n\(ScheduleTime.format(lesson.endMinute))" : detail
        let tight = !wide && (43..<51).contains(tile.height) && lesson.name.count > 6
        let smallTitle = !wide && (tile.height < 37 || tight)
        let detailColor = active ? Color.primary : Color.primary.opacity(0.68)
        return WidgetCourseCard(lesson: lesson, isInClass: active, inset: wide ? 4 : 2,
                                verticalInset: tile.height < 25 ? 0.5 : ((tight || tile.height < 37) ? 1 : 2),
                                badge: inlineBadge ? .inline : .compact) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: wide ? lesson.name : compactTitle(lesson.name))
                    .font(.system(size: smallTitle ? 9 : 10,
                                  weight: active ? .bold : .semibold))
                    .fontWidth(wide ? .standard : .condensed)
                    .lineLimit(titleLines(height: tile.height, wide: wide))
                    .allowsTightening(true)
                    .minimumScaleFactor(0.86)
                if showTime {
                    Spacer(minLength: 0)
                    HStack(spacing: 1) {
                        if inlineBadge { WidgetEventBadge(exam: lesson.isExam, compact: true) }
                        Text(verbatim: time)
                            .font(.system(size: wide ? 8.5 : 8).monospacedDigit())
                            .foregroundStyle(detailColor)
                            .lineLimit(stackedTime ? 2 : 1)
                            .minimumScaleFactor(0.8)
                    }
                    .layoutPriority(1)
                }
                if showRoom {
                    Text(verbatim: lesson.location)
                        .font(.system(size: 8.5))
                        .foregroundStyle(detailColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
        }
    }

    // Avoid a lone final character in narrow CJK titles. Keep the last
    // two ideographs together even when the name ends in a course number.
    // VoiceOver and the header use the original, unmodified name.
    private func compactTitle(_ name: String) -> String {
        let stem = name.last?.isNumber == true ? name.dropLast() : name[...]
        guard let last = stem.last, let code = last.unicodeScalars.first,
              (0x4E00...0x9FFF).contains(code.value) else { return name }
        return "\(stem.dropLast())\u{2060}\(last)\(name[stem.endIndex...])"
    }

    private func titleLines(height: CGFloat, wide: Bool) -> Int {
        if !wide && height >= 43 { return 3 }
        if height >= 33 || (21..<25).contains(height) { return 2 }
        return 1
    }
}
