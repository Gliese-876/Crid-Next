import AppKit
import CoreGraphics
import CoreText
import Foundation

/// Geometry is measured once and reused for preview, bitmap strips and selectable PDF text.
struct TimetablePage {
    static let examSymbolAdvance: CGFloat = 16

    /// The caller supplies the current fill and a baseline-up coordinate system.
    static func drawExamSymbol(_ symbol: CGImage, in context: CGContext, centerY: CGFloat) {
        let height: CGFloat = 13
        let width = height * CGFloat(symbol.width) / CGFloat(symbol.height)
        let rect = CGRect(x: 0, y: centerY - height / 2, width: width, height: height)
        context.saveGState()
        context.clip(to: rect, mask: symbol)
        context.fill(rect)
        context.restoreGState()
    }

    private enum Alignment { case left, center, right }
    private struct Line {
        let content: CTLine
        let width: CGFloat
        let ascent: CGFloat
        let height: CGFloat
        let ink: UInt32
        let symbolCenter: CGFloat?
        let gap: CGFloat
    }
    private enum Item {
        case paper(CGRect, CGFloat, UInt32, UInt32?)
        case type(CGPoint, Line)
    }
    private struct Entry {
        let event: ScheduledLesson
        let lines: [Line]
        let tone: CourseTone
        let exams: Int
        var height: CGFloat { lines.reduce(0) { $0 + $1.height + $1.gap } + 16 }
    }
    private struct Slot {
        let left: CGFloat
        let width: CGFloat
        let start: Int
        let end: Int
        let entry: Entry
        var height: CGFloat { entry.height + 5 }
    }

    private let dark: Bool
    private let background: UInt32
    private let ink: UInt32
    private let secondary: UInt32
    private let accent: UInt32
    private let lineColor: UInt32
    private let headerFill: UInt32
    private let locale: Locale
    private var items: [Item] = []
    private(set) var size: CGSize = .zero
    private(set) var courseBounds: [CGRect] = []
    private(set) var examCount = 0
    private let margin: CGFloat = 24
    private let column: CGFloat = 126
    private let gutter: CGFloat = 6
    private let axis: CGFloat = 48
    private let tileGap: CGFloat = 22

    init(unit: ExportUnit, index: Int, count: Int, dark: Bool) throws {
        self.dark = dark
        background = dark ? 0x10151E : 0xFBFCFF
        ink = dark ? 0xF2F5FC : 0x13233B
        secondary = dark ? 0xB8C3D7 : 0x4F6077
        accent = dark ? 0xADC9FF : 0x245ABC
        lineColor = dark ? 0x293547 : 0xDFE5EF
        headerFill = dark ? 0x1E2838 : 0xEAF0FA
        locale = AppLanguage.selected.locale
        let weeks = unit.weeks
        let day = unit.scope == .day
        let columns = min(weeks.count, unit.scope == .month ? 2 : unit.scope == .semester ? (weeks.count > 6 ? 3 : 2) : 1)
        guard columns > 0 else { throw ExportFailure.dates }
        let tileWidth = day ? 392 : axis + (column + gutter) * 7
        let width = margin * 2 + tileWidth * CGFloat(columns) + tileGap * CGFloat(columns - 1)
        let textWidth = width - 2 * margin
        let magnification: CGFloat = columns >= 2 ? 1.5 : 1
        let format = Date.FormatStyle.dateTime.year().month(.abbreviated).day().weekday(.abbreviated).locale(locale)
        let range = day ? unit.first.formatted(format) :
            (unit.first..<unit.last).formatted(.interval.year().month(.abbreviated).day().locale(locale))
        let left = label(unit.scope.title, margin, margin, textWidth * 0.46, 11 * magnification, accent, bold: true)
        let right = label(range, margin + textWidth * 0.48, margin, textWidth * 0.52, 11 * magnification, secondary, align: .right)
        var y = max(left, right) + 6
        y = label(unit.timetable.plan.name, margin, y, textWidth, (day ? 21 : 26) * magnification, ink, bold: true)
        y = label(unit.semesterName, margin, y, textWidth, 12 * magnification, secondary)
        let pending = unit.pending(in: weeks)
        if pending > 0 { y = label(String(crid: "\(pending) unscheduled meetings"), margin, y, textWidth, 11, secondary) }
        rule(x: margin, y: y + 12, width: textWidth)
        y += 24
        if day {
            y = try agenda(weeks[0][0]?.lessons ?? [], at: y, width: tileWidth)
        } else {
            var rowBottom = y
            for i in weeks.indices {
                try Task.checkCancellation()
                if i > 0 && i % columns == 0 { y = rowBottom + tileGap }
                let x = margin + CGFloat(i % columns) * (tileWidth + tileGap)
                let bottom = try grid(weeks[i], x: x, y: y, width: tileWidth, term: unit.timetable.term,
                                      engine: unit.engine, today: unit.today, showRange: weeks.count > 1)
                rowBottom = max(rowBottom, bottom)
            }
            y = rowBottom
        }
        y += 16
        rule(x: margin, y: y, width: textWidth)
        y += 10
        label("Crid Next", margin, y, 72, 10, accent, bold: true)
        if examCount > 0 {
            label(String(crid: "\(examCount) exams"), margin + 73, y, textWidth - 156, 10, secondary, marked: true)
        }
        label("\(index + 1)  /  \(count)", width - margin - 80, y, 80, 10, secondary, align: .right)
        size = CGSize(width: ceil(width), height: ceil(y + 34))
    }

