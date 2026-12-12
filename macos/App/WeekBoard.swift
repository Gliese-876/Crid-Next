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
    @ViewState private var ink = WeekInk()

    var body: some View {
        let first = engine.weekStart(containing: viewingDate)
        VStack(spacing: 0) {
            heading(first)
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 16)
            WeekSheet(firstWeek: first, calendar: engine.calendar, request: navigationRequest,
                      contentRevision: WeekSheetContentRevision(engine: ObjectIdentifier(engine), asOf: today),
                      viewScrolledWeek: viewScrolledWeek) { weekStart in
                let days = engine.teachingWeek(starting: weekStart).map { day in
                    BoardDay(schedule: day, isToday: engine.calendar.isDate(day.date, inSameDayAs: today))
                }
                WeekBoardPage(days: days, now: today, hasCourses: !timetable.plan.courses.isEmpty,
                              ink: ink, editCourse: editCourse)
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
                HStack(spacing: 10) {
                    Group {
                        if let week { Text("Week \(week)") }
                        else { Text("Outside the Teaching Term") }
                    }
                    .font(.largeTitle.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                    if first == engine.weekStart(containing: today),
                       engine.lessons(on: today).contains(where: { $0.isInClass(at: today) }) {
                        InClassBadge()
                    }
                }
                Text(verbatim: (first..<last).formatted(.interval.year().month(.abbreviated).day()))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            GlassEffectContainer(spacing: 6) {
                weekControls
            }
        }
    }

    private var weekControls: some View {
        HStack(spacing: 10) {
            Button(action: goToToday) {
                Text("Today")
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 8)
                    .frame(height: weekControlHeight)
                    .padding(weekControlInset)
                    .contentShape(Capsule())
                    .glassEffect(.regular.interactive(), in: .capsule)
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
    let now: Date
    let hasCourses: Bool
    let ink: WeekInk
    let editCourse: (Int) -> Void

    @Environment(WeekPageActivity.self) private var activity
    @Environment(\.colorSchemeContrast) private var contrast
    @ViewState private var openedDay: Date?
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
        // Only a page with an open popover needs to observe a change of selection.
        .onChange(of: openedDay != nil && !activity.isSelected) { _, dismiss in
            if dismiss { openedDay = nil }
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
                    .font(.title3.weight(day.isToday ? .bold : .medium).monospacedDigit())
                    .foregroundStyle(day.isToday ? Color.white : Color.primary)
                    .padding(.horizontal, 7)
                    .frame(minWidth: 26, minHeight: 25)
                    .background { if day.isToday { Capsule().fill(Color.accentColor) } }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 49)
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
                    .overlay {
                        if !tiles.isEmpty { CourseColumn(tiles: tiles, ink: ink, editCourse: editCourse) }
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
            return BoardTile(lesson: lesson, frame: rect, isInClass: lesson.isInClass(at: now),
                             highContrast: contrast == .increased)
        }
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
                                        HStack(spacing: 5) {
                                            Text(lesson.courseName).fontWeight(.medium).lineLimit(1)
                                            if lesson.isInClass(at: now) { InClassBadge() }
                                        }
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

private struct BoardTile: Equatable {
    let lesson: ScheduledLesson
    let frame: CGRect
    let isInClass: Bool
    let highContrast: Bool

    // Dates, frames' origins and fills can differ without changing a single glyph.
    func hasSameInk(as other: Self) -> Bool {
        frame.size == other.frame.size && isInClass == other.isInClass && highContrast == other.highContrast
            && lesson.isCancelled == other.lesson.isCancelled && lesson.courseName == other.lesson.courseName
            && lesson.startMinute == other.lesson.startMinute && lesson.endMinute == other.lesson.endMinute
            && lesson.lesson.location == other.lesson.lesson.location
    }
}

// Borrow masks from the visible week while preparing its neighbour. These references
// never keep a course, a bitmap or an offscreen hosting tree alive.
@MainActor private final class WeekInk {
    struct Source { weak var button: CourseHitButton? }
    var sources: [LessonPosition: Source] = [:]
}

private struct CourseColumn: NSViewRepresentable {
    let tiles: [BoardTile]
    let ink: WeekInk
    let editCourse: (Int) -> Void

    func makeNSView(context: Context) -> CourseColumnView { CourseColumnView() }

    func updateNSView(_ view: CourseColumnView, context: Context) {
        view.editCourse = editCourse
        view.updateTiles(tiles, ink: ink)
    }
}

private final class CourseColumnView: NSView {
    var editCourse: ((Int) -> Void)?
    private var tiles: [BoardTile] = []
    private var buttons: [CourseHitButton] = []

    override var isFlipped: Bool { true }

    func updateTiles(_ newTiles: [BoardTile], ink: WeekInk) {
        guard tiles != newTiles else { return }
        while buttons.count > newTiles.count { buttons.removeLast().removeFromSuperview() }
        while buttons.count < newTiles.count {
            let button = CourseHitButton(frame: .zero)
            button.target = self
            button.action = #selector(openCourse(_:))
            addSubview(button)
            buttons.append(button)
        }
        var sources = [LessonPosition: WeekInk.Source](minimumCapacity: newTiles.count)
        for (button, tile) in zip(buttons, newTiles) {
            let lesson = tile.lesson
            let source = ink.sources[lesson.position]?.button
            let details: String
            if let old = source?.tile, tile.isInClass == old.isInClass,
               lesson.status == old.lesson.status, lesson.lesson == old.lesson.lesson,
               lesson.startMinute == old.lesson.startMinute, lesson.endMinute == old.lesson.endMinute,
               let hint = source?.toolTip {
                details = hint
            } else {
                let status = tile.isInClass ? String(localized: "In Class") + ", " : ""
                details = status + lessonAccessibility(lesson, timeRange: lesson.timeRange)
            }
            button.tag = lesson.courseIndex
            button.install(tile, borrowing: source)
            sources[lesson.position] = WeekInk.Source(button: button)
            button.toolTip = details
            button.setAccessibilityLabel(lesson.courseName)
            button.setAccessibilityValue(details)
        }
        ink.sources = sources
        tiles = newTiles
    }

    @objc private func openCourse(_ sender: NSButton) { editCourse?(sender.tag) }
}

@MainActor private enum CourseTileInk {
    private static let activeFont = NSFont.systemFont(ofSize: 12, weight: .bold)
    private static let titleFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    private static let compactFont = NSFont.systemFont(ofSize: 10, weight: .semibold)
    private static let statusFont = NSFont.systemFont(ofSize: 10, weight: .bold)
    private static let timeFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
    private static let locationFont = NSFont.systemFont(ofSize: 10)
    private static let paragraph: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return style
    }()

    static func draw(_ tile: BoardTile, in rect: CGRect) {
        let lesson = tile.lesson
        let leading: CGFloat = tile.isInClass ? 12 : 9
        let textWidth = max(1, rect.width - leading - 4)
        let textX = rect.minX + leading
        let titleFont = rect.height < 32 ? Self.compactFont : (tile.isInClass ? Self.activeFont : Self.titleFont)
        let lineHeight = ceil(titleFont.ascender - titleFont.descender + titleFont.leading)
        let titleLimit = rect.height >= 67 ? 2 * lineHeight : lineHeight
        let title = NSAttributedString(string: lesson.courseName, attributes: [
            .font: titleFont, .foregroundColor: NSColor.black,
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
        if tile.isInClass && rect.maxY - nextLine >= 47 && textWidth >= 62 {
            drawCaption(String(localized: "In Class"), at: NSPoint(x: textX, y: nextLine),
                        width: textWidth, font: Self.statusFont, emphasized: true)
            nextLine += 15
        }
        if rect.maxY - nextLine >= 13 {
            drawCaption(lesson.timeRange, at: NSPoint(x: textX, y: nextLine),
                        width: textWidth, font: Self.timeFont, emphasized: tile.isInClass || tile.highContrast)
            nextLine += 15
        }
        if rect.maxY - nextLine >= 13, !lesson.lesson.location.isEmpty {
            drawCaption(lesson.lesson.location, at: NSPoint(x: textX, y: nextLine),
                        width: textWidth, font: Self.locationFont, emphasized: tile.isInClass || tile.highContrast)
        }
    }

    private static func drawCaption(_ value: String, at origin: NSPoint, width: CGFloat, font: NSFont, emphasized: Bool) {
        let text = NSAttributedString(string: value, attributes: [
            .font: font, .foregroundColor: emphasized ? NSColor.black : NSColor(white: 0.30, alpha: 1),
            .paragraphStyle: Self.paragraph
        ])
        let height = ceil(font.ascender - font.descender + font.leading)
        text.draw(with: NSRect(origin: origin, size: NSSize(width: width, height: height)),
                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}

private final class CourseHitButton: NSButton {
    private let stripe = CALayer()
    private let ink = CALayer()
    private let stencil = CALayer()
    private(set) var tile: BoardTile?
    // Two title lines plus status, time and room. Taller cards only extend the fill.
    private static let maxInkHeight: CGFloat = 88

    override init(frame: NSRect) {
        super.init(frame: frame)
        title = ""
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.cornerCurve = .continuous
        layer?.addSublayer(stripe)
        layer?.addSublayer(ink)
        ink.mask = stencil
    }

    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.opacity = isHighlighted ? 0.74 : 1
    }

    func install(_ tile: BoardTile, borrowing source: CourseHitButton?) {
        guard self.tile != tile else { return }
        if self.tile?.hasSameInk(as: tile) != true {
            if let source, source.tile?.hasSameInk(as: tile) == true {
                stencil.contentsScale = source.stencil.contentsScale
                stencil.contents = source.stencil.contents
                stencil.contentsRect = source.stencil.contentsRect
            } else {
                stencil.contents = nil
            }
        }
        self.tile = tile
        frame = tile.frame
        // AppKit can cull draw(_:) outside the viewport. Prepare the incoming page
        // before Core Animation moves it into view, including during a drag.
        render()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        render()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { render() }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        render()
    }

    private func render() {
        guard let tile, let layer, let window else { return }
        let scale = window.backingScaleFactor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let tint = NSColor(CourseColor.tint(tile.lesson.color, position: tile.lesson.courseIndex))
        let active = tile.isInClass
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let label = NSColor.labelColor.cgColor
            let highContrast = tile.highContrast
            let amount = active ? CourseEmphasis.fillOpacity : (highContrast ? 0.20 : 0.14)
            layer.backgroundColor = NSColor.controlBackgroundColor.blended(withFraction: amount, of: tint)?.cgColor
            layer.borderColor = label
            layer.borderWidth = active ? (highContrast ? 2 : CourseEmphasis.outline) : 0
            stripe.backgroundColor = tint.cgColor
            stripe.frame = CGRect(x: 3, y: 4, width: active ? 4 : 3, height: max(0, bounds.height - 8))
            stripe.cornerRadius = 1.5
            ink.frame = CGRect(x: 0, y: 0, width: bounds.width, height: min(Self.maxInkHeight, bounds.height))
            ink.backgroundColor = label
            stencil.frame = ink.bounds
            if stencil.contents == nil || stencil.contentsScale != scale {
                stencil.contentsScale = scale
                stencil.contents = makeMask(tile, scale: scale)
            }
            ink.isHidden = stencil.contents == nil
        }
    }

    // One coverage byte per pixel. Core Animation supplies the adaptive label color.
    private func makeMask(_ tile: BoardTile, scale: CGFloat) -> CGImage? {
        let width = Int(ceil(ink.bounds.width * scale))
        let height = Int(ceil(ink.bounds.height * scale))
        guard width > 0, height > 0,
              let graphics = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                       bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                       bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        graphics.setFillColor(gray: 1, alpha: 1)
        graphics.fill(CGRect(x: 0, y: 0, width: width, height: height))
        graphics.translateBy(x: 0, y: CGFloat(height))
        graphics.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: graphics, flipped: true)
        CourseTileInk.draw(tile, in: bounds)
        // Trim only empty rows and columns. Keep the original top-left origin
        // and point-to-pixel ratio, including on fractionally sized buttons.
        guard let pixels = graphics.data else { return nil }
        let stride = graphics.bytesPerRow
        var usedWidth = 0, usedHeight = 0
        for y in 0..<height {
            let row = pixels.advanced(by: y * stride).assumingMemoryBound(to: UInt8.self)
            var right = width
            while right > 0, row[right - 1] == 255 { right -= 1 }
            if right > 0 {
                usedWidth = max(usedWidth, right)
                usedHeight = y + 1
            }
        }
        guard usedWidth > 0 else { return nil }
        usedWidth = min(width, usedWidth + 1)
        usedHeight = min(height, usedHeight + 1)
        guard let bytes = NSMutableData(length: usedWidth * usedHeight) else { return nil }
        for y in 0..<usedHeight {
            memcpy(bytes.mutableBytes + y * usedWidth, pixels + y * stride, usedWidth)
        }
        stencil.contentsRect = CGRect(x: 0, y: 0, width: CGFloat(width) / CGFloat(usedWidth),
                                      height: CGFloat(height) / CGFloat(usedHeight))
        guard let data = CGDataProvider(data: bytes) else { return nil }
        return CGImage(maskWidth: usedWidth, height: usedHeight, bitsPerComponent: 8, bitsPerPixel: 8,
                       bytesPerRow: usedWidth, provider: data, decode: nil, shouldInterpolate: false)
    }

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

extension CourseColor {
    @MainActor static func argb(_ color: Color) -> Int32 {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return 0 }
        let red = UInt32((max(0, min(1, rgb.redComponent)) * 255).rounded())
        let green = UInt32((max(0, min(1, rgb.greenComponent)) * 255).rounded())
        let blue = UInt32((max(0, min(1, rgb.blueComponent)) * 255).rounded())
        return Int32(bitPattern: 0xFF000000 | (red << 16) | (green << 8) | blue)
    }
}
