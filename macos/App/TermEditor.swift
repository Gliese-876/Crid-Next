import SwiftUI

struct TermCalendarFields: View {
    @Binding var semester: AcademicTerm
    @State private var showPeriods = false
    @State private var changes = TermDateEditor()

    private var calendar: Calendar { ScheduleDate.calendar(in: .current, weekStartsSunday: semester.schedule.weekStartsSunday) }
    private func date(_ field: TermDateEditor.Field) -> Binding<Date> {
        Binding(get: {
            let stored = field == .start ? semester.schedule.startDate : semester.schedule.endDate
            return ScheduleDate.parse(stored, calendar: calendar) ?? Date()
        }, set: { changes.update(&semester.schedule, field: field, date: $0) })
    }

    private var weeks: Binding<Int> {
        Binding(get: { max(1, semester.schedule.weekCount) },
                set: { changes.update(&semester.schedule, field: .weeks, weeks: $0) })
    }

    var body: some View {
        Section("Teaching Term") {
            TextField("Semester Name", text: $semester.name)
            DatePicker("First Teaching Day", selection: date(.start), displayedComponents: .date)
            DatePicker("Last Teaching Day", selection: date(.end), displayedComponents: .date)
            Stepper(value: weeks, in: 1...366) {
                LabeledContent("Teaching Week Count") {
                    TextField("Weeks", value: weeks, format: .number.grouping(.never))
                        .labelsHidden().multilineTextAlignment(.trailing).monospacedDigit().frame(width: 55)
                }
            }
            Picker("Week Starts On", selection: $semester.schedule.weekStartsSunday) {
                Text("Monday").tag(false)
                Text("Sunday").tag(true)
            }
            .pickerStyle(.segmented)
        }
        Section {
            DisclosureGroup(isExpanded: $showPeriods) {
                ForEach($semester.schedule.periods, id: \.number) { $period in
                    LabeledContent("Period \(period.number)") {
                        TeachingTimePicker(title: "Start", text: $period.start)
                            .labelsHidden()
                            .accessibilityLabel("Period \(period.number) start time")
                        Text("–").foregroundStyle(.secondary)
                        TeachingTimePicker(title: "End", text: $period.end)
                            .labelsHidden()
                            .accessibilityLabel("Period \(period.number) end time")
                    }
                }
                HStack {
                    Button("Add Period", systemImage: "plus", action: addPeriod).disabled(!canAppendPeriod)
                    Button("Remove Last Period", systemImage: "minus") { semester.schedule.periods.removeLast() }
                        .disabled(semester.schedule.periods.count < 2)
                    Spacer()
                    Button("BNU Times") { semester.schedule.periods = ScheduleTerm.defaultPeriods }
                }
            } label: {
                LabeledContent("Period Times") {
                    Text("\(semester.schedule.periods.count) periods per day").foregroundStyle(.secondary)
                }
            }
        }
    }

    private var canAppendPeriod: Bool {
        guard let last = semester.schedule.periods.last, let minute = ScheduleTime.minutes(last.end) else { return false }
        return minute < 23 * 60 + 58
    }

    private func addPeriod() {
        guard canAppendPeriod, let last = semester.schedule.periods.last, let minute = ScheduleTime.minutes(last.end) else { return }
        let start = min(minute + 10, 23 * 60 + 58)
        semester.schedule.periods.append(TeachingPeriod(number: last.number + 1, start: ScheduleTime.format(start),
                                                       end: ScheduleTime.format(min(start + 45, 23 * 60 + 59))))
    }
}

struct TermEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: AcademicTerm
    @State private var issue: String?
    @State private var saving = false
    @State private var firstPlanName = ""
    let library: TimetableLibrary
    let original: AcademicTerm?
    let includePlan: Bool

    init(library: TimetableLibrary, semester: AcademicTerm, isNew: Bool, includePlan: Bool = false) {
        self.library = library
        original = isNew ? nil : semester
        self.includePlan = includePlan
        _draft = State(initialValue: semester)
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: includePlan ? "New Timetable" : (original == nil ? "New Semester" : "Edit Semester"))
            Form {
                if includePlan { TextField("Timetable Name", text: $firstPlanName) }
                TermCalendarFields(semester: $draft)
                if let original, library.index.plans(in: original.id).count > 1 {
                    Text("Changes to dates and periods apply to all timetables in this semester.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            EditorFooter(issue: issue, actionTitle: "Save", cancel: { dismiss() }, commit: submit)
        }
        .frame(width: 530, height: 486)
        .disabled(saving)
        .interactiveDismissDisabled(saving)
    }

    private func submit() {
        guard !saving else { return }
        saving = true
        issue = nil
        Task {
            defer { saving = false }
            do {
                draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !draft.name.isEmpty else { throw PlanCodecError.missingName }
                if includePlan { try library.createPlanWithTerm(name: firstPlanName, term: draft) }
                else { try await library.saveSemester(draft, replacing: original) }
                dismiss()
            } catch { issue = error.localizedDescription }
        }
    }
}

struct PlanNameEditor: View {
    @Environment(\.dismiss) private var dismiss
    let library: TimetableLibrary
    let term: AcademicTerm
    let original: TimetableReference?
    @State private var name: String
    @State private var saving = false
    @State private var issue: String?
    @FocusState private var focused: Bool

    init(library: TimetableLibrary, term: AcademicTerm, original: TimetableReference?) {
        self.library = library
        self.term = term
        self.original = original
        _name = State(initialValue: original?.name ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: original == nil ? "New Timetable" : "Rename Timetable")
            Form {
                LabeledContent("Teaching Term", value: term.name)
                TextField("Timetable Name", text: $name).focused($focused)
            }
            .padding(20)
            EditorFooter(issue: issue, actionTitle: "Save") { dismiss() } commit: {
                guard !saving else { return }
                saving = true
                Task {
                    defer { saving = false }
                    do {
                        try await library.savePlan(name: name, in: term, replacing: original)
                        dismiss()
                    } catch { issue = error.localizedDescription }
                }
            }
        }
        .disabled(saving)
        .interactiveDismissDisabled(saving)
        .frame(width: 430)
        .onAppear { focused = true }
    }
}

struct SheetTitle: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 4)
    }
}

struct EditorFooter: View {
    let issue: String?
    let actionTitle: LocalizedStringKey
    var disabled = false
    let cancel: () -> Void
    let commit: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            if let issue { EditorIssue(message: issue) }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Button("Cancel", role: .cancel, action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button(actionTitle, action: commit).buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction).disabled(disabled)
            }
            .controlSize(.large)
            .fixedSize()
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
    }
}

struct EditorIssue: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.callout).foregroundStyle(.red)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isStaticText)
    }
}

/// A fixed UTC date represents a wall-clock time without daylight-saving gaps.
struct TeachingTimePicker: View {
    let title: LocalizedStringKey
    @Binding var text: String

    var body: some View {
        DatePicker(title, selection: Binding(get: {
            Date(timeIntervalSinceReferenceDate: Double(ScheduleTime.minutes(text) ?? 0) * 60)
        }, set: { value in
            let seconds = Int(value.timeIntervalSinceReferenceDate.rounded())
            text = ScheduleTime.format(((seconds % 86400 + 86400) % 86400) / 60)
        }), displayedComponents: .hourAndMinute)
        .environment(\.timeZone, .gmt)
    }
}
