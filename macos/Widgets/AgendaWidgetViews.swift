import SwiftUI
import WidgetKit

struct TodayWidgetView: View {
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.colorScheme) private var scheme
    let day: WidgetDay
    let now: Date

    var body: some View {
        if let holiday = day.holiday, day.classes.isEmpty {
            WidgetMessage(title: "Day Off", detail: LocalizedStringKey(holiday.name), symbol: "moon.zzz.fill")
        } else if day.classCount == 0 {
            WidgetMessage(title: "Today's Classes", detail: "No classes scheduled today.", symbol: "sun.horizon.fill")
        } else if day.isFinished(at: now) {
            let title: LocalizedStringKey = day.classes.contains(where: \.isExam)
                ? "Today’s events have ended" : "Today’s classes have ended"
            VStack(alignment: .leading, spacing: 8) {
                Text(day.date, format: .dateTime.month(.abbreviated).day().weekday(.abbreviated))
                    .font(.headline).foregroundStyle(.secondary)
                Label(title, systemImage: "checkmark.circle")
                    .font(.title3.weight(.semibold))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(day.date, format: .dateTime.month(.abbreviated).day().weekday(.abbreviated))
                        .font(.headline).lineLimit(1).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 5)
                    if let active = day.activeClass(at: now) { WidgetLiveState(lesson: active) }
                    else if let week = day.weekNumber {
                        Text("Week \(week)").font(.callout.weight(.medium)).foregroundStyle(.secondary).widgetAccentable()
                    }
                }
                GeometryReader { geometry in
                    let height = geometry.size.height
                    let capacity = max(1, Int((height + 4) / 34))
                    let more = max(0, day.classCount - capacity)
                    let rows = day.visibleClasses(maximum: capacity, at: now)
                    let spacing: CGFloat = 4
                    let rowHeight = min(68, max(20, (height - (more == 0 ? 0 : 16) + spacing) / CGFloat(rows.count) - spacing))
                    VStack(alignment: .leading, spacing: spacing) {
                        ForEach(rows) { lesson in
                            row(lesson, large: rowHeight >= 42).frame(height: rowHeight)
                        }
                        if more > 0 {
                            Text("\(more) more").font(.caption).foregroundStyle(.secondary).padding(.leading, 8)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func row(_ lesson: WidgetClass, large: Bool) -> some View {
        let active = lesson.isInClass(at: now)
        let tone = lesson.tone(dark: scheme == .dark, active: active)
        return HStack(spacing: 9) {
            VStack(alignment: .trailing, spacing: 1) {
                Text(ScheduleTime.format(lesson.startMinute)).font(.callout.weight(.semibold))
                if large { Text(ScheduleTime.format(lesson.endMinute)).font(.caption).opacity(0.82) }
            }
            .monospacedDigit().frame(width: 44, alignment: .trailing)
            HStack(alignment: .firstLineInk, spacing: 9) {
                if lesson.isExam || lesson.isMakeup { WidgetEventSymbol(lesson: lesson).frame(width: 14) }
                else {
                    Circle().fill(mode != .fullColor ? Color.primary : Color(widgetRGB: active ? tone.ink : tone.base))
                        .frame(width: 7, height: 7).frame(width: 14).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: lesson.name).font(.body.weight(.semibold)).lineLimit(1).layoutPriority(1)
                        .firstLineInk(lesson.name, weight: .semibold)
                    if large && !lesson.location.isEmpty { Text(lesson.location).font(.caption).lineLimit(1).opacity(0.82) }
                }
            }
            Spacer(minLength: 2)
            if !large && !lesson.location.isEmpty { Text(lesson.location).font(.caption).lineLimit(1).opacity(0.8) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .foregroundStyle(active && mode == .fullColor ? Color(widgetRGB: tone.ink) : Color.primary)
        .background {
            if active {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(mode == .fullColor ? Color(widgetRGB: tone.fill) : Color.primary.opacity(0.20))
            }
        }
        .widgetAccentable(active)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lesson.spoken(at: now))
        .privacySensitive()
    }
}

struct NextClassWidgetView: View {
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.showsWidgetContainerBackground) private var backed
    @Environment(\.colorScheme) private var scheme
    let state: NextClassState

    var body: some View {
        if let lesson = state.lesson {
            let tone = lesson.tone(dark: scheme == .dark, active: state.isInClass)
            let ink = mode == .fullColor && backed ? Color(widgetRGB: tone.ink) : Color.primary
            GeometryReader { geometry in
                let wide = geometry.size.width > 235
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        if state.isInClass { WidgetLiveState(lesson: lesson) }
                        else { Text("Up Next").font(.caption.weight(.semibold)).widgetAccentable() }
                        Spacer(minLength: 0)
                        if wide {
                            Text(lesson.start, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                                .font(.caption).lineLimit(1).opacity(0.8)
                        } else if state.isInClass && !lesson.isExam && !lesson.isMakeup {
                            HStack(spacing: 2) {
                                Image(systemName: "timer").imageScale(.small)
                                Text(timerInterval: lesson.start...lesson.end, countsDown: true)
                                    .monospacedDigit().multilineTextAlignment(.trailing)
                            }
                            .font(.caption).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        WidgetEventSymbol(lesson: lesson)
                    }
                    .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    Text(verbatim: lesson.name)
                        .font(.system(size: wide ? 23 : 19, weight: .semibold))
                        .lineLimit(2).minimumScaleFactor(0.8).privacySensitive()
                    if !lesson.location.isEmpty {
                        Text(verbatim: lesson.location).font(.callout).lineLimit(1).privacySensitive()
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 5) {
                        if !wide {
                            Text(lesson.start, format: .dateTime.weekday(.abbreviated))
                                .lineLimit(1).minimumScaleFactor(0.8)
                        }
                        WidgetTime(lesson: lesson).layoutPriority(1)
                    }
                    .font(.system(size: wide ? 14 : 11, weight: .medium))
                    .opacity(0.88).privacySensitive()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .foregroundStyle(ink)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(lesson.spoken(active: state.isInClass))
            }
        } else {
            WidgetMessage(title: "Next Class", detail: "No upcoming classes.", symbol: "checkmark.circle")
        }
    }
}
