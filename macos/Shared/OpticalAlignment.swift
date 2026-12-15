import AppKit
import CoreText
import SwiftUI

/// A short label can have more visible ink on one side of its typographic midpoint.
/// Balance the outlines without moving the control, focus ring or hit area.
enum OpticalAlignment {
    private final class Measurements: NSCache<NSAttributedString, NSNumber>, @unchecked Sendable {}
    private static let measurements: Measurements = {
        let cache = Measurements()
        cache.countLimit = 384
        return cache
    }()

    /// Core Text measures upwards from the baseline. Ignore line spacing and
    /// empty advances, including those in the last word of a wrapped line.
    static func inkCenterAboveBaseline(_ line: CTLine, font: NSFont) -> CGFloat {
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        return bounds.isEmpty || !bounds.midY.isFinite ? font.capHeight / 2 : bounds.midY
    }

    /// SwiftUI supplies the real baseline. AppKit draws the first line at
    /// the rounded ascent. Subsequent lines must never shift a leading icon.
    static func firstLineCenter(_ title: NSAttributedString, width: CGFloat, font: NSFont,
                                baseline: CGFloat? = nil) -> CGFloat {
        let typesetter = CTTypesetterCreateWithAttributedString(title)
        let length = CTTypesetterSuggestLineBreak(typesetter, 0, width)
        guard length > 0 else { return (baseline ?? ceil(font.ascender)) - font.capHeight / 2 }
        let line = CTTypesetterCreateLine(typesetter, CFRange(location: 0, length: length))
        var ascent: CGFloat = 0
        if baseline == nil { CTLineGetTypographicBounds(line, &ascent, nil, nil) }
        return (baseline ?? ceil(ascent)) - inkCenterAboveBaseline(line, font: font)
    }

    static func shift(_ value: String, font: NSFont) -> CGFloat {
        guard !value.isEmpty, value.utf16.count <= 4, !value.contains(":") else { return 0 }
        let label = NSAttributedString(string: value, attributes: [.font: font])
        if let cached = measurements.object(forKey: label) { return CGFloat(cached.doubleValue) }
        let line = CTLineCreateWithAttributedString(label)
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let outline = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            guard let face = attributes[kCTFontAttributeName] else { continue }
            let runFont = face as! CTFont
            for i in 0..<CTRunGetGlyphCount(run) {
                var glyph = CGGlyph()
                var origin = CGPoint.zero
                let range = CFRange(location: i, length: 1)
                CTRunGetGlyphs(run, range, &glyph)
                CTRunGetPositions(run, range, &origin)
                if let path = CTFontCreatePathForGlyph(runFont, glyph, nil) {
                    outline.addPath(path, transform: .init(translationX: origin.x, y: origin.y))
                }
            }
        }
        let digits = value.allSatisfy(\.isNumber)
        let offset = correction(outline, advance: width, size: font.pointSize, digits: digits)
        measurements.setObject(NSNumber(value: Double(offset)), forKey: label)
        return offset
    }

    private static func correction(_ path: CGPath, advance: CGFloat, size: CGFloat, digits: Bool) -> CGFloat {
        let bounds = path.boundingBoxOfPath
        guard !bounds.isEmpty, advance > 0 else { return 0 }
        // Signed areas subtract counters in 0, 6, 8 and 9. No offscreen images
        // are created when scrolling to a new week or drawing an export.
        var previous = CGPoint.zero, first = CGPoint.zero
        var twiceArea: CGFloat = 0, moment: CGFloat = 0
        path.flattened(threshold: size / 256).applyWithBlock { entry in
            let element = entry.pointee
            if element.type == .moveToPoint {
                first = element.points[0]
                previous = first
                return
            }
            let end = element.type == .closeSubpath ? first : element.points[0]
            let cross = previous.x * end.y - end.x * previous.y
            twiceArea += cross
            moment += (previous.x + end.x) * cross
            previous = end
        }
        let centroid = abs(twiceArea) > 0.001 ? moment / (3 * twiceArea) : bounds.midX
        let center = bounds.midX + (centroid - bounds.midX) * (digits ? 0.60 : 0.30)
        let limit = size * (digits ? 0.085 : 0.045)
        return min(limit, max(-limit, advance / 2 - center))
    }
}

extension VerticalAlignment {
    private enum FirstLineInk: AlignmentID {
        static func defaultValue(in dimensions: ViewDimensions) -> CGFloat { dimensions[VerticalAlignment.center] }
    }

    static let firstLineInk = VerticalAlignment(FirstLineInk.self)
}

extension View {
    /// Give the title an explicit guide, leaving the icon at its native center.
    /// In a stack with a subtitle this guide propagates from the title alone.
    func firstLineInk(_ value: String, size: CGFloat = NSFont.systemFontSize,
                      weight: NSFont.Weight = .regular) -> some View {
        alignmentGuide(.firstLineInk) { dimensions in
            let font = NSFont.systemFont(ofSize: size, weight: weight)
            let title = NSAttributedString(string: value, attributes: [.font: font])
            return OpticalAlignment.firstLineCenter(title, width: dimensions.width, font: font,
                                                    baseline: dimensions[.firstTextBaseline])
        }
    }
}

struct CenteredGlyphs: View {
    let value: String
    let font: NSFont

    init(_ value: String, size: CGFloat, weight: NSFont.Weight = .regular) {
        self.value = value
        font = NSFont.systemFont(ofSize: size, weight: weight)
    }

    var body: some View {
        Text(verbatim: value)
            .font(Font(font))
            .offset(x: OpticalAlignment.shift(value, font: font))
    }
}
