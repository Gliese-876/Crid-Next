import SwiftUI

struct TermEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ViewState private var timetable: SavedTimetable
    @ViewState private var start: Date
    @ViewState private var end: Date
    @ViewState private var showPeriods = false
    @ViewState private var issue: String?
    @ViewState private var unmatched: String?
    let isNew: Bool
    let fromImport: Bool
    let importWarnings: [String]
    let save: (SavedTimetable, Bool) throws -> Void
    private let calendar = Calendar(identifier: .gregorian)

    init(timetable: SavedTimetable, isNew: Bool, fromImport: Bool, importWarnings: [String] = [],
         save: @escaping (SavedTimetable, Bool) throws -> Void) {
        self._timetable = State(initialValue: timetable)
        let calendar = Calendar(identifier: .gregorian)
        self._start = State(initialValue: ScheduleDate.parse(timetable.term.startDate, calendar: calendar) ?? Date())
        self._end = State(initialValue: ScheduleDate.parse(timetable.term.endDate, calendar: calendar) ?? Date())
        self.isNew = isNew
        self.fromImport = fromImport
        self.importWarnings = importWarnings
        self.save = save
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: $timetable.plan.name)
                    if fromImport {
                        let courses = timetable.plan.courses
                        let count = courses.reduce(0) { $0 + $1.lessons.count }
                        Text("\(courses.count) courses · \(count) meetings")
                            .foregroundStyle(.secondary)
                        Text("Match the term dates and period times to the timetable’s source.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        if !importWarnings.isEmpty {
                            DisclosureGroup("Import Notes") {
                                ForEach(importWarnings, id: \.self) { Text($0).foregroundStyle(.secondary) }
                            }
                        }
                    }
                } header: {
                    Text(title)
                }
                Section("Teaching Term") {
                    DatePicker("First Teaching Day", selection: $start, displayedComponents: .date)
                    DatePicker("Last Teaching Day", selection: $end, displayedComponents: .date)
                    Picker("Week Starts On", selection: $timetable.term.weekStartsSunday) {
                        Text("Monday").tag(false)
                        Text("Sunday").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    DisclosureGroup("Period Times", isExpanded: $showPeriods) {
                        ForEach($timetable.term.periods, id: \.number) { $period in
                            LabeledContent("Period \(period.number)") {
                                TextField("Start", text: $period.start)
                                    .labelsHidden()
                                    .frame(width: 72)
                                    .accessibilityLabel("Period \(period.number) start time")
                                Text("–").foregroundStyle(.secondary)
                                TextField("End", text: $period.end)
                                    .labelsHidden()
                                    .frame(width: 72)
                                    .accessibilityLabel("Period \(period.number) end time")
                            }
                        }
                        HStack {
                            Button("Add Period", action: addPeriod).disabled(!canAppendPeriod)
                            Button("Remove Last Period") { timetable.term.periods.removeLast() }
                                .disabled(timetable.term.periods.count < 2)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            EditorFooter(issue: issue, actionTitle: fromImport ? "Import" : "Save") {
                dismiss()
            } commit: {
                submit(acceptUnmatched: false)
            }
        }
        .frame(width: 558, height: showPeriods ? 570 : 408)
        .confirmationDialog("Some meetings do not fit this term", isPresented: Binding(
            get: { unmatched != nil }, set: { if !$0 { unmatched = nil } }), titleVisibility: .visible) {
            Button("Save Anyway") { submit(acceptUnmatched: true) }
            Button("Review Term", role: .cancel) {}
        } message: {
            Text(unmatched ?? "")
        }
    }

    private var title: LocalizedStringKey {
        if fromImport { return "Import Timetable" }
        return isNew ? "New Timetable" : "Timetable Settings"
    }

    private var canAppendPeriod: Bool {
        guard let last = timetable.term.periods.last, let minute = ScheduleTime.minutes(last.end) else { return false }
        return minute < 23 * 60 + 58
    }

    private func addPeriod() {
        guard canAppendPeriod, let last = timetable.term.periods.last,
              let minute = ScheduleTime.minutes(last.end) else { return }
        let start = min(minute + 10, 23 * 60 + 58)
        let end = min(start + 45, 23 * 60 + 59)
        timetable.term.periods.append(TeachingPeriod(number: last.number + 1,
                                                    start: ScheduleTime.format(start), end: ScheduleTime.format(end)))
    }

    private func submit(acceptUnmatched: Bool) {
        issue = nil
        unmatched = nil
        timetable.term.startDate = ScheduleDate.format(start, calendar: calendar)
        timetable.term.endDate = ScheduleDate.format(end, calendar: calendar)
        do {
            try timetable.term.validate()
            if !acceptUnmatched && !timetable.plan.courses.isEmpty {
                do {
                    try PlanCodec.validate(timetable.plan, term: timetable.term)
                } catch {
                    unmatched = error.localizedDescription
                    return
                }
            }
            try save(timetable, isNew)
            dismiss()
        } catch {
            issue = error.localizedDescription
        }
    }
}

struct EditorFooter: View {
    let issue: String?
    let actionTitle: LocalizedStringKey
    let cancel: () -> Void
    let commit: () -> Void

    var body: some View {
        Divider()
        HStack(spacing: 10) {
            if let issue {
                Text(issue)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button("Cancel", role: .cancel, action: cancel)
                .keyboardShortcut(.cancelAction)
            Button(actionTitle, action: commit)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
        .padding(14)
    }
}
