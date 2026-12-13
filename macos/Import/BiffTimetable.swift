import Foundation

/// Compound File Binary container for the legacy BIFF8 exports from BNU.
private struct CompoundWorkbook {
    private static let end = UInt32(0xFFFFFFFE)
    private static let unused = UInt32.max
    private let bytes: SpreadsheetBytes
    private let sectorSize: Int
    private let sectorCount: Int
    private let fat: [UInt32]
    private let version: Int

    init(_ data: Data) throws {
        let bytes = SpreadsheetBytes(data: data)
        let version = try bytes.uint16(26)
        let shift = try bytes.uint16(30)
        guard (version == 3 && shift == 9) || (version == 4 && shift == 12),
              try bytes.uint16(28) == 0xFFFE, try bytes.uint16(32) == 6 else { throw CampusFileError.damaged }
        let sectorSize = 1 << shift
        guard data.count >= 2 * sectorSize, data.count % sectorSize == 0 else { throw CampusFileError.damaged }
        let sectorCount = data.count / sectorSize - 1
        let fatCount = Int(try bytes.uint32(44))
        let difatCount = Int(try bytes.uint32(72))
        let entriesPerSector = sectorSize / 4
        guard fatCount > 0, fatCount <= sectorCount, difatCount <= sectorCount,
              fatCount * entriesPerSector >= sectorCount,
              fatCount * sectorSize <= CampusSpreadsheet.maxBytes else { throw CampusFileError.damaged }

        var fatSectors = try stride(from: 76, to: 512, by: 4).map(bytes.uint32).filter { $0 != Self.unused }
        var difatSector = try bytes.uint32(68)
        var visited: Set<UInt32> = []
        for _ in 0..<difatCount {
            guard Int(difatSector) < sectorCount, visited.insert(difatSector).inserted else { throw CampusFileError.damaged }
            let offset = (Int(difatSector) + 1) * sectorSize
            for index in 0..<(entriesPerSector - 1) {
                let id = try bytes.uint32(offset + index * 4)
                if id != Self.unused { fatSectors.append(id) }
            }
            guard fatSectors.count <= fatCount else { throw CampusFileError.damaged }
            difatSector = try bytes.uint32(offset + sectorSize - 4)
        }
        guard fatSectors.count == fatCount, Set(fatSectors).count == fatCount else { throw CampusFileError.damaged }
        var fat: [UInt32] = []
        fat.reserveCapacity(fatCount * entriesPerSector)
        for sector in fatSectors {
            guard Int(sector) < sectorCount else { throw CampusFileError.damaged }
            let start = (Int(sector) + 1) * sectorSize
            for offset in stride(from: start, to: start + sectorSize, by: 4) {
                fat.append(try bytes.uint32(offset))
            }
        }
        self.bytes = bytes
        self.version = version
        self.sectorSize = sectorSize
        self.sectorCount = sectorCount
        self.fat = fat
    }

    func workbook() throws -> Data {
        let data = try stream(from: bytes.uint32(48))
        let directory = SpreadsheetBytes(data: data)
        var root: DirectoryEntry?
        var book: DirectoryEntry?
        for offset in stride(from: 0, to: directory.count, by: 128) {
            let kind = try directory.byte(offset + 66)
            guard kind == 2 || kind == 5 else { continue }
            let length = try directory.uint16(offset + 64)
            guard (2...64).contains(length), length.isMultiple(of: 2),
                  let name = String(data: try directory.slice(offset, length - 2), encoding: .utf16LittleEndian) else {
                throw CampusFileError.damaged
            }
            guard kind == 5 || ["workbook", "book"].contains(name.lowercased()) else { continue }
            let size = try version == 3 ? UInt64(directory.uint32(offset + 120)) : directory.uint64(offset + 120)
            guard size <= UInt64(bytes.count) else { throw CampusFileError.damaged }
            let entry = DirectoryEntry(start: try directory.uint32(offset + 116), size: Int(size))
            if kind == 5 { root = entry } else { book = entry }
        }
        guard let book, book.size > 0, try bytes.uint32(56) == 4096 else { throw CampusFileError.damaged }
        if book.size >= 4096 { return try stream(from: book.start, size: book.size) }
        guard let root, root.size > 0 else { throw CampusFileError.damaged }
        let miniFatSectors = Int(try bytes.uint32(64))
        guard (1...sectorCount).contains(miniFatSectors) else { throw CampusFileError.damaged }
        let miniFat = SpreadsheetBytes(data: try stream(from: bytes.uint32(60), size: miniFatSectors * sectorSize))
        let miniStream = SpreadsheetBytes(data: try stream(from: root.start, size: root.size))
        var id = book.start
        var result = Data()
        var seen: Set<UInt32> = []
        while result.count < book.size {
            guard Int(id) < miniFat.count / 4, seen.insert(id).inserted else { throw CampusFileError.damaged }
            let length = min(64, book.size - result.count)
            result.append(try miniStream.slice(Int(id) * 64, length))
            id = try miniFat.uint32(Int(id) * 4)
        }
        return result
    }

