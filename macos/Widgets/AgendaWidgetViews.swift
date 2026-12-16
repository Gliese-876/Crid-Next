import SwiftUI
import WidgetKit

struct NextClassWidgetView: View {
    @Environment(\.deskInk) private var ink
    let state: NextClassState
    let now: Date

    var body: some View {
        if let lesson = state.lesson {
            GeometryReader { proxy in
                let wide = proxy.size.width > 220
                let color = ink.course(lesson)
                let active = state.isInClass
                let clockSide = max(1, min(proxy.size.width * 0.40, proxy.size.height - 6))
                HStack(spacing: 17) {
                    if wide {
                        LessonClock(lesson: lesson, color: color, active: active, now: now)
                            .frame(width: clockSide, height: clockSide)
                    }
                    VStack(alignment: .leading, spacing: wide ? 5 : 3) {
                        HStack(spacing: 5) {
                            if active {
                                WidgetLiveState(lesson: lesson)
                            } else {
                                Image(systemName: lesson.isExam ? "pencil.and.list.clipboard" :
                                        lesson.isMakeup ? "arrow.triangle.2.circlepath" : "arrow.up.right")
                                Text(lesson.isExam ? LocalizedStringKey("Exam") : "Up Next")
                            }
                            Spacer(minLength: 0)
                            if active && !wide {
                                Text(timerInterval: lesson.start...lesson.end, countsDown: true)
                                    .monospacedDigit().multilineTextAlignment(.trailing)
                            } else {
                                Text(lesson.start, format: .dateTime.month(.defaultDigits).day())
                                    .fontWeight(.medium)
                            }
                        }
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(color).widgetAccentable()
                        Spacer(minLength: 0)
                        Text(verbatim: lesson.name)
                            .font(.system(size: wide ? 24 : 20, weight: .bold))
                            .lineLimit(2).minimumScaleFactor(0.76).layoutPriority(1)
                        if !lesson.location.isEmpty {
                            HStack(spacing: 4) {
                                Image(systemName: "mappin.and.ellipse").imageScale(.small)
                                Text(verbatim: lesson.location)
                            }
                            .font(.system(size: wide ? 14 : 12, weight: .medium))
                            .foregroundStyle(ink.subdued).lineLimit(1).minimumScaleFactor(0.85)
                        }
                        Spacer(minLength: 0)
                        HStack(spacing: 6) {
                            Text(lesson.start, format: .dateTime.weekday(.abbreviated))
                            Text(verbatim: lesson.timeRange)
                        }
                        .font(.system(size: wide ? 12 : 13, weight: wide ? .medium : .semibold, design: .rounded))
                        .foregroundStyle(wide ? ink.subdued : Color.primary)
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                        if active && !wide { WidgetCourseProgress(lesson: lesson).padding(.top, 3) }
                    }
                    .padding(.top, wide ? 4 : 0)
                    .padding(.bottom, wide ? 13 : 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
                .privacySensitive()
            }
        } else {
            WidgetMessage(title: "Next Class", detail: "No upcoming classes.", symbol: "checkmark.circle")
        }
    }
}

private struct LessonClock: View {
    @Environment(\.timeZone) private var zone
    @Environment(\.deskInk) private var ink
    let lesson: WidgetClass
    let color: Color
    let active: Bool
    let now: Date

    private var countsToStart: Bool {
        now < lesson.start && ScheduleDate.calendar(in: zone).isDate(now, inSameDayAs: lesson.start)
    }

    var body: some View {
        let end = active ? lesson.end : lesson.start
        let countingDown = active || countsToStart
        let longTime = countingDown && end.timeIntervalSince(now) >= 3600
        ZStack {
            ClockScale(lesson: lesson, color: color, active: active)
            VStack(spacing: 0) {
                Text(active ? LocalizedStringKey("Remaining") : countsToStart ? "Starts in" : "Starts")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(ink.subdued)
                Group {
                    if countingDown {
                        Text(timerInterval: (active ? lesson.start : now)...end, countsDown: true)
                    } else {
                        Text(verbatim: ScheduleTime.format(lesson.startMinute))
                    }
                }
                .font(.system(size: longTime ? 31 : 43, weight: .semibold).width(.compressed))
                .monospacedDigit().multilineTextAlignment(.center)
                .lineLimit(1).minimumScaleFactor(0.58)
            }
            .padding(.horizontal, 15)
            // The short start label has less visual weight above the digits.
            .padding(.bottom, countingDown ? 11 : 14)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Each quarter carries fifteen marks. Clipping a live system timer to
/// the marks keeps the dial moving between WidgetKit timeline entries.
private struct ClockScale: View {
    let lesson: WidgetClass
    let color: Color
    let active: Bool

    var body: some View {
        GeometryReader { proxy in
            let radius = min(proxy.size.width, proxy.size.height) / 2
            let intervals = lesson.clockQuarters
            ZStack {
                ForEach(intervals.indices, id: \.self) { index in
                    Group {
                        if active {
                            LessonProgressFill(interval: intervals[index], color: color)
                                .frame(width: radius * sqrt(2), height: radius)
                                .rotationEffect(.degrees(45))
                        } else {
                            color.opacity(0.48)
                        }
                    }
                    .frame(width: radius, height: radius)
                    .clipShape(ClockMarks())
                    .offset(x: radius / 2, y: -radius / 2)
                    .rotationEffect(.degrees(Double(index) * 90 - 3))
                }
            }
            .frame(width: radius * 2, height: radius * 2)
        }
        .accessibilityHidden(true)
    }
}

private struct ClockMarks: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let radius = rect.width - 1.5
        // A half-step inset keeps each mark inside exactly one quadrant.
        for i in 0..<15 {
            let angle = (Double(i) + 0.5) * .pi / 30
            let length: CGFloat = i.isMultiple(of: 5) ? 7 : 3.5
            func position(_ distance: CGFloat) -> CGPoint {
                CGPoint(x: rect.minX + distance * sin(angle), y: rect.maxY - distance * cos(angle))
            }
            path.move(to: position(radius))
            path.addLine(to: position(radius - length))
        }
        return path.strokedPath(StrokeStyle(lineWidth: 1.65, lineCap: .round))
    }
}

struct OutlookWidgetView: View {
    @Environment(\.deskInk) private var ink
    let today: WidgetDay
    let tomorrow: WidgetDay
    let now: Date

    var body: some View {
        GeometryReader { proxy in
            let roomy = proxy.size.width >= 480
            HStack(spacing: roomy ? 18 : 11) {
                ForEach([today, tomorrow]) { day in
                    if day.date != today.date { Rectangle().fill(ink.hairline).frame(width: 1) }
                    Link(destination: WidgetDay.url(day.date)) {
                        TodayWidgetView(day: day, now: now, paired: true)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct TodayWidgetView: View {
    @Environment(\.deskInk) private var ink
    @Environment(\.timeZone) private var zone
    let day: WidgetDay
    let now: Date
    var paired = false

    var body: some View {
        GeometryReader { proxy in
            let narrow = proxy.size.width < 203
            let tall = proxy.size.height > 202
            let today = ScheduleDate.calendar(in: zone).isDate(day.date, inSameDayAs: now)
            let dateInk = today ? ink.calendar : ink.accent
            VStack(alignment: .leading, spacing: tall ? 13 : 8) {
                HStack(alignment: .center, spacing: 5) {
                    if paired {
                        Text(today ? LocalizedStringKey("Today") : "Tomorrow")
                            .foregroundStyle(dateInk).widgetAccentable()
                        Text(day.date, format: .dateTime.day().weekday(.abbreviated))
                            .font(.system(size: tall ? 15 : 11, weight: .medium))
                            .foregroundStyle(ink.subdued)
                    } else {
                        Text(day.date, format: .dateTime.weekday(.abbreviated))
                            .foregroundStyle(dateInk).widgetAccentable()
                        Text(day.date, format: .dateTime.month(.abbreviated).day())
                    }
                    Spacer(minLength: 0)
                    if !narrow {
                        if let active = day.activeClass(at: now) {
                            WidgetLiveState(lesson: active).foregroundStyle(ink.course(active))
                        } else if today && day.isFinished(at: now) {
                            Label("Finished", systemImage: "checkmark.circle").font(.caption.weight(.semibold))
                                .foregroundStyle(ink.subdued)
                        } else if let week = day.weekNumber {
                            Text("Week \(week)").font(.callout.weight(.medium)).foregroundStyle(ink.subdued)
                        }
                    }
                }
                .font(.system(size: tall ? 22 : narrow ? 14 : 16, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.8).lineLimit(1).accessibilityAddTraits(.isHeader)
                if day.classes.isEmpty {
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 6) {
                        Image(systemName: "sun.horizon.fill").font(.title).foregroundStyle(dateInk)
                            .widgetAccentable().accessibilityHidden(true)
                        if let holiday = day.holiday { Text(LocalizedStringKey(holiday.name)) }
                        else { Text("No classes") }
                    }
                    .font(.headline)
                    Spacer(minLength: 0)
                } else if narrow && today && day.isFinished(at: now) {
                    Label("Finished", systemImage: "checkmark.circle").font(.headline)
                        .foregroundStyle(ink.subdued).frame(maxHeight: .infinity)
                } else {
                    if tall { DayStrip(day: day, now: now).frame(height: 34) }
                    AgendaRows(day: day, now: now, narrow: narrow, tall: tall)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .privacySensitive()
        }
    }
}

private struct AgendaRows: View {
    @Environment(\.deskInk) private var ink
    let day: WidgetDay
    let now: Date
    let narrow: Bool
    let tall: Bool

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let spacing: CGFloat = tall ? 7 : 4
            let capacity = max(1, Int((height + spacing) / (tall ? 48 : 31)))
            let rows = day.visibleBands(maximumRows: capacity, columns: proxy.size.width >= 265 ? 2 : 1, at: now)
            let more = day.classCount - rows.reduce(0) { $0 + $1.items.count }
            let rowHeight = max(1, min(tall ? 74 : 54,
                (height - (more > 0 ? 15 : 0) + spacing) / CGFloat(max(1, rows.count)) - spacing))
            VStack(alignment: .leading, spacing: spacing) {
                ForEach(rows.indices, id: \.self) { index in
                    HStack(spacing: 6) {
                        ForEach(rows[index].items) { item in
                            entry(item, height: rowHeight, compact: narrow || rows[index].items.count > 1)
                        }
                    }
                    .frame(height: rowHeight)
                }
                if more > 0 {
                    Text("\(more) more").font(.caption).foregroundStyle(ink.subdued)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
    }

    private func entry(_ lesson: WidgetClass, height: CGFloat, compact: Bool) -> some View {
        let active = lesson.isInClass(at: now)
        let detail = height >= 39
        let color = ink.course(lesson)
        // The moving fill can pass behind any label, including the room.
        let timeInk: Color = active ? .primary : color
        let secondary: Color = active ? .primary.opacity(ink.contrast ? 1 : 0.81) : ink.subdued
        let strong = tall && !compact && height >= 47
        let inBreak = !active && lesson.start < now && lesson.end > now
        let resume = inBreak ? lesson.teachingIntervals.first { $0.start > now }?.start : nil
        return HStack(spacing: compact ? 8 : 13) {
            VStack(alignment: .leading, spacing: 2) {
                if let resume { Text(resume, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute()) }
                else { Text(verbatim: ScheduleTime.format(lesson.startMinute)) }
                if detail {
                    Text(verbatim: ScheduleTime.format(lesson.endMinute))
                        .font(.system(size: strong ? 12 : 10, weight: .medium, design: .rounded))
                        .foregroundStyle(secondary)
                }
            }
            .font(.system(size: strong ? 17 : compact ? 12 : 14, weight: .semibold, design: .rounded))
            .monospacedDigit().lineLimit(1).fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(timeInk).widgetAccentable()
            VStack(alignment: .leading, spacing: strong ? 3 : 1) {
                HStack(spacing: 3) {
                    WidgetEventSymbol(lesson: lesson)
                    Text(verbatim: lesson.name).fontWeight(.semibold)
                }
                .font(.system(size: strong ? 16 : compact ? 12 : 13))
                if detail && !lesson.location.isEmpty {
                    Text(verbatim: lesson.location).font(.system(size: strong ? 12 : 10))
                        .foregroundStyle(secondary)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.86).layoutPriority(1)
            Spacer(minLength: 0)
            if !detail && !compact && !lesson.location.isEmpty {
                Text(verbatim: lesson.location).font(.callout).foregroundStyle(secondary).lineLimit(1)
            } else if active && !compact && detail {
                Text(timerInterval: lesson.start...lesson.end, countsDown: true)
                    .font(.system(size: strong ? 18 : 14, weight: .medium).width(.condensed)).monospacedDigit()
                    .multilineTextAlignment(.trailing).foregroundStyle(timeInk).frame(width: strong ? 74 : 59)
                    .minimumScaleFactor(0.75).lineLimit(1).widgetAccentable()
            }
        }
        .padding(.horizontal, compact ? 6 : 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background {
            if active {
                LessonProgressFill(interval: lesson.start...lesson.end, color: color)
                    .opacity(ink.dark ? 0.27 : 0.20)
                    .clipShape(.rect(cornerRadius: tall ? 13 : 9, style: .continuous))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lesson.spoken(at: now))
    }
}

/// The horizontal strip shows actual clock positions without stacking collisions.
private struct DayStrip: View {
    @Environment(\.deskInk) private var ink
    let day: WidgetDay
    let now: Date

    var body: some View {
        let start = min(8, (day.classes.first?.startMinute ?? 480) / 60)
        let end = max(20, ((day.classes.map(\.endMinute).max() ?? 1200) + 59) / 60)
        VStack(spacing: 4) {
            GeometryReader { proxy in
                let unit = proxy.size.width / CGFloat((end - start) * 60)
                ZStack(alignment: .leading) {
                    Capsule().fill(ink.hairline)
                    ForEach(day.classes.timeBands, id: \.lowerBound) { band in
                        let group = day.classes[band]
                        let front = group.first { $0.isInClass(at: now) && $0.isExam }
                            ?? group.first { $0.isInClass(at: now) } ?? day.classes[band.lowerBound]
                        let minute = day.classes[band.lowerBound].startMinute
                        let finish = group.map(\.endMinute).max() ?? front.endMinute
                        Capsule().fill(ink.course(front)).widgetAccentable()
                            .frame(width: max(1, CGFloat(finish - minute) * unit))
                            .offset(x: CGFloat(minute - start * 60) * unit)
                    }
                }
            }
            .frame(height: 9)
            TimeScale(start: start, end: end, ticks: 5, compact: false)
            .font(.system(size: 10, weight: .medium, design: .rounded)).monospacedDigit().foregroundStyle(ink.subdued)
        }
        .accessibilityHidden(true)
    }
}
