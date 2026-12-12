import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import zlib

// macOS adaptation of app/src/main/res/drawable/ic_launcher_foreground.xml. See the root LICENSE.

private let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
private let schoolBlue: UInt32 = 0x003DA5

private func color(_ hex: UInt32, opacity: CGFloat = 1) -> CGColor {
    CGColor(
        red: CGFloat((hex >> 16) & 0xff) / 255,
        green: CGFloat((hex >> 8) & 0xff) / 255,
        blue: CGFloat(hex & 0xff) / 255,
        alpha: opacity
    )
}

private func rounded(_ rect: CGRect, radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

private struct IconCanvas {
    let context: CGContext

    func fill(_ path: CGPath, color: CGColor) {
        context.setFillColor(color)
        context.addPath(path)
        context.fillPath()
    }

    func layer(_ path: CGPath, fillColor: CGColor, shadow: CGColor, offset: CGFloat, blur: CGFloat) {
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -offset), blur: blur, color: shadow)
        fill(path, color: fillColor)
        context.restoreGState()
    }

    func stroke(_ path: CGPath, color: CGColor, width: CGFloat) {
        context.setLineWidth(width)
        context.setStrokeColor(color)
        context.addPath(path)
        context.strokePath()
    }

    func gradient(_ path: CGPath, colors: [UInt32], from start: CGPoint, to end: CGPoint) {
        let stops = colors.map { color($0) }
        guard let gradient = CGGradient(colorsSpace: sRGB, colors: stops as CFArray, locations: nil) else { return }
        context.saveGState()
        context.addPath(path)
        context.clip()
        context.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.restoreGState()
    }

    func course(_ rect: CGRect, colors: [UInt32]) {
        gradient(rounded(rect, radius: 23), colors: colors,
                 from: CGPoint(x: rect.minX, y: rect.minY),
                 to: CGPoint(x: rect.maxX, y: rect.maxY))
    }
}

private func drawIcon(size: Int) -> Data? {
    // Render gradients at higher precision to avoid baking 8-bit dithering into every layer.
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
    guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 16, bytesPerRow: 0,
                                  space: sRGB, bitmapInfo: bitmapInfo) else { return nil }
    let scale = CGFloat(size) / 1024
    context.translateBy(x: 0, y: CGFloat(size))
    context.scaleBy(x: scale, y: -scale)
    let canvas = IconCanvas(context: context)

    let plate = rounded(CGRect(x: 96, y: 92, width: 832, height: 832), radius: 184)
    canvas.layer(plate, fillColor: color(0xF5F7FA), shadow: color(0x1D345A, opacity: 0.13),
                 offset: 7 * scale, blur: 13 * scale)
    canvas.gradient(plate, colors: [0xFFFFFF, 0xF5F7FA],
                    from: CGPoint(x: 340, y: 93), to: CGPoint(x: 615, y: 925))
    canvas.stroke(plate, color: color(0x15315A, opacity: 0.1), width: 1.6)

    // Center the layered calendar as a single mark within the tile.
    context.saveGState()
    context.translateBy(x: -14, y: -5)

    let rear = rounded(CGRect(x: 284, y: 241, width: 540, height: 496), radius: 83)
    canvas.layer(rear, fillColor: color(0x2668BC), shadow: color(0x153768, opacity: 0.13),
                 offset: 8 * scale, blur: 12 * scale)
    canvas.gradient(rear, colors: [0xA5DFFF, 0x519EEC, 0x185BB4],
                    from: CGPoint(x: 298, y: 223), to: CGPoint(x: 815, y: 722))

    let paper = rounded(CGRect(x: 227, y: 282, width: 570, height: 500), radius: 83)
    canvas.layer(paper, fillColor: color(schoolBlue), shadow: color(0x102E62, opacity: 0.21),
                 offset: 11 * scale, blur: 15 * scale)
    canvas.gradient(paper, colors: [0x205FC0, schoolBlue, 0x002D7A],
                    from: CGPoint(x: 245, y: 412), to: CGPoint(x: 778, y: 788))

    context.saveGState()
    context.addPath(paper)
    context.clip()
    let binding = CGPath(rect: CGRect(x: 227, y: 282, width: 570, height: 132), transform: nil)
    canvas.gradient(binding, colors: [0x5299EC, 0x2C70CF, 0x1856B6],
                    from: CGPoint(x: 233, y: 279), to: CGPoint(x: 790, y: 438))
    context.restoreGState()
    canvas.stroke(paper, color: color(0x81ADDF, opacity: 0.24), width: 2)

    for x in [CGFloat(345), 617] {
        let ring = rounded(CGRect(x: x, y: 237, width: 62, height: 104), radius: 28)
        canvas.layer(ring, fillColor: color(0x488BDE), shadow: color(0x14366D, opacity: 0.25),
                     offset: 5 * scale, blur: 6 * scale)
        canvas.gradient(ring, colors: [0x9ACDFB, 0x478BDF],
                        from: CGPoint(x: x, y: 237), to: CGPoint(x: x + 62, y: 341))
    }

    let lightBlue: [UInt32] = [0xA1D5FD, 0x6AA9EF]
    let mediumBlue: [UInt32] = [0x7CACEE, 0x548EDC]
    let paleBlue: [UInt32] = [0xD5EBFF, 0xA3CBFA]
    canvas.course(CGRect(x: 285, y: 455, width: 112, height: 98), colors: lightBlue)
    canvas.course(CGRect(x: 285, y: 591, width: 112, height: 124), colors: mediumBlue)
    canvas.course(CGRect(x: 456, y: 455, width: 112, height: 260), colors: paleBlue)
    canvas.course(CGRect(x: 627, y: 455, width: 112, height: 146), colors: mediumBlue)
    canvas.course(CGRect(x: 627, y: 637, width: 112, height: 78), colors: lightBlue)

    context.restoreGState()
    guard let image = context.makeImage(),
          let rgba8 = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                space: sRGB, bitmapInfo: bitmapInfo) else { return nil }
    rgba8.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))

    let png = NSMutableData()
    guard let output = rgba8.makeImage(),
          let destination = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil) else {
        return nil
    }
    // On the two largest canvases the long runs of identical colors compress better unfiltered.
    var properties: [CFString: Any] = [:]
    if size >= 512 {
        properties[kCGImagePropertyPNGDictionary] = [kCGImagePropertyPNGCompressionFilter: IMAGEIO_PNG_FILTER_NONE]
    }
    CGImageDestinationAddImage(destination, output, properties as CFDictionary)
    return CGImageDestinationFinalize(destination) ? png as Data : nil
}

