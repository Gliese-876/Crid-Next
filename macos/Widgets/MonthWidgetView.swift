import SwiftUI
import WidgetKit

struct MonthWidgetView: View {
    @Environment(\.deskInk) private var ink
    @Environment(\.timeZone) private var zone
    let page: WidgetMonth
    let now: Date

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width > 460
            HStack(spacing: 18) {
                VStack(spacing: 9) {
                    heading(wide: wide)
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { index in
                            let day = page.days[(index + 7 - page.leadingBlanks) % 7]
                            Text(day.date, format: .dateTime.weekday(.abbreviated))
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(ink.subdued)
                    VStack(spacing: 1) {
                        ForEach(0..<page.rows, id: \.self) { row in
                            HStack(spacing: 0) {
                                ForEach(0..<7, id: \.self) { column in
                                    let i = row * 7 + column - page.leadingBlanks
                                    if page.days.indices.contains(i) {
                                        cell(page.days[i], wide: wide)
                                    } else {
                                        Color.clear.frame(maxWidth: .infinity)
                                    }
                                }
                            }
                        }
                    }
                    .privacySensitive()
                }
                .frame(maxWidth: .infinity)
                if wide {
                    Rectangle().fill(ink.hairline).frame(width: 1)
                    Link(destination: WidgetDay.url(page.selected.date)) {
                        TodayWidgetView(day: page.selected, now: now)
                            .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func heading(wide: Bool) -> some View {
        HStack(spacing: 6) {
            Text(page.selected.date, format: .dateTime.month(.wide).year())
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.72)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 1)
            HStack(spacing: 0) {
                Button(intent: BrowseMonth(date: page.previous, wide: wide)) {
                    Image(systemName: "chevron.left").frame(width: 27, height: 25)
                }
                .accessibilityLabel(Text("Previous Month"))
                Button(intent: BrowseMonth(date: nil, wide: wide)) {
                    Text("Today").fontWeight(.semibold).lineLimit(1).padding(.horizontal, 5).frame(height: 25)
                }
                .accessibilityLabel(Text("Back to Today"))
                Button(intent: BrowseMonth(date: page.next, wide: wide)) {
                    Image(systemName: "chevron.right").frame(width: 27, height: 25)
                }
                .accessibilityLabel(Text("Next Month"))
            }
            .font(.system(size: 12, weight: .medium))
            .buttonStyle(.plain).foregroundStyle(ink.accent)
            .background(ink.accent.opacity(0.07), in: .capsule)
            .glassEffect(ink.full ? .regular : .identity, in: .capsule)
            .widgetAccentable()
        }
    }

    @ViewBuilder
    private func cell(_ day: WidgetMonth.Day, wide: Bool) -> some View {
        if wide {
            Button(intent: BrowseMonth(date: day.date, wide: true)) {
                label(day, selected: day.date == page.selected.date)
            }
            .buttonStyle(.plain)
        } else {
            Link(destination: WidgetDay.url(day.date)) { label(day, selected: false) }
                .buttonStyle(.plain)
        }
    }

    private func label(_ day: WidgetMonth.Day, selected: Bool) -> some View {
        let current = ScheduleDate.calendar(in: zone).isDate(day.date, inSameDayAs: now)
        let accent = current ? ink.calendar : ink.accent
        let size: CGFloat = page.rows == 6 ? 23 : 26
        return VStack(spacing: 1) {
            Text(verbatim: String(ScheduleDate.calendar(in: zone).component(.day, from: day.date)))
                .font(.system(size: 15, weight: current || selected ? .bold : .medium, design: .rounded))
                .foregroundStyle(current || selected ? accent : .primary)
                .frame(width: size, height: size)
                .background(accent.opacity(selected || current ? 0.16 : 0), in: .circle)
                .overlay {
                    if selected { Circle().strokeBorder(accent, lineWidth: 1.5) }
                }
            HStack(spacing: 2) {
                if day.hasExam {
                    Rectangle().fill(ink.exam).frame(width: 4.5, height: 4.5).rotationEffect(.degrees(45))
                }
                ForEach(0..<min(3, max(0, day.count - (day.hasExam ? 1 : 0))), id: \.self) { _ in
                    Circle().fill(ink.accent.opacity(0.73)).frame(width: 4, height: 4)
                }
            }
            .frame(height: 6).widgetAccentable()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .widgetAccentable(current || selected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(day.date, format: .dateTime.month().day().weekday()))
        .accessibilityValue(day.hasExam ? Text("\(day.count) events, including an exam") : Text("\(day.count) events"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
