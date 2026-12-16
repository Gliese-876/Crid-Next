import SwiftUI
import WidgetKit

struct WeekGlanceView: View {
    @Environment(\.deskInk) private var ink
    @Environment(\.timeZone) private var zone
    let week: WidgetWeek
    let now: Date

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                WeekTitle(week: week, now: now)
                Spacer(minLength: 2)
                WeekRange(week: week)
            }
            HStack(spacing: 4) {
                ForEach(week.days) { day in
                    let current = ScheduleDate.calendar(in: zone).isDate(day.date, inSameDayAs: now)
                    Link(destination: WidgetDay.url(day.date)) {
                        VStack(spacing: 3) {
                            Text(day.date, format: .dateTime.weekday(.abbreviated))
                                .font(.system(size: 11, weight: .medium)).foregroundStyle(ink.subdued)
                            Text(verbatim: String(ScheduleDate.calendar(in: zone).component(.day, from: day.date)))
                                .font(.system(size: 19, weight: .bold, design: .rounded))
                                .foregroundStyle(current ? ink.accent : .primary)
                            HStack(spacing: 2) {
                                ForEach(day.classes.prefix(3)) { lesson in
                                    Circle().fill(ink.course(lesson)).frame(width: 5, height: 5)
                                }
                            }
                            .frame(height: 6).widgetAccentable()
                            Group {
                                if day.classes.contains(where: \.isExam) {
                                    HStack(spacing: 2) {
                                        Image(systemName: "pencil.and.list.clipboard")
                                        Text(verbatim: String(day.classCount))
                                    }
                                    .foregroundStyle(ink.exam)
                                } else if day.classCount == 0 { Text(verbatim: "–") }
                                else if day.classCount == 1 { Text("1 event") }
                                else { Text("\(day.classCount) events") }
                            }
                            .font(.system(size: 10, weight: .medium)).foregroundStyle(ink.subdued)
                            .minimumScaleFactor(0.7).lineLimit(1).frame(height: 14)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(ink.accent.opacity(current ? 0.14 : 0), in: .capsule)
                        .contentShape(Rectangle()).widgetAccentable(current)
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.plain)
                }
            }
            .privacySensitive()
        }
    }
}

struct WeeklyProgressWidgetView: View {
    @Environment(\.deskInk) private var ink
    @Environment(\.locale) private var locale
    let week: WidgetWeek
    let now: Date

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width > 220
            let progress = week.classTime.progress(at: now)
            let size = min(proxy.size.height * (wide ? 0.94 : 0.62), proxy.size.width * (wide ? 0.39 : 0.79))
            let layout = wide ? AnyLayout(HStackLayout(spacing: 19)) : AnyLayout(VStackLayout(spacing: 6))
            layout {
                ZStack {
                    DeskRing(fraction: progress.fraction, color: ink.iris, width: size * 0.097, endColor: ink.accent)
                    Text(verbatim: "\(progress.percent)%")
                        .font(.system(size: size * 0.235, weight: .bold, design: .rounded))
                        .minimumScaleFactor(0.8).lineLimit(1)
                }
                .frame(width: size, height: size)
                VStack(alignment: wide ? .leading : .center, spacing: wide ? 6 : 3) {
                    if wide {
                        Text(verbatim: week.name).foregroundStyle(ink.iris).font(.headline)
                            .privacySensitive().widgetAccentable()
                    }
                    Group {
                        if let number = week.number { Text("Week \(number)") }
                        else { Text("Weekly Progress") }
                    }
                    .font(.system(size: wide ? 24 : 15, weight: .bold, design: .rounded))
                    if progress.totalSeconds == 0 {
                        Text("Nothing scheduled this week")
                    } else if progress.elapsedSeconds == progress.totalSeconds {
                        Text("Week Complete")
                    } else {
                        let remaining = duration(progress.totalMinutes - progress.elapsedMinutes)
                        Text("\(remaining) left")
                    }
                    if wide && progress.totalSeconds > 0 {
                        Text("\(duration(progress.elapsedMinutes)) of \(duration(progress.totalMinutes))")
                            .font(.caption).foregroundStyle(ink.subdued)
                    }
                }
                .font(.system(size: wide ? 14 : 12, weight: .medium))
                .lineLimit(1).minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: wide ? .leading : .center)
        }
    }

    private func duration(_ minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow).locale(locale))
    }
}

