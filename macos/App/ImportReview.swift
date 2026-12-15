import SwiftUI

struct ImportReview: View {
    private struct Target: Equatable {
        let mode: PlanImportMode
        let term: AcademicTerm
        let reference: TimetableReference?
    }

    @Environment(\.dismiss) private var dismiss
    let library: TimetableLibrary
    let source: PlanPackage
    let warnings: [String]
    let origin: CampusTerm?
    let exams: Bool
    @State private var semesterID: UUID?
    @State private var created: AcademicTerm
    @State private var mode: PlanImportMode
    @State private var planID: UUID?
    @State private var name: String
    @State private var preview: PlanImport?
    @State private var preparedFor: Target?
    @State private var issue: String?
    @State private var confirmReplace = false
    @State private var saving = false

    init(library: TimetableLibrary, timetable: SavedTimetable, warnings: [String], origin: CampusTerm?) {
        self.origin = origin
        self.library = library
        source = timetable.plan
        self.warnings = warnings
        let onlyExams = timetable.plan.courses.allSatisfy(\.isExam)
        exams = onlyExams
        let selected = library.index.selectedTerm
        let compatible = selected.flatMap { term -> AcademicTerm? in
            guard origin?.matches(term) != false else { return nil }
            do { try PlanCodec.validate(timetable.plan, term: term.schedule); return term } catch { return nil }
        }
        _created = State(initialValue: AcademicTerm(name: AcademicTerm.suggestedName(for: timetable.term), schedule: timetable.term))
        _semesterID = State(initialValue: compatible?.id)
        _mode = State(initialValue: onlyExams && compatible != nil && library.active != nil ? .merge : .new)
        _planID = State(initialValue: library.index.activeID)
        _name = State(initialValue: timetable.plan.name)
    }

