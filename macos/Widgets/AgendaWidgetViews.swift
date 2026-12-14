import SwiftUI
import WidgetKit

struct TodayWidgetView: View {
    let day: WidgetDay
    let now: Date

    var body: some View {
        if let holiday = day.holiday, day.classes.isEmpty {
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
                    if let active = day.activeClass(at: now) {
                        WidgetBadge(title: active.isExam ? "In Progress" : "In Class")
                            .fixedSize()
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
                    let columns = min(cells, 2)
                    let maximumHeight: CGFloat = cells == 1 ? 96 : 54
                    let cellHeight = max(0, min(maximumHeight, (proxy.size.height + spacing) / CGFloat(rowsPerColumn) - spacing))
                    HStack(alignment: .top, spacing: 6) {
                        ForEach(0..<columns, id: \.self) { column in
                            VStack(spacing: spacing) {
                                ForEach(0..<rowsPerColumn, id: \.self) { row in
                                    let index = column * rowsPerColumn + row
                                    if visible.indices.contains(index) {
                                        classCard(visible[index], expanded: cells == 1 && cellHeight >= 72)
                                            .frame(height: cellHeight)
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

    private func classCard(_ lesson: WidgetClass, expanded: Bool) -> some View {
        let ongoing = lesson.isInClass(at: now)
        return WidgetCourseCard(lesson: lesson, isInClass: ongoing, inset: expanded ? 10 : 5) {
            VStack(alignment: .leading, spacing: expanded ? 4 : 1) {
                Text(verbatim: lesson.name)
                    .font(.system(size: expanded ? 18 : 11, weight: ongoing ? .bold : .semibold))
                    .lineLimit(expanded ? 2 : 1)
                HStack(spacing: 4) {
                    Text(verbatim: lesson.timeRange)
                        .monospacedDigit()
                        .fixedSize()
                    if !lesson.location.isEmpty {
                        Text(verbatim: lesson.location)
                            .lineLimit(1)
                    }
                }
                .font(.system(size: expanded ? 13 : 9))
                .foregroundStyle(ongoing ? Color.primary : .secondary)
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
                Label {
                    if lesson.isExam {
                        Text(state.isInClass ? LocalizedStringKey("In Progress") : "Up Next")
                    } else {
                        Text(state.isInClass ? LocalizedStringKey("In Class") : "Next Class")
                    }
                } icon: {
                    if lesson.isExam || lesson.isMakeup {
                        WidgetEventBadge(exam: lesson.isExam)
                    } else {
                        Image(systemName: state.isInClass ? "book.fill" : "arrow.right.circle.fill")
                            .widgetAccentable()
                    }
                }
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)

                Spacer(minLength: 1)

                Text(verbatim: lesson.name)
                    .font(.system(size: family == .systemSmall ? 18 : 23, weight: .semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .privacySensitive()

                Spacer(minLength: 1)

                details(for: lesson)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .privacySensitive()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(alignment: .topTrailing) {
                if lesson.isExam { WidgetExamDots().frame(width: 55, height: 36) }
            }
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
