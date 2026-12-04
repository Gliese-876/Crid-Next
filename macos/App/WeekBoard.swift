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

    var body: some View {
        let first = engine.weekStart(containing: viewingDate)
        VStack(spacing: 0) {
            heading(first)
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 16)
            WeekSheet(firstWeek: first, calendar: engine.calendar, request: navigationRequest,
                      contentRevision: WeekSheetContentRevision(engine: ObjectIdentifier(engine),
                                                                day: engine.calendar.startOfDay(for: today)),
                      viewScrolledWeek: viewScrolledWeek) { weekStart in
                let days = engine.teachingWeek(starting: weekStart).map { day in
                    BoardDay(schedule: day, isToday: engine.calendar.isDate(day.date, inSameDayAs: today))
                }
                WeekBoardPage(days: days, hasCourses: !timetable.plan.courses.isEmpty, editCourse: editCourse)
            }
            .id(WeekSheetIdentity(timetable: timetable.id, timeZone: engine.calendar.timeZone,
                                  firstWeekday: engine.calendar.firstWeekday))
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func dates(inWeekStarting first: Date) -> [Date] {
        (0..<7).compactMap { engine.calendar.date(byAdding: .day, value: $0, to: first) }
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
}

private struct WeekBoardPage: View {
    let days: [BoardDay]
    let hasCourses: Bool
    let editCourse: (Int) -> Void

    @Environment(WeekPageActivity.self) private var activity
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var openedDay: Date?
    private let axisWidth: CGFloat = 54
    private let topPadding: CGFloat = 12
    private let trailingInset: CGFloat = 14

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Spacer().frame(width: axisWidth)
                ForEach(days) { day in dayHeader(day) }
            }
            .padding(.trailing, trailingInset)
            Divider()
            timeline(days)
        }
        .onChange(of: activity.isSelected) { _, selected in
            if !selected { openedDay = nil }
        }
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
        let latest = days.compactMap { $0.lessons.lazy.map(\.endMinute).max() }.max() ?? 18 * 60
        let start = min(8 * 60, earliest / 60 * 60)
        let end = max(18 * 60, (latest + 59) / 60 * 60)
        let isEmpty = days.allSatisfy { $0.lessons.isEmpty }
        return GeometryReader { viewport in
            let scale = max(0.73, (viewport.size.height - 2 * topPadding) / CGFloat(end - start))
            let height = CGFloat(end - start) * scale + 2 * topPadding
            ScrollView(.vertical) {
                GeometryReader { content in
                    let dayWidth = max(0, (content.size.width - axisWidth - trailingInset) / 7)
                    let tiles = days.enumerated().flatMap { index, day in
                        courseTiles(day, from: start, scale: scale, left: axisWidth + CGFloat(index) * dayWidth,
                                    width: dayWidth, height: height)
                    }
                    HStack(spacing: 0) {
                        hourLabels(from: start, through: end, scale: scale)
                            .frame(width: axisWidth)
                        ForEach(days) { day in
                            let tint: Color = day.status.holiday != nil ? Color.orange.opacity(0.045)
                                : day.isToday ? Color.accentColor.opacity(0.045) : .clear
                            tint.frame(width: dayWidth, height: height)
                        }
                    }
                    .padding(.trailing, trailingInset)
                    .background {
                        WeekGrid(hours: (end - start) / 60, inset: topPadding)
                            .fill(Color(nsColor: .separatorColor).opacity(0.55))
                            .padding(.leading, axisWidth)
                            .padding(.trailing, trailingInset)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    .overlay(alignment: .topLeading) {
                        if !tiles.isEmpty { courseInk(tiles) }
                    }
                    .overlay {
                        if !tiles.isEmpty { CourseColumn(tiles: tiles, editCourse: editCourse) }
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

    private func courseTiles(_ day: BoardDay, from start: Int, scale: CGFloat,
                             left: CGFloat, width: CGFloat, height: CGFloat) -> [BoardTile] {
        LessonPlacement.place(day.lessons, minimumMinutes: Int(ceil(23 / scale))).map { placement in
            let lesson = placement.lesson
            let laneWidth = max(1, (width - 7) / CGFloat(placement.lanes))
            let top = topPadding + CGFloat(lesson.startMinute - start) * scale
            let cardHeight = min(height - top, max(22, CGFloat(lesson.endMinute - lesson.startMinute) * scale - 2))
            let rect = CGRect(x: left + 4 + CGFloat(placement.lane) * laneWidth, y: top + 1,
                              width: max(1, laneWidth - 3), height: max(1, cardHeight))
            return BoardTile(lesson: lesson, frame: rect)
        }
    }

    private func courseInk(_ tiles: [BoardTile]) -> some View {
        // The artwork travels as a single surface. One native view supplies editing,
        // keyboard focus, help and accessibility at the matching course positions.
        let appearance: NSAppearance.Name = switch (colorScheme, contrast) {
        case (.dark, .increased): .accessibilityHighContrastDarkAqua
        case (.light, .increased): .accessibilityHighContrastAqua
        case (.dark, _): .darkAqua
        default: .aqua
        }
        return ZStack(alignment: .topLeading) {
            ForEach(tiles.indices, id: \.self) { index in
                CourseTileImage(tile: tiles[index], appearance: appearance).equatable()
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var emptyWeek: some View {
        Group {
            if !hasCourses {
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
                                        Text(lessonAccessibility(lesson, timeRange: lesson.timeRange))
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

private struct BoardDay: Identifiable {
    let schedule: TeachingDay
    let isToday: Bool

    var id: Date { schedule.date }
    var date: Date { schedule.date }
    var week: Int? { schedule.week }
    var status: TeachingDayStatus { schedule.status }
    var lessons: [ScheduledLesson] { schedule.lessons }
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

private func lessonAccessibility(_ lesson: ScheduledLesson, timeRange: String) -> String {
    let state = lesson.status.holiday != nil ? String(localized: "Cancelled for holiday")
        : lesson.status == .makeup ? String(localized: "Make-up class") : ""
    return [timeRange, lesson.lesson.location, lesson.lesson.teacher, state].filter { !$0.isEmpty }.joined(separator: ", ")
}

private struct LessonPlacement {
    let lesson: ScheduledLesson
    let lane: Int
    let lanes: Int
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

private struct CourseTileImage: View, Equatable {
    @Environment(\.displayScale) private var scale
    let tile: BoardTile
    let appearance: NSAppearance.Name

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.tile == rhs.tile && lhs.appearance == rhs.appearance
    }

    var body: some View {
        let frame = tile.frame
        let pixels = CGRect(x: frame.minX * scale, y: frame.minY * scale,
                            width: frame.width * scale, height: frame.height * scale).integral
        if let image = draw(in: pixels) {
            Image(decorative: image, scale: scale, orientation: .up)
                .interpolation(.none)
                .offset(x: pixels.minX / scale, y: pixels.minY / scale)
        }
    }

    private func draw(in pixels: CGRect) -> CGImage? {
        let width = Int(pixels.width)
        let height = Int(pixels.height)
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let graphics = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                       bytesPerRow: 0, space: space,
                                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        graphics.translateBy(x: -pixels.minX, y: pixels.maxY)
        graphics.scaleBy(x: scale, y: -scale)

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: graphics, flipped: true)
        if let theme = NSAppearance(named: appearance) {
            theme.performAsCurrentDrawingAppearance { CourseTileInk.draw([tile]) }
        } else {
            CourseTileInk.draw([tile])
        }
        return graphics.makeImage()
    }
}

private struct BoardTile: Equatable {
    let lesson: ScheduledLesson
    let frame: CGRect
}

private struct CourseColumn: NSViewRepresentable {
    let tiles: [BoardTile]
    let editCourse: (Int) -> Void

    func makeNSView(context: Context) -> CourseColumnView { CourseColumnView() }

    func updateNSView(_ view: CourseColumnView, context: Context) {
        view.editCourse = editCourse
        view.updateTiles(tiles)
    }
}

private final class CourseColumnView: NSView {
    var editCourse: ((Int) -> Void)?
    private var tiles: [BoardTile] = []
    private var buttons: [CourseHitButton] = []

    override var isFlipped: Bool { true }

    func updateTiles(_ newTiles: [BoardTile]) {
        guard tiles != newTiles else { return }
        while buttons.count > newTiles.count { buttons.removeLast().removeFromSuperview() }
        while buttons.count < newTiles.count {
            let button = CourseHitButton(frame: .zero)
            button.isBordered = false
            button.target = self
            button.action = #selector(openCourse(_:))
            addSubview(button)
            buttons.append(button)
        }
        for (button, tile) in zip(buttons, newTiles) {
            let lesson = tile.lesson
            let details = lessonAccessibility(lesson, timeRange: lesson.timeRange)
            button.tag = lesson.courseIndex
            button.frame = tile.frame
            button.toolTip = details
            button.setAccessibilityLabel(lesson.courseName)
            button.setAccessibilityValue(details)
        }
        tiles = newTiles
    }

    @objc private func openCourse(_ sender: NSButton) { editCourse?(sender.tag) }
}

@MainActor private enum CourseTileInk {
    private static let titleFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    private static let compactFont = NSFont.systemFont(ofSize: 10, weight: .semibold)
    private static let timeFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
    private static let locationFont = NSFont.systemFont(ofSize: 10)
    private static let paragraph: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return style
    }()

    static func draw(_ tiles: [BoardTile]) {
        for tile in tiles {
            let lesson = tile.lesson
            let rect = tile.frame
            let tint = NSColor(CourseColor.tint(lesson.color, position: lesson.courseIndex))
            let shape = NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7)
            NSColor.controlBackgroundColor.setFill()
            shape.fill()
            tint.withAlphaComponent(0.17).setFill()
            shape.fill()

            NSGraphicsContext.saveGraphicsState()
            shape.addClip()
            tint.setFill()
            NSBezierPath(rect: NSRect(x: rect.minX, y: rect.minY, width: 3, height: rect.height)).fill()

            let textWidth = max(1, rect.width - 12)
            let textX = rect.minX + 8
            let titleFont = rect.height >= 32 ? Self.titleFont : Self.compactFont
            let lineHeight = ceil(titleFont.ascender - titleFont.descender + titleFont.leading)
            let titleLimit = rect.height >= 67 ? 2 * lineHeight : lineHeight
            let title = NSAttributedString(string: lesson.courseName, attributes: [
                .font: titleFont, .foregroundColor: NSColor.labelColor,
                .paragraphStyle: Self.paragraph,
                .strikethroughStyle: lesson.status.holiday == nil ? 0 : NSUnderlineStyle.single.rawValue
            ])
            let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
            let titleHeight = min(titleLimit, ceil(title.boundingRect(
                with: NSSize(width: textWidth, height: titleLimit), options: options
            ).height))
            let titleRect = NSRect(x: textX, y: rect.minY + 4, width: textWidth, height: titleHeight)
            title.draw(with: titleRect, options: options)
            var nextLine = titleRect.maxY + 3
            if rect.height >= 43 {
                drawCaption(lesson.timeRange, at: NSPoint(x: textX, y: nextLine), width: textWidth, font: Self.timeFont)
                nextLine += 15
            }
            if rect.height >= 55, !lesson.lesson.location.isEmpty {
                drawCaption(lesson.lesson.location, at: NSPoint(x: textX, y: nextLine),
                            width: textWidth, font: Self.locationFont)
            }
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    private static func drawCaption(_ value: String, at origin: NSPoint, width: CGFloat, font: NSFont) {
        let text = NSAttributedString(string: value, attributes: [
            .font: font, .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: Self.paragraph
        ])
        let height = ceil(font.ascender - font.descender + font.leading)
        text.draw(with: NSRect(origin: origin, size: NSSize(width: width, height: height)),
                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}

private final class CourseHitButton: NSButton {
    override func draw(_ dirtyRect: NSRect) {}

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        performClick(nil)
        return true
    }

    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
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
