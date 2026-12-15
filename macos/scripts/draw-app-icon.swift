import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// The same grid and meeting symbol drive the masked Android icon and the
// dimensional Mac artwork. The Mac layers carry shape only; Icon Composer
// supplies their colors, lighting and the system's appearance variants.
guard CommandLine.arguments.count == 2 else {
    print("Usage: swift macos/scripts/draw-app-icon.swift macos/Configuration/AppIcon.icon")
    exit(64)
}
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let assets = directory.appending(path: "Assets")
try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
let white = CGColor(gray: 1, alpha: 1)
func layer(_ name: String, _ draw: (CGContext) -> Void) throws {
    let side = 1024
    let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.translateBy(x: 0, y: 1024)
    context.scaleBy(x: 1, y: -1)
    context.translateBy(x: 512, y: 512)
    context.scaleBy(x: 1.07, y: 1.07)
    context.translateBy(x: -512, y: -507)
    context.setFillColor(white)
    draw(context)
    let url = assets.appending(path: "\(name).png")
    let sink = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(sink, context.makeImage()!, nil)
    if !CGImageDestinationFinalize(sink) { throw CocoaError(.fileWriteUnknown) }
}
func rectangle(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) {
    c.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h),
                     cornerWidth: r, cornerHeight: r, transform: nil))
    c.fillPath()
}
try layer("Sheet") { c in
    rectangle(c, 216, 279, 592, 520, 110)
    c.setBlendMode(.clear)
    for x: CGFloat in [332, 588] { rectangle(c, x, 249, 104, 146, 52) }
}
try layer("Binding") { c in
    for x: CGFloat in [349, 605] { rectangle(c, x, 211, 70, 158, 35) }
}
try layer("Morning") { c in
    rectangle(c, 293, 437, 280, 126, 42)
}
try layer("Now") { c in
    c.fillEllipse(in: CGRect(x: 605, y: 437, width: 126, height: 126))
}
try layer("Afternoon") { c in
    rectangle(c, 451, 597, 280, 126, 42)
}
try layer("Short") { c in
    rectangle(c, 293, 597, 126, 126, 42)
}
