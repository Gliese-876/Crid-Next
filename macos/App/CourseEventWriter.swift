import EventKit
import Foundation

extension HolidayEventStore {
    private enum ReminderFailure: LocalizedError {
        case calendar, unverified, save

        var errorDescription: String? {
            switch self {
            case .calendar: String(localized: "Choose a writable calendar for course reminders.")
            case .unverified: String(localized: "Some reminders could not be verified. Check Calendar and try again.")
            case .save: String(localized: "Calendar could not save these changes. Try again.")
            }
        }
    }

    func addEvents(_ events: [CourseReminder], batch: ReminderBatch) throws -> [String] {
        let target = try writableCalendar(for: batch)
        guard batch.eventIDs.isEmpty, batch.minutes >= 0, events.count == batch.count,
              events.allSatisfy({ batch.from <= $0.start && $0.start < $0.end && $0.end <= batch.until }) else {
            throw ReminderFailure.unverified
        }
        let saved = try saveChanges {
            var pending: [EKEvent] = []
            pending.reserveCapacity(events.count)
            for (index, course) in events.enumerated() {
                try Task.checkCancellation()
                let event = EKEvent(eventStore: store)
                event.calendar = target
                event.title = course.title
                if !course.location.isEmpty { event.location = course.location }
                event.isAllDay = false
                event.startDate = course.start
                event.endDate = course.end
                event.url = batch.marker(at: index)
                event.alarms = [EKAlarm(relativeOffset: -TimeInterval(batch.minutes) * 60)]
                try store.save(event, span: .thisEvent, commit: false)
                pending.append(event)
            }
            return pending
        }
        // Preserve marker indexes if the provider hasn't assigned every identifier yet.
        return saved.map { $0.eventIdentifier ?? "" }
    }

    func removeEvents(_ batch: ReminderBatch) throws -> Int {
        let target = try writableCalendar(for: batch)
        var found: [URL: EKEvent] = [:]
        func verify(_ event: EKEvent) throws {
            guard let url = event.url, batch.owns(url), event.calendar?.calendarIdentifier == batch.calendarID,
                  !event.isAllDay, !event.hasRecurrenceRules, !event.isDetached, !event.hasAttendees,
                  let identifier = event.eventIdentifier, !identifier.isEmpty else {
                throw ReminderFailure.unverified
            }
            // A copied event can carry the same URL. Refuse ambiguous matches.
            if let previous = found[url], previous.eventIdentifier != identifier {
                throw ReminderFailure.unverified
            }
            found[url] = event
        }

        for (index, identifier) in batch.eventIDs.enumerated() where !identifier.isEmpty {
            try Task.checkCancellation()
            if let event = store.event(withIdentifier: identifier) {
                guard event.url == batch.marker(at: index) else { throw ReminderFailure.unverified }
                try verify(event)
            }
        }

        // Sync can change identifiers. The batch may also have been saved before
        // Calendar committed its IDs. Search only its original calendar and interval.
        let range = DateInterval(start: batch.from, end: batch.until)
        guard let windows = Self.queryWindows(in: range, calendar: Calendar(identifier: .gregorian)) else {
            throw ReminderFailure.unverified
        }
        for window in windows {
            try Task.checkCancellation()
            let matching = autoreleasepool {
                let predicate = store.predicateForEvents(withStart: window.start, end: window.end, calendars: [target])
                return store.events(matching: predicate).filter { batch.owns($0.url) }
            }
            for event in matching { try verify(event) }
        }
        guard Self.hasAccess, target.allowsContentModifications else { throw ReminderFailure.calendar }
        guard !found.isEmpty else { return 0 }
        return try saveChanges {
            for event in found.values {
                try Task.checkCancellation()
                try store.remove(event, span: .thisEvent, commit: false)
            }
            return found.count
        }
    }

    private func writableCalendar(for batch: ReminderBatch) throws -> EKCalendar {
        try Task.checkCancellation()
        guard Self.hasAccess, !batch.calendarID.isEmpty, let target = store.calendar(withIdentifier: batch.calendarID),
              target.allowedEntityTypes.contains(.event), target.allowsContentModifications else {
            throw ReminderFailure.calendar
        }
        guard (1...2_000).contains(batch.count), batch.eventIDs.count <= batch.count, batch.from < batch.until,
              batch.until.timeIntervalSince(batch.from) <= 3_660 * 86_400 else {
            throw ReminderFailure.unverified
        }
        return target
    }

    /// There is no suspension between staging and commit on this actor.
    private func saveChanges<Result>(_ stage: () throws -> Result) throws -> Result {
        do {
            let result = try stage()
            try Task.checkCancellation()
            try store.commit()
            return result
        } catch {
            store.reset()
            if error is CancellationError { throw error }
            throw ReminderFailure.save
        }
    }
}
