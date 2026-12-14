
import AppKit
import SwiftUI
import WebKit
private struct JourneyReduceMotionKey: EnvironmentKey {
    static let defaultValue = false
}
extension EnvironmentValues {
    var journeyReduceMotion: Bool {
        get { self[JourneyReduceMotionKey.self] }
        set { self[JourneyReduceMotionKey.self] = newValue }
    }
}

@MainActor @Observable
final class WindowJourney {
    var reduced = false
    private var started = false

    // Use a real local Monday in the future so the window never races a wall-clock deadline.
    static let calendar = ScheduleDate.calendar(in: .current)
    static let monday = calendar.date(byAdding: .day, value: 7,
        to: ScheduleDate.weekStart(containing: .now, calendar: calendar))!
    static let now = calendar.date(bySettingHour: 8, minute: 35, second: 0, of: monday)!

    nonisolated static let directory = Bundle.main.bundleURL.deletingLastPathComponent()
    nonisolated static let snapshot = directory.appending(path: "widget.json")
    private struct Published: Decodable {
        let timetable: SavedTimetable
        let holidaySettings: HolidaySettings?
        static func read() throws -> Published {
            try JSONDecoder().decode(Self.self, from: Data(contentsOf: WindowJourney.snapshot))
        }
    }

    static func isolatedStore() throws -> TimetableStorage {
        let folder = directory.appending(path: "test-data")
        let store = TimetableStorage(directory: folder)
        if !FileManager.default.fileExists(atPath: folder.path) {
            _ = try store.saveHolidays(HolidaySettings(enabled: false, automaticUpdates: false))
        }
        return store
    }

    init() {
        DispatchQueue.global().asyncAfter(deadline: .now() + 25) {
            print("FAIL  Test window timeout")
            exit(1)
        }
    }

    func run(_ library: TimetableLibrary) async {
        guard !started else { return }
        started = true
        do {
            try await exercise(library)
            print("PASS  Window, gestures, editing and widget snapshot")
            exit(0)
        } catch {
            print("FAIL  \(error)")
            exit(1)
        }
    }

    private struct Failure: Error { let reason: String }

    private func wait(_ reason: String, until ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(4)
        while !ready() {
            guard ContinuousClock.now < deadline else { throw Failure(reason: reason) }
            try await Task.sleep(for: .milliseconds(15))
        }
    }

