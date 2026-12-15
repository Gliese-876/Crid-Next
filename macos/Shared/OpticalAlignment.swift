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
