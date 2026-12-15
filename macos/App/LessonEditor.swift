import SwiftUI

struct LessonEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Lesson
    @State private var seat: String
    @State private var mode: MeetingMode
    @State private var timing: MeetingTiming
    @State private var weeks: String
    @State private var date: Date
    @State private var firstPeriod: Int
    @State private var lastPeriod: Int
    @State private var start: String
    @State private var end: String
    @State private var issue: String?
    @State private var pickWeeks = false
    @State private var confirmRemove = false
    @State private var fromWeek = 1
    @State private var throughWeek: Int
    let original: Lesson?
    let term: ScheduleTerm
    let isExam: Bool
    let save: (Lesson) throws -> Void
    let remove: () throws -> Void
    private let calendar = Calendar(identifier: .gregorian)
    private let termWeeks: Int

    init(lesson: Lesson?, term: ScheduleTerm, isExam: Bool = false,
         save: @escaping (Lesson) throws -> Void, remove: @escaping () throws -> Void) {
        let calendar = ScheduleDate.calendar(in: .current, weekStartsSunday: term.weekStartsSunday)
        let now = Date()
        let firstDay = ScheduleDate.parse(term.startDate, calendar: calendar) ?? now
        let lastDay = ScheduleDate.parse(term.endDate, calendar: calendar) ?? now
        let count = max(1, min(366, ScheduleDate.weekNumber(from: firstDay, to: lastDay, calendar: calendar)))
        let originalDay = lesson?.date.flatMap { ScheduleDate.parse($0, calendar: calendar) }
        let meetingDay = originalDay ?? min(max(now, firstDay), lastDay)
        self.original = lesson
        self.term = term
        self.isExam = isExam
        self.save = save
        self.remove = remove
        self.termWeeks = count
        _throughWeek = State(initialValue: count)
        var editable = lesson ?? Lesson()
        self._seat = State(initialValue: isExam ? editable.examSeat : "")
        if isExam { editable.note = editable.examNotes }
        self._draft = State(initialValue: editable)
        self._mode = State(initialValue: isExam || lesson?.date != nil ? .specific : lesson?.unscheduled == true ? .pending : .weekly)
        self._timing = State(initialValue: isExam ? .clock : MeetingTiming(lesson))
        self._weeks = State(initialValue: WeekNumbers.format(lesson?.weeks ?? Array(1...count)))
        self._date = State(initialValue: meetingDay)
        self._firstPeriod = State(initialValue: lesson?.startPeriod ?? 1)
        self._lastPeriod = State(initialValue: lesson?.endPeriod ?? 1)
        self._start = State(initialValue: lesson?.startTime ?? term.periods.first?.start ?? "08:00")
        self._end = State(initialValue: lesson?.endTime ?? term.periods.first?.end ?? "08:45")
    }

    var body: some View {
        Form {
            Section(isExam ? "Exam Schedule" : original == nil ? "New Meeting" : "Edit Meeting") {
                if !isExam {
                    Picker("Repeats", selection: $mode) {
                        Text("Teaching Weeks").tag(MeetingMode.weekly)
                        Text("Specific Date").tag(MeetingMode.specific)
                        Text("Time to Be Arranged").tag(MeetingMode.pending)
                    }
                }
                if mode == .specific {
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                } else {
                    if mode == .weekly {
                        Picker("Day", selection: $draft.weekday) {
                            if draft.weekday == 0 { Text("Choose a Day").tag(0) }
                            ForEach(1...7, id: \.self) { day in Text(weekdayName(day)).tag(day) }
                        }
                    }
                    LabeledContent("Weeks") {
                        TextField("e.g. 1–4, 7, 9", text: $weeks)
                            .labelsHidden()
                            .accessibilityLabel("Weeks")
                        Button("Choose Weeks…") { pickWeeks = true }
                            .popover(isPresented: $pickWeeks) { weekSelection }
                        Menu {
                            Button("All Weeks") { selectWeeks(by: nil) }
                            Button("Odd Weeks") { selectWeeks(by: 1) }
                            Button("Even Weeks") { selectWeeks(by: 0) }
                                .disabled(termWeeks < 2)
                        } label: {
                            Label("Week Patterns", systemImage: "ellipsis.circle")
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                }
                if mode != .pending {
                    if !isExam {
                        Picker("Time", selection: $timing) {
                            Text("By Period").tag(MeetingTiming.periods)
                            Text("By Clock Time").tag(MeetingTiming.clock)
                            if MeetingTiming(original) == .both {
                                Text("Periods and Clock Time").tag(MeetingTiming.both)
                            }
                        }
                    }
                    if timing != .clock {
                        let periods = periodChoices
                        Picker("First Period", selection: $firstPeriod) {
                            ForEach(periods, id: \.self) { Text("Period \($0)").tag($0) }
                        }
                        .onChange(of: firstPeriod) {
                            if lastPeriod < firstPeriod { lastPeriod = firstPeriod }
                        }
                        Picker("Last Period", selection: $lastPeriod) {
                            ForEach(periods, id: \.self) { period in
                                Text("Period \(period)").tag(period).disabled(period < firstPeriod)
                            }
                        }
                    }
                    if timing != .periods {
                        TeachingTimePicker(title: "Start Time", text: $start)
                        TeachingTimePicker(title: "End Time", text: $end)
                    }
                }
            }
            Section("Details") {
                TextField(isExam ? "Exam Room" : "Location", text: $draft.location)
                if !isExam || !draft.teacher.isEmpty { TextField("Teacher", text: $draft.teacher) }
                if isExam { TextField("Seat Number", text: $seat) }
                TextField("Note", text: $draft.note, axis: .vertical).lineLimit(2...4)
            }
            if original != nil {
                Button(isExam ? "Remove Exam" : "Remove Meeting", systemImage: "trash", role: .destructive) {
                    confirmRemove = true
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Remove this meeting?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                do { try remove(); dismiss() } catch { issue = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removing the last meeting also removes the course when saved.")
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            EditorFooter(issue: issue, actionTitle: "Done") {
                dismiss()
            } commit: {
                do {
                    try save(makeLesson())
                    dismiss()
                } catch { issue = error.localizedDescription }
            }
        }
        .frame(width: 530, height: 536)
    }

    private var weekSelection: some View {
        let selection = Set((try? WeekNumbers.parse(weeks)) ?? [])
        let range = min(fromWeek, throughWeek)...max(fromWeek, throughWeek)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Teaching Weeks").font(.headline)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 6) {
                    ForEach(1...termWeeks, id: \.self) { week in
                        Toggle(isOn: Binding(get: { selection.contains(week) }, set: { include in
                            var updated = selection
                            if include { updated.insert(week) } else { updated.remove(week) }
                            weeks = WeekNumbers.format(Array(updated))
                        })) {
                            CenteredGlyphs(String(week), size: 12, weight: .medium).frame(maxWidth: .infinity)
                        }
                        .toggleStyle(.button)
                        .accessibilityLabel("Week \(week)")
                    }
                }
            }
            .frame(height: min(220, CGFloat((termWeeks + 6) / 7) * 32))
            HStack {
                Picker("From", selection: $fromWeek) {
                    ForEach(1...termWeeks, id: \.self) { week in Text("\(week)").tag(week) }
                }
                Picker("Through", selection: $throughWeek) {
                    ForEach(1...termWeeks, id: \.self) { week in Text("\(week)").tag(week) }
                }
            }
            HStack {
                Button("Select Range") { weeks = WeekNumbers.format(Array(selection.union(range))) }
                Button("Clear Range") { weeks = WeekNumbers.format(Array(selection.subtracting(range))) }
                Menu("Week Patterns") {
                    Button("Odd Weeks") { weeks = WeekNumbers.format(range.filter { !$0.isMultiple(of: 2) }) }
                    Button("Even Weeks") { weeks = WeekNumbers.format(range.filter { $0.isMultiple(of: 2) }) }
                }
                Spacer()
                Button("Done") { pickWeeks = false }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(16).frame(width: 414)
    }

    private var periodChoices: [Int] {
        Set(term.periods.map(\.number) + [firstPeriod, lastPeriod]).sorted()
    }

    private func selectWeeks(by parity: Int?) {
        weeks = WeekNumbers.format((1...termWeeks).filter { parity == nil || $0 % 2 == parity })
    }

    private func makeLesson() throws -> Lesson {
        var meeting = draft
        if isExam {
            let number = seat.trimmingCharacters(in: .whitespacesAndNewlines)
            if !number.isEmpty { meeting.note = "座位号：" + number + (draft.note.isEmpty ? "" : "\n" + draft.note) }
        }
        meeting.unscheduled = mode == .pending
        meeting.date = nil
        meeting.weeks = []
        meeting.startPeriod = nil
        meeting.endPeriod = nil
        meeting.startTime = nil
        meeting.endTime = nil

        if mode == .specific {
            let selected = ScheduleDate.format(date, calendar: calendar)
            meeting.date = selected
            if let original, selected == original.date {
                meeting.weekday = original.weekday
                meeting.weeks = original.weeks
            } else {
                let weekday = calendar.component(.weekday, from: date)
                meeting.weekday = weekday == 1 ? 7 : weekday - 1
            }
        } else {
            if let original, weeks == WeekNumbers.format(original.weeks), !original.weeks.isEmpty {
                meeting.weeks = original.weeks
            } else {
                meeting.weeks = try WeekNumbers.parse(weeks)
            }
            if mode == .pending {
                meeting.weekday = 0
                return meeting
            }
            guard (1...7).contains(meeting.weekday) else { throw EditorError.missingWeekday }
        }

        if timing != .clock {
            guard firstPeriod <= lastPeriod else { throw EditorError.invalidPeriods }
            meeting.startPeriod = firstPeriod
            meeting.endPeriod = lastPeriod
        }
        if timing != .periods {
            let start = start.trimmingCharacters(in: .whitespacesAndNewlines)
            let end = end.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let firstMinute = ScheduleTime.minutes(start), let lastMinute = ScheduleTime.minutes(end),
                  firstMinute < lastMinute else { throw EditorError.invalidTime }
            meeting.startTime = start
            meeting.endTime = end
        }
        return meeting
    }
}

private enum MeetingMode: Hashable {
    case weekly, specific, pending
}

private enum MeetingTiming: Hashable {
    case periods, clock, both

    init(_ lesson: Lesson?) {
        if lesson?.startTime == nil { self = .periods }
        else { self = lesson?.startPeriod == nil ? .clock : .both }
    }
}

enum WeekNumbers {
    static func parse(_ text: String) throws -> [Int] {
        let normalized = text.precomposedStringWithCompatibilityMapping
        var weeks: Set<Int> = []
        for part in normalized.split(omittingEmptySubsequences: false, whereSeparator: { ",、;".contains($0) }) {
            let ends = part.split(omittingEmptySubsequences: false, whereSeparator: { "-–—~至".contains($0) })
            guard (1...2).contains(ends.count),
                  let first = Int(ends[0].trimmingCharacters(in: .whitespacesAndNewlines)),
                  let last = Int(ends[ends.count - 1].trimmingCharacters(in: .whitespacesAndNewlines)),
                  first > 0, first <= last, last <= Int(Int32.max), last - first < 366 else {
                throw EditorError.invalidWeeks
            }
            weeks.formUnion(first...last)
            guard weeks.count <= 366 else { throw EditorError.invalidWeeks }
        }
        guard !weeks.isEmpty else { throw EditorError.invalidWeeks }
        return weeks.sorted()
    }

    static func format(_ weeks: [Int]) -> String {
        let ordered = Set(weeks).sorted()
        guard var first = ordered.first else { return "" }
        var last = first
        var groups: [String] = []
        for week in ordered.dropFirst() {
            if week == last + 1 { last = week }
            else {
                groups.append(first == last ? "\(first)" : "\(first)–\(last)")
                first = week
                last = week
            }
        }
        groups.append(first == last ? "\(first)" : "\(first)–\(last)")
        return groups.joined(separator: ", ")
    }
}
