import AppKit
import SwiftUI

// Adapted from Fangyuanz06’s layer-backed course buttons in Crid Next #3.
struct BoardTile: Equatable {
    let lesson: ScheduledLesson
    let frame: CGRect
    let isInClass: Bool
    let highContrast: Bool

    let progress: CGFloat
    let choices: [ScheduledLesson]
    let summary: String?

    // Dates, frames' origins and fills can differ without changing a single glyph.
    func hasSameInk(as other: Self) -> Bool {
        summary == other.summary && frame.size == other.frame.size && isInClass == other.isInClass && highContrast == other.highContrast
            && lesson.status.holiday == other.lesson.status.holiday && lesson.isExam == other.lesson.isExam
            && lesson.courseName == other.lesson.courseName
            && lesson.startMinute == other.lesson.startMinute && lesson.endMinute == other.lesson.endMinute
            && lesson.lesson.location == other.lesson.lesson.location && lesson.isOtherWeek == other.lesson.isOtherWeek
    }
}

// Borrow masks from the visible week while preparing its neighbour. These references
// never keep a course, a bitmap or an offscreen hosting tree alive.
@MainActor final class WeekGlyphCache {
    fileprivate struct Source { weak var button: CourseHitButton? }
    fileprivate var sources: [LessonPosition: Source] = [:]
}

struct WeekCourseButtons: NSViewRepresentable {
    let tiles: [BoardTile]
    let ink: WeekGlyphCache
    @Environment(\.isEnabled) private var enabled
    let editCourse: (BoardTile, Bool) -> Void

    func makeNSView(context: Context) -> CourseButtonGrid { CourseButtonGrid() }

    func updateNSView(_ view: CourseButtonGrid, context: Context) {
        view.editCourse = editCourse
        view.updateTiles(tiles, ink: ink, enabled: enabled)
    }
}

final class CourseButtonGrid: NSView {
    var editCourse: ((BoardTile, Bool) -> Void)?
    private var tiles: [BoardTile] = []
    private var buttons: [CourseHitButton] = []

    override var isFlipped: Bool { true }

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
            if let summary = tile.summary {
                let names = tile.choices.prefix(8).map(\.courseName).joined(separator: ", ")
                button.toolTip = summary + "\n" + names
                button.setAccessibilityLabel(summary)
                button.setAccessibilityValue(names)
                continue
            }
            button.toolTip = details
            button.setAccessibilityLabel(lesson.isExam ? String(crid: "Exam · \(lesson.courseName)") : lesson.courseName)
            button.setAccessibilityValue(details)
        }
        ink.sources = sources
        tiles = newTiles
    }

    @objc private func openCourse(_ sender: CourseHitButton) {
        guard let tile = sender.tile else { return }
        let event = NSApp.currentEvent
        let edit = event?.type == .leftMouseUp && (event?.clickCount ?? 0) > 1
        editCourse?(tile, edit)
    }
}

