import AppKit
import SwiftUI

struct AppSettingsEditor: View {
    let library: TimetableLibrary
    @State private var showReminders = false
    @AppStorage(AppAppearance.defaultsKey) private var appearance: AppAppearance = .system
    @State private var makeupDays: [MakeupDay]
    @State private var issue: String?
    private let calendar = ScheduleDate.calendar(in: .current)
    private var settings: HolidaySettings { library.index.holidays }
    private var calendars: CalendarIntegration { library.calendars }

    init(library: TimetableLibrary) {
        self.library = library
        _makeupDays = State(initialValue: library.index.holidays.makeupDays)
    }

    var body: some View {
        VStack(spacing: 16) {
            Picker("Settings", selection: $showReminders) {
                Text("General").tag(false)
                Text("Course Reminders").tag(true)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .disabled(calendars.writing)
            if showReminders {
                CourseReminderSettings(library: library)
                    .formStyle(.grouped)
                    .onAppear { calendars.loadReceipt() }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Picker("Appearance", selection: $appearance) {
                            Text("Follow System").tag(AppAppearance.system)
                            Text("Light").tag(AppAppearance.light)
                            Text("Dark").tag(AppAppearance.dark)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: appearance) { _, value in value.apply(to: .shared) }
                        Divider()
                        VStack(alignment: .leading, spacing: 10) {
                            Toggle("Public Holidays", isOn: preference(\.enabled))
                                .toggleStyle(.switch)
                            if settings.enabled { holidayOptions }
                        }
                        .disabled(library.storageIssue != nil)
                        if settings.enabled, settings.mode == .withMakeup { makeups }
                        if let issue { EditorIssue(message: issue) }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(20)
        .frame(minWidth: 440, idealWidth: 540, maxWidth: 720, minHeight: 380, idealHeight: 500, maxHeight: 780)
        .onChange(of: settings.makeupDays) { makeupDays = settings.makeupDays }
        .task { await calendars.loadSources() }
        .onDisappear { IdleMemory.reclaimLater() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await calendars.loadSources() }
        }
    }

    @ViewBuilder private var holidayOptions: some View {
        CalendarAccess(calendars: calendars)
            .onChange(of: calendars.sources, initial: true) {
                if let id = calendars.defaultHolidaySource { library.selectHolidayCalendar(id) }
            }
        if calendars.allowed || !calendars.sourceID.isEmpty {
            Picker("Holiday Calendar", selection: Binding(get: { calendars.sourceID },
                                                          set: library.selectHolidayCalendar)) {
                Text("None").tag("")
                ForEach(calendars.sources) { source in Text(source.title).tag(source.id) }
                if !calendars.sourceID.isEmpty, !calendars.sources.contains(where: { $0.id == calendars.sourceID }) {
                    Text("Unavailable").tag(calendars.sourceID)
                }
            }
            if calendars.reading {
                ProgressView().controlSize(.small)
            } else if let days = settings.calendarDays {
                if calendars.issue != nil && !days.isEmpty {
                    Text("Using the last imported holiday dates. Choose None to remove them.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                let work = days.values.filter { $0.kind == .work }.count
                Text("This term · \(days.count - work) days off · \(work) workdays")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        Text("Only recognized all-day holidays and workdays in the selected calendar affect the timetable.")
            .font(.callout).foregroundStyle(.secondary)
        Picker("Schedule Adjustments", selection: preference(\.mode)) {
            Text("Apply Days Off and Make-up Classes").tag(HolidayMode.withMakeup)
            Text("Apply Days Off Without Make-up Classes").tag(HolidayMode.daysOff)
            Text("Public Holidays Only").tag(HolidayMode.statutoryOnly)
        }
        .pickerStyle(.radioGroup)
        DisclosureGroup("Holiday Notices") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Optional online notices fill dates missing from your calendar.")
                    .font(.callout).foregroundStyle(.secondary)
                Toggle("Update Holidays Automatically", isOn: preference(\.automatic))
                Button(library.checkingHolidays ? "Checking…" : "Check Now") {
                    library.checkHolidays(manual: true)
                }
                .disabled(library.checkingHolidays)
                if library.holidayUpdateFailed {
                    Text("Couldn’t save the updated holidays. Try again later.")
                } else if let report = library.holidayReport {
                    Text(report.checkedAt, format: .dateTime.year().month().day().hour().minute())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 6)
        }
    }

    private var makeups: some View {
        Section("Confirmed Make-up Days") {
            Text("Add a make-up day when the school confirms which timetable it follows.")
                .font(.callout).foregroundStyle(.secondary)
            ForEach($makeupDays) { $entry in
                let id = entry.id
                DatePicker("Make-up Date", selection: day($entry.date), displayedComponents: .date)
                DatePicker("Follow Timetable For", selection: day($entry.follows), displayedComponents: .date)
                Button("Remove Make-up Day", role: .destructive) { makeupDays.removeAll { $0.id == id } }
            }
            Button("Add Confirmed Make-up Day") { addMakeupDay() }
            if makeupDays != settings.makeupDays {
                Button("Save Make-up Days") {
                    var updated = settings
                    updated.makeupDays = makeupDays
                    apply(updated)
                }
            }
        }
        .disabled(library.storageIssue != nil)
    }

    private func addMakeupDay() {
        let today = ScheduleDate.format(Date(), calendar: calendar)
        let unused = (settings.calendarDays ?? [:]).filter { key, day in
            day.kind == .work && !makeupDays.contains(where: { $0.date == key })
        }.keys.sorted()
        let next = unused.first(where: { $0 >= today }) ?? unused.last ?? today
        makeupDays.append(MakeupDay(date: next, follows: next))
    }

    private func day(_ value: Binding<String>) -> Binding<Date> {
        Binding(get: { ScheduleDate.parse(value.wrappedValue, calendar: calendar) ?? Date() },
                set: { value.wrappedValue = ScheduleDate.format($0, calendar: calendar) })
    }

    private func preference<Value>(_ property: WritableKeyPath<HolidaySettings, Value>) -> Binding<Value> {
        Binding(get: { settings[keyPath: property] }, set: { value in
            var updated = settings
            updated[keyPath: property] = value
            apply(updated)
        })
    }

    private func apply(_ updated: HolidaySettings) {
        do {
            try library.saveHolidays(updated)
            issue = nil
        } catch {
            issue = error.localizedDescription
        }
    }
}

struct CalendarAccess: View {
    let calendars: CalendarIntegration

    var body: some View {
        if calendars.loading {
            ProgressView().controlSize(.small)
        } else if calendars.allowed {
            Button("Refresh Calendars") { Task { await calendars.loadSources() } }
        } else {
            Text("Calendar access is optional. macOS requires Full Access to read events. Changes always need your confirmation.")
                .font(.callout).foregroundStyle(.secondary)
            Button("Allow Calendar Access…") { Task { await calendars.loadSources(request: true) } }
        }
        if let issue = calendars.issue { Text(issue).foregroundStyle(.red) }
    }
}
