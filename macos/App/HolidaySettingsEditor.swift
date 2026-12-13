import AppKit
import SwiftUI

struct AppSettingsEditor: View {
    let library: TimetableLibrary
    private var settings: HolidaySettings { library.index.holidays }
    private var canEditHolidays: Bool { library.storageIssue == nil }
    @Environment(\.scenePhase) private var phase
    @State private var accessGranted = HolidayUpdate.authorized
    @State private var denied = false
    @AppStorage(AppAppearance.defaultsKey) private var appearance: AppAppearance = .system
    @State private var makeupDays: [MakeupDay]
    @State private var issue: String?

    private let calendar = ScheduleDate.calendar(in: .current)
    private var workdays: [String] { settings.schedule.workdays.sorted() }

    init(library: TimetableLibrary) {
        self.library = library
        _makeupDays = State(initialValue: library.index.holidays.makeupDays)
    }

    var body: some View {
        Form {
            Section {
                Picker("Appearance", selection: $appearance) {
                    Label("Follow System", systemImage: "circle.lefthalf.filled").tag(AppAppearance.system)
                    Label("Light", systemImage: "sun.max").tag(AppAppearance.light)
                    Label("Dark", systemImage: "moon").tag(AppAppearance.dark)
                }
                .labelStyle(.titleAndIcon)
                .pickerStyle(.segmented)
                .onChange(of: appearance) { _, value in value.apply(to: .shared) }
            }
            Section("Holidays") {
                Toggle("Public Holidays", isOn: preference(\.enabled))
                if settings.enabled {
                    Picker("Schedule Adjustments", selection: preference(\.mode)) {
                        Text("Apply Days Off and Make-up Classes").tag(HolidayMode.withMakeup)
                        Text("Apply Days Off Without Make-up Classes").tag(HolidayMode.daysOff)
                        Text("Public Holidays Only").tag(HolidayMode.statutoryOnly)
                    }
                    .pickerStyle(.radioGroup)
                    updateControls
                }
            }
            .disabled(!canEditHolidays)
            if settings.enabled, settings.mode == .withMakeup {
                Section("Confirmed Make-up Days") {
                    Text("Add a make-up day when the school confirms which timetable it follows.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    ForEach($makeupDays) { $entry in
                        let id = entry.id
                        Picker("Make-up Date", selection: $entry.date) {
                            ForEach(workdays, id: \.self) { day in
                                if day == entry.date || !makeupDays.contains(where: { $0.date == day }) {
                                    Text(date(for: day), format: .dateTime.year().month().day()).tag(day)
                                }
                            }
                        }
                        DatePicker("Follow Timetable For", selection: teachingDate(for: $entry),
                                   displayedComponents: .date)
                        Button("Remove Make-up Day", systemImage: "minus.circle", role: .destructive) {
                            makeupDays.removeAll { $0.id == id }
                        }
                    }
                    Button("Add Confirmed Make-up Day", systemImage: "plus", action: addMakeupDay)
                        .disabled(makeupDays.count >= workdays.count)
                }
                .disabled(!canEditHolidays)
            }
        }
        .formStyle(.grouped)
        .safeAreaBar(edge: .bottom, spacing: 0) {
            let changed = settings.enabled && settings.mode == .withMakeup && makeupDays != settings.makeupDays
            if issue != nil || changed {
                HStack {
                    if let issue { EditorIssue(message: issue) }
                    Spacer()
                    if changed {
                        Button("Save Make-up Days") {
                            var updated = settings
                            updated.makeupDays = makeupDays
                            apply(updated)
                        }
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)
                        .disabled(!canEditHolidays)
                        .keyboardShortcut("s")
                    }
                }
                .padding(16)
            }
        }
        .frame(width: 540, height: settings.enabled ? (settings.mode == .withMakeup ? 620 : 500) : 260)
        .onChange(of: phase) {
            if phase == .active {
                accessGranted = HolidayUpdate.authorized
                if accessGranted { denied = false }
                library.checkHolidays()
            }
        }
        .onChange(of: settings.makeupDays) { makeupDays = settings.makeupDays }
    }

    @ViewBuilder
    private var updateControls: some View {
        Toggle("Update Holidays Automatically", isOn: preference(\.automatic))
        Toggle("Use Calendar as a Fallback", isOn: calendarPreference)
        Text("If official notices are unavailable, check all-day events on this Mac for holidays and make-up classes. Events stay on this Mac.")
            .font(.callout).foregroundStyle(.secondary)
        if !accessGranted && (settings.useCalendar || denied) {
            HStack {
                Text("Calendar access is off. Saved notices are still available.")
                Spacer()
                Button("Open Calendar Privacy Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        }
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                if let report = library.holidayReport {
                    if report.received.isEmpty {
                        Text("No new notice available. Using saved dates.")
                    } else {
                        Text("Official notices checked for \(report.received.map(String.init).joined(separator: ", "))")
                    }
                    Text(report.checkedAt, format: .dateTime.year().month().day().hour().minute())
                        .foregroundStyle(.secondary)
                } else {
                    Text("Official holiday dates for 2026 and 2027 are available offline.")
                }
                if library.holidayUpdateFailed { Text("Couldn’t save the updated holidays. Try again later.") }
            }
            .font(.callout)
            Spacer()
            Button {
                library.checkHolidays(manual: true)
            } label: {
                if library.checkingHolidays { Text("Checking…") } else { Text("Check Now") }
            }
            .disabled(library.checkingHolidays)
        }
        let derived = settings.schedule.inferred
        if settings.useCalendar, accessGranted, !derived.isEmpty {
            DisclosureGroup("Dates from Calendar") {
                if settings.mode != .withMakeup && derived.contains(where: { $0.follows != nil }) {
                    Text("Your current settings exclude make-up classes.").font(.callout).foregroundStyle(.secondary)
                }
                ForEach(derived, id: \.date) { entry in
                    LabeledContent {
                        if let source = entry.follows {
                            Text("Follow \(date(for: source), format: .dateTime.month().day())")
                        } else if entry.kind == .workday {
                            Text("Working Day")
                        } else {
                            Text(entry.holiday.name)
                        }
                    } label: {
                        Text(date(for: entry.date), format: .dateTime.year().month().day())
                    }
                }
            }
        }
    }

    private var calendarPreference: Binding<Bool> {
        Binding(get: { settings.useCalendar && accessGranted }, set: { enabled in
            if enabled && !HolidayUpdate.authorized {
                Task {
                    let granted = await HolidayUpdate.requestAccess()
                    accessGranted = granted
                    denied = !granted
                    if granted { preference(\.useCalendar).wrappedValue = true }
                }
            } else {
                preference(\.useCalendar).wrappedValue = enabled
            }
        })
    }

    private func addMakeupDay() {
        let today = ScheduleDate.format(Date(), calendar: calendar)
        let unused = workdays.filter { date in !makeupDays.contains(where: { $0.date == date }) }
        guard let next = unused.first(where: { $0 >= today }) ?? unused.last else { return }
        makeupDays.append(MakeupDay(date: next, follows: next))
    }

    private func teachingDate(for entry: Binding<MakeupDay>) -> Binding<Date> {
        Binding(get: { date(for: entry.wrappedValue.follows) },
                set: { entry.wrappedValue.follows = ScheduleDate.format($0, calendar: calendar) })
    }

    private func date(for value: String) -> Date {
        ScheduleDate.parse(value, calendar: calendar) ?? Date()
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