@MainActor private enum CourseTileInk {
    private static let titleFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
    private static let compactFont = NSFont.systemFont(ofSize: 11, weight: .semibold)
    private static let timeFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
    private static let locationFont = NSFont.systemFont(ofSize: 11, weight: .medium)
    private static let smallLocationFont = NSFont.systemFont(ofSize: 10, weight: .medium)
    private static let examSymbol = TimetablePage.examSymbol()
    private static let titleStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        style.lineBreakStrategy = .pushOut
        return style
    }()
    private static let captionStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingMiddle
        return style
    }()

    static func draw(_ tile: BoardTile, in rect: CGRect) {
        let lesson = tile.lesson
        let leading: CGFloat = rect.width < 82 ? 5 : 8
        let textWidth = max(1, rect.width - leading * 2)
        let textX = rect.minX + leading
        let symbolWidth: CGFloat = lesson.isExam && textWidth > 24 ? 16 : 0
        let titleFont = rect.height < 32 || rect.width < 82 ? Self.compactFont : Self.titleFont
        let lineHeight = ceil(titleFont.pointSize * 1.50)
        let titleY = rect.minY + (rect.height < 34 ? 3 : 6)
        let bottom = rect.maxY - (tile.isInClass ? 11 : 4)
        let titleLimit = bottom - titleY >= 2 * lineHeight + 16 ? 2 * lineHeight : lineHeight
        let titleText = tile.summary ?? lesson.courseName
        if symbolWidth > 0, let symbol = examSymbol, let cg = NSGraphicsContext.current?.cgContext {
            let h: CGFloat = 13
            let mask = CGRect(x: 0, y: 0, width: h * CGFloat(symbol.width) / CGFloat(symbol.height), height: h)
            cg.saveGState()
            cg.translateBy(x: textX, y: titleY + h + 0.5)
            cg.scaleBy(x: 1, y: -1)
            cg.clip(to: mask, mask: symbol)
            cg.setFillColor(gray: 0, alpha: 1)
            cg.fill(mask)
            cg.restoreGState()
        }
        let title = NSAttributedString(string: titleText, attributes: [
            .font: titleFont, .foregroundColor: NSColor.black,
            .paragraphStyle: Self.titleStyle,
            .strikethroughStyle: lesson.status.holiday == nil ? 0 : NSUnderlineStyle.single.rawValue
        ])
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        let titleHeight = min(titleLimit, ceil(title.boundingRect(
            with: NSSize(width: textWidth - symbolWidth, height: titleLimit + lineHeight),
            options: [.usesLineFragmentOrigin]
        ).height))
        let titleRect = NSRect(x: textX + symbolWidth, y: titleY, width: textWidth - symbolWidth, height: titleHeight)
        title.draw(with: titleRect, options: options)
        var nextLine = titleRect.maxY + 2
        let secondary = tile.summary == nil ? lesson.lesson.location : lesson.courseName
        if bottom - nextLine >= 13, !secondary.isEmpty {
            drawCaption(secondary, at: NSPoint(x: textX, y: nextLine),
                        width: textWidth, font: rect.width < 82 ? Self.smallLocationFont : Self.locationFont, emphasized: tile.isInClass || tile.highContrast)
            nextLine += 15
        }
        if bottom - nextLine >= 12 {
            drawCaption(textWidth < 68 ? ScheduleTime.format(lesson.startMinute) : lesson.timeRange,
                        at: NSPoint(x: textX, y: nextLine), width: textWidth, font: Self.timeFont,
                        emphasized: tile.isInClass || tile.highContrast)
        }
    }

    private static func drawCaption(_ value: String, at origin: NSPoint, width: CGFloat, font: NSFont, emphasized: Bool) {
        let text = NSAttributedString(string: value, attributes: [
            .font: font, .foregroundColor: emphasized ? NSColor.black : NSColor(white: 0.18, alpha: 1),
            .paragraphStyle: Self.captionStyle
        ])
        let height = ceil(font.ascender - font.descender + font.leading)
        text.draw(with: NSRect(origin: origin, size: NSSize(width: width, height: height)),
                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}

final class CourseHitButton: NSButton {
    private var referenceOutline: CAShapeLayer?
    private var liveTrack: CAShapeLayer?
    private var liveFill: CAShapeLayer?
    private let ink = CALayer()
    private let stencil = CALayer()
    private(set) var tile: BoardTile?
    // Two title lines plus time and room. Taller cards only extend the fill.
    private static let maxInkHeight: CGFloat = 76

    override init(frame: NSRect) {
        super.init(frame: frame)
        title = ""
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = MacMetrics.cellCorner
        layer?.cornerCurve = .continuous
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
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let tone = CourseTone(color: tile.lesson.color, index: tile.lesson.courseIndex,
                                  exam: tile.lesson.isExam, dark: dark, active: tile.isInClass,
                                  reference: tile.lesson.isOtherWeek, contrast: tile.highContrast)
            let label = NSColor(crid: tone.ink).cgColor
            layer.backgroundColor = NSColor(crid: tone.fill).cgColor
            if tile.lesson.isOtherWeek || tile.highContrast {
                let outline = referenceOutline ?? CAShapeLayer()
                if referenceOutline == nil {
                    layer.addSublayer(outline)
                    referenceOutline = outline
                    outline.fillColor = nil
                    outline.lineWidth = 1
                }
                outline.frame = bounds
                outline.path = CGPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerWidth: MacMetrics.cellCorner,
                                      cornerHeight: MacMetrics.cellCorner, transform: nil)
                outline.lineDashPattern = tile.lesson.isOtherWeek ? [4, 3] : nil
                outline.strokeColor = label.copy(alpha: tile.highContrast ? 0.9 : 0.48)
            } else if let referenceOutline {
                referenceOutline.removeFromSuperlayer()
                self.referenceOutline = nil
            }
            if tile.isInClass && bounds.width >= 24 && bounds.height >= 32 {
                let track = liveTrack ?? CAShapeLayer()
                let fill = liveFill ?? CAShapeLayer()
                if liveTrack == nil {
                    liveTrack = track
                    liveFill = fill
                    for line in [track, fill] {
                        line.lineWidth = 2
                        line.lineCap = .round
                        layer.addSublayer(line)
                    }
                }
                let path = CGMutablePath()
                path.move(to: CGPoint(x: 8, y: bounds.height - 6))
                path.addLine(to: CGPoint(x: bounds.width - 8, y: bounds.height - 6))
                for line in [track, fill] { line.frame = bounds; line.path = path }
                track.strokeColor = label.copy(alpha: 0.23)
                fill.strokeColor = label
                fill.strokeEnd = tile.progress
            } else if let liveTrack {
                liveTrack.removeFromSuperlayer()
                liveFill?.removeFromSuperlayer()
                self.liveTrack = nil
                liveFill = nil
            }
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
        NSBezierPath(roundedRect: bounds, xRadius: MacMetrics.cellCorner, yRadius: MacMetrics.cellCorner).fill()
    }
}
