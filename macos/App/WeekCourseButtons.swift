import AppKit
import SwiftUI

// Adapted from Fangyuanz06’s layer-backed course buttons in Crid Next #3.
struct BoardTile: Equatable {
    let lesson: ScheduledLesson
    let frame: CGRect
    let isInClass: Bool
    let highContrast: Bool

    var separateExamBadge: Bool { lesson.isExam && frame.height >= 39 && frame.width >= 46 }

    // Dates, frames' origins and fills can differ without changing a single glyph.
    func hasSameInk(as other: Self) -> Bool {
        frame.size == other.frame.size && isInClass == other.isInClass && highContrast == other.highContrast
            && lesson.status.holiday == other.lesson.status.holiday && lesson.isExam == other.lesson.isExam
            && lesson.courseName == other.lesson.courseName
            && lesson.startMinute == other.lesson.startMinute && lesson.endMinute == other.lesson.endMinute
            && lesson.lesson.location == other.lesson.lesson.location
    }
}

// Borrow masks from the visible week while preparing its neighbour. These references
// never keep a course, a bitmap or an offscreen hosting tree alive.
@MainActor final class WeekGlyphCache {
    fileprivate struct Source { weak var button: CourseHitButton? }
    fileprivate var sources: [LessonPosition: Source] = [:]
}

struct HourGrid: Equatable {
    let firstMinute, hours: Int
    let minuteHeight, left, top, columnWidth, height: CGFloat
    let today: Int?
    let holidays: [Int]
}

struct WeekCourseButtons: NSViewRepresentable {
    let tiles: [BoardTile]
    let ink: WeekGlyphCache
    let grid: HourGrid
    @Environment(\.isEnabled) private var enabled
    let editCourse: (Int) -> Void

    func makeNSView(context: Context) -> CourseButtonGrid { CourseButtonGrid() }

    func updateNSView(_ view: CourseButtonGrid, context: Context) {
        view.editCourse = editCourse
        view.grid = grid
        view.updateTiles(tiles, ink: ink, enabled: enabled)
    }
}

final class CourseButtonGrid: NSView {
    var editCourse: ((Int) -> Void)?
    private var tiles: [BoardTile] = []
    private var buttons: [CourseHitButton] = []

    override var isFlipped: Bool { true }

    // Two replicated hairlines keep the grid resolution-independent. Only the
    // small time labels and lesson glyphs have backing images, even on Retina.
    private let guides = CALayer()
    var grid: HourGrid? {
        didSet { if grid != oldValue { needsDisplay = true } }
    }

