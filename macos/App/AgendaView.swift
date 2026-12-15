import SwiftUI

struct AgendaView: View {
    @Bindable var library: TimetableLibrary
    let engine: ScheduleEngine
    @State private var rest = NapPose.random()

    private enum RowLayout {
        static let time: CGFloat = 44
        static let marker: CGFloat = 14
        static let gap: CGFloat = 14
        static let textStart = time + marker + 2 * gap
    }

    var body: some View {
        let now = library.today
        let date = library.agendaDate ?? now
        let live = engine.calendar.isDate(date, inSameDayAs: now)
        let status = live ? DayAgenda(engine: engine, at: now) : nil
        let day = status?.day ?? engine.schedule(on: date).forDisplay()
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let status {
                    if !status.current.isEmpty || !status.next.isEmpty {
                        highlights(status, now: now)
                        Divider()
                    }
                }
                if let holiday = day.status.holiday {
                    Label(holiday.name, systemImage: "moon.zzz").foregroundStyle(.secondary)
                } else if day.status == .makeup {
                    Label("Make-up class", systemImage: "arrow.triangle.2.circlepath").foregroundStyle(.secondary)
                }
                if day.lessons.isEmpty {
                    VStack(spacing: 14) {
                        if live, let image = NSImage(named: rest.image) {
                            Image(nsImage: image).resizable().scaledToFit()
                                .frame(width: 112, height: 84)
                                .accessibilityHidden(true)
                        } else {
                            Image(systemName: "sun.horizon").font(.system(size: 34))
                                .symbolRenderingMode(.hierarchical).foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                        Text(live ? "No classes today" : "No classes").font(.title2.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 240)
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(day.lessons.indices, id: \.self) { i in
                            let event = day.lessons[i]
                            if i == 0 || part(day.lessons[i-1]) != part(event) {
                                Text(partName(event)).font(.headline)
                                    .foregroundStyle(.secondary).padding(.vertical, 10)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            agendaRow(event, now: now)
                            if i < day.lessons.count - 1 { Divider().padding(.leading, RowLayout.textStart) }
                        }
                    }
                }
            }
            .padding(MacMetrics.contentInset)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(day.lessons.isEmpty && status?.next.isEmpty != false ? .center : .top, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
        .id(day.date)
    }

    private func part(_ event: ScheduledLesson) -> Int { event.startMinute < 720 ? 0 : event.startMinute < 1080 ? 1 : 2 }
    private func partName(_ event: ScheduledLesson) -> LocalizedStringKey {
        switch part(event) { case 0: "Morning"; case 1: "Afternoon"; default: "Evening" }
    }

    @ViewBuilder private func highlights(_ agenda: DayAgenda, now: Date) -> some View {
        let columns = [GridItem(.adaptive(minimum: 280, maximum: 440), spacing: 24, alignment: .topLeading)]
        LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
            if let event = agenda.current.first {
                highlight(event, now: now, active: true, additional: agenda.current.count - 1)
            }
            if let event = agenda.next.first {
                highlight(event, now: now, active: false, additional: agenda.next.count - 1)
            }
        }
    }

    private func highlight(_ event: ScheduledLesson, now: Date, active: Bool, additional: Int) -> some View {
        Button {
            library.inspect(event.courseIndex, meeting: event)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    if active { InProgressLabel(exam: event.isExam) }
                    else {
                        Text(event.isExam ? "Next Exam" : "Up Next").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                        if !engine.calendar.isDate(event.date, inSameDayAs: now) {
                            Text(event.date, format: .dateTime.month().day().weekday(.abbreviated)).foregroundStyle(.secondary)
                        } else {
                            Text(timerInterval: now...max(now, event.start), countsDown: true, showsHours: true)
                                .monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                                .accessibilityLabel("Time until start")
                        }
                    }
                }
                HStack(spacing: 10) {
                    if active {
                        ProgressView(value: event.progress(at: now))
                            .progressViewStyle(.circular).controlSize(.large).accessibilityLabel("Course Progress")
                    }
                    Text(event.courseName).font(.system(.largeTitle, design: .default, weight: .semibold))
                        .lineLimit(2).minimumScaleFactor(0.85)
                }
                Text([event.timeRange, event.lesson.location].filter { !$0.isEmpty }.joined(separator: " · "))
                    .monospacedDigit().foregroundStyle(.secondary)
                if event.isExam && !event.lesson.examSeat.isEmpty {
                    Text("Seat \(event.lesson.examSeat)").font(.callout)
                }
                if additional > 0 { Text("\(additional) more at this time").font(.callout).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func agendaRow(_ event: ScheduledLesson, now: Date) -> some View {
        let active = event.isInProgress(at: now)
        return Button { library.inspect(event.courseIndex, meeting: event) } label: {
            HStack(alignment: .center, spacing: RowLayout.gap) {
                VStack(alignment: .trailing, spacing: 3) {
                    Text(ScheduleTime.format(event.startMinute)).fontWeight(.medium)
                    Text(ScheduleTime.format(event.endMinute)).foregroundStyle(.secondary)
                }
                .monospacedDigit().frame(width: RowLayout.time, alignment: .leading)
                if event.isExam { ExamSymbol().frame(width: RowLayout.marker) }
                else {
                    Circle().fill(CourseColor.tint(event.color, position: event.courseIndex))
                        .frame(width: 10, height: 10).frame(width: RowLayout.marker)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(event.courseName).font(.title3.weight(.medium))
                    let secondary = [event.lesson.location, event.lesson.teacher,
                                     event.isExam && !event.lesson.examSeat.isEmpty ? String(crid: "Seat \(event.lesson.examSeat)") : ""]
                        .filter { !$0.isEmpty }
                    if !secondary.isEmpty { Text(secondary.joined(separator: " · ")).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
                if active { InProgressLabel(exam: event.isExam) }
                Image(systemName: "chevron.right").foregroundStyle(.tertiary).font(.caption)
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(event.accessibleTitle)
        .accessibilityValue(Text(lessonAccessibility(event, ongoing: active)))
    }
}
