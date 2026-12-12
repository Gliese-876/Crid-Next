import SwiftUI

struct CourseReminderSettings: View {
    let library: TimetableLibrary
    private var calendars: CalendarIntegration { library.calendars }
    private var targets: [HolidayEventStore.Source] { calendars.sources.filter(\.writable) }
    private var target: HolidayEventStore.Source? { targets.first { $0.id == targetID } }
    @ViewState private var targetID = ""
    @ViewState private var minutes = 10
    @ViewState private var preview: Preview?
    @ViewState private var preparing = false
    @ViewState private var removing = false
    @ViewState private var forgetting = false
    @ViewState private var issue: String?
    @ViewState private var result: String?

    private struct Preview {
        let engine: ScheduleEngine
        let calendar: HolidayEventStore.Source
        let minutes: Int
        let events: [CourseReminder]
    }

    var body: some View {
        Form {
            Section("Calendar") {
                CalendarAccess(calendars: calendars)
                Text("Add upcoming classes and exams once. Later timetable edits won’t change these events. Remove the batch before adding it again.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if let error = calendars.receiptError {
                Text(error).foregroundStyle(.red)
            } else if let batch = calendars.batch {
                removal(batch)
            } else if calendars.allowed {
                creation
            }
            if calendars.writing || preparing { ProgressView().controlSize(.small) }
            if let issue { Text(issue).foregroundStyle(.red) }
            if let result { Text(result).foregroundStyle(.secondary) }
        }
        .disabled(calendars.writing || preparing)
        .onChange(of: targets) {
            if target == nil { targetID = "" }
        }
        .alert("Add events to Calendar?", isPresented: Binding(get: { preview != nil }, set: {
            if !$0 { preview = nil }
        }), presenting: preview) { item in
            Button("Cancel", role: .cancel) {}
            Button("Add Events") { Task { await add(item) } }
        } message: { item in
            Text("Add \(item.events.count) events to “\(item.calendar.title)” with alerts \(item.minutes) minutes before each start? The calendar may sync with other devices.")
        }
    }

    private var creation: some View {
        Section("Add Course Reminders") {
            if let name = library.active?.plan.name {
                LabeledContent("Timetable", value: name)
                Picker("Destination", selection: $targetID) {
                    Text("Choose Calendar…").tag("")
                    ForEach(targets) { source in Text(source.title).tag(source.id) }
                }
                if targets.isEmpty {
                    Text("Choose a writable calendar for course reminders.")
                        .font(.callout).foregroundStyle(.secondary)
                } else if let target, !target.local {
                    Text("This calendar may sync or be shared. Choose an On My Mac calendar to keep events local.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Picker("Alert", selection: $minutes) {
                    Text("At start").tag(0)
                    ForEach([5, 10, 15, 30, 60], id: \.self) { value in
                        Text("\(value) minutes before").tag(value)
                    }
                }
                Button("Preview Events…") { Task { await prepare() } }
                    .disabled(target == nil || calendars.reading || calendars.loading)
            } else {
                Text("Import a timetable or create one to get started.")
            }
        }
    }

    private func removal(_ batch: ReminderBatch) -> some View {
        Section("Course Reminders") {
            let name = targets.first(where: { $0.id == batch.calendarID })?.title
            LabeledContent("Destination", value: name ?? String(localized: "Unavailable"))
            if batch.eventIDs.isEmpty {
                Text("This export was interrupted. Remove any saved events before trying again.")
            } else {
                Text("\(batch.count) events added")
            }
            Button("Remove Course Reminders…", role: .destructive) { removing = true }
                .disabled(!calendars.allowed || name == nil)
                .alert("Remove course reminders?", isPresented: $removing) {
                    Button("Cancel", role: .cancel) {}
                    Button("Remove Events", role: .destructive) { Task { await remove(batch) } }
                } message: {
                    Text("Only verified events from this batch will be removed, including any edits to those events. Your timetable will stay intact.")
                }
            if calendars.allowed && !calendars.loading && (name == nil || issue != nil) {
                Button("Forget Local Record…") { forgetting = true }
                    .alert("Forget this batch?", isPresented: $forgetting) {
                        Button("Cancel", role: .cancel) {}
                        Button("Forget Record", role: .destructive) {
                            do {
                                try calendars.forgetReceipt(batch)
                                targetID = ""
                                issue = nil
                            } catch { issue = error.localizedDescription }
                        }
                    } message: {
                        Text("Events will stay in Calendar. You’ll need to remove them manually. Adding them again could create duplicates.")
                    }
            }
        }
    }

    private func prepare() async {
        guard let engine = library.engine, let target else { return }
        preparing = true
        defer { preparing = false }
        issue = nil
        result = nil
        do {
            let events = try await Task.detached { try engine.courseReminders(after: .now) }.value
            guard !events.isEmpty else {
                result = String(localized: "No upcoming classes or exams in this timetable.")
                return
            }
            preview = Preview(engine: engine, calendar: target, minutes: minutes, events: events)
        } catch { issue = error.localizedDescription }
    }

    private func add(_ item: Preview) async {
        do {
            guard library.engine === item.engine, item.calendar == target,
                  !calendars.reading else { throw StorageError.changed }
            try await calendars.add(item.events, to: item.calendar.id, minutes: item.minutes)
        } catch { issue = error.localizedDescription }
    }

    private func remove(_ batch: ReminderBatch) async {
        issue = nil
        do {
            let count = try await calendars.remove(batch)
            result = String(localized: "\(count) events removed")
            targetID = ""
        } catch { issue = error.localizedDescription }
    }
}
