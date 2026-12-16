import SwiftUI

struct AgendaView: View {
    @Bindable var library: TimetableLibrary
    let engine: ScheduleEngine
    @State private var rest = NapPose.random()
    @State private var showingHistory = false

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
        let finished = status?.isFinished == true
        let resting = day.lessons.isEmpty || finished
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let status, !resting {
                    highlights(status, now: now)
                    Divider()
                }
                if resting {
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
                        Text(restTitle(day, live: live))
                            .font(.title2.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)
                        dayNote(day)
                        if finished {
                            DisclosureRow(expanded: $showingHistory) {
                                Text("Today’s Schedule")
                            }
                            .fixedSize()
                            .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 240)
                } else {
                    dayNote(day)
                }
                if !day.lessons.isEmpty && (!finished || showingHistory) {
                    let bands = day.lessons.timeBands
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(bands.indices, id: \.self) { i in
                            let band = bands[i]
                            let event = day.lessons[band.lowerBound]
                            if i == 0 || part(day.lessons[bands[i-1].lowerBound]) != part(event) {
                                Text(partName(event)).font(.headline)
                                    .foregroundStyle(.secondary).padding(.vertical, 10)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            if band.count == 1 {
                                agendaRow(event, now: now)
                            } else {
                                ViewThatFits(in: .horizontal) {
                                    HStack(alignment: .top, spacing: 20) {
                                        ForEach(band, id: \.self) { index in
                                            agendaRow(day.lessons[index], now: now).frame(minWidth: 260, maxWidth: .infinity)
                                        }
                                    }
                                    ScrollView(.horizontal) {
                                        LazyHStack(alignment: .top, spacing: 20) {
                                            ForEach(band, id: \.self) { index in
                                                agendaRow(day.lessons[index], now: now).frame(width: 300)
                                            }
                                        }
                                    }
                                }
                            }
                            if i < bands.count - 1 { Divider().padding(.leading, RowLayout.textStart) }
                        }
                    }
                }
            }
            .padding(MacMetrics.contentInset)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(resting ? .center : .top, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
        .id(day.date)
        .onChange(of: day.date) { showingHistory = false }
        .onChange(of: library.active?.id) { showingHistory = false }
        .onChange(of: finished) { showingHistory = false }
    }

    private func restTitle(_ day: ScheduleDay, live: Bool) -> LocalizedStringKey {
        if !live { return "No classes" }
        if day.lessons.isEmpty { return "No classes today" }
        return day.lessons.contains(where: \.isExam) ? "Today’s events have ended" : "Today’s classes have ended"
    }

    @ViewBuilder private func dayNote(_ day: ScheduleDay) -> some View {
        if let holiday = day.status.holiday {
            Label(holiday.name, systemImage: "moon.zzz").foregroundStyle(.secondary)
        } else if day.status == .makeup {
            Label("Make-up class", systemImage: "arrow.triangle.2.circlepath").foregroundStyle(.secondary)
        }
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
                    if active {
                        InProgressLabel(exam: event.isExam)
                        Spacer(minLength: 4)
                        Text(timerInterval: now...event.end, countsDown: true, showsHours: true)
                            .monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                            .multilineTextAlignment(.trailing).accessibilityLabel("Time remaining")
                    }
                    else {
                        Text(event.isExam ? "Next Exam" : "Up Next").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                        Text(timerInterval: now...max(now, event.start), countsDown: true, showsHours: true)
                            .monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                            .accessibilityLabel("Time until start")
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
                HStack(alignment: .firstLineInk, spacing: RowLayout.gap) {
                    if event.isExam { ExamSymbol().frame(width: RowLayout.marker) }
                    else {
                        Circle().fill(CourseColor.tint(event.color, position: event.courseIndex))
                            .frame(width: 10, height: 10).frame(width: RowLayout.marker)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(event.courseName).font(.title3.weight(.medium))
                            .firstLineInk(event.courseName, size: NSFont.preferredFont(forTextStyle: .title3).pointSize, weight: .medium)
                        let secondary = [event.lesson.location, event.lesson.teacher,
                                         event.isExam && !event.lesson.examSeat.isEmpty ? String(crid: "Seat \(event.lesson.examSeat)") : ""]
                            .filter { !$0.isEmpty }
                        if !secondary.isEmpty { Text(secondary.joined(separator: " · ")).foregroundStyle(.secondary) }
                    }
                }
                Spacer(minLength: 0)
                if active { InProgressLabel(exam: event.isExam) }
                Image(systemName: "chevron.right").foregroundStyle(.tertiary).font(.caption)
            }
            .padding(.top, active ? 11 : 14)
            .padding(.bottom, active ? 17 : 14)
            .overlay(alignment: .bottomLeading) {
                if active {
                    let tint = CourseColor.tint(event.color, position: event.courseIndex)
                    GeometryReader { proxy in
                        Capsule().fill(tint.opacity(0.18))
                            .overlay(alignment: .leading) {
                                Capsule().fill(tint).frame(width: proxy.size.width * event.progress(at: now))
                            }
                    }
                    .frame(height: 3).padding(.leading, RowLayout.textStart).padding(.trailing, 20)
                    .padding(.bottom, 6).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(event.accessibleTitle)
        .accessibilityValue(Text(lessonAccessibility(event, ongoing: active)))
    }
}
