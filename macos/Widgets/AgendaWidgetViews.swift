import SwiftUI
import WidgetKit

struct TodayWidgetView: View {
    let day: WidgetDay
    let now: Date

    var body: some View {
        if let holiday = day.holiday {
            WidgetMessage(title: "Day Off", detail: LocalizedStringKey(holiday.name), symbol: "moon.zzz")
        } else if day.classCount == 0 {
            WidgetMessage(title: "Today's Classes", detail: "No classes scheduled today.", symbol: "calendar")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Label("Today's Classes", systemImage: "list.bullet")
                        .font(.headline)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 5)
                    if day.classes.contains(where: { $0.isInClass(at: now) }) {
                        InClassBadge().widgetAccentable()
                    }
                    Text(day.date, format: .dateTime.month(.abbreviated).day())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                GeometryReader { proxy in
                    let spacing: CGFloat = 4
                    let rows = max(1, Int((proxy.size.height + spacing) / (26 + spacing)))
                    let cells = min(2 * rows, day.classCount)
                    let visible = day.visibleClasses(maximum: day.classCount > cells ? cells - 1 : cells, at: now)
                    let remaining = day.classCount - visible.count
                    let rowsPerColumn = (cells + 1) / 2
                    let cellHeight = max(0, min(52, (proxy.size.height + spacing) / CGFloat(rowsPerColumn) - spacing))
                    HStack(alignment: .top, spacing: 6) {
                        ForEach(0..<2) { column in
                            VStack(spacing: spacing) {
                                ForEach(0..<rowsPerColumn, id: \.self) { row in
                                    let index = column * rowsPerColumn + row
                                    if visible.indices.contains(index) {
                                        classCard(visible[index], roomy: cellHeight >= 39).frame(height: cellHeight)
                                    } else if index == visible.count, remaining > 0 {
                                        Text("\(remaining) more")
                                            .font(.caption.weight(.medium))
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.leading, 5)
                                            .frame(height: cellHeight)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func classCard(_ lesson: WidgetClass, roomy: Bool) -> some View {
        let active = lesson.isInClass(at: now)
        return WidgetCourseCard(lesson: lesson, isInClass: active) {
            VStack(alignment: .leading, spacing: roomy ? 3 : 1) {
                Text(verbatim: lesson.name)
                    .font(.system(size: roomy ? 12 : 11, weight: active ? .bold : .semibold))
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(verbatim: lesson.timeRange)
                        .font(.system(size: roomy ? 10 : 9).monospacedDigit())
                        .fixedSize()
                    if !lesson.location.isEmpty {
                        Text(verbatim: lesson.location)
                            .font(.system(size: roomy ? 10 : 9))
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(active ? Color.primary : Color.secondary)
            }
        }
    }
}

struct NextClassWidgetView: View {
    @Environment(\.widgetFamily) private var family

    let state: NextClassState

    var body: some View {
        if let lesson = state.lesson {
            VStack(alignment: .leading, spacing: 4) {
                Group {
                    if state.isInClass {
                        InClassBadge().widgetAccentable()
                    } else {
                        Label("Next Class", systemImage: "arrow.right.circle.fill")
                            .widgetAccentable()
                    }
                }
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)

                Spacer(minLength: 1)

                Text(verbatim: lesson.name)
                    .font(.system(size: family == .systemSmall ? 18 : 23, weight: state.isInClass ? .bold : .semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .privacySensitive()

                Spacer(minLength: 1)

                details(for: lesson)
                    .font(.caption)
                    .foregroundStyle(state.isInClass ? Color.primary : Color.secondary)
                    .privacySensitive()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            WidgetMessage(title: "Next Class", detail: "No upcoming classes.", symbol: "calendar")
        }
    }

    private func details(for lesson: WidgetClass) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) {
                date(lesson)
                times(lesson)
                if !lesson.location.isEmpty {
                    Text(verbatim: lesson.location).lineLimit(1)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                date(lesson)
                times(lesson)
                if !lesson.location.isEmpty {
                    Text(verbatim: lesson.location).lineLimit(1)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func date(_ lesson: WidgetClass) -> some View {
        Text(lesson.start, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
            .lineLimit(1)
    }

    private func times(_ lesson: WidgetClass) -> some View {
        Text(verbatim: lesson.timeRange).monospacedDigit()
    }
}
