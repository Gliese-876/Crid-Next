import AppKit
import SwiftUI

struct WeekBoard: View {
    let library: TimetableLibrary
    let timetableID: UUID
    let engine: ScheduleEngine
    @State private var openedDay: Date?

    var body: some View {
        let first = engine.weekStart(containing: library.viewingDate)
        let today = engine.calendar.startOfDay(for: library.today)
        VStack(spacing: 0) {
            heading(first)
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 16)
            WeekSheet(firstWeek: first, calendar: engine.calendar, request: library.weekNavigationRequest,
                      viewScrolledWeek: library.viewScrolledWeek) { weekStart in
                WeekPage(first: weekStart, today: today, engine: engine, library: library, openedDay: $openedDay)
                    .equatable()
            }
            .id(WeekSheetIdentity(timetable: timetableID, timeZone: engine.calendar.timeZone,
                                  firstWeekday: engine.calendar.firstWeekday))
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: first) { openedDay = nil }
        .onChange(of: timetableID) { openedDay = nil }
    }

    private func heading(_ first: Date) -> some View {
        let last = engine.calendar.date(byAdding: .day, value: 6, to: first) ?? first
        let week = engine.weekNumber(on: first) ?? (1...6).lazy.compactMap { offset in
            engine.calendar.date(byAdding: .day, value: offset, to: first).flatMap(engine.weekNumber)
        }.first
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
            HStack(spacing: 0) {
                Button(action: library.showToday) {
                    Text("Today")
                        .font(.body.weight(.medium))
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .contentShape(Rectangle())
                }
                .help("Go to Today")
                Divider().frame(height: 17)
                weekArrow("chevron.left", title: "Previous Week", action: { library.moveWeek(by: -1) })
                weekArrow("chevron.right", title: "Next Week", action: { library.moveWeek(by: 1) })
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
            .padding(3)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
    }

    private func weekArrow(_ symbol: String, title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.medium))
                .frame(width: 36, height: 32)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(title))
        .help(Text(title))
    }
}

