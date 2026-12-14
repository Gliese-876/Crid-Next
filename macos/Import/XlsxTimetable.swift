import Compression
import Foundation
import zlib

enum XlsxTimetable {
    static func read(_ data: Data, worksheet: String?) throws -> [CampusTable] {
        let archive = try WorkbookZip(data)
        guard let definition = try archive.read("xl/workbook.xml") else { throw CampusFileError.damaged }
        let workbook = try xml(definition)
        let calendar = try workbook.nodes(forXPath: "/*[local-name()='workbook']/*[local-name()='workbookPr']/@date1904")
        let uses1904Dates: Bool
        switch calendar.first?.stringValue {
        case nil, "0", "false": uses1904Dates = false
        case "1", "true": uses1904Dates = true
        default: throw CampusFileError.damaged
        }
        let sheets = try visibleWorksheets(in: archive, workbook: workbook)
        let index = try CampusSpreadsheet.worksheetIndex(named: worksheet, in: sheets.map(\.name))
        let shared: [String]
        if let data = try archive.read("xl/sharedStrings.xml") {
            let document = try xml(data)
            let items = try document.nodes(forXPath: "//*[local-name()='si']")
            guard items.count <= CampusSpreadsheet.maxCells else { throw CampusFileError.oversized }
            shared = try items.map(textRuns)
        } else {
            shared = []
        }
        guard let data = try archive.read(sheets[index].path) else { throw CampusFileError.damaged }
        var table = try sheet(xml(data), shared: shared)
        table.uses1904Dates = uses1904Dates
        table.worksheetName = sheets[index].name
        return [table]
    }

    private static func visibleWorksheets(in archive: WorkbookZip, workbook: XMLDocument) throws -> [(name: String, path: String)] {
        guard let relationships = try archive.read("xl/_rels/workbook.xml.rels") else { throw CampusFileError.damaged }
        let relations = try xml(relationships).nodes(forXPath: "/*[local-name()='Relationships']/*[local-name()='Relationship']")
        let base = URL(fileURLWithPath: "/xl/workbook.xml")
        var paths: [String: String] = [:]
        for case let relation as XMLElement in relations {
            guard relation.attribute(forName: "Type")?.stringValue?.hasSuffix("/worksheet") == true,
                  relation.attribute(forName: "TargetMode")?.stringValue != "External" else { continue }
            guard let id = relation.attribute(forName: "Id")?.stringValue, paths[id] == nil,
                  let target = relation.attribute(forName: "Target")?.stringValue,
                  let url = URL(string: target, relativeTo: base)?.absoluteURL, url.isFileURL,
                  url.host == nil || url.host == "", url.query == nil, url.fragment == nil else { throw CampusFileError.damaged }
            paths[id] = String(url.standardized.path.dropFirst())
        }
        let nodes = try workbook.nodes(forXPath: "/*[local-name()='workbook']/*[local-name()='sheets']/*[local-name()='sheet']")
        guard nodes.count <= 64 else { throw CampusFileError.oversized }
        var result: [(name: String, path: String)] = []
        for case let node as XMLElement in nodes {
            guard (node.attribute(forName: "state")?.stringValue ?? "visible") == "visible" else { continue }
            guard let id = node.attributes?.first(where: { $0.localName == "id" })?.stringValue,
                  let name = node.attribute(forName: "name")?.stringValue, !name.isEmpty else { throw CampusFileError.damaged }
            if let path = paths[id] { result.append((name, path)) }
        }
        return result
    }

    private static func sheet(_ document: XMLDocument, shared: [String]) throws -> CampusTable {
        let nodes = try document.nodes(forXPath: "//*[local-name()='sheetData']/*[local-name()='row']/*[local-name()='c']")
        guard nodes.count <= CampusSpreadsheet.maxCells else { throw CampusFileError.oversized }
        var spans: [Int: Int] = [:]
        for case let element as XMLElement in try document.nodes(forXPath: "//*[local-name()='mergeCell']") {
            let parts = (element.attribute(forName: "ref")?.stringValue ?? "").split(separator: ":")
            guard parts.count == 2, let first = address(String(parts[0])), let last = address(String(parts[1])),
                  last.column >= first.column else { throw CampusFileError.damaged }
            spans[first.row * CampusSpreadsheet.maxColumns + first.column] = last.column - first.column + 1
        }
        var cells: [CampusCell] = []
        for case let element as XMLElement in nodes {
            guard let position = address(element.attribute(forName: "r")?.stringValue ?? "") else {
                throw CampusFileError.damaged
            }
            let children = (element.children ?? []).compactMap { $0 as? XMLElement }
            if children.contains(where: { $0.localName == "f" || $0.name == "f" }) { throw CampusFileError.formula }
            let value = children.first(where: { $0.localName == "v" || $0.name == "v" })?.stringValue ?? ""
            let text: String
            switch element.attribute(forName: "t")?.stringValue {
            case "s":
                guard let index = Int(value), shared.indices.contains(index) else { throw CampusFileError.damaged }
                text = shared[index]
            case "inlineStr":
                text = try textRuns(element)
            default:
                text = value
            }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                cells.append(CampusCell(row: position.row, column: position.column, text: text,
                                        span: spans[position.row * CampusSpreadsheet.maxColumns + position.column] ?? 1))
            }
        }
        return CampusTable(cells: cells.sorted { ($0.row, $0.column) < ($1.row, $1.column) })
    }

    private static func address(_ value: String) -> (row: Int, column: Int)? {
        guard value.utf8.count <= 8 else { return nil }
        let columnPart = value.utf8.prefix(while: { (65...90).contains($0) })
        let column = columnPart.reduce(0) { $0 * 26 + Int($1 - 64) }
        guard (1...CampusSpreadsheet.maxColumns).contains(column),
              let row = Int(String(decoding: value.utf8.dropFirst(columnPart.count), as: UTF8.self)),
              (1...CampusSpreadsheet.maxRows).contains(row) else { return nil }
        return (row - 1, column - 1)
    }

    private static func textRuns(_ element: XMLNode) throws -> String {
        try element.nodes(forXPath: ".//*[local-name()='t']").compactMap(\.stringValue).joined()
    }

    private static func xml(_ data: Data) throws -> XMLDocument {
        guard let text = String(data: data, encoding: .utf8),
              text.range(of: "<!DOCTYPE", options: .caseInsensitive) == nil,
              text.range(of: "<!ENTITY", options: .caseInsensitive) == nil else { throw CampusFileError.damaged }
        return try XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever])
    }
}

