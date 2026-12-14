import CoreFoundation
import Foundation

struct ExamImport {
    let timetable: SavedTimetable
    let additions: Int
    let warnings: [String]

    init(_ plan: PlanPackage, addingTo current: SavedTimetable) throws {
        guard plan.courses.allSatisfy(\.isExam) else { throw PlanCodecError.invalidStructure }
        try PlanCodec.validate(plan, term: current.term)
        var result = current
        var indices: [String: Int] = [:]
        var known: [String: Set<Lesson>] = [:]
        var ids = Set(current.plan.courses.map(\.id))
        var additions = 0
        var warnings: [String] = []
        for (index, course) in current.plan.courses.enumerated() where course.isExam {
            let key = CampusCourseIdentity.key(course.name)
            indices[key] = index
            known[key, default: []].formUnion(course.lessons)
        }
        for var course in plan.courses {
            let key = CampusCourseIdentity.key(course.name)
            let added = course.lessons.filter { known[key, default: []].insert($0).inserted }
            guard !added.isEmpty else { continue }
            additions += added.count
            if let index = indices[key] {
                var previous = result.plan.courses[index]
                previous.lessons.append(contentsOf: added)
                for (label, value) in course.extra {
                    var field = label
                    var suffix = 2
                    while let old = previous.extra[field], old != value {
                        field = "\(label)（\(suffix)）"
                        suffix += 1
                    }
                    previous.extra[field] = value
                }
                if previous.credits.isEmpty { previous.credits = course.credits }
                result.plan.courses[index] = previous
                warnings.append(String(localized: "Check the times, rooms and seats for the different exams for \(course.name)."))
            } else {
                if !ids.insert(course.id).inserted {
                    course.id = UUID().uuidString
                    ids.insert(course.id)
                }
                indices[key] = result.plan.courses.count
                course.lessons = added
                result.plan.courses.append(course)
            }
        }
        try PlanCodec.validate(result.plan)
        self.timetable = result
        self.additions = additions
        self.warnings = warnings
    }
}

enum CampusFileError: LocalizedError {
    case unsupported, oversized, damaged, formula
    case invalidTimetable(String)
    case chooseWorksheet([String])

    var errorDescription: String? {
        switch self {
        case .unsupported: String(localized: "Choose a BNU XLS, XLSX, or HTML timetable export.")
        case .oversized: String(localized: "The timetable file exceeds the import limits.")
        case .damaged: String(localized: "The spreadsheet could not be read. Download the timetable again.")
        case .formula: String(localized: "The spreadsheet contains formulas. Export the original timetable or paste the values into a new sheet.")
        case .invalidTimetable(let detail): detail
        case .chooseWorksheet: String(localized: "Choose a worksheet to import.")
        }
    }
}

struct CampusCell {
    let row: Int
    let column: Int
    let text: String
    var span = 1
    var blocks: [String] = []
}

struct CampusTable {
    var cells: [CampusCell]
    var semester: String?
    var uses1904Dates = false
    var worksheetName: String?

    var rows: [[CampusCell]] {
        let grouped = Dictionary(grouping: cells, by: \.row)
        return grouped.keys.sorted().compactMap { grouped[$0] }
    }
}

enum CampusSpreadsheet {
    static let maxBytes = 15 * 1024 * 1024
    static let maxCells = 200_000
    static let maxRows = 4096
    static let maxColumns = 128

    static func read(_ data: Data, worksheet: String? = nil) throws -> [CampusTable] {
        guard data.count <= maxBytes else { throw CampusFileError.oversized }
        guard !data.isEmpty else { throw CampusFileError.damaged }
        if data.starts(with: [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]) {
            return try BiffTimetable.read(data, worksheet: worksheet)
        }
        if data.starts(with: [0x50, 0x4B, 0x03, 0x04]) {
            return try XlsxTimetable.read(data, worksheet: worksheet)
        }
        guard let text = htmlText(data),
              text.prefix(4096).range(of: #"<(?:!DOCTYPE\s+html|html|table)\b"#,
                                      options: [.regularExpression, .caseInsensitive]) != nil else {
            throw CampusFileError.unsupported
        }
        return try HTMLTimetable.read(text)
    }

