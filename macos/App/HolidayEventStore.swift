import EventKit
import Foundation

/// Keep EventKit objects and synchronous calendar queries off the main actor.
actor HolidayEventStore {
    struct Source: Identifiable, Sendable, Equatable {
        let id: String
        let title: String
        let writable: Bool
        let local: Bool
        let mainlandHolidays: Bool
    }

    /// Only suggest an unambiguous subscription. The empty string is an
    /// explicit choice of None and must survive refreshes and app restarts.
    nonisolated static func defaultSource(in sources: [Source], savedID: String?) -> String? {
        guard savedID == nil else { return nil }
        let matches = sources.filter(\.mainlandHolidays)
        return matches.count == 1 ? matches[0].id : nil
    }

    private func isMainlandHolidayCalendar(_ calendar: EKCalendar) -> Bool {
        guard !calendar.allowsContentModifications,
              calendar.type == .subscription || calendar.isSubscribed else { return false }
        let name = calendar.title.precomposedStringWithCompatibilityMapping
            .lowercased().filter { !$0.isWhitespace }
        switch name {
        case "中国大陆节假日", "中國大陸節假日", "中國大陸假日", "mainlandchinaholidays",
             "chinamainlandholidays", "holidaysinmainlandchina", "holidaysinchinamainland":
            return true
        default: return false
        }
    }

    private enum Failure: LocalizedError {
        case permission, unavailable, range

        var errorDescription: String? {
            switch self {
            case .permission: String(localized: "Allow Full Access to Calendars in System Settings.")
            case .unavailable: String(localized: "The selected calendar is unavailable. Choose another calendar.")
            case .range: String(localized: "The holiday date range is too long.")
            }
        }
    }

    private(set) lazy var store = EKEventStore()

    nonisolated static var hasAccess: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    /// Only an explicit user action can ask for permission. EventKit requires
    /// full access even when the selected calendar is a read-only subscription.
    func requestAccess() async throws {
        try Task.checkCancellation()
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: return
        case .notDetermined, .writeOnly:
            let granted = await withCheckedContinuation { continuation in
                store.requestFullAccessToEvents { @Sendable granted, _ in
                    continuation.resume(returning: granted)
                }
            }
            try Task.checkCancellation()
            guard granted, Self.hasAccess else { throw Failure.permission }
        default: throw Failure.permission
        }
    }

    func sources() async throws -> [Source] {
        try Task.checkCancellation()
        guard Self.hasAccess else { throw Failure.permission }
        // Include read-only subscriptions. Disambiguate duplicate titles without
        // exposing account names or calendar identifiers in the picker.
        let calendars = store.calendars(for: .event).filter { $0.type != .birthday }.sorted {
            let order = $0.title.localizedStandardCompare($1.title)
            return order == .orderedSame ? $0.calendarIdentifier < $1.calendarIdentifier : order == .orderedAscending
        }
        try Task.checkCancellation()
        guard Self.hasAccess else { throw Failure.permission }
        var labels: Set<String> = []
        return calendars.map { calendar in
            var label = calendar.title
            var ordinal = 1
            while !labels.insert(label).inserted {
                ordinal += 1
                label = "\(calendar.title) (\(ordinal))"
            }
            return Source(id: calendar.calendarIdentifier, title: label,
                          writable: calendar.allowsContentModifications, local: calendar.type == .local,
                          mainlandHolidays: isMainlandHolidayCalendar(calendar))
        }
    }

    func days(sourceID: String, range: DateInterval, calendar: Calendar) async throws -> [String: HolidayDay] {
        try Task.checkCancellation()
        guard Self.hasAccess else { throw Failure.permission }
        guard !sourceID.isEmpty, let source = store.calendar(withIdentifier: sourceID),
              source.type != .birthday, source.allowedEntityTypes.contains(.event) else { throw Failure.unavailable }
        guard let windows = Self.queryWindows(in: range, calendar: calendar) else { throw Failure.range }
        var result: [String: HolidayDay] = [:]
        for window in windows {
            try Task.checkCancellation()
            let days = autoreleasepool {
                let predicate = store.predicateForEvents(withStart: window.start, end: window.end, calendars: [source])
                let entries = store.events(matching: predicate).compactMap { event -> HolidayCalendar.Entry? in
                    guard event.calendar?.calendarIdentifier == sourceID, event.status != .canceled, event.isAllDay,
                          let from = event.startDate, let until = event.endDate, from < window.end, until > window.start,
                          let title = event.title else { return nil }
                    return .init(title: title, start: from, end: until, isAllDay: true)
                }
                return HolidayCalendar.days(from: entries, in: window, calendar: calendar)
            }
            guard Self.hasAccess else { throw Failure.permission }
            result.merge(days) { _, new in new }
        }
        try Task.checkCancellation()
        return result
    }

    // EventKit truncates predicates longer than four years. Keep queries bounded
    // even when an imported timetable covers an unusually long period.
    static func queryWindows(in range: DateInterval, calendar: Calendar) -> [DateInterval]? {
        guard range.duration <= 3_660 * 86_400 else { return nil }
        var windows: [DateInterval] = []
        var start = range.start
        while start < range.end {
            guard let next = calendar.date(byAdding: .year, value: 1, to: start), next > start else { return nil }
            let end = min(next, range.end)
            windows.append(DateInterval(start: start, end: end))
            start = end
        }
        return windows
    }
}
