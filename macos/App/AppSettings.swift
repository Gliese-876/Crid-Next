import AppKit
import SwiftUI

struct AppSettingsEditor: View {
    let library: TimetableLibrary
    @Environment(\.openWindow) private var openWindow
    @AppStorage(AppAppearance.defaultsKey) private var appearance: AppAppearance = .system
    @AppStorage("interfaceLanguage") private var language = AppLanguage.system
    @AppStorage("showOtherWeeks") private var otherWeeks = true
    @AppStorage("breakDisplay") private var breaks = BreakDisplay.none

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") {
                Form {
                    Section {
                        Picker("Appearance", selection: $appearance) {
                            Label("Follow System", systemImage: "circle.lefthalf.filled").tag(AppAppearance.system)
                            Label("Light", systemImage: "sun.max").tag(AppAppearance.light)
                            Label("Dark", systemImage: "moon").tag(AppAppearance.dark)
                        }
                        .labelStyle(.titleAndIcon).pickerStyle(.segmented)
                        .onChange(of: appearance) { _, value in value.apply(to: .shared) }
                        Picker("Language", selection: $language) {
                            Text("Follow System").tag(AppLanguage.system)
                            Text(verbatim: "简体中文").tag(AppLanguage.simplified)
                            Text(verbatim: "繁體中文").tag(AppLanguage.traditional)
                            Text(verbatim: "English").tag(AppLanguage.english)
                        }
                    }
                    Section("Week") {
                        Toggle("Show lessons from other weeks", isOn: $otherWeeks)
                        Picker("Breaks", selection: $breaks) {
                            Text("Hide").tag(BreakDisplay.none)
                            Text("Lunch").tag(BreakDisplay.lunch)
                            Text("Dinner").tag(BreakDisplay.evening)
                            Text("Both").tag(BreakDisplay.both)
                        }
                        .pickerStyle(.segmented)
                        if let term = library.index.selectedTerm {
                            LabeledContent("Teaching Term") {
                                Button(term.name) {
                                    openWindow(id: "timetable")
                                    library.sheet = .semester(term, false)
                                }
                                .disabled(!library.canChange)
                            }
                        }
                    }
                }
                .formStyle(.grouped)
            }
            Tab("Holidays", systemImage: "calendar.badge.clock") {
                HolidaySettingsEditor(library: library)
            }
            Tab("Reminders", systemImage: "bell") {
                ReminderPreferences(reminders: library.reminders)
            }
            Tab("About", systemImage: "info.circle") { AboutCrid() }
        }
        .frame(width: 550, height: 438)
    }
}

private struct ReminderPreferences: View {
    let reminders: CourseReminders
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Form {
            Section {
                Toggle("Remind me before class", isOn: Binding(get: { reminders.enabled }, set: { enabled in
                    Task { await reminders.setEnabled(enabled) }
                }))
                .disabled(reminders.requesting)
                if reminders.enabled {
                    Stepper(value: Binding(get: { reminders.minutes }, set: reminders.setMinutes), in: 0...1440) {
                        LabeledContent("Minutes before class") {
                            TextField("Minutes", value: Binding(get: { reminders.minutes }, set: reminders.setMinutes),
                                      format: .number.grouping(.never))
                            .labelsHidden().monospacedDigit().frame(width: 60).multilineTextAlignment(.trailing)
                        }
                    }
                    if let next = reminders.nextDelivery {
                        LabeledContent("Next Reminder") {
                            Text(next, format: .dateTime.month().day().hour().minute())
                        }
                    }
                    if let last = reminders.lastDelivery {
                        LabeledContent("Scheduled Through") { Text(last, format: .dateTime.month().day().hour().minute()) }
                    }
                }
            } footer: {
                Text("Reminders follow the current timetable, including exams. Open Crid Next to schedule later dates.")
            }
            if reminders.denied {
                Section {
                    Text("Allow notifications for Crid Next in System Settings to receive reminders.")
                    Button("Notification Settings…") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }
            if let issue = reminders.issue { EditorIssue(message: issue) }
        }
        .formStyle(.grouped)
        .onChange(of: phase) { if phase == .active { reminders.refresh() } }
    }
}

private struct AboutCrid: View {
    @State private var showLicense = false
    @State private var showCat = false

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 68, height: 68)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 3) { showCat = true }
                        .accessibilityLabel("Crid Next")
                        .accessibilityAction(named: "Sleeping cat") { showCat = true }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Crid Next").font(.title2.bold())
                        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                            Text("Version \(version)").foregroundStyle(.secondary)
                        }
                    }
                }
                LabeledContent("Project") {
                    Link("GitHub", destination: URL(string: "https://github.com/Gliese-876/Crid-Next")!)
                    Link("Gitee", destination: URL(string: "https://gitee.com/gliese-876/crid-next")!)
                }
                LabeledContent("Developers") {
                    Link("Gliese-876", destination: URL(string: "https://github.com/Gliese-876")!)
                    Link("方缘", destination: URL(string: "https://github.com/Fangyuanz06")!)
                }
                LabeledContent("Beijing campus timetable data") {
                    Link("ChiHuchen", destination: URL(string: "https://github.com/ChiHuchen")!)
                }
                Link("Original Crid", destination: URL(string: "https://github.com/Gliese-876/Crid")!)
                Button("MIT License…") { showLicense = true }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showCat) { SleepingCatSheet() }
        .sheet(isPresented: $showLicense) {
            VStack {
                ScrollView {
                    if let url = Bundle.main.url(forResource: "LICENSE", withExtension: nil),
                       let license = try? String(contentsOf: url, encoding: .utf8) {
                        Text(verbatim: license).textSelection(.enabled)
                    } else {
                        Link("MIT License", destination: URL(string: "https://github.com/Gliese-876/Crid-Next/blob/main/LICENSE")!)
                    }
                }
                Button("Done") { showLicense = false }.keyboardShortcut(.defaultAction)
            }
            .padding(24).frame(width: 465, height: 365)
        }
    }
}