    private func stream(from initial: UInt32, size: Int? = nil) throws -> Data {
        var id = initial
        var result = Data()
        var seen: Set<UInt32> = []
        while id != Self.end {
            guard Int(id) < sectorCount, seen.insert(id).inserted else { throw CampusFileError.damaged }
            let length = min(sectorSize, size.map { $0 - result.count } ?? sectorSize)
            result.append(try bytes.slice((Int(id) + 1) * sectorSize, length))
            if result.count == size { return result }
            id = fat[Int(id)]
        }
        if let size, result.count != size { throw CampusFileError.damaged }
        return result
    }

    private struct DirectoryEntry {
        let start: UInt32
        let size: Int
    }
}

enum BiffTimetable {
    static func read(_ data: Data, worksheet: String?) throws -> [CampusTable] {
        let book = SpreadsheetBytes(data: try CompoundWorkbook(data).workbook())
        var position = 0
        var sheets: [(name: String, offset: Int)] = []
        var strings: [String] = []
        var uses1904Dates = false
        var hasEnd = false
        while position < book.count {
            let record = try next(book, position: &position)
            switch record.type {
            case 0x0085: // BOUNDSHEET
                if try record.bytes.byte(5) == 0, try record.bytes.byte(4) == 0 {
                    let wide = try record.bytes.byte(7) & 1 != 0
                    let length = Int(try record.bytes.byte(6)) * (wide ? 2 : 1)
                    let data = try record.bytes.slice(8, length)
                    guard let name = String(data: data, encoding: wide ? .utf16LittleEndian : .isoLatin1),
                          !name.isEmpty else { throw CampusFileError.damaged }
                    sheets.append((name, Int(try record.bytes.uint32(0))))
                    guard sheets.count <= 64 else { throw CampusFileError.oversized }
                }
            case 0x00FC: // SST followed by any CONTINUE records
                var chunks = [record.bytes]
                while position <= book.count - 4, try book.uint16(position) == 0x003C {
                    chunks.append(try next(book, position: &position).bytes)
                }
                var cursor = BiffStringCursor(chunks: chunks)
                try cursor.skip(4)
                let count = Int(try cursor.uint32())
                guard count <= CampusSpreadsheet.maxCells else { throw CampusFileError.oversized }
                strings = try (0..<count).map { _ in try cursor.readString() }
            case 0x0022: // DATEMODE
                let mode = try record.bytes.uint16(0)
                guard mode <= 1 else { throw CampusFileError.damaged }
                uses1904Dates = mode == 1
            case 0x002F: // FILEPASS (encrypted workbook)
                throw CampusFileError.unsupported
            case 0x000A:
                hasEnd = true
            default:
                break
            }
            if hasEnd { break }
        }
        guard hasEnd, Set(sheets.map(\.offset)).count == sheets.count else {
            throw CampusFileError.damaged
        }
        let index = try CampusSpreadsheet.worksheetIndex(named: worksheet, in: sheets.map(\.name))
        var table = try sheet(in: book, at: sheets[index].offset, strings: strings)
        table.uses1904Dates = uses1904Dates
        table.worksheetName = sheets[index].name
        return [table]
    }

