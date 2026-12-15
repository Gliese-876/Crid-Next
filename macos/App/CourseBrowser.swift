import SwiftUI

private func meetingClock(_ lesson: Lesson, term: ScheduleTerm) -> String {
    if let start = lesson.startTime, let end = lesson.endTime {
        return "\(start)–\(end)"
    }
    if let start = lesson.startPeriod, let end = lesson.endPeriod,
       let first = term.periods.first(where: { $0.number == start }),
       let last = term.periods.first(where: { $0.number == end }) {
        return "\(first.start)–\(last.end)"
    }
    return ""
}

private func meetingDate(_ lesson: Lesson) -> String {
    if let date = lesson.date { return date }
    let day = lesson.unscheduled ? String(crid: "Unscheduled") : weekdayName(lesson.weekday)
    let weeks = WeekNumbers.format(lesson.weeks)
    return weeks.isEmpty ? day : day + " · " + String(crid: "Weeks \(weeks)")
}

func meetingDescription(_ lesson: Lesson, term: ScheduleTerm) -> String {
    [meetingDate(lesson), meetingClock(lesson, term: term)].filter { !$0.isEmpty }.joined(separator: " · ")
}

private struct CourseRow: Identifiable {
    let id: Int
    let course: Course
    let name: String
    let room: String
    let teacher: String
    let count: Int

    init(_ course: Course, at index: Int, pending: Bool) {
        let records = pending ? course.lessons.filter(\.unscheduled) : course.lessons
        self.id = index
        self.course = course
        name = course.name
        count = records.count
        func joined(_ key: KeyPath<Lesson, String>) -> String {
            var seen = Set<String>()
            return records.map { $0[keyPath: key] }.filter { !$0.isEmpty && seen.insert($0).inserted }.joined(separator: ", ")
        }
        room = joined(\.location)
        teacher = joined(\.teacher)
    }
}

struct CourseBrowser: View {
    @Bindable var library: TimetableLibrary
    let timetable: SavedTimetable
    @State private var sort = [KeyPathComparator(\CourseRow.name, comparator: .localizedStandard)]

    private var pending: Bool { library.page == .pending }
    private var rows: [CourseRow] {
        let search = library.search.trimmingCharacters(in: .whitespacesAndNewlines)
        return timetable.plan.courses.enumerated().compactMap { index, course in
            if pending && !course.lessons.contains(where: \.unscheduled) { return nil }
            let row = CourseRow(course, at: index, pending: pending)
            if !search.isEmpty && ![row.name, row.teacher, row.room].contains(where: { $0.localizedStandardContains(search) }) {
                return nil
            }
            return row
        }.sorted(using: sort)
    }

    var body: some View {
        let items = rows
        let active = Set(library.activity.current.map(\.courseIndex))
        Table(items, selection: Binding(get: { library.inspected }, set: { index in
            library.selectedMeeting = nil
            library.inspected = index
        }), sortOrder: $sort) {
            TableColumn("Course Name", value: \.name) { item in
                HStack(alignment: .firstLineInk, spacing: 8) {
                    if item.course.isExam { ExamSymbol() }
                    else {
                        Circle().fill(CourseColor.tint(item.course.color, position: item.id))
                            .frame(width: 9, height: 9)
                    }
                    Text(item.name).fontWeight(.medium).lineLimit(1)
                        .firstLineInk(item.name, weight: .medium)
                    if active.contains(item.id) { InProgressLabel(exam: item.course.isExam) }
                }
                .padding(.vertical, 5)
            }
            .width(min: 140, ideal: 235)
            TableColumn("Teacher", value: \.teacher).width(min: 68, ideal: 115)
            TableColumn("Location", value: \.room).width(min: 78, ideal: 155)
            TableColumn("Meetings", value: \.count) { row in Text("\(row.count)").monospacedDigit() }
                .width(min: 62, ideal: 76, max: 92)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: true))
        .searchable(text: $library.search, prompt: "Course, teacher or room")
        .contextMenu(forSelectionType: Int.self) { selected in
            if let id = selected.first {
                Button("Course Details", systemImage: "info.circle") { library.inspect(id) }
                Button("Edit Course…", systemImage: "pencil") { library.sheet = .course(id) }
                Button("Add Meeting", systemImage: "plus") { library.sheet = .meeting(id, nil) }
            } else {
                Button("Add Course…", systemImage: "plus") { library.sheet = .course(nil) }
            }
        } primaryAction: { selected in
            if let id = selected.first { library.sheet = .course(id) }
        }
        .overlay {
            if items.isEmpty {
                if !library.search.isEmpty { ContentUnavailableView.search(text: library.search) }
                else if pending { ContentUnavailableView("No Unscheduled Meetings", systemImage: "calendar.badge.checkmark") }
                else {
                    ContentUnavailableView {
                        Label("No Courses", systemImage: "books.vertical")
                    } actions: {
                        Button("Add Course…") { library.sheet = .course(nil) }
                        Button("Import Timetable…") { library.showingImporter = true }
                    }
                }
            }
        }
    }
}

