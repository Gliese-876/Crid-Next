import SwiftUI

struct CourseList: View {
    let library: TimetableLibrary
    @Environment(\.dismiss) private var dismiss
    @ViewState private var filter = ""
    @ViewState private var edit: CoursePosition?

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
            }
            .padding(14)
            TextField("Find a Course", text: $filter)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            if let courses = library.active?.plan.courses, !courses.isEmpty {
                let now = library.today
                let active = Set(library.engine?.lessons(on: now).filter { $0.isInClass(at: now) }.map(\.courseIndex) ?? [])
                List {
                    ForEach(courses.indices.filter { filter.isEmpty || courses[$0].name.localizedCaseInsensitiveContains(filter) },
                            id: \.self) { index in
                        let course = courses[index]
                        Button {
                            edit = CoursePosition(index: index)
                        } label: {
                            HStack(spacing: 8) {
                                Circle().fill(CourseColor.tint(course.color, position: index))
                                    .frame(width: 7, height: 7)
                                Text(course.name).font(.body.weight(.medium)).lineLimit(1)
                                if active.contains(index) { InClassBadge() }
                                Spacer(minLength: 0)
                                Text("\(course.lessons.count) meetings").foregroundStyle(.secondary)
                                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listStyle(.inset)
            } else {
                ContentUnavailableView("No Courses", systemImage: "list.bullet")
            }
            Divider()
            Button("Done") { dismiss() }
                .keyboardShortcut(.defaultAction)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(14)
        }
        .frame(width: 520, height: 465)
        .sheet(item: $edit) { edit in
            if let timetable = library.active {
                let courses = timetable.plan.courses
                let course = edit.index.flatMap { courses.indices.contains($0) ? courses[$0] : nil }
                CourseEditor(course: course, position: edit.index, term: timetable.term, save: library.saveCourse,
                             remove: library.removeCourse)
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
    @ViewState private var course: Course
    @ViewState private var lessonToEdit: CoursePosition?
    @ViewState private var issue: String?
    @ViewState private var deleteCourse = false
    let position: Int?
    let term: ScheduleTerm
    let save: (Course, Int?) throws -> Void
    let remove: (Int) throws -> Void

    init(course: Course?, position: Int?, term: ScheduleTerm, save: @escaping (Course, Int?) throws -> Void,
         remove: @escaping (Int) throws -> Void) {
        self._course = State(initialValue: course ?? Course(name: "", lessons: []))
        self.position = position
        self.term = term
        self.save = save
        self.remove = remove
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section(position == nil ? "New Course" : "Edit Course") {
                    TextField("Course Name", text: $course.name)
                    TextField("Credits", text: $course.credits)
                    ColorPicker("Course Color", selection: Binding(
                        get: { CourseColor.tint(course.color, position: position ?? 0) },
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
            .frame(height: course.extra.isEmpty ? 156 : 192)
            HStack {
                Text("Meetings").font(.headline)
                Spacer()
                Button {
                    lessonToEdit = CoursePosition(index: nil)
                } label: {
                    Label("Add Meeting", systemImage: "plus")
                }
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
                            meetingRow(lesson)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Remove Meeting", role: .destructive) { course.lessons.remove(at: index) }
                        }
                    }
                }
                .listStyle(.inset)
            }
            if position != nil {
                Button("Delete Course…", role: .destructive) { deleteCourse = true }
                    .buttonStyle(.borderless)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
            EditorFooter(issue: issue, actionTitle: "Save") {
                dismiss()
            } commit: {
                do {
                    try save(course, position)
                    dismiss()
                } catch { issue = error.localizedDescription }
            }
        }
        .frame(width: 558, height: 495)
        .sheet(item: $lessonToEdit) { edit in
            let lesson = edit.index.flatMap { course.lessons.indices.contains($0) ? course.lessons[$0] : nil }
            LessonEditor(lesson: lesson, term: term) { updated in
                if let index = edit.index { course.lessons[index] = updated }
                else { course.lessons.append(updated) }
            } remove: {
                if let index = edit.index { course.lessons.remove(at: index) }
            }
        }
        .confirmationDialog("Delete this course?", isPresented: $deleteCourse, titleVisibility: .visible) {
            Button("Delete Course", role: .destructive) {
                guard let position else { return }
                do {
                    try remove(position)
                    dismiss()
                } catch { issue = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("“\(course.name)” and all of its meetings will be removed.")
        }
    }

    private func meetingRow(_ lesson: Lesson) -> some View {
        HStack(spacing: 9) {
            Image(systemName: lesson.unscheduled ? "clock.badge.questionmark" : "clock")
                .foregroundStyle(.secondary)
                .frame(width: 17)
            VStack(alignment: .leading, spacing: 2) {
                meetingTitle(lesson).font(.body.weight(.medium))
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
        return [time, recurrence, lesson.location, lesson.teacher].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

func weekdayName(_ weekday: Int) -> String {
    guard (1...7).contains(weekday) else { return "" }
    return Calendar.current.weekdaySymbols[weekday % 7]
}
