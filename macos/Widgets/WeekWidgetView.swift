import SwiftUI
import WidgetKit

struct WeekWidgetView: View {
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    @Environment(\.deskInk) private var ink
    let week: WidgetWeek
    let now: Date
    let layout: WeekLayout

    private static let timeFont = Font.system(size: 10).monospacedDigit()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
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
                let width = max(1, min(310, (room + 4) / CGFloat(max(1, selected.count)) - 4))
                Link(destination: WidgetDay.url(day.date)) {
                    HStack(spacing: 6) {
                        header(day, extra: day.classCount - selected.count)
                            .frame(width: 44)
                        if selected.isEmpty {
                            if let holiday = day.holiday {
                                holidayLabel(holiday)
                            } else {
                                Text("No classes").font(.caption).foregroundStyle(ink.subdued)
                                    .padding(.leading, 7)
                                Rectangle().fill(ink.hairline).frame(maxWidth: .infinity).frame(height: 0.5)
                            }
                        } else {
                            HStack(spacing: 4) {
                                ForEach(selected) { item in
                                    rowCell(item, width: width).frame(width: width)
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
                                    columnCell(tile, width: tile.width)
                                        .frame(width: tile.width, height: tile.height)
                                        .offset(x: tile.left, y: tile.top)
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
        let active = week.days.first(where: { $0.activeClass(at: now) != nil })?.activeClass(at: now)
        return HStack(spacing: 9) {
            WeekTitle(week: week, now: now)
            if let active {
                HStack(spacing: 5) {
                    Image(systemName: active.isExam ? "pencil.and.list.clipboard" : "waveform")
                    Text(verbatim: active.name).fontWeight(.semibold)
                    if !active.location.isEmpty { Text(verbatim: active.location) }
                    Spacer(minLength: 0)
                    Text(verbatim: active.timeRange).monospacedDigit().layoutPriority(1)
                }
                .font(.callout).lineLimit(1).minimumScaleFactor(0.82)
                .foregroundStyle(ink.course(active)).widgetAccentable().privacySensitive()
            } else {
                Text(verbatim: week.name).font(.callout.weight(.medium))
                    .foregroundStyle(ink.subdued).lineLimit(1).privacySensitive()
                Spacer(minLength: 0)
                WeekRange(week: week).layoutPriority(1)
            }
        }
    }

    private func header(_ day: WidgetDay, extra: Int) -> some View {
        let calendar = ScheduleDate.calendar(in: timeZone)
        let current = calendar.isDate(day.date, inSameDayAs: now)
        let number = calendar.component(.day, from: day.date)
        return VStack(spacing: 0) {
            CenteredGlyphs(day.date.formatted(.dateTime.weekday(.abbreviated).locale(locale)),
                           size: 10, weight: .medium).lineLimit(1)
                .frame(height: 10).offset(y: -2)
            HStack(spacing: 2) {
                CenteredGlyphs(String(number), size: 12, weight: .semibold)
                    .frame(width: 20, height: 20)
                    .foregroundStyle(current && ink.full ? (ink.dark ? Color.black : .white) : .primary)
                    .background {
                        if current { Circle().fill(ink.accent.opacity(ink.full ? 1 : 0.2)) }
                    }
                if extra > 0 { Text(verbatim: "+\(extra)").font(.system(size: 9, weight: .medium)).minimumScaleFactor(0.65) }
            }
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(current ? ink.accent : Color.primary)
        .widgetAccentable(current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(day.date, format: .dateTime.month().day().weekday()))
        .accessibilityValue(extra > 0 ? Text("\(extra) more classes") : Text(""))
    }

    private func rowCell(_ lesson: WidgetClass, width: CGFloat) -> some View {
        let active = lesson.isInClass(at: now)
        return WidgetEvent(lesson: lesson, now: now, inset: 7) {
            HStack(spacing: 5) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 3) {
                        WidgetEventSymbol(lesson: lesson)
                        if active { Image(systemName: "waveform").imageScale(.small) }
                        Text(verbatim: lesson.name).lineLimit(1).minimumScaleFactor(0.85)
                    }
                    .font(.system(size: width >= 122 ? 13 : 11, weight: .semibold))
                    Text(verbatim: lesson.timeRange).font(Self.timeFont)
                        .opacity(0.84).lineLimit(1).minimumScaleFactor(0.8)
                }
                .layoutPriority(1)
                if width >= 132 && !lesson.location.isEmpty {
                    Spacer(minLength: 0)
                    Text(verbatim: lesson.location).lineLimit(1).font(.caption).opacity(0.88)
                }
            }
        }
    }

    private func columnCell(_ tile: WeekGrid.Tile, width: CGFloat) -> some View {
        let lesson = tile.lesson
        let active = lesson.isInClass(at: now)
        let wide = width >= WeekGrid.wideColumnWidth
        let inset: CGFloat = wide ? 6 : (width < 42 ? 1.25 : 2)
        let showTime = tile.showsTime
        let showRoom = wide && tile.height >= 58 && !lesson.location.isEmpty
        let showEnd = !wide && lesson.isLongBlock && tile.height >= 58
        // Keep the time readable even when an exam symbol is present.
        let symbolInTitle = !showTime || !wide
        let lines: Int
        if !wide && tile.height >= (showEnd ? 67 : 56) { lines = 3 }
        else { lines = tile.height >= WeekGrid.twoLineHeight || !showTime ? 2 : 1 }
        let fontSize: CGFloat = wide && tile.height >= 58 ? 12 : 11
        let title = lines == 1
            ? lesson.name
            : WeekGrid.title(lesson.name, charactersPerLine: Int((width - 2 * inset) / fontSize))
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
                .font(.system(size: fontSize, weight: .semibold))
                if showTime {
                    // Keep the time with the title. Give up the gap first when a name wraps.
                    Spacer(minLength: 0).frame(maxHeight: 2).layoutPriority(-1)
                    HStack(spacing: 1) {
                        if !symbolInTitle { WidgetEventSymbol(lesson: lesson) }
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
            .padding(.vertical, lines == 3 && showEnd ? 0 : tile.height >= 60 ? 5 : 1)
            .padding(.top, tile.height >= 46 && !showRoom && !showEnd ? 2 : 0)
        }
    }
}
