import SwiftUI

struct LessonEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Lesson
    @State private var mode: MeetingMode
    @State private var timing: MeetingTiming
    @State private var weeks: String
    @State private var date: Date
    @State private var firstPeriod: Int
    @State private var lastPeriod: Int
    @State private var start: String
    @State private var end: String
    @State private var issue: String?
    let original: Lesson?
    let term: ScheduleTerm
    let isExam: Bool
    let save: (Lesson) -> Void
    let remove: () -> Void
    private let calendar = Calendar(identifier: .gregorian)
    private let termWeeks: Int

    init(lesson: Lesson?, term: ScheduleTerm, isExam: Bool = false,
         save: @escaping (Lesson) -> Void, remove: @escaping () -> Void) {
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
        self._draft = State(initialValue: lesson ?? Lesson())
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
                        Menu {
                            Button("All Weeks") { selectWeeks(by: nil) }
                            Button("Odd Weeks") { selectWeeks(by: 1) }
                            Button("Even Weeks") { selectWeeks(by: 0) }
                                .disabled(termWeeks < 2)
                        } label: {
                            Label("Week Patterns", systemImage: "ellipsis.circle")
                        }
                        .menuStyle(.borderlessButton)
                        .layoutPriority(1)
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
                        TextField("Start Time", text: $start, prompt: Text(verbatim: "08:00"))
                            .monospacedDigit()
                        TextField("End Time", text: $end, prompt: Text(verbatim: "09:40"))
                            .monospacedDigit()
                    }
                }
            }
            Section("Details") {
                TextField(isExam ? "Exam Room" : "Location", text: $draft.location)
                if !isExam || !draft.teacher.isEmpty { TextField("Teacher", text: $draft.teacher) }
                TextField("Note", text: $draft.note, axis: .vertical).lineLimit(2...4)
            }
            if original != nil {
                Button(isExam ? "Remove Exam" : "Remove Meeting", systemImage: "trash", role: .destructive) {
                    remove()
                    dismiss()
                }
            }
        }
        .formStyle(.grouped)
        .safeAreaBar(edge: .bottom, spacing: 0) {
            EditorFooter(issue: issue, actionTitle: "Done") {
                dismiss()
            } commit: {
                do {
                    save(try makeLesson())
                    dismiss()
                } catch { issue = error.localizedDescription }
            }
        }
        .frame(width: 515, height: 546)
    }

    private var periodChoices: [Int] {
        Set(term.periods.map(\.number) + [firstPeriod, lastPeriod]).sorted()
    }

    private func selectWeeks(by parity: Int?) {
        weeks = WeekNumbers.format((1...termWeeks).filter { parity == nil || $0 % 2 == parity })
    }

    private func makeLesson() throws -> Lesson {
        var meeting = draft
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
