import AppKit
import SwiftUI

struct WeekBoard: View {
    let timetable: SavedTimetable
    let engine: ScheduleEngine
    let viewingDate: Date
    let today: Date
    let previous: () -> Void
    let goToToday: () -> Void
    let next: () -> Void
    let editCourse: (Int) -> Void

    @State private var openedDay: Date?
    private let axisWidth: CGFloat = 54
    private let topPadding: CGFloat = 12

    var body: some View {
        let first = engine.weekStart(containing: viewingDate)
        let days = (0..<7).compactMap { offset -> BoardDay? in
            guard let date = engine.calendar.date(byAdding: .day, value: offset, to: first) else { return nil }
            return BoardDay(date: date, week: engine.weekNumber(on: date),
                            isToday: engine.calendar.isDate(date, inSameDayAs: today), lessons: engine.lessons(on: date))
        }
        VStack(spacing: 0) {
            heading(days)
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 16)
            HStack(spacing: 0) {
                Spacer().frame(width: axisWidth)
                ForEach(days) { day in dayHeader(day) }
            }
            .padding(.trailing, 14)
            Divider()
            timeline(days)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .background {
            WeekSwipeView { offset in
                if offset > 0 { next() }
                else { previous() }
            }
            .accessibilityHidden(true)
        }
        .onChange(of: first) { openedDay = nil }
    }