    private func lines(_ value: String, width: CGFloat, pointSize: CGFloat, color: UInt32,
                       bold: Bool = false, marked: Bool = false, gap: CGFloat = 0) -> [Line] {
        guard !value.isEmpty else { return [] }
        let font = NSFont.systemFont(ofSize: pointSize, weight: bold ? .semibold : .regular)
        let string = NSAttributedString(string: value, attributes: [
            .font: font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
        ])
        let typesetter = CTTypesetterCreateWithAttributedString(string)
        var output: [Line] = []
        var offset = 0
        while offset < string.length {
            let symbol = marked && offset == 0
            let inset = symbol ? Self.examSymbolAdvance : 0
            let available = max(1, width - inset)
            let length = CTTypesetterSuggestLineBreak(typesetter, offset, available)
            let count = length > 0 ? length : (value as NSString).rangeOfComposedCharacterSequence(at: offset).length
            let run = CTTypesetterCreateLine(typesetter, CFRange(location: offset, length: count))
            var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
            let measured = CGFloat(CTLineGetTypographicBounds(run, &ascent, &descent, &leading))
            let center = symbol ? OpticalAlignment.inkCenterAboveBaseline(run, font: font) : nil
            output.append(Line(content: run, width: measured + inset, ascent: ascent,
                               height: max(ceil(ascent + descent + leading), pointSize * 1.38),
                               ink: color, symbolCenter: center, gap: offset == 0 ? gap : 0))
            offset += count
        }
        return output
    }

