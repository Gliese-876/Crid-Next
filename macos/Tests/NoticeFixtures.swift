import Foundation

// Tests load these into the same archive as a downloaded notice. No application target includes them.
extension TeachingHolidays {
    // State Council notices 国办发明电〔2025〕7号 and 〔2026〕10号.
    static let notices: [Int: [HolidayEntry]] = {
        var years: [Int: [HolidayEntry]] = [:]
        for year in [2026, 2027] {
            let legal = statutory(year: year)
            func add(_ holiday: ChineseHoliday, _ start: String, _ count: Int, _ work: String...) {
                guard let first = date("\(year)-\(start)") else { return }
                for offset in 0..<count {
                    let key = format(first.addingTimeInterval(Double(offset * 86_400)))
                    let kind: HolidayEntry.Kind = legal[holiday]?.contains(key) == true ? .statutory : .extraRest
                    years[year, default: []].append(HolidayEntry(date: key, holiday: holiday, kind: kind))
                }
                for day in work {
                    years[year, default: []].append(HolidayEntry(date: "\(year)-\(day)", holiday: holiday, kind: .workday))
                }
            }
            if year == 2026 {
                add(.newYear, "01-01", 3, "01-04")
                add(.springFestival, "02-15", 9, "02-14", "02-28")
                add(.qingming, "04-04", 3)
                add(.laborDay, "05-01", 5, "05-09")
                add(.dragonBoat, "06-19", 3)
                add(.midAutumn, "09-25", 3)
                add(.nationalDay, "10-01", 7, "09-20", "10-10")
            } else {
                add(.newYear, "01-01", 3)
                add(.springFestival, "02-05", 9, "01-31", "02-14")
                add(.qingming, "04-03", 3)
                add(.laborDay, "05-01", 5, "05-08")
                add(.dragonBoat, "06-09", 1)
                add(.midAutumn, "09-15", 1)
                add(.nationalDay, "10-01", 7, "09-26", "10-09")
            }
            years[year]?.sort { $0.date < $1.date }
        }
        return years
    }()
}