    static func worksheetIndex(named name: String?, in names: [String]) throws -> Int {
        guard !names.isEmpty, Set(names).count == names.count else { throw CampusFileError.damaged }
        if let name {
            guard let index = names.firstIndex(of: name) else { throw CampusFileError.damaged }
            return index
        }
        guard names.count == 1 else { throw CampusFileError.chooseWorksheet(names) }
        return 0
    }

    private static func htmlText(_ data: Data) -> String? {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        ))
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: gb18030)
    }
}

/// Bounds-checked little-endian reads for the ZIP, OLE, and BIFF formats.
struct SpreadsheetBytes {
    let data: Data
    var count: Int { data.count }

    func byte(_ offset: Int) throws -> UInt8 {
        try check(offset, 1)
        return data[data.startIndex + offset]
    }

    func uint16(_ offset: Int) throws -> Int {
        try Int(byte(offset)) | (Int(byte(offset + 1)) << 8)
    }

    func uint32(_ offset: Int) throws -> UInt32 {
        try UInt32(uint16(offset)) | (UInt32(uint16(offset + 2)) << 16)
    }

    func uint64(_ offset: Int) throws -> UInt64 {
        try UInt64(uint32(offset)) | (UInt64(uint32(offset + 4)) << 32)
    }

    func slice(_ offset: Int, _ length: Int) throws -> Data {
        try check(offset, length)
        let first = data.startIndex + offset
        return data[first..<(first + length)]
    }

    func check(_ offset: Int, _ length: Int) throws {
        guard offset >= 0, length >= 0, offset <= count, length <= count - offset else {
            throw CampusFileError.damaged
        }
    }
}

private enum HTMLTimetable {
    private static let ignored: Set<String> = [
        "script", "style", "input", "button", "select", "option", "textarea", "template", "noscript"
    ]

    static func read(_ text: String) throws -> [CampusTable] {
        // TidyHTML recognizes a UTF-8 BOM even for fragments and HTML5 meta charset declarations.
        guard text.range(of: "<!ENTITY", options: .caseInsensitive) == nil else { throw CampusFileError.damaged }
        let utf8Text = text.replacingOccurrences(
            of: #"(?i)(<meta\b[^>]*?\bcharset\s*=\s*['"]?|<\?xml\b[^?>]*?\bencoding\s*=\s*['"])[a-z0-9._-]+"#,
            with: "$1utf-8", options: .regularExpression
        )
        var utf8 = Data([0xEF, 0xBB, 0xBF])
        utf8.append(contentsOf: utf8Text.drop(while: { $0 == "\u{FEFF}" }).utf8)
        let doc = try XMLDocument(data: utf8, options: [.documentTidyHTML, .nodeLoadExternalEntitiesNever])
        let tables = try doc.nodes(forXPath: "//table[not(ancestor::table)]").compactMap { $0 as? XMLElement }
        guard tables.count <= 64 else { throw CampusFileError.oversized }
        return try tables.map(readTable)
    }