private func appendBigEndian(_ value: UInt32, to data: inout Data) {
    withUnsafeBytes(of: value.bigEndian) { data.append(contentsOf: $0) }
}

private func compressImageData(_ png: Data, size: Int) -> Data {
    // Recompress the existing RGBA scanlines without modifying their pixels or PNG metadata.
    guard png.count > 29, png[24] == 8, png[25] == 6, png[28] == 0 else { return png }
    let idat = Array("IDAT".utf8)
    var original = Data()
    var first: Int?
    var end = 8
    var offset = 8
    while offset + 12 <= png.count {
        let length = png[offset..<(offset + 4)].reduce(0) { ($0 << 8) | Int($1) }
        let next = offset + 12 + length
        guard next <= png.count else { return png }
        if png[(offset + 4)..<(offset + 8)].elementsEqual(idat) {
            if first == nil { first = offset }
            end = next
            original.append(png[(offset + 8)..<(next - 4)])
        } else if first != nil {
            break
        }
        offset = next
    }
    guard let first else { return png }

    var scanlines = Data(count: (size * 4 + 1) * size)
    var unpackedLength = uLongf(scanlines.count)
    let unpacked = original.withUnsafeBytes { input in
        scanlines.withUnsafeMutableBytes { output in
            uncompress(output.bindMemory(to: Bytef.self).baseAddress, &unpackedLength,
                       input.bindMemory(to: Bytef.self).baseAddress, uLong(original.count))
        }
    }
    guard unpacked == Z_OK else { return png }

    var packedLength = compressBound(unpackedLength)
    var packed = Data(count: Int(packedLength))
    let result = scanlines.withUnsafeBytes { input in
        packed.withUnsafeMutableBytes { output in
            compress2(output.bindMemory(to: Bytef.self).baseAddress, &packedLength,
                      input.bindMemory(to: Bytef.self).baseAddress, unpackedLength, Z_BEST_COMPRESSION)
        }
    }
    guard result == Z_OK, packedLength < original.count else { return png }

    var chunk = Data(idat)
    chunk.append(packed.prefix(Int(packedLength)))
    let checksum = chunk.withUnsafeBytes {
        UInt32(crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt(chunk.count)))
    }
    var output = Data(png.prefix(first))
    appendBigEndian(UInt32(packedLength), to: &output)
    output.append(chunk)
    appendBigEndian(checksum, to: &output)
    output.append(png.suffix(from: end))
    return output
}

private func iconElement(_ type: String, containing content: Data) -> Data {
    var element = Data(type.utf8)
    appendBigEndian(UInt32(8 + content.count), to: &element)
    element.append(content)
    return element
}

guard (2...4).contains(CommandLine.arguments.count) else {
    print("Usage: swift draw-app-icon.swift CridNextBlue.icns [preview.png [CridNextWidget.icns]]")
    exit(64)
}

// Store each PNG pixel size once. AppKit selects it for both standard and Retina rendering.
let representations = [
    ("icp4", 16), ("icp5", 32), ("icp6", 64), ("ic07", 128), ("ic08", 256),
    ("ic09", 512), ("ic10", 1024)
]
var elements = Data()
var widgetElements = Data()
var preview: Data?
for (type, size) in representations {
    guard let png = drawIcon(size: size) else { throw CocoaError(.fileWriteUnknown) }
    let compressed = compressImageData(png, size: size)
    if size == 512 { preview = compressed }
    let element = iconElement(type, containing: compressed)
    elements.append(element)
    if size <= 128 { widgetElements.append(element) }
}
let output = URL(fileURLWithPath: CommandLine.arguments[1])
try iconElement("icns", containing: elements).write(to: output, options: .atomic)
if CommandLine.arguments.count >= 3, let preview {
    try preview.write(to: URL(fileURLWithPath: CommandLine.arguments[2]), options: .atomic)
}
if CommandLine.arguments.count == 4 {
    try iconElement("icns", containing: widgetElements).write(
        to: URL(fileURLWithPath: CommandLine.arguments[3]), options: .atomic)
}
