import SwiftUI
import WidgetKit

struct WeekWidgetView: View {
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    @Environment(\.widgetRenderingMode) private var mode
    let week: WidgetWeek
    let now: Date
    let layout: WeekLayout

    // Both layouts use the same type. Narrow columns wrap first.
    private static let courseSize: CGFloat = 11
    private static let courseFont = Font.system(size: courseSize, weight: .semibold)
    private static let timeFont = Font.system(size: 10).monospacedDigit()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading
            GeometryReader { geometry in
                if layout.usesColumns(width: geometry.size.width) {
                    columns(size: geometry.size)
                } else {
                    rows(size: geometry.size)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func rows(size: CGSize) -> some View {
        let height = max(1, (size.height + 4) / CGFloat(max(1, week.days.count)) - 4)
        let room = size.width - 50
        let capacity = max(1, Int((room + 4) / 80))
        return VStack(spacing: 4) {
            ForEach(week.days) { day in
                let selected = day.visibleClasses(maximum: capacity, at: now)
                let width = max(1, min(180, (room + 4) / CGFloat(max(1, selected.count)) - 4))
                Link(destination: WidgetDay.url(day.date)) {
                    HStack(spacing: 6) {
                        header(day, extra: day.classCount - selected.count)
                            .frame(width: 44)
                        if selected.isEmpty {
                            if let holiday = day.holiday {
                                holidayLabel(holiday)
                            } else {
                                Color.secondary.opacity(0.16).frame(maxWidth: .infinity).frame(height: 0.5)
                            }
                        } else {
                            HStack(spacing: 4) {
                                ForEach(selected) { item in
                                    rowCell(item).frame(width: width)
                                }
                            }
                        }
                    }
                    .frame(width: size.width, height: height, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func columns(size: CGSize) -> some View {
        let grid = WeekGrid(size: size, days: week.days)
        return HStack(alignment: .top, spacing: grid.columnSpacing) {
            ForEach(week.days) { day in
                let tiles = grid.tiles(for: day, at: now)
                Link(destination: WidgetDay.url(day.date)) {
                    VStack(spacing: grid.rowSpacing) {
                        header(day, extra: day.classCount - tiles.count)
                            .frame(height: grid.headerHeight)
                        if tiles.isEmpty, let holiday = day.holiday {
                            holidayLabel(holiday)
                        } else {
                            ZStack(alignment: .topLeading) {
                                ForEach(tiles) { tile in
                                    columnCell(tile, width: grid.columnWidth)
                                        .frame(width: grid.columnWidth, height: tile.height)
                                        .offset(y: tile.top)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        }
                    }
                    .frame(width: grid.columnWidth, height: size.height, alignment: .top)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func holidayLabel(_ holiday: ChineseHoliday) -> some View {
        Text(LocalizedStringKey(holiday.name))
            .font(.caption2).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.75)
    }

    private var heading: some View {
        let active = week.days.last(where: { $0.date <= now })?.activeClass(at: now)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                if let number = week.number {
                    Text("Week \(number)").font(.headline).lineLimit(1).widgetAccentable()
                }
                Text(verbatim: week.name).font(.callout.weight(.medium)).lineLimit(1).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if let active { WidgetLiveState(lesson: active) }
                else if let start = week.days.first?.date, let end = week.days.last?.date {
                    let format = Date.IntervalFormatStyle(locale: locale, timeZone: timeZone).month(.abbreviated).day()
                    Text(verbatim: (start..<end).formatted(format)).font(.caption).lineLimit(1).foregroundStyle(.secondary)
                }
            }
            .accessibilityAddTraits(.isHeader)
            if let active {
                let summary = [active.timeRange, active.name, active.location].filter { !$0.isEmpty }.joined(separator: " · ")
                HStack(alignment: .firstLineInk, spacing: 5) {
                    WidgetEventSymbol(lesson: active)
                    Text(summary)
                        .firstLineInk(summary, size: NSFont.preferredFont(forTextStyle: .caption1).pointSize)
                }
                .font(.caption.monospacedDigit()).lineLimit(1).privacySensitive()
            }
        }
    }

    private func header(_ day: WidgetDay, extra: Int) -> some View {
        let calendar = ScheduleDate.calendar(in: timeZone)
        let current = calendar.isDate(day.date, inSameDayAs: now)
        let number = calendar.component(.day, from: day.date)
        return VStack(spacing: 1) {
            CenteredGlyphs(day.date.formatted(.dateTime.weekday(.abbreviated).locale(locale)),
                           size: 10, weight: .medium).lineLimit(1)
            HStack(spacing: 2) {
                CenteredGlyphs(String(number), size: 13, weight: .semibold)
                if extra > 0 { Text(verbatim: "+\(extra)").font(.system(size: 9, weight: .medium)).minimumScaleFactor(0.65) }
            }
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(current && mode == .fullColor ? Color.accentColor : Color.primary)
        .background {
            if current {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(mode == .fullColor ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.18))
            }
        }
        .widgetAccentable(current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(day.date, format: .dateTime.month().day().weekday()))
        .accessibilityValue(extra > 0 ? Text("\(extra) more classes") : Text(""))
    }

    private func rowCell(_ lesson: WidgetClass) -> some View {
        let active = lesson.isInClass(at: now)
        return WidgetEvent(lesson: lesson, now: now, inset: 6) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstLineInk, spacing: 3) {
                    WidgetEventSymbol(lesson: lesson)
                    if active { Circle().frame(width: 4, height: 4) }
                    Text(verbatim: lesson.name)
                        .font(Self.courseFont).lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .firstLineInk(lesson.name, size: Self.courseSize, weight: .semibold)
                }
                Text(verbatim: lesson.timeRange)
                    .font(Self.timeFont).opacity(0.84).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
    }

    private func columnCell(_ tile: WeekGrid.Tile, width: CGFloat) -> some View {
        let lesson = tile.lesson
        let active = lesson.isInClass(at: now)
        let wide = width >= WeekGrid.wideColumnWidth
        let inset: CGFloat = wide ? 5 : (width < 42 ? 1.25 : 2)
        let showTime = tile.height >= 28
        let showRoom = wide && tile.height >= 58 && !lesson.location.isEmpty
        let showEnd = !wide && lesson.isLongBlock && tile.height >= 58
        // Keep the time readable even when an exam symbol is present.
        let symbolInTitle = !showTime || !wide
        let lines: Int
        if !wide && tile.height >= (showEnd ? 67 : 56) { lines = 3 }
        else { lines = tile.height >= WeekGrid.twoLineHeight || !showTime ? 2 : 1 }
        let title = wide || lines == 1
            ? lesson.name
            : WeekGrid.title(lesson.name, charactersPerLine: Int((width - 2 * inset) / Self.courseSize))
        return WidgetEvent(lesson: lesson, now: now, inset: inset) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 1) {
                    if symbolInTitle { WidgetEventSymbol(lesson: lesson) }
                    if active && !showTime { Circle().frame(width: 3, height: 3) }
                    Text(verbatim: title)
                        .lineLimit(lines)
                        .truncationMode(.tail)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(Self.courseFont)
                if showTime {
                    Spacer(minLength: 0)
                    HStack(spacing: 1) {
                        if !symbolInTitle { WidgetEventSymbol(lesson: lesson) }
                        if active { Circle().frame(width: 3, height: 3) }
                        Text(verbatim: wide ? lesson.timeRange : ScheduleTime.format(lesson.startMinute))
                            .lineLimit(1)
                    }
                    .font(Self.timeFont).opacity(0.84).layoutPriority(1)
                    if showEnd {
                        Text(verbatim: (width < WeekGrid.compactColumnWidth ? "" : "–") + ScheduleTime.format(lesson.endMinute))
                            .font(Self.timeFont).opacity(0.84).lineLimit(1)
                    }
                }
                if showRoom {
                    Text(verbatim: lesson.location).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .padding(.vertical, lines == 3 && showEnd ? 0 : tile.height >= 60 ? 3 : 1)
        }
    }
}
