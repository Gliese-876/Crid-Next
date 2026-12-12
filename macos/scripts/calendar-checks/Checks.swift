import Foundation

extension HolidayEventStore {
    func perform() async throws {
        let cal = ScheduleDate.calendar(in: TimeZone(identifier: "Asia/Shanghai")!)
        let start = cal.date(from: DateComponents(year: 2032, month: 1, day: 1))!
        func day(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: start)! }
        let range = DateInterval(start: start, end: day(1800))
        precondition(!Self.hasAccess)
        do {
            _ = try await sources()
            fatalError()
        } catch {}
        do {
            _ = try await days(sourceID: "a", range: range, calendar: cal)
            fatalError()
        } catch {}
        do {
            try await requestAccess()
            fatalError()
        } catch {}
        precondition(EKEventStore.stores == 0 && EKEventStore.requests == 0)
        EKEventStore.status = .notDetermined
        try await requestAccess()
        try await requestAccess()
        precondition(EKEventStore.stores == 1 && EKEventStore.requests == 1)
        let sources = try await sources()
        precondition(
            sources.map(\.id) == ["a", "b", "c"]
                && sources.map(\.title) == ["Holidays", "Holidays (2)", "Work"])
        precondition(
            sources.map(\.writable) == [false, true, true] && sources.map(\.local) == [false, true, false])
        func preferred(_ savedID: String? = nil) async throws -> String? {
            Self.defaultSource(in: try await self.sources(), savedID: savedID)
        }
        let normal = store.sources
        store.sources += [EKCalendar("local", "中国大陆节假日", .local, true),
                          EKCalendar("shared", "中国大陆节假日", .remote, false),
                          EKCalendar("other", "中国大陆节假日备份", .subscription, false)]
        let none = try await preferred()
        precondition(none == nil)
        store.sources.append(EKCalendar("mainland", "中国大陆节假日", .subscription, false))
        let automatic = try await preferred()
        let optOut = try await preferred("")
        let manual = try await preferred("a")
        precondition(automatic == "mainland" && optOut == nil && manual == nil)
        let otherSubscription = EKCalendar("second", "China Mainland Holidays", .remote, false)
        otherSubscription.isSubscribed = true
        store.sources.append(otherSubscription)
        let multiple = try await preferred()
        precondition(multiple == nil)
        store.sources = normal
        print("PASS mainland holiday default, manual opt-out, subscriptions, duplicate and unrelated calendars")
        func seed(_ calendar: String, _ title: String, _ offset: Int, _ length: Int, _ all: Bool = true)
            -> EKEvent
        {
            let e = EKEvent(eventStore: store)
            e.eventIdentifier = UUID().uuidString
            e.calendar = store.calendar(withIdentifier: calendar)
            e.title = title
            e.startDate = day(offset)
            e.endDate = day(offset + length)
            e.isAllDay = all
            store.rows.append(e)
            return e
        }
        _ = seed("a", "元旦", 0, 1)
        _ = seed("a", "春节（休）", 365, 3)
        _ = seed("a", "国庆节（班）", 1799, 2)
        _ = seed("a", "ignore", 2, 1)
        _ = seed("a", "春节", 9, 1, false)
        seed("a", "清明节", 10, 1).status = .canceled
        _ = seed("c", "劳动节", 1, 1)
        let days = try await days(sourceID: "a", range: range, calendar: cal)
        precondition(
            days.count == 5 && days["2032-01-01"]?.kind == .statutory && days["2033-01-02"]?.kind == .rest)
        precondition(store.queries.count == 5 && store.queries.allSatisfy { $0.2.calendarIdentifier == "a" })
        do {
            _ = try await self.days(
                sourceID: "a", range: DateInterval(start: start, end: day(3661)), calendar: cal)
            fatalError()
        } catch {}
        do {
            _ = try await self.days(sourceID: "unknown", range: range, calendar: cal)
            fatalError()
        } catch {}
        precondition(store.queries.count == 5)
        print("PASS isolated access, subscription, duplicate titles, 5-year windows, clipping and bounds")
        var batch = ReminderBatch(
            id: UUID(), calendarID: "b", from: start, until: day(1800), minutes: 10, count: 2)
        let input = [5, 1798].map {
            CourseReminder(
                title: "Course", location: "Room", start: day($0), end: day($0).addingTimeInterval(3600))
        }
        let initial = store.rows.count
        let readOnly = ReminderBatch(calendarID: "a", from: start, until: day(1800), minutes: 10, count: 2)
        do {
            _ = try addEvents(input, batch: readOnly)
            fatalError()
        } catch {}
        store.failAdd = true
        do {
            _ = try addEvents(input, batch: batch)
            fatalError()
        } catch {}
        store.failAdd = false
        store.failCommit = true
        do {
            _ = try addEvents(input, batch: batch)
            fatalError()
        } catch {}
        precondition(store.resets == 2 && store.adds.isEmpty && store.rows.count == initial)
        store.failCommit = false
        batch.eventIDs = try addEvents(input, batch: batch)
        precondition(batch.eventIDs.count == 2 && store.commits == 1 && store.rows.count == initial + 2)
        let first = store.event(withIdentifier: batch.eventIDs[0])!
        let second = store.event(withIdentifier: batch.eventIDs[1])!
        precondition(
            first.url == batch.marker(at: 0) && second.url == batch.marker(at: 1) && first.alarms?.count == 1
                && first.alarms?[0].relativeOffset == -600)
        precondition(
            first.calendar.calendarIdentifier == "b" && !first.isAllDay && first.title == "Course"
                && first.location == "Room")
        print(
            "PASS blocked read-only target, staged writes, relative alarm, reset on save and commit failure")
        func blocked() {
            do {
                _ = try removeEvents(batch)
                fatalError()
            } catch {}
            precondition(store.rows.count == initial + 2 && store.commits == 1)
        }
        EKEventStore.status = .denied
        blocked()
        EKEventStore.status = .fullAccess
        first.url = batch.marker(at: 1)
        blocked()
        first.url = nil
        blocked()
        first.url = batch.marker(at: 0)
        first.calendar = store.calendar(withIdentifier: "c")
        blocked()
        first.calendar = store.calendar(withIdentifier: "b")
        first.hasRecurrenceRules = true
        blocked()
        first.hasRecurrenceRules = false
        first.isDetached = true
        blocked()
        first.isDetached = false
        first.hasAttendees = true
        blocked()
        first.hasAttendees = false
        first.isAllDay = true
        blocked()
        first.isAllDay = false
        store.failDelete = true
        blocked()
        store.failDelete = false
        store.failCommit = true
        blocked()
        store.failCommit = false
        precondition(store.removes.isEmpty)
        let clone = seed("b", "Copied", 5, 1, false)
        clone.url = batch.marker(at: 0)
        do {
            _ = try removeEvents(batch)
            fatalError()
        } catch {}
        precondition(store.rows.count == initial + 3 && store.commits == 1)
        clone.url = nil
        second.eventIdentifier = UUID().uuidString
        let other = seed("b", "Other batch", 15, 1, false)
        other.url = readOnly.marker(at: 1)
        let removed = try removeEvents(batch)
        precondition(removed == 2 && store.rows.count == initial + 2 && store.commits == 2)
        precondition(store.rows.contains { $0 === other })
        let again = try removeEvents(batch)
        precondition(again == 0 && store.commits == 2)
        batch.eventIDs = []
        _ = try addEvents(input, batch: batch)
        let interrupted = try removeEvents(batch)
        precondition(interrupted == 2 && store.rows.count == initial + 2 && store.commits == 4)
        print(
            "PASS moved, missing URL, recurring, attendees, copied marker, changed IDs, pre-ID recovery and deletion rollback"
        )
    }
}
@main struct Run { static func main() async throws { try await HolidayEventStore().perform() } }