// The pager changes a page's column when it lands. That move does not change
// the seven days, their lesson placements or the buttons under the pointer.
private struct WeekPage: View, Equatable {
    let first: Date
    let today: Date
    let engine: ScheduleEngine
    let library: TimetableLibrary
    @Binding var openedDay: Date?
    @Environment(\.accessibilityShowBorders) private var showBorders
    @Environment(\.colorSchemeContrast) private var contrast
    private let axisWidth: CGFloat = 54
    private let topPadding: CGFloat = 12

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.first == rhs.first && lhs.today == rhs.today && lhs.engine === rhs.engine && lhs.library === rhs.library
    }

    var body: some View {
        let days = (0..<7).compactMap { offset -> ScheduleDay? in
            guard let date = engine.calendar.date(byAdding: .day, value: offset, to: first) else { return nil }
            return engine.schedule(on: date, includingCancelled: true)
        }
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Spacer().frame(width: axisWidth)
                ForEach(days) { day in dayHeader(day, isToday: day.date == today) }
            }
            .padding(.trailing, 14)
            Divider()
            timeline(days, currentDay: today)
        }
    }

    private func dayHeader(_ day: ScheduleDay, isToday: Bool) -> some View {
        Button {
            openedDay = day.date
        } label: {
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    Text(day.date, format: .dateTime.weekday(.abbreviated))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(isToday ? Color.accentColor : Color.secondary)
                    if let holiday = day.status.holiday {
                        Text(holiday.name).font(.caption2).foregroundStyle(.orange).lineLimit(1)
                    } else if day.status == .makeup {
                        Text("Make-up").font(.caption2).foregroundStyle(Color.accentColor).lineLimit(1)
                    }
                }
                Text(day.date, format: .dateTime.day())
                    .font(.system(size: 17, weight: isToday ? .bold : .medium).monospacedDigit())
                    .foregroundStyle(isToday ? Color.accentColor : Color.primary)
            }
            .padding(.horizontal, 8)
            .frame(minWidth: 54, minHeight: 45)
            .background {
                if isToday { Capsule().fill(Color.accentColor.opacity(0.13)) }
            }
            .overlay {
                if showBorders { Capsule().strokeBorder(.secondary) }
            }
            .frame(maxWidth: .infinity, minHeight: 49)
            .contentShape(Rectangle())
            .opacity(day.week == nil && !isToday && contrast != .increased ? 0.65 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(day.date, format: .dateTime.weekday(.wide).month().day()))
        .accessibilityValue(Text(day.status.holiday?.name ?? (day.status == .makeup ? String(localized: "Make-up") : "")))
        .accessibilityHint("Shows all courses for this day")
        .popover(isPresented: Binding(get: { openedDay == day.date },
                                      set: { if !$0 && openedDay == day.date { openedDay = nil } }),
                 arrowEdge: .bottom) {
            dayDetails(day)
        }
    }

    private func timeline(_ days: [ScheduleDay], currentDay: Date) -> some View {
        let earliest = days.compactMap { $0.lessons.first?.startMinute }.min() ?? 8 * 60
        let latest = days.lazy.flatMap(\.lessons).map(\.endMinute).max() ?? 18 * 60
        let start = min(8 * 60, earliest / 60 * 60)
        let end = max(18 * 60, (latest + 59) / 60 * 60)
        return GeometryReader { viewport in
            let scale = max(0.73, (viewport.size.height - 2 * topPadding) / CGFloat(end - start))
            let height = CGFloat(end - start) * scale + 2 * topPadding
            ScrollView(.vertical) {
                HStack(spacing: 0) {
                    hourLabels(from: start, through: end, scale: scale)
                        .frame(width: axisWidth)
                    ForEach(days) { day in
                        dayColumn(day, isToday: day.date == currentDay, from: start, scale: scale, height: height)
                    }
                }
                .frame(height: height)
                .padding(.trailing, 14)
                .background {
                    WeekGrid(hours: (end - start) / 60, inset: topPadding)
                        .fill(Color(nsColor: .separatorColor).opacity(0.55))
                        .padding(.leading, axisWidth)
                        .padding(.trailing, 14)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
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

    private func dayColumn(_ day: ScheduleDay, isToday: Bool, from start: Int, scale: CGFloat, height: CGFloat) -> some View {
        GeometryReader { column in
            let placements = LessonPlacement.place(day.lessons, minimumMinutes: Int(ceil(23 / scale)))
            ForEach(placements) { placement in
                let lesson = placement.lesson
                let laneWidth = max(1, (column.size.width - 7) / CGFloat(placement.lanes))
                let width = max(1, laneWidth - 3)
                let cardHeight = min(height - topPadding - CGFloat(lesson.startMinute - start) * scale,
                                     max(22, CGFloat(lesson.endMinute - lesson.startMinute) * scale - 2))
                let details = lessonAccessibility(lesson)
                Button {
                    library.sheet = .course(lesson.courseIndex)
                } label: {
                    CourseTile(lesson: lesson, width: width, height: max(1, cardHeight),
                               showOutline: showBorders || contrast == .increased)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(lesson.accessibleTitle)
                .accessibilityValue(Text(details))
                .help(details)
                .offset(x: 4 + CGFloat(placement.lane) * laneWidth,
                        y: topPadding + CGFloat(lesson.startMinute - start) * scale + 1)
            }
        }
        .background {
            if day.status.holiday != nil {
                Color.orange.opacity(0.045)
            } else if isToday {
                Color.accentColor.opacity(0.045)
            }
        }
    }

    private var emptyWeek: some View {
        Group {
            if library.active?.plan.courses.isEmpty == true {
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

    private func dayDetails(_ day: ScheduleDay) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(day.date, format: .dateTime.weekday(.wide).month().day())
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if let holiday = day.status.holiday {
                Label(holiday.name, systemImage: "moon.zzz").foregroundStyle(.secondary)
            } else if day.status == .makeup {
                Label("Make-up", systemImage: "calendar.badge.clock").foregroundStyle(.secondary)
            }
            if day.lessons.isEmpty {
                Text("No classes").foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVStack(spacing: 7) {
                        ForEach(day.lessons, id: \.position) { lesson in
                            Button {
                                openedDay = nil
                                library.sheet = .course(lesson.courseIndex)
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 9) {
                                    if lesson.isExam { ExamBadge() }
                                    else {
                                        Circle().fill(CourseColor.tint(lesson.color, position: lesson.courseIndex))
                                            .frame(width: 6, height: 6)
                                    }
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(lesson.courseName)
                                            .fontWeight(.medium)
                                            .strikethrough(lesson.status.holiday != nil)
                                        Text(lesson.timeRange)
                                            .font(.callout.monospacedDigit())
                                        let details = [lesson.lesson.location, lesson.lesson.teacher,
                                                       lesson.isExam ? lesson.lesson.note : ""]
                                            .filter { !$0.isEmpty }.joined(separator: " · ")
                                        if !details.isEmpty {
                                            Text(details)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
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
                            .accessibilityLabel(lesson.accessibleTitle)
                            .accessibilityValue(Text(lessonAccessibility(lesson)))
                            .accessibilityHint("Edit Course")
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(CGFloat(day.lessons.count) * 76, 310))
            }
        }
        .padding(14)
        .frame(width: 312, alignment: .leading)
    }
}

private struct WeekGrid: Shape {
    let hours: Int
    let inset: CGFloat

    func path(in rect: CGRect) -> Path {
        let rowHeight = (rect.height - 2 * inset) / CGFloat(hours)
        let columnWidth = rect.width / 7
        return Path { path in
            for hour in 0...hours {
                let y = rect.minY + inset + CGFloat(hour) * rowHeight
                path.addRect(CGRect(x: rect.minX, y: y, width: rect.width, height: 0.5))
            }
            for day in 0..<7 {
                let x = rect.minX + CGFloat(day) * columnWidth
                path.addRect(CGRect(x: x, y: rect.minY, width: 0.5, height: rect.height))
            }
        }
    }
}

private struct WeekSheetIdentity: Hashable {
    let timetable: UUID
    let timeZone: TimeZone
    let firstWeekday: Int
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

    var accessibleTitle: Text {
        isExam ? Text("Exam · \(courseName)") : Text(courseName)
    }
}

private func lessonAccessibility(_ lesson: ScheduledLesson) -> String {
    let state = lesson.status.holiday != nil ? String(localized: "Cancelled for holiday")
        : lesson.status == .makeup ? String(localized: "Make-up class") : ""
    return [lesson.timeRange, lesson.lesson.location, lesson.lesson.teacher, lesson.isExam ? lesson.lesson.note : "", state]
        .filter { !$0.isEmpty }.joined(separator: ", ")
}

struct ExamBadge: View {
    var body: some View {
        Text("Exam")
            .font(.system(size: 10, weight: .bold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(Color.black)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(Color(red: 1, green: 0.76, blue: 0.29), in: .capsule)
    }
}

private struct ExamPattern: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            for y in stride(from: rect.minY + 4, to: rect.maxY, by: 8) {
                for x in stride(from: rect.minX + 4, to: rect.maxX, by: 8) {
                    path.addEllipse(in: CGRect(x: x, y: y, width: 1.6, height: 1.6))
                }
            }
        }
    }
}

private struct LessonPlacement: Identifiable {
    let lesson: ScheduledLesson
    let lane: Int
    var lanes = 1
    var id: LessonPosition { lesson.position }

    static func place(_ lessons: [ScheduledLesson], minimumMinutes: Int) -> [LessonPlacement] {
        var output: [LessonPlacement] = []
        output.reserveCapacity(lessons.count)
        var laneEnds: [Int] = []
        var groupStart = 0
        var groupEnd = 0

        func finishGroup() {
            guard laneEnds.count > 1 else { return }
            for index in groupStart..<output.count {
                output[index].lanes = laneEnds.count
            }
        }

        for lesson in lessons {
            if lesson.startMinute >= groupEnd {
                finishGroup()
                groupStart = output.count
                laneEnds.removeAll(keepingCapacity: true)
            }
            let end = max(lesson.endMinute, lesson.startMinute + minimumMinutes)
            groupEnd = max(groupEnd, end)
            let lane = laneEnds.firstIndex(where: { $0 <= lesson.startMinute }) ?? laneEnds.count
            if lane == laneEnds.count { laneEnds.append(end) }
            else { laneEnds[lane] = end }
            output.append(LessonPlacement(lesson: lesson, lane: lane))
        }
        finishGroup()
        return output
    }
}

private struct CourseTile: View {
    let lesson: ScheduledLesson
    let width: CGFloat
    let height: CGFloat
    let showOutline: Bool

    private var compact: Bool { width < 76 }

    @ViewBuilder
    private var labels: some View {
        let spacing: CGFloat = compact ? 2 : 3
        let hasTime = height >= (compact ? 50 : 43) && width >= 34
        let hasRoom = height >= (compact ? 64 : 55) && width >= 52 && !lesson.lesson.location.isEmpty
        let name = Text(lesson.courseName)
            .font(.system(size: compact || height < 32 ? 10 : 12, weight: .semibold))
            .strikethrough(lesson.status.holiday != nil)
        let time = Text(compact ? ScheduleTime.format(lesson.startMinute) : lesson.timeRange)
            .font(.caption2.monospacedDigit()).foregroundColor(.secondary)
        let room = Text(lesson.lesson.location).font(.caption2).foregroundColor(.secondary)

        ViewThatFits {
            // Keep one text layer when those fields fit at their natural size.
            // Long titles and exam badges use independent line limits instead.
            if !lesson.isExam && hasTime {
                let combined = hasRoom ? Text("\(name)\n\(time)\n\(room)") : Text("\(name)\n\(time)")
                combined.lineSpacing(spacing).fixedSize()
            }
            VStack(alignment: .leading, spacing: spacing) {
                if lesson.isExam {
                    if compact, height >= 38 { ExamBadge() }
                    HStack(spacing: 3) {
                        if !compact { ExamBadge() }
                        name.lineLimit(height >= 67 ? 2 : 1)
                    }
                } else {
                    name.lineLimit(height >= (compact ? 36 : 67) ? 2 : 1)
                }
                if hasTime { time.minimumScaleFactor(0.85).lineLimit(1) }
                if hasRoom { room.lineLimit(1) }
            }
        }
    }

    var body: some View {
        let tint = CourseColor.tint(lesson.color, position: lesson.courseIndex, isExam: lesson.isExam)
        let shape = RoundedRectangle(cornerRadius: 7)
        let background = Color(nsColor: .controlBackgroundColor).mix(with: lesson.isExam ? .orange : tint, by: 0.17, in: .device)
        let edge = min(1, 3 / width)
        labels
        .padding(.leading, compact ? 5 : 8)
        .padding(.trailing, compact ? 2 : 4)
        .padding(.vertical, 4)
        .frame(width: width, height: height, alignment: .topLeading)
        .background {
            // A hard stop paints the three-point stripe and rounded fill together.
            // Only the dotted exam texture needs its own clipping mask.
            shape.fill(LinearGradient(stops: [
                .init(color: tint, location: edge),
                .init(color: background, location: edge)
            ], startPoint: .leading, endPoint: .trailing))
            if lesson.isExam { ExamPattern().fill(.orange.opacity(0.34)).clipShape(shape) }
        }
        .overlay {
            if showOutline { shape.strokeBorder(.secondary) }
        }
        .contentShape(shape)
    }
}

enum CourseColor {
    private static let standard: [Color] = [.blue, .teal, .indigo, .orange, .purple, .mint, .pink, .cyan]

    static func tint(_ argb: Int32, position: Int, isExam: Bool = false) -> Color {
        guard argb != 0 else { return isExam ? .orange : standard[position % standard.count] }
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
