import AppKit
import SwiftUI

struct AppSettingsEditor: View {
    let settings: HolidaySettings
    let canEditHolidays: Bool
    let save: (HolidaySettings) throws -> Void
    @AppStorage(AppAppearance.defaultsKey) private var appearance: AppAppearance = .system
    @ViewState private var makeupDays: [MakeupDay]
    @ViewState private var issue: String?

    private let calendar = ScheduleDate.calendar(in: .current)
    private let workdays = TeachingHolidays.workdays.sorted()

    init(settings: HolidaySettings, canEditHolidays: Bool, save: @escaping (HolidaySettings) throws -> Void) {
        self.settings = settings
        self.canEditHolidays = canEditHolidays
        self.save = save
        _makeupDays = State(initialValue: settings.makeupDays)
    }

    var body: some View {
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
                if settings.enabled {
                    Picker("Schedule Adjustments", selection: preference(\.mode)) {
                        Text("Apply Days Off and Make-up Classes").tag(HolidayMode.withMakeup)
                        Text("Apply Days Off Without Make-up Classes").tag(HolidayMode.daysOff)
                        Text("Public Holidays Only").tag(HolidayMode.statutoryOnly)
                    }
                    .pickerStyle(.radioGroup)
                    Text("Official holiday dates for 2026 and 2027 are available offline.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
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
                        Button("Remove Make-up Day", role: .destructive) {
                            makeupDays.removeAll { $0.id == id }
                        }
                    }
                    Button("Add Confirmed Make-up Day") { addMakeupDay() }
                        .disabled(makeupDays.count >= workdays.count)
                    if makeupDays != settings.makeupDays {
                        Button("Save Make-up Days") {
                            var updated = settings
                            updated.makeupDays = makeupDays
                            apply(updated)
                        }
                        .buttonStyle(.glass)
                    }
                }
                .disabled(!canEditHolidays)
            }
            if let issue { Text(issue).foregroundStyle(.red) }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: settings.enabled && settings.mode == .withMakeup ? 545 : 310)
        .onChange(of: settings.makeupDays) { makeupDays = settings.makeupDays }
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
            try save(updated)
            issue = nil
        } catch {
            issue = error.localizedDescription
        }
    }
}
