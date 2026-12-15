import AppKit
import CoreGraphics
import Foundation
import zlib

extension TimetablePage {
    @MainActor static func examSymbol() -> CGImage? {
        let symbol = NSImage(systemSymbolName: "pencil.and.list.clipboard", accessibilityDescription: nil)
        let image = symbol?.withSymbolConfiguration(.init(pointSize: 48, weight: .medium))
        return image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    private static func surface(width: Int, height: Int) throws -> CGContext {
        let flags = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space, bitmapInfo: flags) else {
            throw ExportFailure.write
        }
        return context
    }

    func preview(maximum: CGFloat, symbol: CGImage?) throws -> CGImage {
        try Task.checkCancellation()
        let factor = min(4096, max(1, maximum)) / max(size.width, size.height)
        let context = try Self.surface(width: max(1, Int(ceil(size.width * factor))),
                                       height: max(1, Int(ceil(size.height * factor))))
        context.scaleBy(x: factor, y: factor)
        draw(in: context, symbol: symbol)
        guard let image = context.makeImage() else { throw ExportFailure.write }
        return image
    }

    static func writePDF(_ units: [ExportUnit], dark: Bool, to url: URL, symbol: CGImage?) throws {
        guard !units.isEmpty else { throw ExportFailure.empty }
        let bytes = NSMutableData()
        var defaultBox = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let sink = CGDataConsumer(data: bytes),
              let pdf = CGContext(consumer: sink, mediaBox: &defaultBox, nil) else { throw ExportFailure.write }
        for (i, unit) in units.enumerated() {
            try Task.checkCancellation()
            try autoreleasepool {
                let layout = try TimetablePage(unit: unit, index: i, count: units.count, dark: dark)
                var rect = CGRect(origin: .zero, size: layout.size)
                let box = NSData(bytes: &rect, length: MemoryLayout<CGRect>.size)
                pdf.beginPDFPage([kCGPDFContextMediaBox: box] as CFDictionary)
                layout.draw(in: pdf, symbol: symbol)
                pdf.endPDFPage()
            }
        }
        pdf.closePDF()
        try Task.checkCancellation()
        try (bytes as Data).write(to: url, options: .atomic)
    }

    static func writeImages(_ units: [ExportUnit], dark: Bool, scale: Int, to destination: URL,
                            symbol: CGImage?) throws -> [URL] {
        guard !units.isEmpty else { throw ExportFailure.empty }
        var results: [URL] = []
        do {
            for (i, unit) in units.enumerated() {
                try Task.checkCancellation()
                try autoreleasepool {
                    let layout = try TimetablePage(unit: unit, index: i, count: units.count, dark: dark)
                    let bytes = try layout.png(scale: scale, symbol: symbol)
                    try Task.checkCancellation()
                    if units.count == 1 {
                        try bytes.write(to: destination, options: .atomic)
                        results.append(destination)
                    } else {
                        let name = String(unit.timetable.plan.name.replacingOccurrences(of: "/", with: "-").prefix(52))
                        let date = ScheduleDate.format(unit.first, calendar: unit.engine.calendar)
                        let filename = "\(name)-\(date)-\(String(format: "%03d", i + 1))"
                        var suffix = 1
                        while true {
                            try Task.checkCancellation()
                            let base = suffix == 1 ? filename : "\(filename) (\(suffix))"
                            let url = destination.appending(path: base).appendingPathExtension("png")
                            do {
                                try bytes.write(to: url, options: .withoutOverwriting)
                                results.append(url)
                                break
                            } catch CocoaError.fileWriteFileExists {
                                suffix += 1
                            }
                        }
                    }
                }
            }
            return results
        } catch {
            if units.count > 1 { for url in results { try? FileManager.default.removeItem(at: url) } }
            throw error
        }
    }

    /// PNG scanlines are encoded in display order. A small guard region protects
    /// text baselines and antialiased paths where two strips meet.
    func png(scale: Int, symbol: CGImage?) throws -> Data {
        guard (1...3).contains(scale) else { throw ExportFailure.size }
        let width = Int(size.width) * scale, height = Int(size.height) * scale
        guard width > 0, width <= 16_384, height > 0, height <= 65_535, width * height <= 192_000_000 else {
            throw ExportFailure.size
        }
        let stride = 4 * width
        let rows = min(height, max(1, 2_097_152 / width - 8))
        let surface = try Self.surface(width: width, height: rows + 8)
        guard let start = surface.data?.assumingMemoryBound(to: UInt8.self) else { throw ExportFailure.write }
        let writer = try PNGWriter(width: width, height: height)
        var scanline = [UInt8](repeating: 0, count: stride + 1)
        var top = 0
        while top < height {
            try Task.checkCancellation()
            surface.saveGState()
            surface.translateBy(x: 0, y: CGFloat(rows + 4 - height + top))
            surface.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
            draw(in: surface, symbol: symbol)
            surface.restoreGState()
            let count = min(rows, height - top)
            for row in 0..<count {
                let pixels = start.advanced(by: stride * (row + 4))
                scanline.withUnsafeMutableBytes { buffer in
                    buffer.baseAddress!.advanced(by: 1).copyMemory(from: pixels, byteCount: stride)
                }
                try writer.append(&scanline)
            }
            top += count
        }
        return try writer.finish()
    }
}

private final class PNGWriter {
    private var bytes = Data([137, 80, 78, 71, 13, 10, 26, 10])
    private var stream = z_stream()
    private var compressed = [UInt8](repeating: 0, count: 65536)
    private var ready = false

    init(width: Int, height: Int) throws {
        guard deflateInit_(&stream, Z_BEST_SPEED, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw ExportFailure.write
        }
        ready = true
        var header = Data()
        header.appendNetworkOrder(UInt32(width))
        header.appendNetworkOrder(UInt32(height))
        header.append(contentsOf: [8, 6, 0, 0, 0])
        chunk("IHDR", header)
        chunk("sRGB", Data([0]))
    }

    deinit { if ready { deflateEnd(&stream) } }

    func append(_ row: inout [UInt8]) throws {
        try row.withUnsafeMutableBufferPointer { input in
            stream.next_in = input.baseAddress
            stream.avail_in = uInt(input.count)
            defer { stream.next_in = nil }
            while stream.avail_in > 0 { _ = try flush(Z_NO_FLUSH) }
        }
    }

    func finish() throws -> Data {
        while try flush(Z_FINISH) != Z_STREAM_END {}
        chunk("IEND", Data())
        return bytes
    }

    private func flush(_ mode: Int32) throws -> Int32 {
        let result = compressed.withUnsafeMutableBufferPointer { output -> Int32 in
            stream.next_out = output.baseAddress
            stream.avail_out = uInt(output.count)
            defer { stream.next_out = nil }
            return deflate(&stream, mode)
        }
        guard result == Z_OK || result == Z_STREAM_END else { throw ExportFailure.write }
        let length = compressed.count - Int(stream.avail_out)
        if length > 0 { chunk("IDAT", Data(compressed.prefix(length))) }
        return result
    }

    private func chunk(_ name: String, _ content: Data) {
        bytes.appendNetworkOrder(UInt32(content.count))
        let payload = Data(name.utf8) + content
        bytes.append(payload)
        let crc = payload.withUnsafeBytes { buffer in
            crc32(0, buffer.bindMemory(to: UInt8.self).baseAddress, uInt(buffer.count))
        }
        bytes.appendNetworkOrder(UInt32(truncatingIfNeeded: crc))
    }
}

private extension Data {
    mutating func appendNetworkOrder(_ value: UInt32) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }
}
