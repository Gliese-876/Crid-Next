import Foundation

enum EKAuthorizationStatus { case denied, fullAccess, writeOnly, notDetermined }
enum Entity { case event }
enum EKCalendarType { case local, subscription, remote, birthday }
enum EventStatus { case canceled, confirmed }
enum EKSpan { case thisEvent }
final class EKCalendar {
    let calendarIdentifier: String
    let title: String
    let type: EKCalendarType
    var allowsContentModifications: Bool
    var isSubscribed = false
    var allowedEntityTypes: [Entity] = [.event]
    init(_ id: String, _ name: String, _ type: EKCalendarType, _ rw: Bool) {
        calendarIdentifier = id
        title = name
        self.type = type
        allowsContentModifications = rw
    }
}
final class EKAlarm {
    let relativeOffset: TimeInterval
    init(relativeOffset: TimeInterval) { self.relativeOffset = relativeOffset }
}
final class EKEvent {
    var calendar: EKCalendar!
    var eventIdentifier: String!
    var status: EventStatus = .confirmed
    var startDate: Date!, endDate: Date!
    var title: String!, location: String?, url: URL?
    var isAllDay = false, hasRecurrenceRules = false, isDetached = false, hasAttendees = false
    var alarms: [EKAlarm]?
    init(eventStore: EKEventStore) {}
}
typealias Predicate = (Date, Date, EKCalendar)
enum SimError: Error { case failure }
final class EKEventStore {
    nonisolated(unsafe) static var status: EKAuthorizationStatus = .denied
    nonisolated(unsafe) static var stores = 0, requests = 0
    static func authorizationStatus(for entity: Entity) -> EKAuthorizationStatus { status }
    init() { Self.stores += 1 }
    func requestFullAccessToEvents(completion: @Sendable (Bool, Error?) -> Void) {
        Self.requests += 1
        Self.status = .fullAccess
        completion(true, nil)
    }
    var sources: [EKCalendar] = [
        EKCalendar("b", "Holidays", .local, true), EKCalendar("a", "Holidays", .subscription, false),
        EKCalendar("c", "Work", .remote, true), EKCalendar("d", "Bdays", .birthday, false),
    ]
    var rows: [EKEvent] = [], adds: [EKEvent] = [], removes: [EKEvent] = [], queries: [Predicate] = []
    var resets = 0, commits = 0
    var failAdd = false, failCommit = false, failDelete = false
    func calendars(for entity: Entity) -> [EKCalendar] { sources }
    func calendar(withIdentifier id: String) -> EKCalendar? { sources.first { $0.calendarIdentifier == id } }
    func event(withIdentifier id: String) -> EKEvent? { rows.first { $0.eventIdentifier == id } }
    func predicateForEvents(withStart start: Date, end: Date, calendars: [EKCalendar]) -> Predicate {
        precondition(calendars.count == 1 && start < end && end.timeIntervalSince(start) <= 367 * 86400)
        let predicate = (start, end, calendars[0])
        queries.append(predicate)
        return predicate
    }
    func events(matching p: Predicate) -> [EKEvent] {
        rows.filter { $0.calendar === p.2 && $0.startDate < p.1 && $0.endDate > p.0 }
    }
    func save(_ event: EKEvent, span: EKSpan, commit: Bool) throws {
        precondition(!commit)
        guard !failAdd else { throw SimError.failure }
        adds.append(event)
    }
    func remove(_ event: EKEvent, span: EKSpan, commit: Bool) throws {
        precondition(!commit)
        guard !failDelete else { throw SimError.failure }
        removes.append(event)
    }
    func commit() throws {
        guard !failCommit else { throw SimError.failure }
        for event in adds {
            event.eventIdentifier = UUID().uuidString
            rows.append(event)
        }
        for event in removes { rows.removeAll { $0 === event } }
        adds.removeAll()
        removes.removeAll()
        commits += 1
    }
    func reset() {
        resets += 1
        adds.removeAll()
        removes.removeAll()
    }
}