struct CourseInspector: View {
    @Bindable var library: TimetableLibrary
    let timetable: SavedTimetable
    let index: Int
    @State private var deleting = false
    private var course: Course { timetable.plan.courses[index] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(course.name).font(.title2.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    if let meeting = library.selectedMeeting, meeting.courseIndex == index {
                        selectedDetails(meeting)
                    }
                    if !course.credits.isEmpty { LabeledContent("Credits", value: course.credits) }
                }
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(course.isExam ? "Exam Schedule" : "Meetings").font(.headline)
                        Spacer()
                        Button { library.sheet = .meeting(index, nil) } label: {
                            Label(course.isExam ? "Add Exam" : "Add Meeting", systemImage: "plus")
                                .frame(width: 24, height: 24).contentShape(Rectangle())
                        }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                        .help(course.isExam ? "Add Exam" : "Add Meeting")
                    }
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(course.lessons.indices, id: \.self) { i in
                            if i > 0 { Divider() }
                            meetingRow(i)
                        }
                    }
                }
                if !course.extra.isEmpty {
                    Divider()
                    DisclosureGroup("Imported Details") {
                        ForEach(course.extra.keys.sorted(), id: \.self) { key in
                            LabeledContent(key, value: course.extra[key] ?? "").textSelection(.enabled)
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toolbar {
            ToolbarItem(placement: .automatic) {
                HStack(alignment: .firstLineInk, spacing: 8) {
                    if course.isExam { ExamSymbol() }
                    else {
                        Circle().fill(CourseColor.tint(course.color, position: index)).frame(width: 10, height: 10)
                    }
                    Text("Course Details").font(.headline)
                        .firstLineInk(String(crid: "Course Details"), weight: .semibold)
                }
                .padding(.leading, 11)
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarSpacer(.flexible, placement: .automatic)
            ToolbarItem(placement: .automatic) {
                Button {
                    library.inspected = nil
                    library.selectedMeeting = nil
                } label: {
                    Label("Close Inspector", systemImage: "sidebar.right")
                }
                .help("Close Inspector")
            }
        }
        .safeAreaBar(edge: .bottom) {
            HStack {
                Button(role: .destructive) { deleting = true } label: { Label("Delete", systemImage: "trash") }
                    .labelStyle(.iconOnly)
                Spacer()
                Button("Edit…") { library.sheet = .course(index) }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
            }
            .padding(16)
        }
        .confirmationDialog(course.isExam ? "Delete these exams?" : "Delete this course?",
                            isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                do { try library.removeCourse(at: index) } catch { library.error = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func selectedDetails(_ meeting: ScheduledLesson) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(meeting.date, format: .dateTime.year().month().day().weekday()).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Text(meeting.timeRange).font(.title3.monospacedDigit().weight(.medium))
                if meeting.isInProgress(at: library.today) { InProgressLabel(exam: meeting.isExam) }
            }
            if !meeting.lesson.location.isEmpty {
                Label(meeting.lesson.location, systemImage: "mappin.and.ellipse").textSelection(.enabled)
            }
            if meeting.status == .makeup { Label("Make-up class", systemImage: "arrow.triangle.2.circlepath") }
            if meeting.isOtherWeek { Label("Other Week", systemImage: "calendar") }
            if meeting.status.holiday != nil { Label("Cancelled for holiday", systemImage: "moon.zzz") }
        }
    }

    private func meetingRow(_ i: Int) -> some View {
        let lesson = course.lessons[i]
        let clock = meetingClock(lesson, term: timetable.term)
        let details = [lesson.location, lesson.teacher].filter { !$0.isEmpty }
        let note = course.isExam ? lesson.examNotes : lesson.note
        return HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(meetingDate(lesson)).font(.body.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                if !clock.isEmpty { Text(clock).monospacedDigit() }
                if !details.isEmpty {
                    Text(details.joined(separator: " · ")).foregroundStyle(.secondary).textSelection(.enabled)
                }
                if library.selectedMeeting == nil && library.activity.current.contains(where: { $0.courseIndex == index && $0.lessonIndex == i }) {
                    InProgressLabel(exam: course.isExam)
                }
                if course.isExam && !lesson.examSeat.isEmpty { LabeledContent("Seat Number", value: lesson.examSeat) }
                if !note.isEmpty { Text(note).foregroundStyle(.secondary).textSelection(.enabled) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { library.sheet = .meeting(index, i) } label: {
                Label("Edit Meeting", systemImage: "pencil")
                    .frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .labelStyle(.iconOnly).buttonStyle(.borderless).help("Edit Meeting")
        }
    }
}
