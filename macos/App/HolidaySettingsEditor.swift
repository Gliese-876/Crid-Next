import AppKit
import SwiftUI

struct AppSettingsEditor: View {
    let library: TimetableLibrary
    @AppStorage(AppAppearance.defaultsKey) private var appearance: AppAppearance = .system
    @ViewState private var makeupDays: [MakeupDay]
    @ViewState private var issue: String?
    private let calendar = ScheduleDate.calendar(in: .current)
    private var settings: HolidaySettings { library.index.holidays }
    private var calendars: CalendarIntegration { library.calendars }

    init(library: TimetableLibrary) {
        self.library = library
        _makeupDays = State(initialValue: library.index.holidays.makeupDays)
    }

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") {
                Form {
                    Section {
                        Picker("Appearance", selection: $appearance) {
                            Text("Follow System").tag(AppAppearance.system)
                            Text("Light").tag(AppAppearance.light)
                            Text("Dark").tag(AppAppearance.dark)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: appearance) { _, value in value.apply(to: .shared) }
                    }
                    Section("Holidays") {
                        Toggle("Public Holidays", isOn: preference(\.enabled))
                        if settings.enabled { holidayOptions }
                    }
                    .disabled(library.storageIssue != nil)
                    if settings.enabled, settings.mode == .withMakeup { makeups }
                    if let issue { Text(issue).foregroundStyle(.red) }
                }
            }
            Tab("Course Reminders", systemImage: "bell") {
                CourseReminderSettings(library: library)
            }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 500)
        .onChange(of: settings.makeupDays) { makeupDays = settings.makeupDays }
        .task {
            calendars.loadReceipt()
            await calendars.loadSources()
        }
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