    private func accept(_ sheet: NSWindow) throws {
        // Route Return directly to this sheet's default action without posting system events.
        guard let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: sheet.windowNumber,
            context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36),
              sheet.performKeyEquivalent(with: enter) else { throw Failure(reason: "No default action for the active sheet") }
    }

    // Local HTML fixtures with a campus base URL, no requests or real accounts.
    private func checkPortal() async throws {
        let url = URL(string: "https://jwxt.bnuzh.edu.cn/")!
        guard CampusPortal.allows(url), !CampusPortal.allows(URL(string: "https://bnu.edu.cn.invalid/")),
              !CampusPortal.allows(URL(string: "http://jwxt.bnuzh.edu.cn/")) else {
            throw Failure(reason: "Portal origin policy")
        }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 960, height: 600), configuration: configuration)
        let markup = """
        <select><option selected>2026-2027学年秋季学期</option></select>
        <table hidden><tr><th>课程名称</th><th>上课时间地点</th></tr><tr><td>Hidden</td><td>X</td></tr></table>
        <table><tr><th>课程名称</th><th>上课时间、地点</th><th>学生</th></tr>
        <tr><td>Test &amp; Study</td><td>1-16周 星期一[1-2] A</td><td>Private</td></tr></table>
        <table><tr><th>课程</th><th>考试时间</th><th>考试地点</th><th>座位号</th></tr>
        <tr><td>Exam</td><td>2026-12-28 08:00-09:40</td><td>B</td><td>01</td></tr></table>
        """
        web.loadHTMLString(markup, baseURL: url)
        try await wait("WebKit did not render the fixture") { !web.isLoading && web.url != nil }
        for exams in [false, true] {
            let text: String = try await withCheckedThrowingContinuation { continuation in
                web.evaluateJavaScript(CampusPortal.tableScript(exams: exams), in: nil, in: .defaultClient) { result in
                    continuation.resume(with: result.map { $0 as? String ?? "" })
                }
            }
            guard !text.isEmpty, !text.contains("Private"), !text.contains("Hidden") else {
                throw Failure(reason: "Unexpected page fields")
            }
            let source = exams ? TimetableFile.CampusSource.examTable(text) : .timetableHTML(text)
            guard case .timetable(let plan, let term, _) = try source.read(),
                  plan.courses.count == 1, plan.courses.first?.isExam == exams,
                  exams || (term?.startDate == "2026-09-07" && term?.endDate == "2027-01-10") else {
                throw Failure(reason: "Unexpected portal preview")
            }
        }
        print("PASS  WebKit timetable, semester, exam and unrelated-column filtering")
    }

    private func checkActionsMenu(in window: NSWindow) async throws {
        try await wait("The toolbar actions menu must remain visible and square") {
            guard let menu = window.toolbar?.visibleItems?.last(where: { $0.label == "Timetable Actions" }),
                  menu.isEnabled, let size = menu.view?.bounds.size else { return false }
            return size.height > 0 && abs(size.width - size.height) * window.backingScaleFactor < 1
        }
    }

    private func exercise(_ library: TimetableLibrary) async throws {
        try await checkPortal()
        let date = ScheduleDate.format(Self.monday, calendar: Self.calendar)
        let course = Course(name: "Physics", lessons: [Lesson(weekday: 1, startPeriod: 1, endPeriod: 2,
                                                            date: date, location: "Room A", teacher: "Private teacher")])
        let longTitle = String(repeating: "Autumn semester timetable ", count: 6)
        let data = try PlanCodec.encode(PlanPackage(name: longTitle, courses: [course]))
        let html = """
        <table><tr><th>考试科目</th><th>考试日期</th><th>考试时段</th><th>考试地点</th><th>座位号</th></tr>
        <tr><td>Physics</td><td>\(date)</td><td>08:30-09:30</td><td>Room B</td><td>007</td></tr></table>
        """
        try await wait("Window did not open") { NSApp.windows.contains { $0.isVisible && $0.contentView != nil } }
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }),
              let root = window.contentView else { throw Failure(reason: "Missing timetable window") }
        try await checkActionsMenu(in: window)
        let exam = Data(html.utf8)
        for (name, input) in [("A.json", data), ("exams.html", exam), ("exams.html", exam)] {
            let url = Self.directory.appending(path: name)
            try input.write(to: url)
            library.importTimetable(from: url, examsOnly: name.hasSuffix("html"))
            try await wait("Preview \(name)") { window.attachedSheet?.isVisible == true }
            guard let sheet = window.attachedSheet else { throw Failure(reason: "Missing import preview") }
            try accept(sheet)
            try await wait("Save \(name)") { window.attachedSheet == nil && library.active != nil }
        }
        let current = try Published.read()
        guard current.timetable.plan.courses.count == 2,
              library.activity.current.count == 2, library.activity.featured?.isExam == true else {
            throw Failure(reason: "Same-name class and exam must stay separate")
        }
        let schedule = WidgetSchedule(timetable: current.timetable, holidays: current.holidaySettings ?? HolidaySettings())
        guard case .next(.inClass(let featured)) = schedule.snapshot(for: .next, at: Self.now).content,
              featured.isExam, featured.location == "Room B",
              current.timetable.plan.courses.flatMap(\.lessons).allSatisfy({ $0.teacher.isEmpty && $0.note.isEmpty }) else {
            throw Failure(reason: "Widget must prioritize the exam without exposing private data")
        }
        try await wait("Timetable window not ready") { board != nil }
        try await checkActionsMenu(in: window)
        print("PASS  Square toolbar menu for empty and long-titled timetables")
        func isWeek(_ n: Int) -> Bool { library.engine?.weekNumber(on: library.viewingDate) == n }
        func sliding() -> Bool { root.tree.contains { $0.layer?.animation(forKey: "weekTravel") != nil } }
        func swipe(_ direction: CGFloat) throws {
            guard let capture = board, let receive = capture.receive else { throw Failure(reason: "Missing contact receiver") }
            for (phase, x, seconds) in [(WeekSwipeGesture.Phase.began, 0.0, 0.0), (.changed, 135.0, 0.03), (.ended, 0.0, 0.04), (.momentum, 600.0, 0.7)] {
                _ = receive(.init(phase: phase, x: direction * x, y: 0, timestamp: ProcessInfo.processInfo.systemUptime + seconds),
                            capture.bounds.width, true)
            }
        }
        try swipe(-1)
        try await wait("First turn did not start") { isWeek(2) && sliding() }
        try swipe(1)
        try await wait("Reverse did not return to Monday") { isWeek(1) && !sliding() }
        try swipe(-1)
        try await wait("Turn did not start") { sliding() }
        reduced = true
        try await wait("Reducing motion must keep the selected week") { isWeek(2) && !sliding() }
        try swipe(-1)
        guard isWeek(3), !sliding() else { throw Failure(reason: "Reduced motion must skip the transition") }
        guard let menu = NSApp.mainMenu?.items.compactMap(\.submenu).first(where: { $0.title == "Timetable" }) else {
            throw Failure(reason: "Missing timetable menu")
        }
        menu.update()
        let index = menu.indexOfItem(withTitle: "Today")
        guard index >= 0, menu.items[index].isEnabled else { throw Failure(reason: "Missing Today action") }
        menu.performActionForItem(at: index)
        func tile(_ name: String) -> NSButton? {
            root.tree.compactMap { $0 as? NSButton }.first { $0.accessibilityLabel() == name }
        }
        try await wait("Today must restore both events") { isWeek(1) && !sliding() && tile("Exam · Physics") != nil }
        guard let button = tile("Physics"), button.toolTip?.contains("In Class") == true,
              tile("Exam · Physics")?.toolTip?.contains("Exam in Progress") == true,
              button.accessibilityPerformPress() else { throw Failure(reason: "Missing active course action") }
        try await wait("The course button must present the editor") { window.attachedSheet != nil }
        guard case .course(0) = library.sheet, let sheet = window.attachedSheet else {
            throw Failure(reason: "Wrong course editor")
        }
        func findName() -> NSTextField? {
            sheet.contentView?.tree.compactMap { $0 as? NSTextField }.first { $0.stringValue == course.name }
        }
        try await wait("Name field did not load") { findName() != nil }
        guard let name = findName(), sheet.makeFirstResponder(name), let editor = name.currentEditor() as? NSTextView else {
            throw Failure(reason: "Unable to edit the chosen course")
        }
        var edited = course
        edited.name = "Mechanics"
        editor.insertText(edited.name, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
        sheet.makeFirstResponder(nil)
        try await wait("Name edit did not commit") { name.stringValue == edited.name }
        try accept(sheet)
        try await wait("Saving did not refresh the board") { window.attachedSheet == nil && tile(edited.name) != nil }
        let reopened = TimetableLibrary()
        guard reopened.active?.plan.courses.first == edited, reopened.active?.plan.courses.last?.isExam == true,
              try Published.read().timetable.plan.courses.first?.name == edited.name else {
            throw Failure(reason: "Edit did not survive reopening or reach the widget")
        }
        // The ephemeral store has no calendar permission. Losing access must
        // not erase dates previously imported from the selected source.
        reopened.selectHolidayCalendar("test-only-source")
        let days = [date: HolidayDay(name: "Test", kind: .rest)]
        try reopened.saveHolidays(HolidaySettings(enabled: true, automaticUpdates: false, calendarDays: days))
        await reopened.readHolidays()
        guard reopened.calendars.issue != nil, try Published.read().holidaySettings?.calendarDays == days else {
            throw Failure(reason: "Lost cached holidays on calendar read failure")
        }
        reopened.selectHolidayCalendar("")
        guard try Published.read().holidaySettings?.calendarDays == nil else {
            throw Failure(reason: "Choosing None should remove the cached dates")
        }
        print("PASS  Calendar read failure preserves dates, choosing None removes them")
    }

    private var board: WeekTrackpadInput.CaptureView? {
        NSApp.windows.compactMap(\.contentView).flatMap(\.tree).compactMap { $0 as? WeekTrackpadInput.CaptureView }.first
    }
}

private extension NSView {
    var tree: [NSView] { [self] + subviews.flatMap(\.tree) }
}
