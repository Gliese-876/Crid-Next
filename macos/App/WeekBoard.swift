import AppKit
import SwiftUI

struct WeekBoard: View {
    let timetable: SavedTimetable
    let engine: ScheduleEngine
    let viewingDate: Date
    let today: Date
    let navigationRequest: WeekNavigationRequest?
    let previous: () -> Void
    let goToToday: () -> Void
    let next: () -> Void
    let viewScrolledWeek: (Date) -> Void
    let editCourse: (Int) -> Void

    @State private var openedDay: Date?
    private let axisWidth: CGFloat = 54
    private let topPadding: CGFloat = 12

    var body: some View {
        let first = engine.weekStart(containing: viewingDate)
        VStack(spacing: 0) {
            heading(first)
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 16)
            WeekSheet(firstWeek: first, calendar: engine.calendar, request: navigationRequest,
                      viewScrolledWeek: viewScrolledWeek) { weekStart in
                weekPage(weekStart)
            }
            .id(WeekSheetIdentity(timetable: timetable.id, timeZone: engine.calendar.timeZone,
                                  firstWeekday: engine.calendar.firstWeekday))
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: first) { openedDay = nil }
        .onChange(of: timetable.id) { openedDay = nil }
    }

    private func dates(inWeekStarting first: Date) -> [Date] {
        (0..<7).compactMap { engine.calendar.date(byAdding: .day, value: $0, to: first) }
    }

    private func weekPage(_ weekStart: Date) -> some View {
        let days = dates(inWeekStarting: weekStart).map { date in
            BoardDay(date: date, week: engine.weekNumber(on: date),
                     isToday: engine.calendar.isDate(date, inSameDayAs: today), status: engine.dayStatus(on: date),
                     lessons: engine.lessons(on: date, includingCancelled: true))
        }
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Spacer().frame(width: axisWidth)
                ForEach(days) { day in dayHeader(day) }
            }
            .padding(.trailing, 14)
            Divider()
            timeline(days)
        }
    }

    private let weekControlHeight: CGFloat = 28
    private let weekControlInset: CGFloat = 3

    private func heading(_ first: Date) -> some View {
        let dates = dates(inWeekStarting: first)
        let week = dates.lazy.compactMap { engine.weekNumber(on: $0) }.first
        let last = dates.last ?? first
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
                        .padding(.horizontal, 8)
                        .frame(height: weekControlHeight)
                        .padding(weekControlInset)
                        .contentShape(Capsule())
                        .glassEffect(.regular, in: .capsule)
                }
                .help("Go to Today")
                HStack(spacing: 2) {
                    weekArrow("chevron.left", title: "Previous Week", action: previous)
                    weekArrow("chevron.right", title: "Next Week", action: next)
                }
                .padding(weekControlInset)
                .glassEffect(.regular, in: .capsule)
            }
            .buttonStyle(.plain)
        }
    }

    private func weekArrow(_ symbol: String, title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 34, height: weekControlHeight)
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
                HStack(spacing: 4) {
                    Text(day.date, format: .dateTime.weekday(.abbreviated))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(day.isToday ? Color.accentColor : Color.secondary)
                    if let holiday = day.status.holiday {
                        Text(holiday.name).font(.caption2).foregroundStyle(.orange).lineLimit(1)
                    } else if day.status == .makeup {
                        Text("Make-up").font(.caption2).foregroundStyle(Color.accentColor).lineLimit(1)
                    }
                }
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
        .accessibilityValue(Text(day.status.holiday?.name ?? (day.status == .makeup ? String(localized: "Make-up") : "")))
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
            ScrollView(.vertical) {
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
        .background {
            if day.status.holiday != nil {
                Color.orange.opacity(0.045)
            } else if day.isToday {
                Color.accentColor.opacity(0.045)
            }
        }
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
            if let holiday = day.status.holiday {
                Label(holiday.name, systemImage: "moon.zzz").foregroundStyle(.secondary)
            }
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

private struct WeekSheetIdentity: Hashable {
    let timetable: UUID
    let timeZone: TimeZone
    let firstWeekday: Int
}

private struct WeekSheet<Page: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var windowCenter: Date
    @State private var scrollWeek: Date?
    @State private var settledWeek: Date
    @State private var swipeOrigin: Date?
    @State private var scrollPhase: ScrollPhase = .idle
    @State private var deferredWeek: Date?

    let calendar: Calendar
    let request: WeekNavigationRequest?
    let viewScrolledWeek: (Date) -> Void
    let page: (Date) -> Page
    private let radius = 12

    init(firstWeek: Date, calendar: Calendar, request: WeekNavigationRequest?,
         viewScrolledWeek: @escaping (Date) -> Void, @ViewBuilder page: @escaping (Date) -> Page) {
        _windowCenter = State(initialValue: firstWeek)
        _scrollWeek = State(initialValue: firstWeek)
        _settledWeek = State(initialValue: firstWeek)
        self.calendar = calendar
        self.request = request
        self.viewScrolledWeek = viewScrolledWeek
        self.page = page
    }

    var body: some View {
        GeometryReader { viewport in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach((-radius...radius).compactMap { week(offsetBy: $0, from: windowCenter) }, id: \.self) { date in
                        page(date)
                            .frame(width: viewport.size.width, height: viewport.size.height)
                            .id(date)
                    }
                }
                .scrollTargetLayout()
            }
            .background { WeekTrackpadDamping().allowsHitTesting(false).accessibilityHidden(true) }
            .scrollIndicators(.hidden, axes: .horizontal)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne, anchor: .center))
            .scrollPosition(id: $scrollWeek, anchor: .center)
            .defaultScrollAnchor(.center, for: .initialOffset)
            .onChange(of: request) { _, request in
                guard let request else { return }
                let target = ScheduleDate.weekStart(containing: request.date, calendar: calendar)
                if scrollPhase == .idle || scrollPhase == .animating {
                    move(to: target)
                } else {
                    deferredWeek = target
                }
            }
            .onScrollPhaseChange { previous, phase in
                scrollPhase = phase
                if phase == .tracking || (phase == .interacting && (previous == .idle || previous == .animating)) {
                    swipeOrigin = settledWeek
                }
                guard phase == .idle else { return }
                if let target = deferredWeek {
                    deferredWeek = nil
                    move(to: target)
                } else {
                    settle()
                }
            }
            .onChange(of: scrollWeek) {
                // The final target may arrive just after the idle phase callback.
                if scrollPhase == .idle, deferredWeek == nil { settle() }
            }
        }
    }

    private func move(to target: Date) {
        swipeOrigin = nil
        guard scrollWeek != target else { return }
        let targetIsLoaded = contains(target, radius: radius)
        let isAdjacent = scrollWeek.map { date in
            week(offsetBy: -1, from: date) == target || week(offsetBy: 1, from: date) == target
        } ?? false
        if !reduceMotion, targetIsLoaded, isAdjacent {
            withAnimation(.easeInOut(duration: 0.23)) { scrollWeek = target }
        } else {
            withoutAnimation {
                if !targetIsLoaded { windowCenter = target }
                scrollWeek = target
            }
        }
    }

    private func settle() {
        guard let scrollWeek else { return }
        let target: Date
        if let origin = swipeOrigin, let previous = week(offsetBy: -1, from: origin),
           let next = week(offsetBy: 1, from: origin) {
            target = min(next, max(previous, scrollWeek))
        } else {
            target = scrollWeek
        }
        settledWeek = target
        if scrollWeek != target { withoutAnimation { self.scrollWeek = target } }
        viewScrolledWeek(target)
        // Replenish nearby pages only after native motion has stopped, keeping stable date IDs.
        if !contains(target, radius: radius - 3) {
            withoutAnimation { windowCenter = target }
        }
    }

    private func contains(_ date: Date, radius: Int) -> Bool {
        guard let first = week(offsetBy: -radius, from: windowCenter),
              let last = week(offsetBy: radius, from: windowCenter) else { return false }
        return (first...last).contains(date)
    }

    private func week(offsetBy offset: Int, from date: Date) -> Date? {
        calendar.date(byAdding: .day, value: offset * 7, to: date).map {
            ScheduleDate.weekStart(containing: $0, calendar: calendar)
        }
    }

    private func withoutAnimation(_ update: () -> Void) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction, update)
    }
}

private struct BoardDay: Identifiable {
    let date: Date
    let week: Int?
    let isToday: Bool
    let status: TeachingDayStatus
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
    let state = lesson.status.holiday != nil ? String(localized: "Cancelled for holiday")
        : lesson.status == .makeup ? String(localized: "Make-up class") : ""
    return [lesson.timeRange, lesson.lesson.location, lesson.lesson.teacher, state].filter { !$0.isEmpty }.joined(separator: ", ")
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
                .strikethrough(lesson.status.holiday != nil)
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
