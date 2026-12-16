import AppKit
import SwiftUI

struct WeekBoard: View {
    let library: TimetableLibrary
    @State private var ink = WeekGlyphCache()
    let timetableID: UUID
    let engine: ScheduleEngine

    @AppStorage("showOtherWeeks") private var otherWeeks = true
    @AppStorage("breakDisplay") private var breaks = BreakDisplay.none
    @Environment(\.locale) private var locale
    @State private var cache = WeekScheduleCache()

    var body: some View {
        let first = engine.weekStart(containing: library.viewingDate)
        let now = library.today
        let progress = cache.progress(engine: engine, now: now)
        let rests = library.active?.term.breaks(breaks) ?? []
        WeekSheet(firstWeek: first, calendar: engine.calendar, request: library.weekNavigationRequest,
                  contentRevision: WeekSheetContentRevision(engine: ObjectIdentifier(engine), asOf: now,
                        otherWeeks: otherWeeks, breaks: breaks, locale: locale.identifier),
                  viewScrolledWeek: library.viewScrolledWeek) { weekStart in
            WeekPage(first: weekStart, now: now, progress: progress, engine: engine, library: library, ink: ink,
                     days: cache.days(engine: engine, first: weekStart, otherWeeks: otherWeeks), otherWeeks: otherWeeks, breaks: rests)
                .equatable()
        }
        .id(WeekSheetIdentity(timetable: timetableID, timeZone: engine.calendar.timeZone,
                              firstWeekday: engine.calendar.firstWeekday))
    }
}

/// Keep just the current window of weeks. A new engine replaces every projection,
/// while resizing the window and updating the clock can reuse the same lessons.
@MainActor private final class WeekScheduleCache {
    private weak var source: ScheduleEngine?
    private var liveWeek: (start: Date, time: WeeklyClassTime)?
    private var includeReferences = false
    private var entries: [Date: [ScheduleDay]] = [:]

    private func use(_ engine: ScheduleEngine) {
        if source !== engine {
            entries.removeAll(keepingCapacity: true)
            liveWeek = nil
            source = engine
        }
    }

    func progress(engine: ScheduleEngine, now: Date) -> WeeklyProgress {
        use(engine)
        let first = engine.weekStart(containing: now)
        if let liveWeek, liveWeek.start == first { return liveWeek.time.progress(at: now) }
        let time = engine.weeklyClassTime(in: engine.weekDays(containing: now))
        liveWeek = (first, time)
        return time.progress(at: now)
    }

    func days(engine: ScheduleEngine, first: Date, otherWeeks: Bool) -> [ScheduleDay] {
        use(engine)
        if includeReferences != otherWeeks {
            entries.removeAll(keepingCapacity: true)
            includeReferences = otherWeeks
        }
        if let cached = entries[first] { return cached }
        let days = (0..<7).compactMap { offset -> ScheduleDay? in
            guard let date = engine.calendar.date(byAdding: .day, value: offset, to: first) else { return nil }
            return engine.schedule(on: date, includingCancelled: true, includingOtherWeeks: otherWeeks).forDisplay()
        }
        if entries.count >= 5, let distant = entries.keys.max(by: { abs($0.timeIntervalSince(first)) < abs($1.timeIntervalSince(first)) }) {
            entries[distant] = nil
        }
        entries[first] = days
        return days
    }
}