    private static func readTable(_ element: XMLElement) throws -> CampusTable {
        let rows = try element.nodes(forXPath: ".//tr[count(ancestor::table)=1]")
        guard rows.count <= CampusSpreadsheet.maxRows else { throw CampusFileError.oversized }
        var cells: [CampusCell] = []
        var occupied: Set<Int> = []
        for (index, row) in rows.enumerated() {
            var column = 0
            for cell in elements(of: row) where cell.name == "td" || cell.name == "th" {
                while occupied.contains(index * CampusSpreadsheet.maxColumns + column) { column += 1 }
                let width = max(1, Int(cell.attribute(forName: "colspan")?.stringValue ?? "") ?? 1)
                let height = max(1, Int(cell.attribute(forName: "rowspan")?.stringValue ?? "") ?? 1)
                guard width <= CampusSpreadsheet.maxColumns - column, height <= CampusSpreadsheet.maxRows - index else {
                    throw CampusFileError.oversized
                }
                for coveredRow in index..<(index + height) {
                    for coveredColumn in column..<(column + width) {
                        guard occupied.insert(coveredRow * CampusSpreadsheet.maxColumns + coveredColumn).inserted else {
                            throw CampusFileError.damaged
                        }
                    }
                }
                guard occupied.count <= CampusSpreadsheet.maxCells else { throw CampusFileError.oversized }
                let text = lines(of: cell).joined(separator: "\n")
                // TidyHTML can move an inline xkinfo span inside each of its original block elements.
                let record = ".//*[contains(concat(' ',normalize-space(@class),' '),' xkinfo ')]"
                let blockNodes = try cell.nodes(forXPath: "\(record)/div | \(record)[not(div) and .//br]")
                let blocks = blockNodes.map { lines(of: $0, paragraphBreaks: false).joined(separator: "\n") }
                    .filter { !$0.trimmed.isEmpty }
                cells.append(CampusCell(row: index, column: column, text: text, span: width, blocks: blocks))
                column += width
            }
        }
        return CampusTable(cells: cells, semester: try precedingSemester(element))
    }

    private static func precedingSemester(_ table: XMLElement) throws -> String? {
        var sibling = table.previousSibling
        while let current = sibling {
            sibling = current.previousSibling
            guard let element = current as? XMLElement else { continue }
            if element.name == "table" { break }
            if try !element.nodes(forXPath: ".//table").isEmpty { break }
            let children = try element.nodes(forXPath: ".//*").compactMap { $0 as? XMLElement }
            for heading in [element] + children where isVisible(heading) {
                let own = (heading.children ?? []).filter { $0.kind == .text }
                    .compactMap(\.stringValue).joined().trimmed
                if CampusSemester.isHeading(own) { return own }
            }
        }
        return nil
    }

    private static func isVisible(_ node: XMLElement) -> Bool {
        var ancestor: XMLNode? = node
        while let item = ancestor as? XMLElement {
            if ignored.contains(item.name ?? "") || item.attribute(forName: "hidden") != nil ||
                item.attribute(forName: "aria-hidden")?.stringValue?.lowercased() == "true" { return false }
            let style = item.attribute(forName: "style")?.stringValue?.lowercased()
                .replacingOccurrences(of: #"\s"#, with: "", options: .regularExpression) ?? ""
            if style.contains("display:none") || style.contains("visibility:hidden") || style.contains("visibility:collapse") { return false }
            ancestor = item.parent
        }
        return true
    }

    private static func elements(of node: XMLNode) -> [XMLElement] {
        (node.children ?? []).compactMap { $0 as? XMLElement }
    }

    private static func lines(of node: XMLNode, paragraphBreaks: Bool = true) -> [String] {
        func content(_ node: XMLNode) -> String {
            guard let element = node as? XMLElement else {
                guard node.kind == .text, let text = node.stringValue else { return "" }
                // In a record only BR marks a field boundary. Indentation is ordinary HTML whitespace.
                return text.components(separatedBy: .newlines).joined(separator: " ")
            }
            let tag = element.name ?? ""
            let classes = element.attribute(forName: "class")?.stringValue?.split(whereSeparator: \.isWhitespace) ?? []
            if ignored.contains(tag) || classes.contains("choice") { return "" }
            if tag == "br" { return "\n" }
            let text = (element.children ?? []).map(content).joined()
            return paragraphBreaks && (tag == "div" || tag == "p") ? text + "\n" : text
        }
        return content(node).replacingOccurrences(of: "\u{A0}", with: " ")
            .components(separatedBy: .newlines).map(\.trimmed)
    }
}

extension String {
    fileprivate var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
