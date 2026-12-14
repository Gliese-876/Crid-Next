import Foundation

enum HolidayText {
    private static let replacements = Dictionary(uniqueKeysWithValues:
        zip("國務辦廳關於節發電號週農曆臘勞動慶調補課學陸執", "国务办厅关于节发电号周农历腊劳动庆调补课学陆执"))

    static func canonical(_ value: String) -> String {
        var result = ""
        result.reserveCapacity(value.utf8.count)
        for character in value.precomposedStringWithCompatibilityMapping
            where !character.isWhitespace && character != "\u{200B}" && character != "\u{FEFF}" {
            result.append(replacements[character] ?? character)
        }
        return result
    }

    static func match(_ pattern: String, in value: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let hit = regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) else { return nil }
        return (0..<hit.numberOfRanges).map { i in
            guard let range = Range(hit.range(at: i), in: value) else { return "" }
            return String(value[range])
        }
    }

    static func date(_ year: Int, _ month: Int, _ day: Int, _ note: String = "") -> Date? {
        let key = String(format: "%04ld-%02ld-%02ld", year, month, day)
        guard let date = TeachingHolidays.date(key) else { return nil }
        if note.contains("周") {
            let weekday = TeachingHolidays.utc.component(.weekday, from: date)
            let label = ["日", "一", "二", "三", "四", "五", "六"][weekday - 1]
            guard note.filter({ $0 == "周" }).count == 1,
                  note.replacingOccurrences(of: "周天", with: "周日").contains("周" + label) else { return nil }
        }
        return date
    }
}

/// A notice is one transaction. Ignore unrelated pages, partial downloads, conflicting weekdays and missing sections.
enum HolidayNotice {
    static let sources = [
        2026: ["https://www.gov.cn/zhengce/zhengceku/202511/content_7047091.htm",
               "https://www.beijing.gov.cn/zhengce/zhengcefagui/202511/t20251104_4258873.html"],
        2027: ["https://www.gov.cn/zhengce/zhengceku/202611/content_7085102.htm",
               "https://www.xinhuanet.com/politics/20261105/f90cd6ad4df94ab4833b141e52ccfc13/c.html"]
    ]

    static let directory = "https://www.shanghai.gov.cn/gwyxx/index.html"
    private static let paperPath = #"https://www\.gov\.cn/zhengce/(?:zhengceku|content)/[0-9]{6}/content_[0-9]{6,10}\.htm"#

    static func governmentListing(_ html: String, year: Int) -> String? {
        let link = #"<a\b[^>]{0,1024}?\bhref\s*=\s*["']("# + paperPath +
            #")["'][^>]{0,1024}>\s*国务院办公厅关于\#(year)年部分节假日安排的通知\s*</a>"#
        guard html.utf8.count <= 1_048_576 else { return nil }
        return HolidayText.match(link, in: html)?[1]
    }

    /// Use the annual index solely for discovery. Only a government notice can supply dates.
    static func papers(_ data: Data, year: Int) -> [String] {
        struct Index: Decodable { let year: Int; let papers: [String] }
        guard data.count <= 65_536, let index = try? JSONDecoder().decode(Index.self, from: data),
              index.year == year else { return [] }
        let pattern = "^" + paperPath + #"\z"#
        var found: [String] = []
        for paper in index.papers where !found.contains(paper) && HolidayText.match(pattern, in: paper) != nil {
            found.append(paper)
            if found.count == 2 { break }
        }
        return found
    }

    private static let datePattern = #"(?:(\d{4})年)?(\d{1,2})月(\d{1,2})日(?:\(([^()]{0,50})\))?"#
    private static let restPattern = "^" + datePattern +
        #"(?:至(?:(\d{4})年)?(?:(\d{1,2})月)?(\d{1,2})日(?:\(([^()]{0,50})\))?)?放假(?:调休)?,共(\d{1,2})天。"#