// The pager changes a page's column when it lands. That move does not change
// the seven days, their lesson placements or the buttons under the pointer.
private struct WeekPage: View, Equatable {
    let first: Date
    let now: Date
    let progress: WeeklyProgress
    private var today: Date { engine.calendar.startOfDay(for: now) }
    let engine: ScheduleEngine
    let library: TimetableLibrary
    let ink: WeekGlyphCache
    let days: [ScheduleDay]
    let otherWeeks: Bool
    let breaks: [TeachingBreak]
    @Environment(WeekPageActivity.self) private var activity
    @Environment(\.locale) private var locale
    @State private var openedDay: Date?
    @State private var openedGroup: BoardTile?
    @Environment(\.accessibilityShowBorders) private var showBorders
    @Environment(\.colorSchemeContrast) private var contrast
    private let trailingInset: CGFloat = 16
    private let axisWidth: CGFloat = 54
    private let topPadding: CGFloat = 12

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.first == rhs.first && lhs.now == rhs.now && lhs.engine === rhs.engine && lhs.library === rhs.library
            && lhs.breaks == rhs.breaks && lhs.otherWeeks == rhs.otherWeeks
    }

    var body: some View {
        let today = self.today
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                timeColumn {
                    WeeklyProgressRing(progress: progress)
                }
                ForEach(days) { day in dayHeader(day, isToday: day.date == today) }
            }
            .padding(.trailing, trailingInset)
            .padding(.top, 8).padding(.bottom, 10)
            Divider()
            timeline(days)
        }
        .onChange(of: activity.isSelected) { _, selected in
            if !selected {
                openedDay = nil
                openedGroup = nil
            }
        }
        .onChange(of: ObjectIdentifier(engine)) { openedGroup = nil }
    }

    private func dayHeader(_ day: ScheduleDay, isToday: Bool) -> some View {
        Button {
            openedDay = day.date
        } label: {
            VStack(spacing: 3) {
                HStack(spacing: 3) {
                    CenteredGlyphs(day.date.formatted(.dateTime.weekday(.abbreviated).locale(locale)),
                                   size: 12, weight: .medium)
                        .foregroundStyle(isToday ? Color.accentColor : Color.secondary)
                    if let holiday = day.status.holiday {
                        Text(holiday.name).font(.caption).foregroundStyle(.orange).lineLimit(1)
                    } else if day.status == .makeup {
                        Image(systemName: "arrow.triangle.2.circlepath").font(.caption).foregroundStyle(.tint)
                    }
                }
                CenteredGlyphs(String(engine.calendar.component(.day, from: day.date)), size: 17, weight: .semibold)
                    .foregroundStyle(isToday ? Color(nsColor: .selectedMenuItemTextColor) : Color.primary)
                    .frame(width: 32, height: 32)
                    .background { if isToday { Circle().fill(.tint) } }
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
            .opacity(day.week == nil && !isToday && contrast != .increased ? 0.65 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(day.date, format: .dateTime.weekday(.wide).month().day()))
        .accessibilityValue(Text(day.status.holiday?.name ?? (day.status == .makeup ? String(crid: "Make-up") : "")))
        .accessibilityHint("Shows all courses for this day")
        .popover(isPresented: Binding(get: { openedDay == day.date },
                                      set: { if !$0 && openedDay == day.date { openedDay = nil } }),
                 arrowEdge: .bottom) {
            dayDetails(day)
        }
    }

    private func timeline(_ days: [ScheduleDay]) -> some View {
        let earliest = days.compactMap { $0.lessons.first?.startMinute }.min() ?? 8 * 60
        let latest = days.compactMap { $0.lessons.lazy.map(\.endMinute).max() }.max() ?? 18 * 60
        let start = min(8 * 60, earliest / 60 * 60)
        let end = max(18 * 60, (latest + 59) / 60 * 60)
        let isEmpty = days.allSatisfy { $0.lessons.isEmpty }
        return GeometryReader { viewport in
            let scale = max(0.74, (viewport.size.height - 2 * topPadding) / CGFloat(end - start))
            let height = CGFloat(end - start) * scale + 2 * topPadding
            ScrollView(.vertical) {
                GeometryReader { content in
                    let dayWidth = max(0, (content.size.width - axisWidth - trailingInset) / 7)
                    let tiles = days.enumerated().flatMap { index, day in
                        courseTiles(day, from: start, scale: scale, left: axisWidth + CGFloat(index) * dayWidth,
                                    width: dayWidth, height: height)
                    }
                    HStack(spacing: 0) {
                        timeColumn {
                            hourLabels(from: start, through: end, scale: scale)
                        }
                        ForEach(days) { day in
                            let tint: Color = day.status.holiday != nil ? Color.orange.opacity(0.045)
                                : day.date == today ? Color.accentColor.opacity(0.045) : .clear
                            tint.frame(width: dayWidth, height: height)
                        }
                    }
                    .padding(.trailing, trailingInset)
                    .background(alignment: .topLeading) {
                        ForEach(breaks, id: \.start) { rest in
                            let upper = max(start, rest.start)
                            let lower = min(end, rest.end)
                            if upper < lower {
                                HStack(spacing: 0) {
                                    timeColumn {
                                        Text(rest.kind == .lunch ? "Lunch" : "Dinner")
                                            .font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Color.secondary.opacity(0.055)
                                }
                                .padding(.trailing, trailingInset)
                                .frame(height: CGFloat(lower - upper) * scale)
                                .offset(y: topPadding + CGFloat(upper - start) * scale)
                            }
                        }
                    }
                    .background {
                        WeekGrid(hours: (end - start) / 60, inset: topPadding)
                            .fill(Color(nsColor: .separatorColor).opacity(0.55))
                            .padding(.leading, axisWidth)
                            .padding(.trailing, trailingInset)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    .overlay {
                        if !tiles.isEmpty {
                            buttons(for: tiles)
                        }
                    }
                    .overlay(alignment: .top) {
                        if isEmpty {
                            emptyWeek
                                .padding(.top, 65)
                                .allowsHitTesting(false)
                        }
                    }
                }
                .frame(height: height)
            }
        }
    }

    private func buttons(for tiles: [BoardTile]) -> some View {
        WeekCourseButtons(tiles: tiles, ink: ink) { tile, edit in
            let lesson = tile.lesson
            if !tile.choices.isEmpty { openedGroup = tile }
            else if edit { library.sheet = .course(lesson.courseIndex) }
            else { library.inspect(lesson.courseIndex, meeting: lesson) }
        }
        .popover(isPresented: Binding(get: { openedGroup != nil },
                                      set: { if !$0 { openedGroup = nil } }),
                 attachmentAnchor: .rect(.rect(openedGroup?.frame ?? .zero))) {
            if let group = openedGroup, let day = days.first(where: { $0.date == group.lesson.date }) {
                dayDetails(day, showing: group.choices)
            }
        }
    }

    // The inset belongs to the entire time column, including the ring above it.
    private func timeColumn<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content().padding(.leading, 8).frame(width: axisWidth)
    }

    private func hourLabels(from start: Int, through end: Int, scale: CGFloat) -> some View {
        Color.clear.overlay(alignment: .top) {
            ForEach(Array(stride(from: start, through: end, by: 60)), id: \.self) { minute in
                Text(ScheduleTime.format(minute))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .offset(y: topPadding + CGFloat(minute - start) * scale - 6)
            }
        }
        .accessibilityHidden(true)
    }

    private func courseTiles(_ day: ScheduleDay, from start: Int, scale: CGFloat,
                             left: CGFloat, width: CGFloat, height: CGFloat) -> [BoardTile] {
        let maximumLanes = max(1, Int(width / (36 + MacMetrics.columnGap)))
        return LessonPlacement.place(day.lessons, minimumMinutes: Int(ceil(23 / scale)),
                                     maximumLanes: maximumLanes, at: now).map { placement in
            let lesson = placement.lesson
            let laneWidth = width / CGFloat(placement.lanes)
            let gap = min(MacMetrics.columnGap, max(0, laneWidth - 1))
            let top = topPadding + CGFloat(placement.startMinute - start) * scale
            let cardHeight = min(height - top, max(22, CGFloat(placement.endMinute - placement.startMinute) * scale - 2))
            let rect = CGRect(x: left + gap / 2 + CGFloat(placement.lane) * laneWidth, y: top + 1,
                              width: max(1, laneWidth - gap), height: max(1, cardHeight))
            return BoardTile(lesson: lesson, frame: rect, isInClass: lesson.isInProgress(at: now),
                             highContrast: showBorders || contrast == .increased, progress: lesson.progress(at: now),
                             choices: placement.choices, summary: placement.choices.isEmpty ? nil :
                                String(crid: "\(placement.choices.count) meetings"))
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

    private func dayDetails(_ day: ScheduleDay, showing subset: [ScheduledLesson]? = nil) -> some View {
        let rows = subset ?? day.lessons
        return VStack(alignment: .leading, spacing: 10) {
            Text(day.date, format: .dateTime.weekday(.wide).month().day())
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if let holiday = day.status.holiday {
                Label(holiday.name, systemImage: "moon.zzz").foregroundStyle(.secondary)
            } else if day.status == .makeup {
                Label("Make-up", systemImage: "calendar.badge.clock").foregroundStyle(.secondary)
            }
            if rows.isEmpty {
                Text("No classes").foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVStack(spacing: 7) {
                        ForEach(rows, id: \.position) { lesson in
                            let ongoing = lesson.isInProgress(at: now)
                            Button {
                                openedDay = nil
                                openedGroup = nil
                                library.inspect(lesson.courseIndex, meeting: lesson)
                            } label: {
                                HStack(alignment: .firstLineInk, spacing: 9) {
                                    if lesson.isExam { ExamSymbol() }
                                    else {
                                        Circle().fill(CourseColor.tint(lesson.color, position: lesson.courseIndex))
                                            .frame(width: 6, height: 6)
                                    }
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(lesson.courseName)
                                                .fontWeight(ongoing ? .bold : .medium)
                                                .strikethrough(lesson.status.holiday != nil)
                                                .firstLineInk(lesson.courseName, weight: ongoing ? .bold : .medium)
                                            if ongoing { InProgressLabel(exam: lesson.isExam) }
                                        }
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
                            .accessibilityValue(Text(lessonAccessibility(lesson, ongoing: ongoing)))
                            .accessibilityHint("Course Details")
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(CGFloat(rows.count) * 76, 310))
            }
        }
        .padding(14)
        .frame(width: 312, alignment: .leading)
    }
}

private struct WeeklyProgressRing: View {
    let progress: WeeklyProgress

    var body: some View {
        let label = progress.totalSeconds == 0 ? Text("Nothing scheduled this week")
            : Text("\(progress.elapsedMinutes) of \(progress.totalMinutes) minutes elapsed")
        ZStack {
            Circle().stroke(Color.accentColor.opacity(0.16), lineWidth: 3)
            Circle().trim(from: 0, to: progress.fraction)
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(verbatim: "\(progress.percent)%")
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 3)
        }
        .frame(width: 34, height: 34)
        .help(label)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Weekly progress")
        .accessibilityValue(label)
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

struct LessonPosition: Hashable {
    let course: Int
    let lesson: Int
}

extension ScheduledLesson {
    var position: LessonPosition { LessonPosition(course: courseIndex, lesson: lessonIndex) }

    var accessibleTitle: Text {
        isExam ? Text("Exam · \(courseName)") : Text(courseName)
    }
}

func lessonAccessibility(_ lesson: ScheduledLesson, ongoing: Bool) -> String {
    let progress = ongoing
        ? (lesson.isExam ? String(crid: "Exam in Progress") : String(crid: "In Class")) : ""
    let state = lesson.isOtherWeek ? String(crid: "Other Week") : lesson.status.holiday != nil ? String(crid: "Cancelled for holiday")
        : lesson.status == .makeup ? String(crid: "Make-up class") : ""
    return [progress, lesson.timeRange, lesson.lesson.location, lesson.lesson.teacher, lesson.isExam ? lesson.lesson.note : "", state]
        .filter { !$0.isEmpty }.joined(separator: ", ")
}

struct InProgressLabel: View {
    let exam: Bool

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(.tint).frame(width: 6, height: 6)
            Text(exam ? LocalizedStringKey("Exam in Progress") : "In Class")
                .font(.caption.weight(.medium)).lineLimit(1)
        }
        .foregroundStyle(.tint).fixedSize()
    }
}

struct ExamSymbol: View {
    var body: some View {
        Image(systemName: "pencil.and.list.clipboard")
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(.orange)
            .accessibilityLabel("Exam")
            .help("Exam Schedule")
    }
}

enum CourseColor {

    static func tint(_ argb: Int32, position: Int, isExam: Bool = false) -> Color {
        guard argb != 0 else { return isExam ? .orange : Color(nsColor: NSColor(crid: CourseTone.automatic[position % CourseTone.automatic.count])) }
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

enum MacMetrics {
    static let cellCorner: CGFloat = 8
    static let columnGap: CGFloat = 5
    static let toolbarInset: CGFloat = 8
    static let contentInset: CGFloat = 24
}

extension NSColor {
    convenience init(crid value: UInt32) {
        self.init(srgbRed: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255,
                  blue: CGFloat(value & 255) / 255, alpha: 1)
    }
}
