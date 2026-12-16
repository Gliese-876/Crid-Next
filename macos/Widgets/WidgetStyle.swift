import SwiftUI
import WidgetKit

/// In clear and tinted appearances the system replaces the entire surface.
struct WidgetSurface: View {
    let mode: ScheduleWidgetMode
    let entry: ScheduleWidgetEntry
    let dark: Bool

    private var hue: Color {
        if case .next(let state) = entry.content, let item = state.lesson {
            return Color(widgetRGB: item.tone(dark: dark, active: false).base)
        }
        switch mode {
        case .exam: return .orange
        case .free: return .mint
        case .weeklyProgress: return .indigo
        case .month: return .pink
        default: return .blue
        }
    }

    var body: some View {
        let vivid = mode == .next || mode == .weeklyProgress || mode == .exam
        ZStack {
            Color(widgetRGB: dark ? 0x191B20 : 0xFAFBFE)
            LinearGradient(colors: [hue.opacity(vivid ? 0.14 : 0.035), .clear],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [hue.opacity(vivid ? 0.24 : 0.09), .clear],
                           center: .topTrailing, startRadius: 0, endRadius: vivid ? 195 : 260)
        }
    }
}

struct DeskInk {
    let full: Bool
    let dark: Bool
    let contrast: Bool

    var accent: Color { color(0x0064D9, 0x6FB6FF) }
    var calendar: Color { color(0xCF3546, 0xFF828B) }
    var free: Color { color(0x007961, 0x67E4C5) }
    var exam: Color { color(0xAD4E06, 0xFFB463) }
    var iris: Color { color(0x6046CB, 0xBAAAFF) }
    var subdued: Color { .primary.opacity(contrast ? 0.84 : 0.64) }
    var hairline: Color { .primary.opacity(contrast ? 0.32 : 0.11) }

    func color(_ light: UInt32, _ night: UInt32) -> Color {
        full ? Color(widgetRGB: dark ? night : light) : .primary
    }

    func course(_ item: WidgetClass) -> Color {
        guard full else { return .primary }
        let tone = item.tone(dark: dark, active: true)
        return Color(widgetRGB: contrast ? item.tone(dark: dark, active: false).ink : tone.fill)
    }
}

private struct DeskInkKey: EnvironmentKey {
    static let defaultValue = DeskInk(full: true, dark: false, contrast: false)
}

extension EnvironmentValues {
    var deskInk: DeskInk {
        get { self[DeskInkKey.self] }
        set { self[DeskInkKey.self] = newValue }
    }
}

struct DeskRing: View {
    let fraction: Double
    let color: Color
    let width: CGFloat
    var endColor: Color?

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.16), lineWidth: width)
            if fraction > 0 {
                Circle().trim(from: 0, to: min(1, fraction))
                    .stroke(AngularGradient(colors: [color, endColor ?? color], center: .center),
                            style: StrokeStyle(lineWidth: width, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .widgetAccentable()
            }
        }
        .padding(width / 2)
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

struct WidgetEvent<Content: View>: View {
    @Environment(\.deskInk) private var ink
    let lesson: WidgetClass
    let now: Date
    let inset: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        let active = lesson.isInClass(at: now)
        let tone = lesson.tone(dark: ink.dark, active: active)
        let color = ink.course(lesson)
        let foreground = ink.full ? Color(widgetRGB: tone.ink) : .primary
        let radius = min(11, inset + 4)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, inset)
            .foregroundStyle(foreground)
            .background {
                if active && ink.full {
                    shape.fill(Color(widgetRGB: tone.fill))
                } else {
                    shape.fill(color.opacity(active ? 0.22 : ink.full ? 0.135 : 0.075))
                }
            }
            .overlay(shape.strokeBorder((active ? foreground : color).opacity(ink.contrast ? 0.48 : 0.12), lineWidth: 0.6))
            .widgetAccentable(active)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(lesson.spoken(at: now))
            .privacySensitive()
    }
}

/// WidgetKit animates a timer in the foreground. Archiving it as a mask
/// loses the elapsed fraction, so clip the live view to the desired shape.
struct LessonProgressFill: View {
    @Environment(\.deskInk) private var ink
    let interval: ClosedRange<Date>
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            ProgressView(timerInterval: interval, countsDown: false)
                .progressViewStyle(.linear)
                .labelsHidden()
                .controlSize(.mini)
                .tint(ink.dark ? .white : color)
                .colorMultiply(ink.dark ? color : .white)
                .scaleEffect(x: 1, y: max(1, proxy.size.height / 2))
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .widgetAccentable()
        .accessibilityHidden(true)
    }
}

struct WidgetCourseProgress: View {
    @Environment(\.deskInk) private var ink
    let lesson: WidgetClass

    var body: some View {
        let color = ink.course(lesson)
        LessonProgressFill(interval: lesson.start...lesson.end, color: color)
            .frame(height: 3).clipShape(.capsule)
    }
}

struct WidgetLiveState: View {
    let lesson: WidgetClass

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: lesson.isExam ? "pencil.and.list.clipboard" : "waveform")
                .accessibilityHidden(true)
            Text(lesson.isExam ? LocalizedStringKey("In Progress") : "In Class")
        }
        .font(.system(size: 11, weight: .semibold)).lineLimit(1)
        .widgetAccentable()
    }
}

struct WeekTitle: View {
    @Environment(\.deskInk) private var ink
    let week: WidgetWeek
    let now: Date

    var body: some View {
        let progress = week.classTime.progress(at: now)
        HStack(spacing: 7) {
            DeskRing(fraction: progress.fraction, color: ink.accent, width: 3, endColor: ink.iris)
                .frame(width: 21, height: 21)
                .accessibilityHidden(false)
                .accessibilityLabel(Text("Weekly Progress"))
                .accessibilityValue(Text(verbatim: "\(progress.percent)%"))
            if let number = week.number { Text("Week \(number)") }
            else { Text("Week Timetable") }
        }
        .font(.system(size: 17, weight: .bold, design: .rounded))
        .lineLimit(1).fixedSize().accessibilityAddTraits(.isHeader)
    }
}

struct WeekRange: View {
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var zone
    let week: WidgetWeek

    var body: some View {
        if let start = week.days.first?.date, let end = week.days.last?.date {
            let format = Date.IntervalFormatStyle(locale: locale, timeZone: zone).month(.abbreviated).day()
            Text(verbatim: (start..<end).formatted(format)).font(.callout.weight(.medium))
                .lineLimit(1).minimumScaleFactor(0.85).foregroundStyle(.secondary)
        }
    }
}

struct TimeScale: View {
    let start: Int
    let end: Int
    let ticks: Int
    let compact: Bool

    var body: some View {
        GeometryReader { proxy in
            ForEach(0..<ticks, id: \.self) { index in
                let fraction = CGFloat(index) / CGFloat(ticks - 1)
                let hour = start + Int((fraction * CGFloat(end - start)).rounded())
                let x = CGFloat(hour - start) * proxy.size.width / CGFloat(end - start)
                let inset: CGFloat = compact ? 7 : 14
                Text(verbatim: compact ? String(format: "%02d", hour) : ScheduleTime.format(hour * 60))
                    .fixedSize().position(x: max(inset, min(proxy.size.width - inset, x)), y: 7)
            }
        }
        .frame(height: 14)
    }
}
