import Foundation

struct CampusImport: Sendable {
    let plan: PlanPackage
    let semester: String?
    let warnings: [String]

    var sourceTerm: CampusTerm? { semester.flatMap(CampusTerm.init) }

    var suggestedTerm: ScheduleTerm? {
        guard CampusSemester.name(in: semester ?? "") == "2026-2027 秋季学期" ||
                CampusSemester.name(in: plan.name) == "2026-2027 秋季学期" else { return nil }
        return ScheduleTerm(startDate: "2026-09-07", endDate: "2027-01-10")
    }
}

enum CampusTimetableParser {
    static func parse(_ data: Data, filename: String, worksheet: String? = nil) throws -> CampusImport {
        let tables: [CampusTable]
        do {
            tables = try CampusSpreadsheet.read(data, worksheet: worksheet)
        } catch let error as CampusFileError {
            throw error
        } catch {
            throw CampusFileError.damaged
        }
        return try parse(tables, filename: filename)
    }

    static func parsePastedExams(_ text: String) throws -> CampusImport {
        guard text.utf8.count <= CampusSpreadsheet.maxBytes else { throw CampusFileError.oversized }
        let lines = text.drop(while: { $0 == "\u{FEFF}" })
            .split(maxSplits: CampusSpreadsheet.maxRows, whereSeparator: \.isNewline)
        guard lines.count <= CampusSpreadsheet.maxRows else { throw CampusFileError.oversized }
        let separator: Character = text.contains("\t") ? "\t" : "|"
        var cells: [CampusCell] = []
        for (row, line) in lines.enumerated() {
            let values = line.split(separator: separator, maxSplits: CampusSpreadsheet.maxColumns,
                                    omittingEmptySubsequences: false)
            guard values.count <= CampusSpreadsheet.maxColumns,
                  cells.count + values.count <= CampusSpreadsheet.maxCells else { throw CampusFileError.oversized }
            for (column, value) in values.enumerated() {
                cells.append(CampusCell(row: row, column: column, text: String(value)))
            }
        }
        let imported = try parse([CampusTable(cells: cells)], filename: String(crid: "Exam Schedule"), pasted: true)
        guard imported.plan.courses.allSatisfy(\.isExam) else { throw CampusFileError.unsupported }
        return imported
    }

    private static func parse(_ tables: [CampusTable], filename: String, pasted: Bool = false) throws -> CampusImport {
        let state = ParseState()
        var recognized = false
        for table in tables {
            let rows = table.rows
            let examTitle = pasted || filename.contains("考试") || table.worksheetName?.contains("考试") == true ||
                table.cells.prefix(15).contains { $0.text.contains("考试安排") }
            if let index = rows.firstIndex(where: { row in
                let labels = Set(row.map { listHeader($0.text) })
                if labels.contains("上课时间地点") {
                    return labels.contains("课程名称") || labels.contains("课程代码及名称")
                }
                guard examTitle || labels.contains(where: { $0.contains("考") || $0.contains("座") }) else { return false }
                let fields = Set(labels.compactMap(examHeader))
                let explicitlyExam = labels.contains { label in
                    guard label.contains("考"), let key = examHeader(label) else { return false }
                    return examTimeFields.contains(key) || key == "考场" || key == "课程名称"
                }
                return (fields.contains("课程名称") || fields.contains("课程代码及名称"))
                    && (explicitlyExam || fields.contains("座位号") || (examTitle && !fields.isDisjoint(with: examTimeFields)))
            }) {
                parseList(table, rows: rows, header: index, state: state)
                recognized = true
            } else if let index = rows.firstIndex(where: { $0.filter { weekday($0.text) != nil }.count >= 5 }) {
                parseGrid(table, rows: rows, header: index, state: state)
                recognized = true
            }
        }
        guard recognized else { throw CampusFileError.unsupported }
        guard state.errors.isEmpty else {
            throw CampusFileError.invalidTimetable(state.errors.prefix(5).joined(separator: "\n"))
        }
        let courses = state.courses.map(\.course)
        guard !courses.isEmpty else {
            throw CampusFileError.invalidTimetable(state.hasExamTable
                ? String(crid: "No exams with a confirmed date and time were found.")
                : String(crid: "No courses were found in this timetable."))
        }
        let name = CampusSemester.name(in: state.semester ?? "") ?? CampusSemester.name(in: filename)
            ?? (filename.isEmpty ? String(crid: "Imported Timetable") : filename)
        let plan = PlanPackage(name: String(name.prefix(160)), courses: courses)
        try PlanCodec.validate(plan)
        return CampusImport(plan: plan, semester: state.semester, warnings: state.warnings)
    }