    private static func sheet(in book: SpreadsheetBytes, at offset: Int, strings: [String]) throws -> CampusTable {
        var position = offset
        var cells: [CampusCell] = []
        var spans: [Int: Int] = [:]
        guard try next(book, position: &position).type == 0x0809 else { throw CampusFileError.damaged }
        func append(row: Int, column: Int, text: String) throws {
            guard row < CampusSpreadsheet.maxRows, column < CampusSpreadsheet.maxColumns,
                  cells.count < CampusSpreadsheet.maxCells else { throw CampusFileError.oversized }
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { cells.append(CampusCell(row: row, column: column, text: text)) }
        }
        while position < book.count {
            let record = try next(book, position: &position)
            let bytes = record.bytes
            switch record.type {
            case 0x00FD: // LABELSST
                let index = Int(try bytes.uint32(6))
                guard strings.indices.contains(index) else { throw CampusFileError.damaged }
                try append(row: bytes.uint16(0), column: bytes.uint16(2), text: strings[index])
            case 0x0204, 0x00D6: // LABEL and RSTRING
                var cursor = BiffStringCursor(chunks: [bytes])
                try cursor.skip(6)
                try append(row: bytes.uint16(0), column: bytes.uint16(2), text: cursor.readString())
            case 0x0203: // NUMBER
                try append(row: bytes.uint16(0), column: bytes.uint16(2), text: numeric(Double(bitPattern: bytes.uint64(6))))
            case 0x027E: // RK
                try append(row: bytes.uint16(0), column: bytes.uint16(2), text: numeric(rk(bytes.uint32(6))))
            case 0x00BD: // MULRK
                let row = try bytes.uint16(0)
                let first = try bytes.uint16(2)
                let last = try bytes.uint16(bytes.count - 2)
                guard last >= first, bytes.count == 6 + (last - first + 1) * 6 else { throw CampusFileError.damaged }
                for column in first...last {
                    try append(row: row, column: column, text: numeric(rk(bytes.uint32(6 + (column - first) * 6))))
                }
            case 0x00E5: // MERGEDCELLS
                let count = try bytes.uint16(0)
                try bytes.check(2, count * 8)
                for index in 0..<count {
                    let base = 2 + index * 8
                    let row = try bytes.uint16(base)
                    let first = try bytes.uint16(base + 4)
                    let last = try bytes.uint16(base + 6)
                    guard last >= first, last < CampusSpreadsheet.maxColumns,
                          row < CampusSpreadsheet.maxRows else { throw CampusFileError.oversized }
                    spans[row * CampusSpreadsheet.maxColumns + first] = last - first + 1
                }
            case 0x0006:
                throw CampusFileError.formula
            case 0x000A:
                for index in cells.indices {
                    let cell = cells[index]
                    cells[index].span = spans[cell.row * CampusSpreadsheet.maxColumns + cell.column] ?? 1
                }
                return CampusTable(cells: cells.sorted { ($0.row, $0.column) < ($1.row, $1.column) })
            default:
                break
            }
        }
        throw CampusFileError.damaged
    }

    private static func next(_ book: SpreadsheetBytes, position: inout Int) throws -> (type: Int, bytes: SpreadsheetBytes) {
        let type = try book.uint16(position)
        let length = try book.uint16(position + 2)
        let bytes = try book.slice(position + 4, length)
        position += 4 + length
        return (type, SpreadsheetBytes(data: bytes))
    }

    private static func rk(_ value: UInt32) -> Double {
        let number = value & 2 != 0 ? Double(Int32(bitPattern: value) >> 2)
            : Double(bitPattern: UInt64(value & 0xFFFFFFFC) << 32)
        return value & 1 == 0 ? number : number / 100
    }

    private static func numeric(_ value: Double) throws -> String {
        guard value.isFinite else { throw CampusFileError.damaged }
        return String(value)
    }
}

private struct BiffStringCursor {
    let chunks: [SpreadsheetBytes]
    private var chunk = 0
    private var offset = 0

    init(chunks: [SpreadsheetBytes]) { self.chunks = chunks }

    mutating func readString() throws -> String {
        let length = try uint16()
        let options = try byte()
        let formattingRuns = options & 8 == 0 ? 0 : try uint16()
        let phoneticBytes = options & 4 == 0 ? 0 : Int(try uint32())
        var wide = options & 1 != 0
        var characters: [UInt16] = []
        characters.reserveCapacity(length)
        for _ in 0..<length {
            if offset == chunks[chunk].count {
                chunk += 1
                offset = 0
                guard chunks.indices.contains(chunk), chunks[chunk].count > 0 else { throw CampusFileError.damaged }
                wide = try byte() & 1 != 0
            }
            guard chunks.indices.contains(chunk) else { throw CampusFileError.damaged }
            if wide {
                characters.append(UInt16(try chunks[chunk].uint16(offset)))
                offset += 2
            } else {
                characters.append(UInt16(try chunks[chunk].byte(offset)))
                offset += 1
            }
        }
        try skip(formattingRuns * 4 + phoneticBytes)
        return String(decoding: characters, as: UTF16.self)
    }

    mutating func skip(_ length: Int) throws {
        var remaining = length
        while remaining > 0 {
            try prepare()
            let count = min(remaining, chunks[chunk].count - offset)
            offset += count
            remaining -= count
        }
    }

    mutating func uint32() throws -> UInt32 {
        try UInt32(uint16()) | (UInt32(uint16()) << 16)
    }

    private mutating func uint16() throws -> Int {
        try Int(byte()) | (Int(byte()) << 8)
    }

    private mutating func byte() throws -> UInt8 {
        try prepare()
        let value = try chunks[chunk].byte(offset)
        offset += 1
        return value
    }

    private mutating func prepare() throws {
        while chunks.indices.contains(chunk), offset == chunks[chunk].count {
            chunk += 1
            offset = 0
        }
        guard chunks.indices.contains(chunk) else { throw CampusFileError.damaged }
    }
}