/// Reads only spreadsheet XML, with no extraction to disk and a bounded output buffer.
private struct WorkbookZip {
    private let bytes: SpreadsheetBytes
    private let entries: [String: Entry]

    init(_ data: Data) throws {
        let bytes = SpreadsheetBytes(data: data)
        let end = try Self.directoryEnd(in: bytes)
        let count = try bytes.uint16(end + 10)
        let size = Int(try bytes.uint32(end + 12))
        var offset = Int(try bytes.uint32(end + 16))
        let centralStart = offset
        try bytes.check(offset, size)
        guard (1...256).contains(count), offset + size <= end,
              try bytes.uint16(end + 4) == 0, try bytes.uint16(end + 6) == 0,
              try bytes.uint16(end + 8) == count else { throw CampusFileError.damaged }
        let centralEnd = offset + size
        var entries: [String: Entry] = [:]
        var total = 0
        for _ in 0..<count {
            guard offset <= centralEnd - 46, try bytes.uint32(offset) == 0x02014B50 else { throw CampusFileError.damaged }
            let nameLength = try bytes.uint16(offset + 28)
            let extra = try bytes.uint16(offset + 30)
            let comment = try bytes.uint16(offset + 32)
            let next = offset + 46 + nameLength + extra + comment
            guard next <= centralEnd,
                  let name = String(data: try bytes.slice(offset + 46, nameLength), encoding: .utf8),
                  !name.isEmpty, entries[name] == nil else { throw CampusFileError.damaged }
            let outputSize = Int(try bytes.uint32(offset + 24))
            total += outputSize
            guard total <= 64 * 1024 * 1024 else { throw CampusFileError.oversized }
            let inputSize = Int(try bytes.uint32(offset + 20))
            let local = Int(try bytes.uint32(offset + 42))
            guard local < centralStart else { throw CampusFileError.damaged }
            entries[name] = Entry(local: local, flags: try bytes.uint16(offset + 8),
                                  method: try bytes.uint16(offset + 10), checksum: try bytes.uint32(offset + 16),
                                  inputSize: inputSize, outputSize: outputSize)
            offset = next
        }
        self.bytes = bytes
        self.entries = entries
    }

    func read(_ path: String) throws -> Data? {
        guard let entry = entries[path] else { return nil }
        let local = entry.local
        guard entry.flags & 1 == 0, try bytes.uint32(local) == 0x04034B50,
              try bytes.uint16(local + 8) == entry.method else { throw CampusFileError.damaged }
        let offset = try local + 30 + bytes.uint16(local + 26) + bytes.uint16(local + 28)
        let source = try bytes.slice(offset, entry.inputSize)
        let output: Data
        switch entry.method {
        case 0:
            guard entry.inputSize == entry.outputSize else { throw CampusFileError.damaged }
            output = source
        case 8:
            guard !source.isEmpty, entry.outputSize > 0 else { throw CampusFileError.damaged }
            var inflated = Data(count: entry.outputSize + 1)
            let length = inflated.withUnsafeMutableBytes { result in
                source.withUnsafeBytes { input in
                    compression_decode_buffer(result.bindMemory(to: UInt8.self).baseAddress!, result.count,
                                              input.bindMemory(to: UInt8.self).baseAddress!, input.count,
                                              nil, COMPRESSION_ZLIB)
                }
            }
            guard length == entry.outputSize else { throw CampusFileError.damaged }
            inflated.removeLast()
            output = inflated
        default:
            throw CampusFileError.unsupported
        }
        let checksum = output.withUnsafeBytes { raw in
            crc32(0, raw.bindMemory(to: UInt8.self).baseAddress, uInt(raw.count))
        }
        guard checksum == entry.checksum else { throw CampusFileError.damaged }
        return output
    }

    private static func directoryEnd(in bytes: SpreadsheetBytes) throws -> Int {
        guard bytes.count >= 22 else { throw CampusFileError.damaged }
        for offset in stride(from: bytes.count - 22, through: max(0, bytes.count - 65_557), by: -1) {
            if try bytes.uint32(offset) == 0x06054B50,
               try offset + 22 + bytes.uint16(offset + 20) == bytes.count { return offset }
        }
        throw CampusFileError.damaged
    }

    struct Entry {
        let local: Int
        let flags: Int
        let method: Int
        let checksum: UInt32
        let inputSize: Int
        let outputSize: Int
    }
}