    private static func parseList(_ table: CampusTable, rows: [[CampusCell]], header: Int, state: ParseState) {
        let isExam = !rows[header].contains { listHeader($0.text) == "上课时间地点" }
        if isExam { state.hasExamTable = true }
        var labels: [String: Int] = [:]
        for cell in rows[header] {
            let label = listHeader(cell.text)
            if isExam {
                guard let key = examHeader(label) else { continue }
                guard labels.updateValue(cell.column, forKey: key) == nil else {
                    state.errors.append(String(crid: "The exam schedule has duplicate columns."))
                    return
                }
            } else {
                labels[label] = cell.column
            }
        }
        state.semester = rows[..<header].lazy.flatMap { $0 }.map(\.text)
            .first { CampusSemester.name(in: $0) != nil } ?? table.semester ?? state.semester
        let combined = labels["课程代码及名称"] != nil
        for row in rows.dropFirst(header + 1) {
            let fields = Dictionary(row.map { ($0.column, $0.text.campusTrimmed) }, uniquingKeysWith: { _, last in last })
            func field(_ key: String) -> String { labels[key].flatMap { fields[$0] } ?? "" }
            if isExam, labels.allSatisfy({ key, index in examHeader(listHeader(fields[index] ?? "")) == key }) {
                continue
            }
            let useCode = combined && (!isExam || !field("课程代码及名称").isEmpty)
            let rawName = field(useCode ? "课程代码及名称" : "课程名称")
            if isExam, ["暂无数据", "没有数据", "暂无考试安排", "无考试安排"].contains(rawName) { continue }
            let schedule = field("上课时间地点")
            if rawName.isEmpty, schedule.isEmpty,
               !isExam || examTimeFields.allSatisfy({ field($0).isEmpty }) { continue }
            let identity = useCode || isExam ? codeAndName.fullMatch(rawName) : nil
            let name = identity?[2].campusTrimmed ?? rawName
            guard !name.isEmpty, !useCode || identity != nil else {
                state.errors.append(String(crid: "A row is missing its course name or course code."))
                continue
            }
            var extra: [String: String] = [:]
            for key in isExam ? examExtras : extras {
                let value = field(key)
                if !value.isEmpty { extra[key] = value }
            }
            if let code = identity?[1] {
                if let separate = extra["课程代码"], separate != code {
                    state.errors.append(String(crid: "\(name) has conflicting course codes."))
                    continue
                }
                extra["课程代码"] = code
            }
            let teacher = field("任课教师").isEmpty ? field("授课教师") : field("任课教师")
            if isExam {
                if ["时间", "开始时间", "结束时间"].allSatisfy({ pendingTimes.contains(normalize(field($0))) }),
                   !normalize(field("日期")).contains(":") {
                    state.warn(String(crid: "The exam time for \(name) has not been announced yet."))
                    continue
                }
                guard let exam = examLesson(field: field, teacher: teacher, uses1904Dates: table.uses1904Dates) else {
                    state.errors.append(String(crid: "The exam date or time for \(name) is missing or invalid."))
                    continue
                }
                if state.semester == nil { state.semester = CampusSemester.name(in: field("考试轮次名称")) }
                if field("考场").isEmpty { state.warn(String(crid: "\(name) has no exam room in the export.")) }
                let course = state.course(name, credits: field("学分"), extra: extra, isExam: true)
                if course.examAppointments.insert(exam).inserted { course.course.lessons.append(exam) }
                continue
            }
            let course = state.course(name, credits: field("学分"), extra: extra)
            if teacher.isEmpty { state.warn(String(crid: "\(name) has no teacher in the export.")) }
            if course.course.credits.isEmpty { state.warn(String(crid: "\(name) has no credits in the export.")) }
            parseListSchedule(schedule, teacher: teacher, course: course, state: state)
        }
    }