    static func parse(_ html: String, year: Int) -> [HolidayEntry]? {
        let legal = TeachingHolidays.statutory(year: year)
        guard !legal.isEmpty, html.utf8.count <= 1_048_576 else { return nil }
        let plain = html
            .replacingOccurrences(of: #"(?is)<!--.*?-->|<(script|style)\b[^>]*>.*?</\1\s*>|<[^>]+>"#,
                                  with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)&(?:nbsp|ensp|emsp|#160|#xA0|#12288|#x3000);"#,
                                  with: "", options: .regularExpression)
        let text = HolidayText.canonical(plain).replacingOccurrences(of: "放假1天,不调休。", with: "放假,共1天。")
        let serial = year == 2026 ? "7" : year == 2027 ? "10" : "[1-9][0-9]?"
        guard text.contains("国务院办公厅关于\(year)年部分节假日安排的通知"),
              HolidayText.match("国办发明电〔\(year - 1)〕\(serial)号", in: text) != nil,
              let first = text.range(of: "一、元旦:"),
              let signature = text.range(of: "国务院办公厅", range: first.upperBound..<text.endIndex),
              let signed = HolidayText.match(#"^国务院办公厅(\d{4})年(\d{1,2})月(\d{1,2})日"#,
                                              in: String(text[signature.lowerBound...])),
              let issued = Int(signed[1]), (year - 1...year).contains(issued),
              let month = Int(signed[2]), let day = Int(signed[3]), HolidayText.date(issued, month, day) != nil
        else { return nil }

        func date(_ fields: [String], _ start: Int, defaultMonth: Int? = nil) -> Date? {
            guard fields[start].isEmpty || Int(fields[start]) == year,
                  let month = Int(fields[start + 1]) ?? defaultMonth, let day = Int(fields[start + 2]) else { return nil }
            return HolidayText.date(year, month, day, fields[start + 3])
        }
        var body = String(text[first.lowerBound..<signature.lowerBound])
        var groups: [[ChineseHoliday]] = [[.newYear], [.springFestival], [.qingming], [.laborDay], [.dragonBoat]]
        if body.contains("六、国庆节、中秋节:") { groups.append([.nationalDay, .midAutumn]) }
        else if body.contains("六、中秋节、国庆节:") { groups.append([.midAutumn, .nationalDay]) }
        else if body.contains("六、国庆节:") { groups += [[.nationalDay], [.midAutumn]] }
        else { groups += [[.midAutumn], [.nationalDay]] }
        var output: [HolidayEntry] = []
        let order = Array("一二三四五六七")
        for (index, group) in groups.enumerated() {
            let title = String(order[index]) + "、" + group.map(\.rawValue).joined(separator: "、") + ":"
            guard body.hasPrefix(title) else { return nil }
            body.removeFirst(title.count)
            guard let fields = HolidayText.match(restPattern, in: body), let start = date(fields, 1),
                  let count = Int(fields[9]), (1...16).contains(count) else { return nil }
            let end = start.addingTimeInterval(Double((count - 1) * 86_400))
            if fields[7].isEmpty {
                guard count == 1 else { return nil }
            } else if date(fields, 5, defaultMonth: Int(fields[2])) != end { return nil }
            let required = Set(group.flatMap { legal[$0] ?? [] })
            let dates = (0..<count).map { TeachingHolidays.format(start.addingTimeInterval(Double($0 * 86_400))) }
            guard !required.isEmpty, required.isSubset(of: dates) else { return nil }
            for key in dates {
                let label = group.first { legal[$0]?.contains(key) == true } ?? group[0]
                output.append(HolidayEntry(date: key, holiday: label, kind: required.contains(key) ? .statutory : .extraRest))
            }
            body.removeFirst(fields[0].count)
            if let first = body.first, first.isASCII, first.isNumber {
                guard let delimiter = body.range(of: "上班。") else { return nil }
                let tokens = body[..<delimiter.lowerBound].split(separator: "、", omittingEmptySubsequences: false)
                guard (1...4).contains(tokens.count) else { return nil }
                for token in tokens {
                    guard let work = HolidayText.match("^" + datePattern + "$", in: String(token)),
                          let workday = date(work, 1), workday >= start.addingTimeInterval(-31 * 86_400),
                          workday <= end.addingTimeInterval(31 * 86_400) else { return nil }
                    output.append(HolidayEntry(date: TeachingHolidays.format(workday), holiday: group[0], kind: .workday))
                }
                body.removeSubrange(..<delimiter.upperBound)
            }
        }
        guard HolidayText.match(#"\d{1,4}[年月日]|放假|上班|调休|补班|补课"#, in: body) == nil,
              Set(output.map(\.date)).count == output.count else { return nil }
        return output.sorted { $0.date < $1.date }
    }
}