    private func heading(_ days: [BoardDay]) -> some View {
        let week = days.compactMap(\.week).first
        let first = days.first?.date ?? viewingDate
        let last = days.last?.date ?? viewingDate
        return HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Group {
                    if let week { Text("Week \(week)") }
                    else { Text("Outside the Teaching Term") }
                }
                .font(.system(size: 28, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
                Text("\(first, format: .dateTime.month(.abbreviated).day()) – \(last, format: .dateTime.year().month(.abbreviated).day())")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 10) {
                Button(action: goToToday) {
                    Text("Today")
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 5)
                }
                .help("Go to Today")
                .buttonStyle(.glass)
                .controlSize(.large)
                HStack(spacing: 2) {
                    weekArrow("chevron.left", title: "Previous Week", action: previous)
                    weekArrow("chevron.right", title: "Next Week", action: next)
                }
                .padding(3)
                .buttonStyle(.plain)
                .glassEffect(.regular, in: .capsule)
            }
        }
    }

    private func weekArrow(_ symbol: String, title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 34, height: 28)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(title))
        .help(Text(title))
    }

    private func dayHeader(_ day: BoardDay) -> some View {
        Button {
            openedDay = day.date
        } label: {
            VStack(spacing: 4) {
                Text(day.date, format: .dateTime.weekday(.abbreviated))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(day.isToday ? Color.accentColor : Color.secondary)
                Text(day.date, format: .dateTime.day())
                    .font(.system(size: 17, weight: day.isToday ? .bold : .medium).monospacedDigit())
                    .foregroundStyle(day.isToday ? Color.accentColor : Color.primary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 49)
            .background {
                if day.isToday { Capsule().fill(Color.accentColor.opacity(0.13)).frame(width: 54) }
            }
            .contentShape(Rectangle())
            .opacity(day.week == nil && !day.isToday ? 0.58 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(day.date, format: .dateTime.weekday(.wide).month().day()))
        .accessibilityHint("Shows all courses for this day")
        .popover(isPresented: Binding(get: { openedDay == day.date },
                                      set: { if !$0 && openedDay == day.date { openedDay = nil } }),
                 arrowEdge: .bottom) {
            dayDetails(day)
        }
    }

    private func timeline(_ days: [BoardDay]) -> some View {
        let earliest = days.compactMap { $0.lessons.first?.startMinute }.min() ?? 8 * 60
        let latest = days.compactMap { $0.lessons.map(\.endMinute).max() }.max() ?? 18 * 60
        let start = min(8 * 60, earliest / 60 * 60)
        let end = max(18 * 60, (latest + 59) / 60 * 60)
        return GeometryReader { viewport in
            let scale = max(0.73, (viewport.size.height - 2 * topPadding) / CGFloat(end - start))
            let height = CGFloat(end - start) * scale + 2 * topPadding
            ScrollView {
                HStack(spacing: 0) {
                    hourLabels(from: start, through: end, scale: scale)
                        .frame(width: axisWidth)
                    ForEach(days) { day in
                        dayColumn(day, from: start, scale: scale, height: height)
                    }
                }
                .frame(height: height)
                .padding(.trailing, 14)
                .background(alignment: .topLeading) {
                    Rectangle().fill(.clear)
                        .overlay(alignment: .top) {
                            hourLines(from: start, through: end, scale: scale)
                                .padding(.leading, axisWidth)
                                .padding(.trailing, 14)
                        }
                }
                .overlay(alignment: .top) {
                    if days.allSatisfy({ $0.lessons.isEmpty }) {
                        emptyWeek
                            .padding(.top, 65)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
    }

    private func hourLabels(from start: Int, through end: Int, scale: CGFloat) -> some View {
        Color.clear.overlay(alignment: .topTrailing) {
            ForEach(Array(stride(from: start, through: end, by: 60)), id: \.self) { minute in
                Text(ScheduleTime.format(minute))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .padding(.trailing, 8)
                    .offset(y: topPadding + CGFloat(minute - start) * scale - 6)
            }
        }
        .accessibilityHidden(true)
    }

    private func hourLines(from start: Int, through end: Int, scale: CGFloat) -> some View {
        ZStack(alignment: .top) {
            ForEach(Array(stride(from: start, through: end, by: 60)), id: \.self) { minute in
                Rectangle()
                    .fill(Color(nsColor: .separatorColor).opacity(0.55))
                    .frame(height: 0.5)
                    .offset(y: topPadding + CGFloat(minute - start) * scale)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func dayColumn(_ day: BoardDay, from start: Int, scale: CGFloat, height: CGFloat) -> some View {
        GeometryReader { column in
            let placements = LessonPlacement.place(day.lessons, minimumMinutes: Int(ceil(23 / scale)))
            ForEach(placements) { placement in
                let lesson = placement.lesson
                let laneWidth = max(1, (column.size.width - 7) / CGFloat(placement.lanes))
                let width = max(1, laneWidth - 3)
                let cardHeight = min(height - topPadding - CGFloat(lesson.startMinute - start) * scale,
                                     max(22, CGFloat(lesson.endMinute - lesson.startMinute) * scale - 2))
                Button {
                    editCourse(lesson.courseIndex)
                } label: {
                    CourseTile(lesson: lesson, width: width, height: max(1, cardHeight))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(lesson.courseName))
                .accessibilityValue(Text(lessonAccessibility(lesson)))
                .help(lessonAccessibility(lesson))
                .offset(x: 4 + CGFloat(placement.lane) * laneWidth,
                        y: topPadding + CGFloat(lesson.startMinute - start) * scale + 1)
            }
        }
        .background(day.isToday ? Color.accentColor.opacity(0.045) : Color.clear)
        .overlay(alignment: .leading) {
            Rectangle().fill(Color(nsColor: .separatorColor).opacity(0.55)).frame(width: 0.5)
                .allowsHitTesting(false)
        }
    }

    private var emptyWeek: some View {
        Group {
            if timetable.plan.courses.isEmpty {
                Label("Add a course or import a timetable", systemImage: "calendar.badge.plus")
            } else {
                Label("No classes this week", systemImage: "calendar")
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: .capsule)
    }

    private func dayDetails(_ day: BoardDay) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(day.date, format: .dateTime.weekday(.wide).month().day())
                .font(.headline)
            if day.lessons.isEmpty {
                Text("No classes").foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVStack(spacing: 7) {
                        ForEach(day.lessons, id: \.position) { lesson in
                            Button {
                                openedDay = nil
                                editCourse(lesson.courseIndex)
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 9) {
                                    Circle().fill(CourseColor.tint(lesson.color, position: lesson.courseIndex))
                                        .frame(width: 6, height: 6)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(lesson.courseName).fontWeight(.medium)
                                        Text(lessonAccessibility(lesson))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(height: min(CGFloat(day.lessons.count) * 52, 290))
            }
        }
        .padding(14)
        .frame(width: 290, alignment: .leading)
    }
}

private struct BoardDay: Identifiable {
    let date: Date
    let week: Int?
    let isToday: Bool
    let lessons: [ScheduledLesson]

    var id: Date { date }
}

private struct LessonPosition: Hashable {
    let course: Int
    let lesson: Int
}

private extension ScheduledLesson {
    var position: LessonPosition { LessonPosition(course: courseIndex, lesson: lessonIndex) }

    var timeRange: String {
        "\(ScheduleTime.format(startMinute))–\(ScheduleTime.format(endMinute))"
    }
}

private func lessonAccessibility(_ lesson: ScheduledLesson) -> String {
    [lesson.timeRange, lesson.lesson.location, lesson.lesson.teacher].filter { !$0.isEmpty }.joined(separator: ", ")
}

private struct LessonPlacement: Identifiable {
    let lesson: ScheduledLesson
    let lane: Int
    let lanes: Int
    var id: LessonPosition { lesson.position }

    static func place(_ lessons: [ScheduledLesson], minimumMinutes: Int) -> [LessonPlacement] {
        var output: [LessonPlacement] = []
        var group: [(ScheduledLesson, Int)] = []
        var laneEnds: [Int] = []
        var groupEnd = 0

        for lesson in lessons {
            if lesson.startMinute >= groupEnd {
                let count = laneEnds.count
                output += group.map { LessonPlacement(lesson: $0.0, lane: $0.1, lanes: count) }
                group.removeAll(keepingCapacity: true)
                laneEnds.removeAll(keepingCapacity: true)
            }
            let end = max(lesson.endMinute, lesson.startMinute + minimumMinutes)
            groupEnd = max(groupEnd, end)
            if let lane = laneEnds.firstIndex(where: { $0 <= lesson.startMinute }) {
                laneEnds[lane] = end
                group.append((lesson, lane))
            } else {
                group.append((lesson, laneEnds.count))
                laneEnds.append(end)
            }
        }
        let count = laneEnds.count
        output += group.map { LessonPlacement(lesson: $0.0, lane: $0.1, lanes: count) }
        return output
    }
}

private struct CourseTile: View {
    let lesson: ScheduledLesson
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let tint = CourseColor.tint(lesson.color, position: lesson.courseIndex)
        let shape = RoundedRectangle(cornerRadius: 7)
        VStack(alignment: .leading, spacing: 3) {
            Text(lesson.courseName)
                .font(.system(size: height >= 32 ? 12 : 10, weight: .semibold))
                .lineLimit(height >= 67 ? 2 : 1)
            if height >= 43 {
                Text(lesson.timeRange)
                    .font(.caption2.monospacedDigit())
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
            }
            if height >= 55 && !lesson.lesson.location.isEmpty {
                Text(lesson.lesson.location)
                    .font(.caption2)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .frame(width: width, height: height, alignment: .topLeading)
        .background {
            shape.fill(Color(nsColor: .controlBackgroundColor))
                .overlay { shape.fill(tint.opacity(0.17)) }
        }
        .overlay(alignment: .leading) {
            Rectangle().fill(tint).frame(width: 3)
        }
        .clipShape(shape)
        .contentShape(shape)
    }
}

enum CourseColor {
    private static let standard: [Color] = [.blue, .teal, .indigo, .orange, .purple, .mint, .pink, .cyan]

    static func tint(_ argb: Int32, position: Int) -> Color {
        guard argb != 0 else { return standard[position % standard.count] }
        let bits = UInt32(bitPattern: argb)
        return Color(red: Double((bits >> 16) & 255) / 255,
                     green: Double((bits >> 8) & 255) / 255, blue: Double(bits & 255) / 255)
    }

    @MainActor static func argb(_ color: Color) -> Int32 {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return 0 }
        let red = UInt32((max(0, min(1, rgb.redComponent)) * 255).rounded())
        let green = UInt32((max(0, min(1, rgb.greenComponent)) * 255).rounded())
        let blue = UInt32((max(0, min(1, rgb.blueComponent)) * 255).rounded())
        return Int32(bitPattern: 0xFF000000 | (red << 16) | (green << 8) | blue)
    }
}
