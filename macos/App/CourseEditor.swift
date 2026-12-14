import SwiftUI

struct CourseList: View {
    let library: TimetableLibrary
    @Environment(\.dismiss) private var dismiss
    @State private var filter = ""
    @State private var edit: CoursePosition?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Courses").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    edit = CoursePosition(index: nil)
                } label: {
                    Label("Add Course", systemImage: "plus")
                }
                .buttonStyle(.glass)
                .controlSize(.large)
            }
            .padding(14)
            TextField("Find a Course", text: $filter)
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            if let courses = library.active?.plan.courses, !courses.isEmpty {
                let query = filter.trimmingCharacters(in: .whitespacesAndNewlines)
                let matches = courses.indices.filter { query.isEmpty || courses[$0].name.localizedStandardContains(query) }
                let ongoing = Set(library.activity.current.map(\.courseIndex))
                List {
                    ForEach(matches, id: \.self) { index in
                        let course = courses[index]
                        Button {
                            edit = CoursePosition(index: index)
                        } label: {
                            HStack(spacing: 8) {
                                if course.isExam { ExamBadge() }
                                else {
                                    Circle().fill(CourseColor.tint(course.color, position: index))
                                        .frame(width: 7, height: 7)
                                }
                                Text(course.name)
                                    .font(.body.weight(ongoing.contains(index) ? .bold : .medium))
                                    .lineLimit(1)
                                if ongoing.contains(index) { InProgressBadge(exam: course.isExam) }
                                Spacer(minLength: 0)
                                Group {
                                    if course.isExam { Text("\(course.lessons.count) exams") }
                                    else { Text("\(course.lessons.count) meetings") }
                                }.foregroundStyle(.secondary)
                                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listStyle(.inset)
                .overlay {
                    if matches.isEmpty { ContentUnavailableView.search(text: query) }
                }
            } else {
                ContentUnavailableView("No Courses", systemImage: "list.bullet")
            }
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            Button("Done") { dismiss() }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(14)
        }
        .frame(width: 520, height: 465)
        .sheet(item: $edit) { edit in
            if let timetable = library.active {
                CourseEditor(in: timetable, at: edit.index, activity: library.activity,
                             save: library.saveCourse, remove: library.removeCourse)
            }
        }
    }
}

private struct CoursePosition: Identifiable {
    let index: Int?
    var id: Int { index ?? -1 }
}

struct CourseEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var course: Course
    @State private var lessonToEdit: CoursePosition?
    @State private var issue: String?
    @State private var deleteCourse = false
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
        self._course = State(initialValue: course ?? Course(name: "", lessons: []))
        self.position = position
        self.activity = activity
        self.colorIndex = position ?? courses.count
        self.term = timetable.term
        self.save = save
        self.remove = remove
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section(course.isExam ? "Edit Exam" : position == nil ? "New Course" : "Edit Course") {
                    TextField("Course Name", text: $course.name)
                    if !course.isExam { TextField("Credits", text: $course.credits) }
                    ColorPicker("Course Color", selection: Binding(
                        get: { CourseColor.tint(course.color, position: colorIndex, isExam: course.isExam) },
                        set: { course.color = CourseColor.argb($0) }), supportsOpacity: false)
                    if course.color != 0 { Button("Use Automatic Color") { course.color = 0 } }
                    if !course.extra.isEmpty {
                        DisclosureGroup("Imported Details") {
                            ForEach(course.extra.keys.sorted(), id: \.self) { key in
                                LabeledContent(key, value: course.extra[key] ?? "")
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .frame(height: 184 + (course.extra.isEmpty ? 0 : 44) + (course.color == 0 ? 0 : 40))
            HStack {
                Text(course.isExam ? "Exam Schedule" : "Meetings").font(.headline)
                Spacer()
                Button {
                    lessonToEdit = CoursePosition(index: nil)
                } label: {
                    Label(course.isExam ? "Add Exam" : "Add Meeting", systemImage: "plus")
                }
                .buttonStyle(.glass)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
            if course.lessons.isEmpty {
                ContentUnavailableView("No Meetings", systemImage: "calendar.badge.plus")
                    .frame(maxHeight: .infinity)
            } else {
                List {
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
                }
                .listStyle(.inset)
            }
            if position != nil {
                HStack {
                    Button(course.isExam ? "Delete Exams…" : "Delete Course…", systemImage: "trash", role: .destructive) {
                        deleteCourse = true
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            EditorFooter(issue: issue, actionTitle: "Save") {
                dismiss()
            } commit: {
                do {
                    try save(course, position)
                    dismiss()
                } catch { issue = error.localizedDescription }
            }
        }
        .frame(width: 558, height: 540)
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
                    if ongoing { InProgressBadge(exam: course.isExam) }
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
            time = start == end ? String(localized: "Period \(start)") : String(localized: "Periods \(start)–\(end)")
        } else {
            time = ""
        }
        let weeks = WeekNumbers.format(lesson.weeks)
        let recurrence = weeks.isEmpty || lesson.date != nil ? "" : String(localized: "Weeks \(weeks)")
        return [time, recurrence, lesson.location, lesson.teacher, course.isExam ? lesson.note : ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

func weekdayName(_ weekday: Int) -> String {
    guard (1...7).contains(weekday) else { return "" }
    return Calendar.current.weekdaySymbols[weekday % 7]
}
