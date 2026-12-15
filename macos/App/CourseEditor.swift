import SwiftUI

private struct CoursePosition: Identifiable {
    let index: Int?
    var id: Int { index ?? -1 }
}

private struct CourseField: Identifiable, Equatable {
    let id = UUID()
    var key: String
    var value: String
}

struct CourseEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var course: Course
    @State private var lessonToEdit: CoursePosition?
    @State private var issue: String?
    @State private var deleteCourse = false
    @State private var askDiscard = false
    @State private var editDetails = false
    @State private var fields: [CourseField]
    private let original: Course
    private let originalFields: [CourseField]
    let position: Int?
    let activity: ScheduleActivity
    let term: ScheduleTerm
    private let colorIndex: Int
    let save: (Course, Int?) throws -> Void
    let remove: (Int) throws -> Void

    init(in timetable: SavedTimetable, at position: Int?, activity: ScheduleActivity,
         save: @escaping (Course, Int?) throws -> Void,
         remove: @escaping (Int) throws -> Void) {
        let courses = timetable.plan.courses
        let course = position.flatMap { courses.indices.contains($0) ? courses[$0] : nil }
        let source = course ?? Course(name: "", lessons: [])
        original = source
        let details = source.extra.keys.sorted().map { CourseField(key: $0, value: source.extra[$0] ?? "") }
        originalFields = details
        _fields = State(initialValue: details)
        _course = State(initialValue: source)
        self.position = position
        self.activity = activity
        self.colorIndex = position ?? courses.count
        self.term = timetable.term
        self.save = save
        self.remove = remove
    }

    private var dirty: Bool { course != original || fields != originalFields }

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: course.isExam ? "Edit Exam" : position == nil ? "New Course" : "Edit Course")
            Form {
                Section {
                    TextField("Course Name", text: $course.name)
                    if !course.isExam { TextField("Credits", text: $course.credits) }
                    HStack {
                        ColorPicker("Course Color", selection: Binding(
                            get: { CourseColor.tint(course.color, position: colorIndex, isExam: course.isExam) },
                            set: { course.color = CourseColor.argb($0) }), supportsOpacity: false)
                        if course.color != 0 {
                            Button("Use Automatic Color") { course.color = 0 }
                        }
                    }
                }
                Section {
                    if course.lessons.isEmpty {
                        Text("No Meetings").foregroundStyle(.secondary)
                    }
                    ForEach(course.lessons.indices, id: \.self) { index in
                        let lesson = course.lessons[index]
                        Button {
                            lessonToEdit = CoursePosition(index: index)
                        } label: {
                            meetingRow(lesson, ongoing: activity.current.contains {
                                $0.courseIndex == position && $0.lesson == lesson
                            })
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(course.isExam ? "Remove Exam" : "Remove Meeting", systemImage: "trash", role: .destructive) {
                                course.lessons.remove(at: index)
                            }
                        }
                    }
                    Button {
                        lessonToEdit = CoursePosition(index: nil)
                    } label: {
                        Label(course.isExam ? "Add Exam" : "Add Meeting", systemImage: "plus")
                    }
                } header: {
                    Text(course.isExam ? "Exam Schedule" : "Meetings")
                }
                Section {
                    DisclosureGroup(isExpanded: $editDetails) {
                        ForEach($fields) { $field in
                            HStack(spacing: 12) {
                                TextField("Detail Name", text: $field.key).labelsHidden().frame(width: 130)
                                TextField("Value", text: $field.value, axis: .vertical).labelsHidden().lineLimit(1...4)
                                Button("Remove Detail", systemImage: "minus.circle", role: .destructive) {
                                    let id = field.id
                                    fields.removeAll { $0.id == id }
                                }.labelStyle(.iconOnly).buttonStyle(.borderless)
                            }
                        }
                        Button("Add Detail", systemImage: "plus") { fields.append(CourseField(key: "", value: "")) }
                    } label: {
                        LabeledContent("Other Details") { Text("\(fields.count)").foregroundStyle(.secondary) }
                    }
                }
                if position != nil {
                    Button(course.isExam ? "Delete Exams…" : "Delete Course…", systemImage: "trash", role: .destructive) {
                        deleteCourse = true
                    }
                }
            }
            .formStyle(.grouped)
            EditorFooter(issue: issue, actionTitle: "Save") {
                if dirty { askDiscard = true } else { dismiss() }
            } commit: {
                do {
                    var saved = course
                    saved.name = saved.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    var extra: [String: String] = [:]
                    for field in fields {
                        let name = field.key.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty, extra[name] == nil else {
                            editDetails = true
                            issue = String(crid: "Give each detail a unique name.")
                            return
                        }
                        extra[name] = field.value
                    }
                    saved.extra = extra
                    try save(saved, position)
                    dismiss()
                } catch { issue = error.localizedDescription }
            }
        }
        .frame(minWidth: 510, idealWidth: 546, minHeight: 450, idealHeight: 568)
        .interactiveDismissDisabled(dirty)
        .confirmationDialog("Discard unsaved changes?", isPresented: $askDiscard, titleVisibility: .visible) {
            Button("Discard Changes", role: .destructive) { dismiss() }
            Button("Keep Editing", role: .cancel) {}
        }
        .sheet(item: $lessonToEdit) { edit in
            let lesson = edit.index.flatMap { course.lessons.indices.contains($0) ? course.lessons[$0] : nil }
            LessonEditor(lesson: lesson, term: term, isExam: course.isExam) { updated in
                if let index = edit.index { course.lessons[index] = updated }
                else { course.lessons.append(updated) }
            } remove: {
                if let index = edit.index { course.lessons.remove(at: index) }
            }
        }
        .confirmationDialog(course.isExam ? "Delete these exams?" : "Delete this course?",
                            isPresented: $deleteCourse, titleVisibility: .visible) {
            Button(course.isExam ? "Delete Exams" : "Delete Course", role: .destructive) {
                guard let position else { return }
                do {
                    try remove(position)
                    dismiss()
                } catch { issue = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if course.isExam { Text("The exams for “\(course.name)” will be removed. Classes will stay on your timetable.") }
            else { Text("“\(course.name)” and all of its meetings will be removed.") }
        }
    }

    private func meetingRow(_ lesson: Lesson, ongoing: Bool) -> some View {
        HStack(spacing: 9) {
            Image(systemName: lesson.unscheduled ? "clock.badge.questionmark" : "clock")
                .foregroundStyle(.secondary)
                .frame(width: 17)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    meetingTitle(lesson).font(.body.weight(ongoing ? .bold : .medium))
                    if ongoing { InProgressLabel(exam: course.isExam) }
                }
                Text(meetingDetails(lesson))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func meetingTitle(_ lesson: Lesson) -> Text {
        if lesson.unscheduled { return Text("Time to Be Arranged") }
        let calendar = Calendar(identifier: .gregorian)
        if let date = lesson.date, let day = ScheduleDate.parse(date, calendar: calendar) {
            return Text(day, format: .dateTime.weekday(.abbreviated).month().day())
        }
        return Text(weekdayName(lesson.weekday))
    }

    private func meetingDetails(_ lesson: Lesson) -> String {
        let time: String
        if let start = lesson.startTime, let end = lesson.endTime {
            time = "\(start)–\(end)"
        } else if let start = lesson.startPeriod, let end = lesson.endPeriod {
            time = start == end ? String(crid: "Period \(start)") : String(crid: "Periods \(start)–\(end)")
        } else {
            time = ""
        }
        let weeks = WeekNumbers.format(lesson.weeks)
        let recurrence = weeks.isEmpty || lesson.date != nil ? "" : String(crid: "Weeks \(weeks)")
        return [time, recurrence, lesson.location, lesson.teacher, course.isExam ? lesson.note : ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

func weekdayName(_ weekday: Int) -> String {
    guard (1...7).contains(weekday) else { return "" }
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = AppLanguage.selected.locale
    return calendar.weekdaySymbols[weekday % 7]
}
