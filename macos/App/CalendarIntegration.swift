import Foundation
import Observation

struct HolidayQuery: Equatable {
    let sourceID: String
    let range: DateInterval
    let zone: TimeZone
    let revision: UInt
}

extension TimetableLibrary {
    var holidayQuery: HolidayQuery? {
        guard index.holidays.enabled, !calendars.sourceID.isEmpty,
              let engine, let range = engine.termInterval else { return nil }
        return HolidayQuery(sourceID: calendars.sourceID, range: range, zone: engine.calendar.timeZone,
                            revision: calendars.revision)
    }

    func selectHolidayCalendar(_ id: String) {
        guard id != calendars.sourceID else { return }
        do {
            try replaceDays(nil)
            calendars.select(id)
        } catch { calendars.issue = error.localizedDescription }
    }

    private func replaceDays(_ days: [String: HolidayDay]?) throws {
        var settings = index.holidays
        guard settings.calendarDays != days else { return }
        settings.calendarDays = days
        try saveHolidays(settings)
    }

    func readHolidays() async {
        guard let query = holidayQuery else {
            calendars.reading = false
            if calendars.sourceID.isEmpty {
                do { try replaceDays(nil) } catch { calendars.issue = error.localizedDescription }
            }
            return
        }
        calendars.reading = true
        defer { if holidayQuery == query || holidayQuery == nil { calendars.reading = false } }
        do {
            // A single edit or account refresh may post several notifications.
            try await Task.sleep(for: .milliseconds(180))
            let days = try await calendars.store.days(sourceID: query.sourceID, range: query.range,
                                                      calendar: ScheduleDate.calendar(in: query.zone))
            guard !Task.isCancelled, query == holidayQuery else { return }
            try replaceDays(days)
            calendars.issue = nil
        } catch {
            guard !Task.isCancelled, query == holidayQuery else { return }
            // A temporary EventKit outage or renewed permission prompt is not
            // an empty calendar. Only a successful read or source change may
            // replace the user's previously imported schedule adjustments.
            calendars.issue = error.localizedDescription
        }
    }
}

@MainActor
@Observable
final class CalendarIntegration {
    private static let sourceKey = "holidayCalendarID"
    @ObservationIgnored lazy var store = HolidayEventStore()
    private(set) var sourceID = UserDefaults.standard.string(forKey: sourceKey) ?? ""
    private(set) var revision: UInt = 0
    private(set) var allowed = false
    private(set) var sources: [HolidayEventStore.Source] = []
    private(set) var loading = false
    var reading = false
    var issue: String?
    private(set) var writing = false
    private(set) var batch: ReminderBatch?
    private(set) var receiptError: String?

    var defaultHolidaySource: String? {
        HolidayEventStore.defaultSource(in: sources, savedID: UserDefaults.standard.string(forKey: Self.sourceKey))
    }

    func select(_ id: String) {
        UserDefaults.standard.set(id, forKey: Self.sourceKey)
        sourceID = id
        issue = nil
        reading = false
    }

    func calendarChanged() {
        if !sourceID.isEmpty { revision &+= 1 }
    }

    func checkCalendarPermission() {
        guard !sourceID.isEmpty || allowed else { return }
        let access = HolidayEventStore.hasAccess
        if access != allowed {
            allowed = access
            if !access { sources = [] }
            calendarChanged()
        }
    }

    func loadSources(request: Bool = false) async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            if request { try await store.requestAccess() }
            allowed = HolidayEventStore.hasAccess
            sources = allowed ? try await store.sources() : []
            if allowed {
                issue = nil
                calendarChanged()
            }
        } catch is CancellationError {
            return
        } catch {
            allowed = HolidayEventStore.hasAccess
            if !allowed { sources = [] }
            issue = error.localizedDescription
        }
    }

    // Outside the App Group and the widget snapshot, including in signed builds.
    private var receipt: URL {
        URL.applicationSupportDirectory.appending(path: "Crid Next Reminders.json")
    }

    func loadReceipt() {
        guard !writing else { return }
        do {
            receiptError = nil
            batch = try JSONDecoder().decode(ReminderBatch.self, from: Data(contentsOf: receipt))
        } catch CocoaError.fileReadNoSuchFile {
            batch = nil
        } catch {
            receiptError = error.localizedDescription
        }
    }

    func add(_ events: [CourseReminder], to calendarID: String, minutes: Int) async throws {
        guard !writing, batch == nil, receiptError == nil,
              let first = events.first, first.start > Date.now,
              let last = events.map(\.end).max(), sources.contains(where: { $0.id == calendarID && $0.writable })
        else { throw StorageError.changed }
        writing = true
        defer { writing = false }
        var pending = ReminderBatch(calendarID: calendarID, from: first.start, until: last,
                                    minutes: minutes, count: events.count)
        // Save the marker before committing. If interrupted we can still locate
        // the batch by its URLs and never offer to add a duplicate.
        try FileManager.default.createDirectory(at: receipt.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(pending).write(to: receipt, options: .withoutOverwriting)
        batch = pending
        pending.eventIDs = try await store.addEvents(events, batch: pending)
        batch = pending
        try JSONEncoder().encode(pending).write(to: receipt, options: .atomic)
    }

    func remove(_ expected: ReminderBatch) async throws -> Int {
        guard !writing, batch == expected else { throw StorageError.changed }
        writing = true
        defer { writing = false }
        let count = try await store.removeEvents(expected)
        try forgetReceipt(expected)
        return count
    }

    func forgetReceipt(_ expected: ReminderBatch) throws {
        guard batch == expected else { throw StorageError.changed }
        try FileManager.default.removeItem(at: receipt)
        batch = nil
    }
}