    private var existing: AcademicTerm? { library.index.terms.first { $0.id == semesterID } }
    private var plans: [TimetableReference] { semesterID.map(library.index.plans) ?? [] }
    private var target: Target {
        Target(mode: mode, term: existing ?? created, reference: mode == .new ? nil : plans.first { $0.id == planID })
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: exams ? "Import Exams" : "Import Timetable")
            HSplitView {
                Form {
                    Section("Destination") {
                        if let origin { LabeledContent("Semester in File", value: origin.label) }
                        Picker("Semester", selection: $semesterID) {
                            ForEach(library.index.terms) { term in Text(term.name).tag(Optional(term.id)) }
                            Divider()
                            Text("New Semester…").tag(nil as UUID?)
                        }
                        .onChange(of: semesterID) {
                            planID = plans.first?.id
                            if plans.isEmpty { mode = .new }
                        }
                        if !plans.isEmpty {
                            Picker("Import As", selection: $mode) {
                                Text("New Timetable").tag(PlanImportMode.new)
                                Text("Merge").tag(PlanImportMode.merge)
                                if !exams { Text("Replace").tag(PlanImportMode.replace) }
                            }
                            .pickerStyle(.radioGroup)
                        }
                        if mode == .new {
                            TextField("Timetable Name", text: $name)
                        } else {
                            Picker("Timetable", selection: $planID) {
                                ForEach(plans) { item in Text(item.name).tag(Optional(item.id)) }
                            }
                        }
                        if let existing {
                            Text("\(existing.schedule.startDate) – \(existing.schedule.endDate)")
                                .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    if existing == nil { TermCalendarFields(semester: $created) }
                    if let preview, preparedFor == target {
                        Section("Review") {
                            LabeledContent("Duplicate meetings skipped") { Text("\(preview.duplicateCount)") }
                            LabeledContent("Time conflicts") { Text("\(preview.conflictCount)") }
                            if mode == .replace {
                                Text("This will replace all courses and exams in the selected timetable.")
                                    .foregroundStyle(.orange)
                            }
                            let messages = warnings + preview.warnings
                            if !messages.isEmpty {
                                DisclosureGroup("Import Notes") {
                                    ForEach(messages.indices, id: \.self) { index in
                                        Text(messages[index]).font(.callout).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
                .formStyle(.grouped)
                .frame(minWidth: 328, idealWidth: 370, maxWidth: 450)
                VStack(alignment: .leading, spacing: 10) {
                    Text(source.name).font(.headline).lineLimit(2)
                    Text("\(source.courses.count) courses · \(source.courses.reduce(0) { $0 + $1.lessons.count }) meetings")
                        .foregroundStyle(.secondary)
                    List(source.courses.indices, id: \.self) { i in
                        let course = source.courses[i]
                        DisclosureGroup {
                            ForEach(course.lessons.indices, id: \.self) { j in
                                let lesson = course.lessons[j]
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(meetingDescription(lesson, term: target.term.schedule))
                                        .font(.callout.monospacedDigit())
                                    let details = [lesson.location, lesson.teacher, lesson.note].filter { !$0.isEmpty }
                                    if !details.isEmpty { Text(details.joined(separator: " · ")).foregroundStyle(.secondary) }
                                }
                                .padding(.vertical, 3).textSelection(.enabled)
                            }
                        } label: {
                            HStack(alignment: .firstLineInk) {
                                if course.isExam { ExamSymbol() }
                                Text(course.name).lineLimit(3).firstLineInk(course.name)
                                Spacer()
                                Text("\(course.lessons.count)").foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                    }
                    .listStyle(.inset)
                    .scrollContentBackground(.hidden)
                    .background(Color(nsColor: .quaternaryLabelColor).opacity(0.24),
                                in: .rect(cornerRadius: 12, style: .continuous))
                }
                .padding(20)
                .frame(minWidth: 320)
            }
            EditorFooter(issue: issue, actionTitle: mode == .replace ? "Replace…" : "Import",
                         disabled: preparedFor != target || preview == nil || saving) { dismiss() } commit: {
                if mode == .replace { confirmReplace = true } else { submit() }
            }
        }
        .frame(minWidth: 720, idealWidth: 810, minHeight: 460, idealHeight: 545)
        .disabled(saving)
        .interactiveDismissDisabled(saving)
        .task(id: target) { await prepare(target) }
        .confirmationDialog("Replace this timetable?", isPresented: $confirmReplace, titleVisibility: .visible) {
            Button("Replace", role: .destructive, action: submit)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will replace all courses and exams in the selected timetable.")
        }
    }

    private func prepare(_ destination: Target) async {
        preview = nil
        issue = nil
        preparedFor = nil
        if let origin, !origin.matches(destination.term) {
            issue = String(crid: "Choose a semester matching the file or correct the semester dates.")
            return
        }
        do {
            let storage = try library.openStorage()
            let plan = source
            let request = Task.detached(priority: .userInitiated) {
                let current = try destination.reference.map(storage.load)
                return try PlanImport(source: plan, term: destination.term.schedule, mode: destination.mode,
                                      target: current, name: current?.plan.name ?? plan.name)
            }
            let result = try await withTaskCancellationHandler { try await request.value } onCancel: { request.cancel() }
            guard !Task.isCancelled, target == destination else { return }
            preview = result
            preparedFor = destination
        } catch {
            guard !Task.isCancelled else { return }
            issue = error.localizedDescription
        }
    }

    private func submit() {
        guard !saving, preparedFor == target, var result = preview?.result else { return }
        if mode == .new {
            result.plan.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !result.plan.name.isEmpty else { issue = EditorError.missingName.localizedDescription; return }
        }
        if existing == nil && created.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issue = String(crid: "Enter a semester name.")
            return
        }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await library.commitImport(result, replacing: target.reference, in: existing,
                                               newSemesterName: created.name, source: source)
                dismiss()
            } catch { issue = error.localizedDescription }
        }
    }
}