    @discardableResult
    private mutating func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ size: CGFloat, _ color: UInt32,
                                bold: Bool = false, align: Alignment = .left, marked: Bool = false) -> CGFloat {
        var top = y
        for line in lines(text, width: width, pointSize: size, color: color, bold: bold, marked: marked) {
            let offset: CGFloat = switch align {
            case .left: 0
            case .center:
                (width - line.width) / 2 + OpticalAlignment.shift(
                    text, font: .systemFont(ofSize: size, weight: bold ? .semibold : .regular)
                )
            case .right: width - line.width
            }
            items.append(.type(CGPoint(x: x + offset, y: top), line))
            top += line.height
        }
        return top
    }

    private mutating func rule(x: CGFloat, y: CGFloat, width: CGFloat) {
        items.append(.paper(CGRect(x: x, y: y, width: width, height: 0.75), 0, lineColor, nil))
    }

    private func entry(_ event: ScheduledLesson, width: CGFloat, agenda: Bool, group: [ScheduledLesson] = []) -> Entry {
        let tone = CourseTone(color: event.color, index: event.courseIndex, exam: event.isExam, dark: dark,
                              active: false, reference: !event.isActual)
        let textWidth = width - 16
        if !group.isEmpty {
            let summary = group.map { lesson in
                let title = lesson.isExam ? String(crid: "Exam") + " · " + lesson.courseName : lesson.courseName
                var details = [title, lesson.timeRange, lesson.lesson.location, lesson.lesson.teacher]
                if lesson.isOtherWeek { details.append(String(crid: "Other Week")) }
                if lesson.status.holiday != nil { details.append(String(crid: "Cancelled for holiday")) }
                if lesson.status == .makeup { details.append(String(crid: "Make-up class")) }
                return details.filter { !$0.isEmpty }.joined(separator: " · ")
            }.joined(separator: " / ")
            let text = lines(summary, width: textWidth, pointSize: agenda ? 14 : 11, color: tone.ink, marked: event.isExam)
            return Entry(event: event, lines: text, tone: tone, exams: group.filter(\.isExam).count)
        }
        let muted = CourseTone.mix(tone.ink, tone.fill, 0.11)
        var text = lines(event.courseName, width: textWidth, pointSize: agenda ? 16 : 12, color: tone.ink,
                         bold: true, marked: event.isExam)
        func detail(_ value: String) {
            text += lines(value, width: textWidth, pointSize: agenda ? 12 : 10, color: muted, gap: 2)
        }
        if !agenda { detail(event.timeRange) }
        detail(event.lesson.location)
        detail(event.lesson.teacher)
        if event.status.holiday != nil { detail(String(crid: "Cancelled for holiday")) }
        if event.status == .makeup { detail(String(crid: "Make-up class")) }
        if event.isOtherWeek { detail(String(crid: "Other Week")) }
        return Entry(event: event, lines: text, tone: tone, exams: event.isExam ? 1 : 0)
    }

    private mutating func card(_ record: Entry, in rect: CGRect, radius: CGFloat) {
        courseBounds.append(rect)
        examCount += record.exams
        let stroke = record.event.isOtherWeek ? CourseTone.mix(record.tone.ink, record.tone.fill, 0.45) : nil
        items.append(.paper(rect, radius, record.tone.fill, stroke))
        var y = rect.minY + 8
        for line in record.lines {
            y += line.gap
            items.append(.type(CGPoint(x: rect.minX + 8, y: y), line))
            y += line.height
        }
    }

    private mutating func agenda(_ lessons: [ScheduledLesson], at top: CGFloat, width: CGFloat) throws -> CGFloat {
        guard !lessons.isEmpty else { return label(String(crid: "No classes"), margin, top + 24, width, 15, secondary, align: .center) + 42 }
        var previous = -1
        var y = top
        for band in lessons.timeBands {
            try Task.checkCancellation()
            let lesson = lessons[band.lowerBound]
            let group = lesson.startMinute < 720 ? 0 : lesson.startMinute < 1080 ? 1 : 2
            if group != previous {
                let title = group == 0 ? String(crid: "Morning") : group == 1 ? String(crid: "Afternoon") : String(crid: "Evening")
                y = label(title, margin, y + (previous == -1 ? 0 : 12), width, 12, accent, bold: true) + 8
                previous = group
            }
            let collapse = band.count > 3
            let count = collapse ? 1 : band.count
            let step = (width + 8) / CGFloat(count)
            var rowHeight: CGFloat = 62
            for lane in 0..<count {
                let item = lessons[band.lowerBound + lane]
                let left = margin + CGFloat(lane) * step
                let cardWidth = step - 70
                let record = entry(item, width: cardWidth, agenda: true, group: collapse ? Array(lessons[band]) : [])
                let height = max(62, record.height)
                let end = collapse ? lessons[band].map(\.endMinute).max() ?? item.endMinute : item.endMinute
                label(ScheduleTime.format(item.startMinute), left, y + 9, 54, 14, ink, bold: true)
                label(ScheduleTime.format(end), left, y + 31, 54, 12, secondary)
                card(record, in: CGRect(x: left + 62, y: y, width: cardWidth, height: height), radius: 11)
                rowHeight = max(rowHeight, height)
            }
            y += rowHeight + 8
        }
        return y
    }

    private mutating func grid(_ days: [ScheduleDay?], x: CGFloat, y: CGFloat, width: CGFloat,
                               term: ScheduleTerm, engine: ScheduleEngine, today: Date, showRange: Bool) throws -> CGFloat {
        let first = days.compactMap { $0 }.first
        let week = first?.week.map { String(crid: "Week \($0)") } ?? String(crid: "Outside the Teaching Term")
        label(week, x, y, width / 2, 14, accent, bold: true)
        if showRange, let start = first?.date, let end = days.compactMap({ $0?.date }).last {
            let format = Date.FormatStyle.dateTime.month(.abbreviated).day().locale(locale)
            label("\(start.formatted(format)) – \(end.formatted(format))", x + width / 2, y, width / 2, 11, secondary, align: .right)
        }
        items.append(.paper(CGRect(x: x, y: y + 26, width: width, height: 35), 9, headerFill, nil))
        label(String(crid: "Period"), x, y + 36, axis, 9, secondary, align: .center)
        let body = y + 68
        var slots: [Slot] = []
        var boundaries = Set<Int>()
        let format = Date.FormatStyle.dateTime.weekday(.abbreviated).locale(locale)
        let numberFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
        let centerY = y + 43.5
        let numberY = centerY + numberFont.capHeight / 2 - numberFont.ascender
        for (i, day) in days.enumerated() {
            guard let day else { continue }
            let left = x + axis + gutter + CGFloat(i) * (column + gutter)
            let current = day.date == today
            if current {
                items.append(.paper(CGRect(x: left + 29, y: centerY - 13, width: 26, height: 26), 13, accent, nil))
            }
            label(String(engine.calendar.component(.day, from: day.date)), left + 26, numberY, 32, 13,
                  current ? (dark ? 0x092C63 : 0xFFFFFF) : ink, bold: true, align: .center)
            label(day.date.formatted(format), left + 58, y + 36, 56, 11, secondary, align: .center)
            // Keep simultaneous meetings at their actual time coordinates.
            // More than two lanes would leave too little room for a time label.
            for placement in LessonPlacement.place(day.lessons, minimumMinutes: 1, maximumLanes: 2, at: .distantPast) {
                try Task.checkCancellation()
                let step = (column + 4) / CGFloat(placement.lanes)
                let width = step - 4
                let event = entry(placement.lesson, width: width, agenda: false, group: placement.choices)
                slots.append(Slot(left: left + CGFloat(placement.lane) * step, width: width,
                                  start: placement.startMinute, end: placement.endMinute, entry: event))
            }
        }
        guard !slots.isEmpty else { return label(String(crid: "No classes"), x, body + 22, width, 13, secondary, align: .center) + 36 }
        let periods = term.periods.compactMap { period -> (TeachingPeriod, Int, Int)? in
            guard let a = ScheduleTime.minutes(period.start), let b = ScheduleTime.minutes(period.end) else { return nil }
            boundaries.insert(a)
            boundaries.insert(b)
            return (period, a, b)
        }
        for slot in slots { boundaries.insert(slot.start); boundaries.insert(slot.end) }
        let sorted = boundaries.sorted()
        let endings = Dictionary(grouping: slots, by: \.end)
        var positions: [Int: CGFloat] = [sorted[0]: body]
        // Every day shares the same piecewise-linear axis. A long course name
        // expands its interval for the whole week, never just the next card.
        for (a, b) in zip(sorted, sorted.dropFirst()) {
            let baseline = periods.first { $0.1 <= a && $0.2 >= b }
            let rate = baseline.map { max(0.55, 40 / CGFloat($0.2 - $0.1)) }
            let height = rate.map { $0 * CGFloat(b - a) } ?? min(8, CGFloat(b - a))
            var next = (positions[a] ?? body) + height
            for slot in endings[b] ?? [] { next = max(next, (positions[slot.start] ?? body) + slot.height) }
            positions[b] = next
        }
        let bottom = positions.values.max() ?? body
        for (i, day) in days.enumerated() where day?.status.holiday != nil {
            let left = x + axis + gutter + CGFloat(i) * (column + gutter)
            let rest = CourseTone.mix(background, 0xD77E12, dark ? 0.11 : 0.075)
            items.append(.paper(CGRect(x: left, y: body, width: column, height: bottom - body), 8, rest, nil))
        }
        for (period, a, b) in periods {
            guard let start = positions[a], let end = positions[b] else { continue }
            rule(x: x + axis, y: start, width: width - axis)
            let top = (start + end) / 2 - 19
            label(String(period.number), x, top, axis, 10.5, ink, bold: true, align: .center)
            label(period.start, x, top + 15, axis, 8.5, secondary, align: .center)
            label(period.end, x, top + 27, axis, 8.5, secondary, align: .center)
        }
        for slot in slots {
            guard let start = positions[slot.start], let end = positions[slot.end] else { continue }
            card(slot.entry, in: CGRect(x: slot.left, y: start, width: slot.width, height: end - start - 5), radius: 8)
        }
        return bottom
    }

    func draw(in context: CGContext, symbol: CGImage?) {
        func color(_ rgb: UInt32) -> CGColor {
            CGColor(red: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                    blue: CGFloat(rgb & 255) / 255, alpha: 1)
        }
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        context.setFillColor(color(background))
        context.fill(CGRect(origin: .zero, size: size))
        let visible = context.boundingBoxOfClipPath.insetBy(dx: -2, dy: -2)
        for item in items {
            switch item {
            case .paper(let rect, let radius, let fill, let stroke):
                guard visible.intersects(rect) else { continue }
                context.setFillColor(color(fill))
                if radius == 0 { context.fill(rect); continue }
                let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
                context.addPath(path)
                context.fillPath()
                if let stroke {
                    context.saveGState()
                    context.setStrokeColor(color(stroke))
                    context.setLineDash(phase: 0, lengths: [4, 3])
                    context.setLineWidth(0.9)
                    context.addPath(path)
                    context.strokePath()
                    context.restoreGState()
                }
            case .type(let origin, let line):
                guard origin.y <= visible.maxY && origin.y + line.height >= visible.minY else { continue }
                context.saveGState()
                context.translateBy(x: origin.x, y: origin.y + line.ascent)
                context.scaleBy(x: 1, y: -1)
                context.textMatrix = .identity
                context.setFillColor(color(line.ink))
                if let center = line.symbolCenter, let symbol {
                    Self.drawExamSymbol(symbol, in: context, centerY: center)
                }
                context.textPosition = CGPoint(x: line.symbolCenter == nil ? 0 : Self.examSymbolAdvance, y: 0)
                CTLineDraw(line.content, context)
                context.restoreGState()
            }
        }
    }
}