struct ExamWidgetView: View {
    @Environment(\.deskInk) private var ink
    let exam: WidgetClass
    let daysUntil: Int
    let now: Date

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width > 220
            let active = exam.isInClass(at: now)
            let layout = wide ? AnyLayout(HStackLayout(spacing: 18)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            layout {
                VStack(alignment: .leading, spacing: wide ? 4 : 1) {
                    Label("Next Exam", systemImage: "pencil.and.list.clipboard")
                        .font(.system(size: 12, weight: .semibold))
                    if active {
                        Text("In Progress").font(.headline)
                    } else if daysUntil == 0 {
                        Text("Today").font(.title.bold())
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(verbatim: "\(daysUntil)")
                                .font(.system(size: wide ? 48 : 29, weight: .bold, design: .rounded))
                            Text(daysUntil == 1 ? LocalizedStringKey("day") : "days").font(.callout.weight(.medium))
                        }
                    }
                }
                .foregroundStyle(ink.exam).widgetAccentable()
                .frame(width: wide ? 94 : nil, alignment: .leading)
                if wide { Rectangle().fill(ink.hairline).frame(width: 1).padding(.vertical, 12) }
                VStack(alignment: .leading, spacing: wide ? 7 : 2) {
                    Text(verbatim: exam.name).font(.system(size: wide ? 21 : 16, weight: .bold))
                        .lineLimit(wide ? 2 : 1)
                    HStack(spacing: 4) {
                        Text(exam.start, format: .dateTime.month(.defaultDigits).day())
                        Text(verbatim: exam.timeRange).monospacedDigit()
                    }
                    if !exam.location.isEmpty { Text(verbatim: exam.location).foregroundStyle(ink.subdued) }
                    if active && wide { WidgetCourseProgress(lesson: exam) }
                }
                .font(.system(size: wide ? 13 : 11, weight: .medium))
            }
            .lineLimit(1).minimumScaleFactor(0.77)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .privacySensitive()
    }
}

struct FreeTimeView: View {
    @Environment(\.deskInk) private var ink
    @Environment(\.timeZone) private var zone
    let week: WidgetWeek
    let now: Date

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 460
            let calendar = ScheduleDate.calendar(in: zone)
            let label: CGFloat = wide ? 84 : 49
            let gap: CGFloat = wide ? 124 : 87
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Label("Free Time", systemImage: "clock.badge.checkmark")
                        .font(.system(size: 17, weight: .bold)).foregroundStyle(ink.free).widgetAccentable()
                    Spacer()
                    WeekRange(week: week)
                }
                HStack(spacing: 8) {
                    Color.clear.frame(width: label, height: 1)
                    TimeScale(start: 8, end: 22, ticks: 8, compact: true)
                    Text("Longest gap").frame(width: gap, alignment: .trailing)
                }
                .font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(ink.subdued)
                ForEach(week.days) { day in
                    let current = calendar.isDate(day.date, inSameDayAs: now)
                    let data = DayAvailability(day: day, calendar: calendar)
                    Link(destination: WidgetDay.url(day.date)) {
                        HStack(spacing: 8) {
                            Text(day.date, format: .dateTime.day().weekday(.abbreviated))
                                .font(.system(size: wide ? 15 : 12, weight: current ? .bold : .medium))
                                .frame(width: label, alignment: .leading).widgetAccentable(current)
                            rail(data, current: current).frame(height: wide ? 20 : 14)
                            Group {
                                if let span = data.longestGap {
                                    Text(verbatim: "\(ScheduleTime.format(span.lowerBound))–\(ScheduleTime.format(span.upperBound))")
                                } else { Text("Full") }
                            }
                            .font(.system(size: wide ? 16 : 12, weight: current ? .bold : .medium, design: .rounded))
                            .monospacedDigit().frame(width: gap, alignment: .trailing)
                        }
                        .lineLimit(1).minimumScaleFactor(0.78)
                        .foregroundStyle(current ? ink.free : .primary)
                        .frame(maxHeight: .infinity).contentShape(Rectangle())
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.plain)
                }
                HStack(spacing: 5) {
                    Capsule().fill(ink.free).frame(width: 14, height: 7)
                    Text("Longest gap")
                    Capsule().fill(Color.primary.opacity(0.36)).frame(width: 14, height: 7).padding(.leading, 10)
                    Text("Busy")
                    Spacer()
                    Text(verbatim: "08:00–22:00").monospacedDigit()
                }
                .font(.caption).foregroundStyle(ink.subdued)
            }
            .privacySensitive()
        }
    }

    private func rail(_ data: DayAvailability, current: Bool) -> some View {
        GeometryReader { proxy in
            let hours = DayAvailability.window
            let width = proxy.size.width / CGFloat(hours.count)
            ZStack(alignment: .leading) {
                Capsule().fill(ink.hairline)
                ForEach(data.busy, id: \.lowerBound) { interval in
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color.primary.opacity(0.36))
                        .frame(width: max(1, width * CGFloat(interval.count)))
                        .offset(x: width * CGFloat(interval.lowerBound - hours.lowerBound))
                }
                if let gap = data.longestGap {
                    Capsule().fill(ink.free.opacity(current ? 1 : 0.73))
                        .frame(width: max(1, width * CGFloat(gap.count)))
                        .offset(x: width * CGFloat(gap.lowerBound - hours.lowerBound))
                        .widgetAccentable()
                }
            }
        }
        .accessibilityHidden(true)
    }
}