    private static let pendingTimes: Set<String> = ["", "-", "--", "待定", "未定", "待安排", "未安排", "暂未安排"]
    private static let examTimeFields = ["日期", "时间", "开始时间", "结束时间"]
    private static let examExtras = ["课程代码", "考试方式", "考试类型", "考场号", "上课班号", "考试轮次名称", "类别", "考核方式"]
    private static let examDate = CampusExpression(#"^([0-9]{4})\s*[-./年]\s*([0-9]{1,2})\s*[-./月]\s*([0-9]{1,2})日?"#)
    private static let examWeekday = CampusExpression(#"\(?\s*(?:第?[0-9]{1,3}周\s*)?(?:星期|周|礼拜)([一二三四五六日天1-7])\s*\)?"#)
    private static let examRange = CampusExpression(#"^([0-9]{1,2}:[0-9]{2})(?::00)?\s*(?:--|[-~至到])\s*([0-9]{1,2}:[0-9]{2})(?::00)?$"#)

    private static func examHeader(_ label: String) -> String? {
        let key = label.hasSuffix(":") ? String(label.dropLast()) : label
        switch key {
        case "课程名", "考试课程", "考试课程名称", "科目", "考试科目", "考试科目名称", "课程", "课程名称": return "课程名称"
        case "课程代码及名称", "考试方式", "考试类型", "考场号", "上课班号", "学分", "考试轮次名称", "类别", "考核方式": return key
        case "课程号", "课号", "课程编号", "课程代码": return "课程代码"
        case "考试日期", "日期": return "日期"
        case "考试时间", "考试日期时间", "考试日期及时间", "考试起止时间", "考试时段", "考试时间段", "时间", "时间段": return "时间"
        case "考试开始时间", "开考时间", "开始时间": return "开始时间"
        case "考试结束时间", "结束时间": return "结束时间"
        case "考试星期", "星期", "星期几": return "星期"
        case "考场", "考试地点", "考场地点", "考场名称", "考场教室", "考试教室", "地点", "教室": return "考场"
        case "座号", "座位", "考场座位", "考场座位号", "座位编号", "座位号", "考试座位号": return "座位号"
        case "考试校区", "校区": return "校区"
        case "教学楼", "考试楼", "楼宇": return "教学楼"
        case "任课教师", "授课教师": return "任课教师"
        case "备注", "考试备注": return "备注"
        default: return nil
        }
    }

    private static func examLesson(field: (String) -> String, teacher: String, uses1904Dates: Bool) -> Lesson? {
        let calendar = ScheduleDate.calendar(in: .gmt)
        var dates: Set<Date> = []
        var statedWeekdays: Set<Int> = []
        func stripWeekday(_ source: String) -> String {
            guard let found = examWeekday.firstMatch(source), let day = weekday(found[1]) else { return source }
            statedWeekdays.insert(day)
            return source.replacingOccurrences(of: found[0], with: "").campusTrimmed
        }
        // A date may be a stand-alone field or part of either clock field.
        func clock(_ source: String, dateOnly: Bool = false) -> String? {
            guard source.utf8.count <= 256 else { return nil }
            let text = stripWeekday(normalize(source))
            if let found = examDate.firstMatch(text), let month = Int(found[2]), let day = Int(found[3]) {
                let iso = found[1] + String(format: "-%02d-%02d", month, day)
                guard let date = ScheduleDate.parse(iso, calendar: calendar) else { return nil }
                dates.insert(date)
                let rest = String(text.dropFirst(found[0].count)).campusTrimmed
                let suffix = rest.hasPrefix("T") ? String(rest.dropFirst()) : rest
                if dateOnly && (suffix == "00:00" || suffix == "00:00:00") { return "" }
                return suffix
            }
            guard let serial = Double(text) else { return text }
            // Excel's 1900 calendar includes a fictional leap day at serial 60.
            guard serial.isFinite, (0...2_958_465).contains(serial) else { return nil }
            let days = Int(serial)
            if dateOnly || days > 0 {
                guard uses1904Dates || days > 60 else { return nil }
                let unixEpoch = uses1904Dates ? 24_107 : 25_569
                dates.insert(Date(timeIntervalSince1970: TimeInterval(days - unixEpoch) * 86_400))
            }
            let minutes = (serial - Double(days)) * 1440
            guard abs(minutes - minutes.rounded()) < 0.00001, minutes.rounded() < 1440 else { return nil }
            if dateOnly, minutes.rounded() == 0 { return "" }
            return ScheduleTime.format(Int(minutes.rounded()))
        }
        let stated = normalize(field("星期"))
        if !stated.isEmpty, !stripWeekday(stated.count == 1 ? "周" + stated : stated).isEmpty { return nil }
        guard let date = clock(field("日期"), dateOnly: true), let time = clock(field("时间")) else { return nil }
        var ranges = [date, time].filter { !$0.isEmpty }
        if !field("开始时间").isEmpty || !field("结束时间").isEmpty {
            guard let start = clock(field("开始时间")), let end = clock(field("结束时间")) else { return nil }
            ranges.append(start + "-" + end)
        }
        guard let day = dates.first, dates.count == 1, ranges.count == 1,
              let range = examRange.fullMatch(ranges[0]),
              let start = ScheduleTime.minutes(range[1].count == 4 ? "0" + range[1] : range[1]),
              let end = ScheduleTime.minutes(range[2].count == 4 ? "0" + range[2] : range[2]),
              start < end else { return nil }
        let isoWeekday = (calendar.component(.weekday, from: day) + 5) % 7 + 1
        guard statedWeekdays.allSatisfy({ $0 == isoWeekday }) else { return nil }
        var location: [String] = []
        for value in [field("校区"), field("教学楼"), field("考场")] where !value.isEmpty && !location.contains(value) {
            location.append(value)
        }
        let seat = field("座位号")
        let note = [seat.isEmpty ? "" : "座位号：" + seat, field("备注")].filter { !$0.isEmpty }.joined(separator: "\n")
        return Lesson(weekday: isoWeekday, date: ScheduleDate.format(day, calendar: calendar),
                      startTime: ScheduleTime.format(start), endTime: ScheduleTime.format(end),
                      location: location.joined(separator: " "), teacher: teacher, note: note)
    }

    private static func parseListSchedule(_ schedule: String, teacher: String, course: ImportedCourse, state: ParseState) {
        let name = course.course.name
        let normalized = normalize(schedule)
        let text = normalized as NSString
        let offsets = listStart.ranges(in: normalized).map(\.location)
        let separators = CharacterSet(charactersIn: " ,;\t\r\n")
        guard let first = offsets.first, text.substring(to: first).trimmingCharacters(in: separators).isEmpty else {
            state.errors.append(String(crid: "\(name) has an unrecognized class time."))
            return
        }
        let segments = offsets.enumerated().map { index, start in
            let next = offsets.indices.contains(index + 1) ? offsets[index + 1] : text.length
            return text.substring(with: NSRange(location: start, length: next - start)).trimmingCharacters(in: separators)
        }
        let matches = segments.map(listSchedule.fullMatch)
        let teachers = assignTeachers(teacher, matches: matches, course: course, state: state)
        for (index, segment) in segments.enumerated() {
            guard let match = matches[index], embeddedSchedule.ranges(in: match[4]).isEmpty else {
                state.errors.append(String(crid: "\(name) has an unrecognized class time."))
                continue
            }
            let day = weekday(match[2])
            let periods = match[3].campusTrimmed
            let room = match[4].campusTrimmed
            if day == nil, periods.isEmpty {
                state.addPending(course, weeks: match[1], raw: segment, teacher: teachers[index], location: room)
            } else if let day, !periods.isEmpty {
                state.addLessons(course, weeks: match[1], day: day, periods: periods, location: room, teacher: teachers[index])
            } else {
                state.errors.append(String(crid: "\(name) is missing a weekday or period."))
            }
        }
    }

    private static func assignTeachers(_ source: String, matches: [[String]?], course: ImportedCourse, state: ParseState) -> [String] {
        let teachers = source.components(separatedBy: CharacterSet(charactersIn: ";；")).map(\.campusTrimmed)
        if teachers.count == 1 { return Array(repeating: teachers[0], count: matches.count) }
        if teachers.count == matches.count { return teachers }
        let weeks = matches.map { $0.flatMap { parseWeeks($0[1]) } }
        let distinct = weeks.reduce(into: [[Int]]()) { result, list in
            if let list, !result.contains(list) { result.append(list) }
        }
        if weeks.allSatisfy({ $0 != nil }), teachers.count == distinct.count {
            return weeks.map { list in list.flatMap { distinct.firstIndex(of: $0) }.map { teachers[$0] } ?? "" }
        }
        course.course.extra["教师名单"] = source
        let name = course.course.name
        state.warn(String(crid: "\(name) has a teacher list that could not be assigned to specific weeks. The list is kept in course details."))
        return Array(repeating: "", count: matches.count)
    }

    private static func parseGrid(_ table: CampusTable, rows: [[CampusCell]], header: Int, state: ParseState) {
        state.semester = table.semester ?? state.semester
        let weekdays = Dictionary(rows[header].compactMap { cell in weekday(cell.text).map { (cell.column, $0) } },
                                  uniquingKeysWith: { _, last in last })
        for cell in rows.dropFirst(header + 1).joined() where !cell.text.campusTrimmed.isEmpty {
            if cell.span >= 7 {
                for line in cell.text.components(separatedBy: .newlines) where !line.campusTrimmed.isEmpty {
                    if let match = pendingGrid.fullMatch(line.campusTrimmed) {
                        state.addPending(state.course(match[1]), weeks: match[3], raw: match[3], teacher: match[2])
                    } else if line.contains(where: \.isNumber) {
                        state.errors.append(String(crid: "An unscheduled course could not be identified."))
                    }
                }
                continue
            }
            guard let day = weekdays[cell.column] else { continue }
            for record in cell.blocks.isEmpty ? [cell.text] : cell.blocks {
                let blocks = splitGridBlocks(record)
                if blocks.isEmpty {
                    state.errors.append(String(crid: "Separate meetings in the same cell with a blank line, or import the list view."))
                }
                for block in blocks { parseGridBlock(block, day: day, state: state) }
            }
        }
        state.warn(String(crid: "This weekly export has no credits."))
    }

    private static func parseGridBlock(_ block: String, day: Int, state: ParseState) {
        let lines = block.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: .newlines).map(\.campusTrimmed)
        guard let name = lines.first, !name.isEmpty,
              let index = lines.indices.dropFirst().first(where: { gridSchedule.fullMatch(normalize(lines[$0])) != nil }),
              let match = gridSchedule.fullMatch(normalize(lines[index])) else {
            state.errors.append(String(crid: "A weekly timetable cell has an unrecognized class time."))
            return
        }
        let course = state.course(name)
        let teacher = lines[1..<index].filter { !$0.isEmpty }.joined(separator: "；")
        let room = lines.indices.contains(index + 1) ? lines[index + 1] : ""
        let note = lines.dropFirst(index + 2).filter { !$0.isEmpty }.joined(separator: "；")
        if teacher.isEmpty { state.warn(String(crid: "\(name) has no teacher in the export.")) }
        state.addLessons(course, weeks: match[1], day: day, periods: match[2], location: room, teacher: teacher, note: note)
    }

    private static func splitGridBlocks(_ text: String) -> [String] {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: .newlines).map(\.campusTrimmed)
        let times = lines.indices.filter { gridSchedule.fullMatch(normalize(lines[$0])) != nil }
        guard times.count > 1 else { return [text] }
        var start = 0
        var blocks: [String] = []
        for (previous, next) in zip(times, times.dropFirst()) {
            // The line after a time belongs to its classroom, even when the classroom is empty.
            // Free-form names, teachers and notes cannot identify the start of another meeting.
            guard previous + 2 < next,
                  let separator = lines[(previous + 2)..<next].firstIndex(of: ""),
                  separator + 1 < next, !lines[separator + 1].isEmpty else { return [] }
            blocks.append(lines[start..<separator].joined(separator: "\n"))
            start = separator + 1
        }
        blocks.append(lines[start...].joined(separator: "\n"))
        return blocks
    }

    static func parseWeeks(_ source: String) -> [Int]? {
        let normalized = normalize(source)
        let odd = normalized.contains("单")
        let even = normalized.contains("双")
        guard !(odd && even), let numbers = parseNumbers(normalized.filter { !"周单双()".contains($0) }, maximum: 366) else { return nil }
        let weeks = numbers.filter { (!odd || !$0.isMultiple(of: 2)) && (!even || $0.isMultiple(of: 2)) }
        return weeks.isEmpty ? nil : weeks
    }

    private static func parseNumbers(_ source: String, maximum: Int) -> [Int]? {
        let text = normalize(source).filter { !$0.isWhitespace }
            .replacingOccurrences(of: "、", with: ",")
            .replacingOccurrences(of: #"[~至]"#, with: "-", options: .regularExpression)
        guard numberExpression.fullMatch(text) != nil else { return nil }
        var included: Set<Int> = []
        for part in text.split(separator: ",") {
            let range = part.split(separator: "-")
            guard let lower = range.first.flatMap({ Int($0) }), let upper = range.last.flatMap({ Int($0) }),
                  lower > 0, upper >= lower, upper <= maximum else { return nil }
            included.formUnion(lower...upper)
        }
        return included.sorted()
    }

    private static func normalize(_ value: String) -> String {
        value.precomposedStringWithCompatibilityMapping
            .replacingOccurrences(of: #"[－–—]"#, with: "-", options: .regularExpression).campusTrimmed
    }

    private static func listHeader(_ text: String) -> String {
        let label = normalize(text).filter { !$0.isWhitespace }
        switch label {
        case "[课程号]课程名", "[课程号]课程名称", "[课程代码]课程名", "[课程代码]课程名称": return "课程代码及名称"
        case "上课时间、地点", "上课时间,地点": return "上课时间地点"
        case "辅修标志": return "辅修标识"
        case "是否免听": return "免听标识"
        default: return label
        }
    }

    private static func weekday(_ text: String) -> Int? {
        var value = normalize(text).filter { !$0.isWhitespace }
        if value.hasPrefix("星期") { value.removeFirst(2) }
        if value.hasPrefix("周") { value.removeFirst() }
        switch value {
        case "一", "1": return 1
        case "二", "2": return 2
        case "三", "3": return 3
        case "四", "4": return 4
        case "五", "5": return 5
        case "六", "6": return 6
        case "日", "天", "7": return 7
        default: return nil
        }
    }

    private static let extras = ["课程代码", "总学时", "上课班号", "修读性质", "辅修标识", "免听标识", "修读方式", "重修标识", "补修标识"]
    private static let weekExpression = #"\d+(?:\s*[-~至]\s*\d+)?(?:\s*[,、]\s*\d+(?:\s*[-~至]\s*\d+)?)*\s*(?:[单双]周|周)"#
    private static let listStart = CampusExpression(#"(?:^|(?<=[,;\r\n]))\s*"# + weekExpression)
    private static let embeddedSchedule = CampusExpression(#"(?<![\d-])"# + weekExpression +
        #"(?:\s*\([单双](?:周)?\))?\s*(?:星期|周)?[一二三四五六日天1-7]?\s*\["#)
    private static let listSchedule = CampusExpression(#"^(.+?周(?:\s*\([单双](?:周)?\))?)\s*(?:星期|周)?([一二三四五六日天1-7]?)\s*\[([^]]*)]\s*(.*)$"#,
                                                       options: .dotMatchesLineSeparators)
    private static let gridSchedule = CampusExpression(#"^(\d[\d\s,、~至\-]*(?:[单双]?周)?(?:\([单双](?:周)?\))?)\s*\[([^]]+)]$"#)
    private static let pendingGrid = CampusExpression(#"^(.+?)\s+(\S+)\s+(\d[\d,、~至\-]*(?:周(?:[（(][单双][）)])?)?)$"#)
    private static let codeAndName = CampusExpression(#"^[\[［]([^\]］\s]+)[\]］]\s*(\S.*)$"#, options: .dotMatchesLineSeparators)
    private static let numberExpression = CampusExpression(#"^\d+(?:-\d+)?(?:,\d+(?:-\d+)?)*$"#)

    private final class ImportedCourse {
        var course: Course
        var examAppointments: Set<Lesson> = []
        init(_ course: Course) { self.course = course }

        func addExtra(_ value: String, key: String, separator: String = "；") {
            if let previous = course.extra[key], previous != value {
                course.extra[key] = previous + separator + value
            } else {
                course.extra[key] = value
            }
        }
    }

    private final class ParseState {
        var courses: [ImportedCourse] = []
        var warnings: [String] = []
        var errors: [String] = []
        var semester: String?
        var hasExamTable = false

        private struct Identity: Hashable {
            let name: String
            let isExam: Bool
        }

        private var indexed: [Identity: ImportedCourse] = [:]
        private var warned: Set<String> = []

        func warn(_ text: String) {
            if warned.insert(text).inserted { warnings.append(text) }
        }

        func course(_ name: String, credits: String = "", extra: [String: String] = [:], isExam: Bool = false) -> ImportedCourse {
            let key = Identity(name: CampusCourseIdentity.key(name), isExam: isExam)
            let item: ImportedCourse
            if let previous = indexed[key] {
                item = previous
                if previous.course.credits.isEmpty {
                    previous.course.credits = credits
                } else if !credits.isEmpty, previous.course.credits != credits {
                    previous.addExtra(credits, key: "其他学分")
                    warn(String(crid: "\(name) has different credit values in the export. Both were kept."))
                }
            } else {
                item = ImportedCourse(Course(name: name.campusTrimmed, credits: credits, lessons: [], isExam: isExam))
                indexed[key] = item
                courses.append(item)
            }
            for (key, value) in extra { item.addExtra(value, key: key) }
            return item
        }

        func addPending(_ item: ImportedCourse, weeks: String, raw: String, teacher: String, location: String = "") {
            let name = item.course.name
            guard let weeks = parseWeeks(weeks) else {
                errors.append(String(crid: "\(name) has invalid teaching weeks."))
                return
            }
            item.course.lessons.append(Lesson(weeks: weeks, weekday: 0, location: location,
                                             teacher: teacher, note: raw, unscheduled: true))
            item.addExtra([raw, teacher].filter { !$0.isEmpty }.joined(separator: "；"), key: "未排课", separator: "\n")
            warn(String(crid: "\(name) has unscheduled meetings. Their teaching weeks were kept."))
        }

        func addLessons(_ item: ImportedCourse, weeks: String, day: Int, periods: String,
                        location: String, teacher: String, note: String = "") {
            let name = item.course.name
            guard let weeks = parseWeeks(weeks), let periods = parseNumbers(periods, maximum: 30),
                  let first = periods.first else {
                errors.append(String(crid: "\(name) has invalid teaching weeks or periods."))
                return
            }
            var start = first
            var end = first
            for period in periods.dropFirst() {
                if period != end + 1 {
                    item.course.lessons.append(Lesson(weeks: weeks, weekday: day, startPeriod: start, endPeriod: end,
                                                     location: location, teacher: teacher, note: note))
                    start = period
                }
                end = period
            }
            item.course.lessons.append(Lesson(weeks: weeks, weekday: day, startPeriod: start, endPeriod: end,
                                             location: location, teacher: teacher, note: note))
            if location.isEmpty { warn(String(crid: "\(name) has no classroom in the export.")) }
        }
    }
}

/// The academic year shown on a campus form spans two calendar years.
/// Retain only the year and season, never the original heading or student details.
struct CampusTerm: Equatable, Sendable {
    let year: Int
    let autumn: Bool

    init?(_ heading: String) {
        let compact = heading.precomposedStringWithCompatibilityMapping.lowercased().filter { !$0.isWhitespace }
        let years = compact.matches(of: /20[0-9]{2}/).compactMap { Int($0.output) }
        guard let first = years.first else { return nil }
        if compact.contains("秋") || compact.contains("autumn") || compact.contains("fall")
            || compact.contains(/第?[一1][学學]期/) {
            year = first
            autumn = true
        } else if compact.contains("春") || compact.contains("spring") || compact.contains(/第?[二2][学學]期/) {
            year = years.dropFirst().first ?? first
            autumn = false
        } else { return nil }
    }

    var label: String {
        let yearLabel = String(year)
        return autumn ? String(crid: "Autumn \(yearLabel)") : String(crid: "Spring \(yearLabel)")
    }

    func matches(_ destination: AcademicTerm) -> Bool {
        if let named = CampusTerm(destination.name) { return named == self }
        let date = destination.schedule.startDate
        guard let y = Int(date.prefix(4)), let m = Int(date.dropFirst(5).prefix(2)) else { return true }
        return y == year && (m >= 7) == autumn
    }
}

enum CampusSemester {
    private static let text = #"(\d{4})\s*[-－–—~～]\s*(\d{4})\s*(?:学年)?\s*(春季|秋季|夏季|冬季)学期"#
    private static let heading = CampusExpression(#"^[（(]?\s*"# + text + #"\s*[）)]?$"#)
    private static let label = CampusExpression(text)

    static func isHeading(_ text: String) -> Bool { heading.fullMatch(text) != nil }

    static func name(in text: String) -> String? {
        guard let match = label.firstMatch(text) else { return nil }
        return "\(match[1])-\(match[2]) \(match[3])学期"
    }
}

private struct CampusExpression {
    private let regex: NSRegularExpression

    init(_ pattern: String, options: NSRegularExpression.Options = []) {
        regex = try! NSRegularExpression(pattern: pattern, options: options)
    }

    func fullMatch(_ text: String) -> [String]? {
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.range.length == text.utf16.count else { return nil }
        return groups(match, in: text)
    }

    func firstMatch(_ text: String) -> [String]? {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)).map { groups($0, in: text) }
    }

    func ranges(in text: String) -> [NSRange] {
        regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map(\.range)
    }

    private func groups(_ match: NSTextCheckingResult, in text: String) -> [String] {
        (0..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
        }
    }
}


enum CampusCourseIdentity {
    private static let words = CampusExpression(#"\.?[\p{Latin}\p{Nd}]+(?:[._'’/-][\p{Latin}\p{Nd}]+)*[+#]*"#)
    private static let addresses = CampusExpression(
        #"(?:[A-Za-z][A-Za-z0-9+.-]*://|www\.)[^\s<>"，；。！？、（）]+|[A-Za-z0-9.!#$%&'*+/=?^_{|}~-]+@[A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?\.[A-Za-z]{2,}"#,
        options: .caseInsensitive
    )
    private static let latin = CampusExpression(#"\p{Latin}"#)
    private static let han = CampusExpression(#"^\p{Han}$"#)
    private static let level = CampusExpression(#"\p{Nd}+$"#)

    static func key(_ name: String) -> String {
        let text = name.precomposedStringWithCompatibilityMapping.campusTrimmed
        let protected = addresses.ranges(in: text)
        let string = text as NSString
        var remove = IndexSet()
        func unprotected(_ range: NSRange) -> Bool {
            !protected.contains { NSIntersectionRange($0, range).length > 0 }
        }
        func space(at index: Int) -> Bool {
            guard let scalar = UnicodeScalar(string.character(at: index)) else { return false }
            return CharacterSet.whitespaces.contains(scalar)
        }
        func scanBefore(_ boundary: Int) {
            var start = boundary
            while start > 0 && space(at: start - 1) { start -= 1 }
            guard start > 0, start < boundary else { return }
            let previous = string.rangeOfComposedCharacterSequence(at: start - 1)
            if han.fullMatch(string.substring(with: previous)) != nil { remove.insert(integersIn: start..<boundary) }
        }
        for word in words.ranges(in: text) where unprotected(word) {
            guard !latin.ranges(in: string.substring(with: word)).isEmpty else { continue }
            scanBefore(word.location)
            let end = NSMaxRange(word)
            var next = end
            while next < string.length && space(at: next) { next += 1 }
            if next < string.length, next > end,
               han.fullMatch(string.substring(with: string.rangeOfComposedCharacterSequence(at: next))) != nil {
                remove.insert(integersIn: end..<next)
            }
        }
        if let suffix = level.ranges(in: text).first, unprotected(suffix) { scanBefore(suffix.location) }
        let output = NSMutableString(string: text)
        for range in remove.rangeView.reversed() {
            output.deleteCharacters(in: NSRange(location: range.lowerBound, length: range.count))
        }
        return (output as String).lowercased()
    }
}

private extension String {
    var campusTrimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
