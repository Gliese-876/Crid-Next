import SwiftUI
import WidgetKit

struct WeekWidgetView: View {
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    @Environment(\.widgetRenderingMode) private var mode
    let week: WidgetWeek
    let now: Date

    var body: some View {
        let calendar = ScheduleDate.calendar(in: timeZone)
        VStack(alignment: .leading, spacing: 8) {
            heading
            GeometryReader { geometry in
                let columns = geometry.size.width >= 440
                let slots = max(1, week.days.count)
                let size = columns ? geometry.size.width : geometry.size.height
                let extent = max(1, (size + 4) / CGFloat(slots) - 4)
                let group = columns ? AnyLayout(HStackLayout(alignment: .top, spacing: 4))
                    : AnyLayout(VStackLayout(spacing: 4))
                group {
                    ForEach(week.days) { day in
                        let current = calendar.isDate(day.date, inSameDayAs: now)
                        let number = calendar.component(.day, from: day.date)
                        let direction = columns ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
                        let room = columns ? geometry.size.height - 46 : geometry.size.width - 50
                        let capacity = max(1, Int((room + 4) / (columns ? 51 : 80)))
                        let selected = day.visibleClasses(maximum: capacity, at: now)
                        let extra = day.classCount - selected.count
                        let length = max(1, min(columns ? 76 : 180, (room + 4) / CGFloat(max(1, selected.count)) - 4))
                        Link(destination: WidgetDay.url(day.date)) {
                            direction {
                                header(day, number: number, current: current, extra: extra)
                                    .frame(width: columns ? extent : 44, height: columns ? 40 : extent)
                                if selected.isEmpty {
                                    if let holiday = day.holiday {
                                        Text(LocalizedStringKey(holiday.name)).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                                    } else if !columns { Color.secondary.opacity(0.16).frame(maxWidth: .infinity).frame(height: 0.5) }
                                } else {
                                    let cells = columns ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
                                    cells {
                                        ForEach(selected) { item in
                                            cell(item, compact: !columns, showRoom: columns && length > 57 && extent > 65)
                                                .frame(width: columns ? nil : length, height: columns ? length : nil)
                                        }
                                    }
                                }
                            }
                            .frame(width: columns ? extent : geometry.size.width, height: columns ? geometry.size.height : extent,
                                   alignment: columns ? .top : .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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

    private func header(_ day: WidgetDay, number: Int, current: Bool, extra: Int) -> some View {
        VStack(spacing: 1) {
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

    private func cell(_ lesson: WidgetClass, compact: Bool, showRoom: Bool) -> some View {
        let active = lesson.isInClass(at: now)
        return WidgetEvent(lesson: lesson, now: now, inset: compact ? 6 : 5) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstLineInk, spacing: 3) {
                    WidgetEventSymbol(lesson: lesson)
                    if active { Circle().frame(width: 4, height: 4) }
                    Text(verbatim: lesson.name)
                        .font(.system(size: 11, weight: .semibold)).lineLimit(compact ? 1 : 2)
                        .minimumScaleFactor(0.85)
                        .firstLineInk(lesson.name, size: 11, weight: .semibold)
                }
                Text(verbatim: compact ? lesson.timeRange : ScheduleTime.format(lesson.startMinute))
                    .font(.system(size: 10).monospacedDigit()).opacity(0.84).lineLimit(1).minimumScaleFactor(0.8)
                if showRoom && !lesson.location.isEmpty {
                    Text(verbatim: lesson.location).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
        }
    }
}