    override var wantsUpdateLayer: Bool { true }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }

    override func updateLayer() {
        guard let grid, let layer else { return }
        let scale = window?.backingScaleFactor ?? 1
        let pixel = 1 / scale
        let row = grid.minuteHeight * 60
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guides.sublayers = nil
        guides.frame = bounds
        if guides.superlayer == nil { layer.insertSublayer(guides, at: 0) }
        for day in 0..<7 where grid.today == day || grid.holidays.contains(day) {
            let tint = CALayer()
            tint.frame = CGRect(x: grid.left + CGFloat(day) * grid.columnWidth, y: 0,
                                width: grid.columnWidth, height: grid.height)
            tint.backgroundColor = (grid.holidays.contains(day) ? NSColor.systemOrange : .controlAccentColor)
                .withAlphaComponent(0.045).cgColor
            guides.addSublayer(tint)
        }
        func lines(_ rect: CGRect, count: Int, dx: CGFloat = 0, dy: CGFloat = 0) {
            let copies = CAReplicatorLayer()
            copies.frame = guides.bounds
            copies.instanceCount = count
            copies.instanceTransform = CATransform3DMakeTranslation(dx, dy, 0)
            let rule = CALayer()
            rule.backgroundColor = NSColor.separatorColor.cgColor
            rule.opacity = 0.55
            rule.frame = rect
            copies.addSublayer(rule)
            guides.addSublayer(copies)
        }
        lines(CGRect(x: grid.left, y: grid.top, width: 7 * grid.columnWidth, height: pixel),
              count: grid.hours + 1, dy: row)
        lines(CGRect(x: grid.left, y: 0, width: pixel, height: grid.height), count: 7, dx: grid.columnWidth)
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        for hour in 0...grid.hours {
            let time = CATextLayer()
            time.contentsScale = scale
            time.alignmentMode = .right
            time.font = font
            time.fontSize = font.pointSize
            time.foregroundColor = NSColor.secondaryLabelColor.cgColor
            time.string = ScheduleTime.format(grid.firstMinute + hour * 60)
            time.frame = CGRect(x: 0, y: (grid.top + CGFloat(hour) * row - 7).rounded(),
                                width: grid.left - 8, height: 16)
            guides.addSublayer(time)
        }
    }

    func updateTiles(_ newTiles: [BoardTile], ink: WeekGlyphCache, enabled: Bool) {
        guard tiles != newTiles || buttons.first?.isEnabled != enabled else { return }
        while buttons.count > newTiles.count { buttons.removeLast().removeFromSuperview() }
        while buttons.count < newTiles.count {
            let button = CourseHitButton(frame: .zero)
            button.target = self
            button.action = #selector(openCourse(_:))
            addSubview(button)
            buttons.append(button)
        }
        var sources = [LessonPosition: WeekGlyphCache.Source](minimumCapacity: newTiles.count)
        for (button, tile) in zip(buttons, newTiles) {
            let lesson = tile.lesson
            let source = ink.sources[lesson.position]?.button
            let details = lessonAccessibility(lesson, ongoing: tile.isInClass)
            button.isEnabled = enabled
            button.tag = lesson.courseIndex
            button.install(tile, borrowing: source)
            sources[lesson.position] = WeekGlyphCache.Source(button: button)
            button.toolTip = details
            button.setAccessibilityLabel(lesson.isExam ? String(localized: "Exam · \(lesson.courseName)") : lesson.courseName)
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
        let titleFont = rect.height < 32 || rect.width < 76
            ? (tile.isInClass ? Self.statusFont : Self.compactFont)
            : (tile.isInClass ? Self.activeFont : Self.titleFont)
        let lineHeight = ceil(titleFont.ascender - titleFont.descender + titleFont.leading)
        let titleY = rect.minY + (tile.separateExamBadge ? 21 : 4)
        let titleLimit = rect.maxY - titleY >= 61 ? 2 * lineHeight : lineHeight
        let titleText = lesson.isExam && !tile.separateExamBadge ? String(localized: "Exam · \(lesson.courseName)") : lesson.courseName
        let title = NSAttributedString(string: titleText, attributes: [
            .font: titleFont, .foregroundColor: NSColor.black,
            .strikethroughStyle: lesson.status.holiday == nil ? 0 : NSUnderlineStyle.single.rawValue
        ])
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        let titleHeight = min(titleLimit, ceil(title.boundingRect(
            with: NSSize(width: textWidth, height: titleLimit), options: options
        ).height))
        let titleRect = NSRect(x: textX, y: titleY, width: textWidth, height: titleHeight)
        title.draw(with: titleRect, options: options)
        var nextLine = titleRect.maxY + 3
        if tile.isInClass && rect.maxY - nextLine >= 47 && textWidth >= 62 {
            drawCaption(lesson.isExam ? String(localized: "Exam in Progress") : String(localized: "In Class"), at: NSPoint(x: textX, y: nextLine),
                        width: textWidth, font: Self.statusFont, emphasized: true)
            nextLine += 15
        }
        if rect.maxY - nextLine >= 13 {
            drawCaption(textWidth < 68 ? ScheduleTime.format(lesson.startMinute) : lesson.timeRange, at: NSPoint(x: textX, y: nextLine),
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

fileprivate final class CourseHitButton: NSButton {
    private var dots: CAShapeLayer?
    private var examBadge: CATextLayer?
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
        let tint = NSColor(CourseColor.tint(tile.lesson.color, position: tile.lesson.courseIndex, isExam: tile.lesson.isExam))
        let active = tile.isInClass
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let label = NSColor.labelColor.cgColor
            let highContrast = tile.highContrast
            let amount = active ? 0.30 : (highContrast ? 0.20 : 0.14)
            layer.backgroundColor = NSColor.controlBackgroundColor.blended(withFraction: amount, of: tint)?.cgColor
            layer.borderColor = label
            layer.borderWidth = active ? (highContrast ? 2.5 : 1.5) : (highContrast ? 0.75 : 0)
            if tile.lesson.isExam {
                let pattern = dots ?? CAShapeLayer()
                if dots == nil {
                    layer.insertSublayer(pattern, at: 0)
                    dots = pattern
                }
                if pattern.bounds.size != bounds.size {
                    pattern.frame = bounds
                    let points = CGMutablePath()
                    for y in stride(from: CGFloat(5), to: bounds.height - 2, by: 8) {
                        for x in stride(from: CGFloat(6), to: bounds.width - 2, by: 8) {
                            points.addEllipse(in: CGRect(x: x, y: y, width: 1.6, height: 1.6))
                        }
                    }
                    pattern.path = points
                }
                pattern.fillColor = NSColor.systemOrange.withAlphaComponent(0.35).cgColor
            } else if let dots {
                dots.removeFromSuperlayer()
                self.dots = nil
            }
            if tile.separateExamBadge {
                let badge = examBadge ?? CATextLayer()
                if examBadge == nil {
                    layer.addSublayer(badge)
                    examBadge = badge
                    badge.alignmentMode = .center
                    badge.font = NSFont.systemFont(ofSize: 10, weight: .bold)
                    badge.fontSize = 10
                    badge.cornerRadius = 7
                    badge.foregroundColor = NSColor.black.cgColor
                    badge.backgroundColor = NSColor(srgbRed: 1, green: 0.76, blue: 0.29, alpha: 1).cgColor
                }
                badge.contentsScale = scale
                badge.string = String(localized: "Exam")
                badge.frame = CGRect(x: active ? 12 : 9, y: 4, width: min(38, bounds.width - 15), height: 14)
            } else if let examBadge {
                examBadge.removeFromSuperlayer()
                self.examBadge = nil
            }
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
