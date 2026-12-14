import Foundation

enum HolidayUpdate {
    struct Report: Codable, Equatable, Sendable {
        let checkedAt: Date
        let requested: [Int]
        let received: [Int]

        private static let key = "holidayUpdateReport"
        static var previous: Report? {
            guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
            return try? JSONDecoder().decode(Self.self, from: data)
        }

        func save() {
            if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
        }

        func isFresh(for years: [Int], at now: Date) -> Bool {
            let elapsed = now.timeIntervalSince(checkedAt)
            return years == requested && elapsed >= 0 && elapsed < (requested == received ? 24 : 6) * 3_600
        }
    }

    static func targetYears(at now: Date) -> [Int] {
        let calendar = ScheduleDate.calendar(in: .current)
        let year = calendar.component(.year, from: now)
        return calendar.component(.month, from: now) >= 9 ? [year, year + 1] : [year]
    }

    static func refresh(_ archive: HolidayArchive, years: [Int]) async throws -> (HolidayArchive, Report) {
        var updated = archive
        updated.inferred = []
        var received: [Int] = []
        for year in years {
            try Task.checkCancellation()
            let notice = await fetch(year: year)
            try Task.checkCancellation()
            if notice != nil { received.append(year) }
            updated.apply(year: year, notice: notice, fallback: nil)
        }
        try Task.checkCancellation()
        return (updated, Report(checkedAt: Date(), requested: years, received: received))
    }

    static func fetch(year: Int) async -> [HolidayEntry]? {
        guard !TeachingHolidays.statutory(year: year).isEmpty else { return nil }
        var sources = HolidayNotice.sources[year] ?? []
        if sources.isEmpty, let data = await read(HolidayNotice.directory), let html = String(data: data, encoding: .utf8),
           let link = HolidayNotice.governmentListing(html, year: year) {
            sources = [link]
        }
        if sources.isEmpty, let index = await read("https://raw.githubusercontent.com/NateScarlet/holiday-cn/master/\(year).json",
                                                   index: true) {
            sources = HolidayNotice.papers(index, year: year)
        }
        for source in sources {
            if Task.isCancelled { return nil }
            if let data = await read(source), let html = String(data: data, encoding: .utf8),
               let notice = HolidayNotice.parse(html, year: year) { return notice }
        }
        return nil
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 15
        return URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    }()

    private static func read(_ source: String, index: Bool = false) async -> Data? {
        guard let url = URL(string: source), url.scheme == "https", url.user == nil, url.port == nil,
              let host = url.host, ["www.gov.cn", "www.shanghai.gov.cn", "www.beijing.gov.cn", "www.xinhuanet.com", "raw.githubusercontent.com"].contains(host)
        else { return nil }
        let limit = index ? 65_536 : 1_048_576
        let types = index ? ["application/json", "text/plain"] : ["text/html", "application/xhtml+xml"]
        do {
            var request = URLRequest(url: url)
            request.setValue(types.joined(separator: ","), forHTTPHeaderField: "Accept")
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.expectedContentLength <= limit,
                  let type = http.mimeType?.lowercased(), types.contains(type) else { return nil }
            var data = Data()
            for try await byte in bytes {
                guard data.count < limit else { return nil }
                data.append(byte)
            }
            return data
        } catch { return nil }
    }
}
