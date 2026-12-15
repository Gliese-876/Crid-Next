import AppKit
import Observation
import UserNotifications

@Observable @MainActor
final class CourseReminders {
    private static let enabledKey = "courseReminderEnabled"
    private static let minutesKey = "courseReminderMinutes"
    private static let prefix = "cn.crid.next.course."
    private(set) var enabled = UserDefaults.standard.bool(forKey: enabledKey)
    private(set) var minutes = min(1440, max(0, UserDefaults.standard.object(forKey: minutesKey) as? Int ?? 15))
    private(set) var requesting = false
    private(set) var denied = false
    private(set) var issue: String?
    private(set) var nextDelivery: Date?
    private(set) var lastDelivery: Date?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var engine: ScheduleEngine?
    @ObservationIgnored private var timetableID: UUID?

    func setEnabled(_ value: Bool) async {
        guard !requesting else { return }
        issue = nil
        if value {
            requesting = true
            defer { requesting = false }
            do {
                let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                denied = !granted
                guard granted else { return }
            } catch {
                issue = error.localizedDescription
                return
            }
        }
        enabled = value
        UserDefaults.standard.set(value, forKey: Self.enabledKey)
        refresh(clear: !value)
    }

    func setMinutes(_ value: Int) {
        minutes = min(1440, max(0, value))
        UserDefaults.standard.set(minutes, forKey: Self.minutesKey)
        refresh()
    }

    func update(engine: ScheduleEngine?, id: UUID?) {
        self.engine = engine
        timetableID = id
        refresh()
    }

    func refresh(clear: Bool = false) {
        guard enabled || clear else { return }
        let previous = pending
        previous?.cancel()
        let source = engine
        let selected = timetableID
        let before = minutes
        pending = Task { [weak self] in
            // Let a submission already in flight finish before reconciling the new set.
            await previous?.value
            guard let self, !Task.isCancelled else { return }
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            let old = await center.pendingNotificationRequests()
            guard !Task.isCancelled else { return }
            denied = settings.authorizationStatus == .denied
            let ours = old.filter { $0.identifier.hasPrefix(Self.prefix) }
            let authorized = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
            nextDelivery = nil
            lastDelivery = nil
            issue = nil
            guard enabled, authorized, let source, let selected else {
                center.removePendingNotificationRequests(withIdentifiers: ours.map(\.identifier))
                return
            }
            let work = Task.detached(priority: .utility) {
                LessonReminder.upcoming(engine: source, after: .now, minutes: before)
            }
            let planned = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard !Task.isCancelled else { return }
            let existing = Dictionary(uniqueKeysWithValues: ours.map { ($0.identifier, $0) })
            let desired = planned.compactMap { reminder -> UNNotificationRequest? in
                guard let first = reminder.lessons.first, reminder.due > .now else { return nil }
                let id = Self.prefix + selected.uuidString + "." + String(Int(reminder.due.timeIntervalSince1970))
                let message = UNMutableNotificationContent()
                message.title = first.isExam ? String(crid: "Exam · \(first.courseName)") : first.courseName
                var details = [first.timeRange, first.lesson.location].filter { !$0.isEmpty }
                if reminder.lessons.count > 1 {
                    details.append(String(crid: "\(reminder.lessons.count - 1) more at this time"))
                }
                message.body = details.joined(separator: " · ")
                message.sound = .default
                message.userInfo = ["date": ScheduleDate.format(first.date, calendar: source.calendar), "timetable": selected.uuidString]
                var components = source.calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: reminder.due)
                components.calendar = source.calendar
                components.timeZone = source.calendar.timeZone
                let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                return UNNotificationRequest(identifier: id, content: message, trigger: trigger)
            }
            let ids = Set(desired.map(\.identifier))
            center.removePendingNotificationRequests(withIdentifiers: existing.keys.filter { !ids.contains($0) })
            for request in desired {
                guard !Task.isCancelled else { return }
                if let old = existing[request.identifier], old.content.title == request.content.title,
                   old.content.body == request.content.body,
                   old.content.userInfo["date"] as? String == request.content.userInfo["date"] as? String { continue }
                do { try await center.add(request) }
                catch {
                    if !Task.isCancelled { issue = error.localizedDescription }
                    return
                }
            }
            guard !Task.isCancelled else { return }
            nextDelivery = planned.first?.due
            lastDelivery = planned.last?.due
        }
    }
}

extension Notification.Name {
    static let reminderOpened = Notification.Name("CridNextReminderOpened")
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void) {
        let fields = response.notification.request.content.userInfo
        if let date = fields["date"] as? String, let id = fields["timetable"] as? String {
            Task { @MainActor in
                NotificationCenter.default.post(name: .reminderOpened, object: nil, userInfo: ["date": date, "timetable": id])
                NSApp.activate()
            }
        }
        completionHandler()
    }
}
