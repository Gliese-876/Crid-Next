
import AppKit
import SwiftUI
import WebKit

extension EnvironmentValues {
    @Entry var journeyReduceMotion = false
}

@MainActor @Observable
final class WindowJourney {
    var reduced = false
    private var started = false

    // Use a real local Monday in the future so the window never races a wall-clock deadline.
    static let calendar = ScheduleDate.calendar(in: .current)
    static let monday = calendar.date(byAdding: .day, value: 7,
        to: ScheduleDate.weekStart(containing: .now, calendar: calendar))!
    static var now = calendar.date(bySettingHour: 8, minute: 35, second: 0, of: monday)!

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
        DispatchQueue.global().asyncAfter(deadline: .now() + 40) {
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

    /// Send events to the test window only. The second probe is near the
    /// trailing whitespace, well outside both the label and the chevron.
    private func verifyDisclosure(in window: NSWindow, history: Bool = false) async throws {
        func probe() -> DisclosureHitProbe.Target? {
            window.contentView?.tree.compactMap { $0 as? DisclosureHitProbe.Target }.first { view in
                if history { return view.convert(view.bounds, to: nil).midX > window.frame.width / 3 }
                return view.bounds.width > 90
            }
        }
        try await wait("Visible disclosure row") { probe() != nil }
        try await Task.sleep(for: .milliseconds(300))
        for fraction in [0.40, 0.89] {
            guard let view = probe() else { throw Failure(reason: "Missing disclosure view") }
            let before = view.expanded
            let point = view.convert(NSPoint(x: view.bounds.width * fraction, y: view.bounds.midY), to: nil)
            func click(_ kind: NSEvent.EventType) -> NSEvent? {
                NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1,
                                   pressure: kind == .leftMouseDown ? 1 : 0)
            }
            guard let down = click(.leftMouseDown), let up = click(.leftMouseUp) else { throw Failure(reason: "Missing events") }
            NSApp.postEvent(down, atStart: false)
            NSApp.postEvent(up, atStart: false)
            try await wait("A click at \(fraction) of the disclosure row must change its state") {
                probe()?.expanded == !before
            }
            try await Task.sleep(for: .milliseconds(190))
        }
        let location = history ? "today's history" : window.isSheet ? "editor" : "sidebar"
        print("PASS  Disclosure label and trailing whitespace in \(location)")
    }

    private func checkActionsMenu(in window: NSWindow) async throws {
        try await wait("The toolbar actions menu must remain visible and square") {
            guard let menu = window.toolbar?.visibleItems?.last(where: { $0.label == "Timetable Actions" }),
                  menu.isEnabled, let size = menu.view?.bounds.size else { return false }
            return size.height > 0 && abs(size.width - size.height) * window.backingScaleFactor < 1
        }
    }

    private func verifyInspectorLayout(in window: NSWindow) async throws {
        func rect(_ view: NSView?) -> CGRect? {
            guard let view, let source = view.window else { return nil }
            return window.convertFromScreen(source.convertToScreen(view.convert(view.bounds, to: nil)))
        }
        func control(_ label: String) -> CGRect? {
            rect(window.toolbar?.visibleItems?.first(where: { $0.label == label })?.view)
        }
        try await wait("Each toolbar must end inside its own column") {
            guard let board = rect(self.board), let menu = control("Timetable Actions"),
                  let inspector = control("Close Inspector") else { return false }
            return board.maxX - menu.maxX >= 0 && board.maxX - menu.maxX < 24 &&
                inspector.minX > board.maxX && window.frame.width - inspector.maxX < 24
        }
        let size = window.frame.size
        let compact = NSSize(width: 920, height: 620)
        window.setContentSize(compact)
        try await wait("The inspector and all seven dates fit in a narrow window") {
            guard let board = rect(self.board) else { return false }
            return board.minX >= -1 && board.minX < 10 && board.width >= 500 && board.maxX < compact.width - 245
        }
        try await verifyTimeColumn(in: window)
        window.setFrame(CGRect(origin: window.frame.origin, size: size), display: true)
        try await wait("Restore the sidebar when the three columns fit again") {
            guard let board = rect(self.board), let menu = control("Timetable Actions") else { return false }
            return board.minX >= 180 && menu.maxX <= board.maxX && board.maxX - menu.maxX < 24
        }
        print("PASS  Inspector toolbar placement and narrow-window recovery")
    }

    private func verifyTimeColumn(in window: NSWindow) async throws {
        try await wait("The weekly progress ring must be centered above the hour labels") {
            guard let board, let root = window.contentView else { return false }
            let bounds = board.convert(board.bounds, to: nil)
            let views = root.tree.compactMap { $0 as? TimeColumnProbe.Target }.filter {
                let x = $0.convert($0.bounds, to: nil).midX
                return $0.bounds.width > 0 && x >= bounds.minX && x < bounds.maxX
            }
            let hours = views.filter { !$0.ring }
            guard let ring = views.first(where: \.ring), hours.count >= 2 else { return false }
            let center = ring.convert(ring.bounds, to: nil).midX
            return hours.allSatisfy {
                abs($0.convert($0.bounds, to: nil).midX - center) * window.backingScaleFactor <= 1
            }
        }
        print("PASS  Weekly progress ring and hour labels share a center within one pixel")
    }

    private static var browser: URL?

    static func openBrowser(_ url: URL) -> Bool {
        browser = url
        return true
    }

    // The isolated test build binds these four controls to Command-1 through Command-4.
    private enum CampusAction: UInt16 { case beijing = 18, zhuhai, browser, readExams }

    private func press(_ action: CampusAction, in window: NSWindow) async throws {
        let key = String(action.rawValue - 17)
        try await wait("Missing campus action: \(action)") {
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: action.rawValue)
            else { return false }
            return window.performKeyEquivalent(with: event)
        }
    }

    private func checkCampus(_ library: TimetableLibrary, in window: NSWindow, exam: String) async throws {
        library.sheet = .campus(exams: false)
        try await wait("Campus chooser") { window.attachedSheet?.isVisible == true }
        guard let sheet = window.attachedSheet else { throw Failure(reason: "Missing campus sheet") }
        func portal() -> CampusPortal? {
            window.attachedSheet?.contentView?.tree.compactMap { ($0 as? WKWebView)?.navigationDelegate as? CampusPortal }.first
        }
        try await press(.beijing, in: sheet)
        try await wait("Beijing sign-in must stay in the app") { portal()?.loading == false }
        guard Self.browser == nil, portal()?.entry.host == "cas.bnu.edu.cn" else { throw Failure(reason: "Unexpected browser launch") }
        try await press(.browser, in: sheet)
        try await wait("Browser fallback") { Self.browser?.host == "cas.bnu.edu.cn" && portal() == nil }
        Self.browser = nil
        try await press(.zhuhai, in: sheet)
        try await wait("Zhuhai sign-in must stay in the app") { portal()?.loading == false }
        guard let campus = portal(), Self.browser == nil, campus.entry.host == "jwxt.bnuzh.edu.cn",
              !campus.view.configuration.websiteDataStore.isPersistent else { throw Failure(reason: "Unexpected campus or shared session") }
        try await campus.view.evaluateJavaScript("""
            const file = new Blob(["<table><tr><th>课程名称</th><th>上课时间地点</th></tr><tr><td>物理</td><td>1周 一[1-2] A</td></tr></table>"],
                                  {type: "application/vnd.ms-excel"});
            const link = document.createElement("a");
            link.href = URL.createObjectURL(file);
            link.download = "sample.xls";
            document.body.appendChild(link);
            link.click();
            """)
        try await wait("A WebKit download should produce a preview") { library.sheet?.id != "campus" || campus.issue != nil }
        guard case .setup(let preview, _, true, _, _) = library.sheet,
              preview.plan.courses.first?.name == "物理", library.active == nil, Self.browser == nil else {
            throw Failure(reason: campus.issue ?? "A campus download must not silently save or open a browser")
        }
        library.sheet = nil
        try await wait("Cancel campus preview") { window.attachedSheet == nil }
        print("PASS  Campus chooser, browser fallback and WebKit download preview")

        library.sheet = .campus(exams: true)
        try await wait("Exam chooser") { window.attachedSheet?.isVisible == true }
        guard let exams = window.attachedSheet else { throw Failure(reason: "Missing exam sheet") }
        try await press(.zhuhai, in: exams)
        try await wait("Exam sign-in") { portal()?.loading == false }
        guard let page = portal() else { throw Failure(reason: "Missing exam portal") }
        try await press(.readExams, in: exams)
        try await wait("An empty page must not open a preview") { page.issue != nil }
        _ = try await page.view.callAsyncJavaScript("document.body.innerHTML = table",
            arguments: ["table": exam], in: nil, contentWorld: .page)
        page.issue = nil
        try await press(.readExams, in: exams)
        try await wait("Exam preview") { library.sheet?.id == "exams" || page.issue != nil }
        guard case .exams(let draft, _, _) = library.sheet, let course = draft.plan.courses.first, course.isExam,
              let sitting = course.lessons.first, sitting.startTime == "08:30", sitting.endTime == "09:30",
              sitting.location == "Room B", sitting.note.contains("007"),
              library.active == nil, Self.browser == nil else { throw Failure(reason: page.issue ?? "Missing exam or seat") }
        library.sheet = nil
        try await wait("Cancel exam preview") { window.attachedSheet == nil }
        print("PASS  Exam page, missing table, seat and cancellation")
    }

    /// Read the same grayscale stencil as the live grid. Measure only the first
    /// line of text, without consulting the alignment helper under test.
    private func verifyExamInk() throws {
        for scale: CGFloat in [1, 2] {
            for (name, width, height) in [("代数学基础 III", 196, 96), ("马克思主义基本原理", 95, 96),
                                          ("Python 程序设计", 95, 96), ("Physics", 156, 96),
                                          ("大学物理实验", 61, 96), ("代数学基础 III", 140, 29)] {
                let rect = CGRect(x: 0, y: 0, width: width, height: height)
                let lesson = ScheduledLesson(courseName: name, courseIndex: 0, lessonIndex: 0, color: 0,
                    lesson: Lesson(), date: Self.monday, start: Self.now, end: Self.now.addingTimeInterval(6000),
                    startMinute: 480, endMinute: 580, isExam: true)
                let tile = BoardTile(lesson: lesson, frame: rect, isInClass: false, highContrast: false,
                                     progress: 0, choices: [], summary: nil)
                guard let buffer = CGContext(data: nil, width: width * Int(scale), height: height * Int(scale),
                    bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue) else { throw Failure(reason: "Missing stencil") }
                buffer.setFillColor(gray: 1, alpha: 1)
                buffer.fill(CGRect(x: 0, y: 0, width: buffer.width, height: buffer.height))
                buffer.translateBy(x: 0, y: CGFloat(buffer.height))
                buffer.scaleBy(x: scale, y: -scale)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: buffer, flipped: true)
                CourseTileInk.draw(tile, in: rect)
                NSGraphicsContext.restoreGraphicsState()
                let inset = width < 82 ? 5 : 8
                let top = height < 34 ? 3 : 6
                let lineHeight = width < 82 || height < 32 ? 13 : 16
                func middle(_ x: Range<Int>) throws -> CGFloat {
                    guard let bytes = buffer.data?.assumingMemoryBound(to: UInt8.self) else {
                        throw Failure(reason: "Missing stencil data")
                    }
                    let rows = (top * Int(scale)..<(top + lineHeight) * Int(scale)).filter { y in
                        x.contains { bytes[y * buffer.bytesPerRow + $0] < 200 }
                    }
                    guard let first = rows.first, let last = rows.last else {
                        throw Failure(reason: "Missing exam symbol or title for \(name)")
                    }
                    return CGFloat(first + last + 1) / 2
                }
                let split = (inset + 16) * Int(scale)
                let error = try middle(0..<split) - middle(split..<buffer.width)
                guard abs(error) <= 1 else { throw Failure(reason: "First-line drift \(error) px for \(name) at \(scale)x") }
            }
        }
        print("PASS  First-line exam symbols at both display scales")
    }

    private func exercise(_ library: TimetableLibrary) async throws {
        try verifyExamInk()
        let date = ScheduleDate.format(Self.monday, calendar: Self.calendar)
        let course = Course(name: "Physics", lessons: [Lesson(weekday: 1, startPeriod: 1, endPeriod: 2,
                                                            date: date, location: "Room A", teacher: "Private teacher")])
        let longTitle = String(repeating: "Autumn semester timetable ", count: 6)
        let data = try PlanCodec.encode(PlanPackage(name: longTitle, courses: [course]))
        let html = """
        <table id="keywords"><tr><th>考试科目</th><th>考试日期</th><th>考试时段</th><th>考试地点</th><th>座位号</th></tr>
        <tr><td>Physics</td><td>\(date)</td><td>08:30-09:30</td><td>Room B</td><td>007</td></tr></table>
        """
        try await wait("Window did not open") { NSApp.windows.contains { $0.isVisible && $0.contentView != nil } }
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }),
              let root = window.contentView else { throw Failure(reason: "Missing timetable window") }
        let previous = NSWorkspace.shared.frontmostApplication
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        defer {
            if NSApp.isActive, previous?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                previous?.activate()
            }
        }
        try await checkActionsMenu(in: window)
        try await checkCampus(library, in: window, exam: html)
        let exam = Data(html.utf8)
        for (name, input) in [("A.json", data), ("exams.html", exam), ("exams.html", exam)] {
            let url = Self.directory.appending(path: name)
            try input.write(to: url)
            library.importTimetable(from: url, examsOnly: name.hasSuffix("html"))
            try await wait("Preview \(name)") { window.attachedSheet?.isVisible == true }
            guard let sheet = window.attachedSheet else { throw Failure(reason: "Missing import preview") }
            try await wait("Import preview ready for \(name)") { (try? self.accept(sheet)) != nil }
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
        try await verifyTimeColumn(in: window)
        try await checkActionsMenu(in: window)
        try await verifyDisclosure(in: window)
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
        guard let ordinary = tile("Physics"), let examTile = tile("Exam · Physics"),
              abs(examTile.frame.minX - ordinary.frame.maxX - 5) <= 0.5 else {
            throw Failure(reason: "The two lesson lanes must leave five points between adjacent cards")
        }
        guard let button = tile("Physics"), button.toolTip?.contains("In Class") == true,
              tile("Exam · Physics")?.toolTip?.contains("Exam in Progress") == true,
              button.accessibilityPerformPress() else { throw Failure(reason: "Missing active course action") }
        try await wait("The course button must select the correct meeting") {
            library.inspected == 0 && library.selectedMeeting?.courseName == course.name
        }
        try await verifyInspectorLayout(in: window)
        func editCommand() -> (NSMenu, Int)? {
            guard let command = NSApp.mainMenu?.items.compactMap(\.submenu)
                .first(where: { $0.title == "File" }) else { return nil }
            command.delegate?.menuNeedsUpdate?(command)
            command.update()
            guard let index = command.items.firstIndex(where: { $0.title.hasPrefix("Edit Course") && $0.isEnabled }) else { return nil }
            return (command, index)
        }
        try await wait("The selected course has an edit command") { editCommand() != nil }
        guard let (command, edit) = editCommand() else { throw Failure(reason: "Edit command disappeared") }
        command.performActionForItem(at: edit)
        try await wait("The edit command must present the editor") { window.attachedSheet != nil }
        guard case .course(0) = library.sheet, let sheet = window.attachedSheet else {
            throw Failure(reason: "Wrong course editor")
        }
        func findName() -> NSTextField? {
            sheet.contentView?.tree.compactMap { $0 as? NSTextField }.first { $0.stringValue == course.name }
        }
        try await wait("Name field did not load") { findName() != nil }
        try await verifyDisclosure(in: sheet)
        guard let name = findName(), sheet.makeFirstResponder(name), let editor = name.currentEditor() as? NSTextView else {
            throw Failure(reason: "Unable to edit the chosen course")
        }
        var edited = course
        edited.name = "Mechanics"
        editor.insertText(edited.name, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
        sheet.makeFirstResponder(nil)
        try await wait("Name edit did not commit") { name.stringValue == edited.name }
        try accept(sheet)
        try await wait("Saving did not finish the edit") {
            window.attachedSheet == nil && library.active?.plan.courses.first?.name == edited.name
        }
        // With the inspector open the two simultaneous records can share a button.
        // Check its actual accessible content, then widen the board and check each tile.
        func grouped() -> Bool {
            root.tree.compactMap { $0 as? CourseHitButton }.contains { button in
                guard let choices = button.tile?.choices, choices.count == 2 else { return false }
                return choices.contains { $0.courseName == edited.name } && choices.contains { $0.isExam }
                    && button.toolTip?.contains(edited.name) == true
            }
        }
        try await wait("The current column must expose the new course name") { tile(edited.name) != nil || grouped() }
        if grouped() { print("PASS  The narrowed column exposes both edited meeting and exam") }
        library.inspected = nil
        try await wait("The expanded week did not refresh both course buttons") {
            tile(edited.name) != nil && tile("Exam · Physics") != nil && tile("Physics") == nil
        }
        let reopened = TimetableLibrary()
        guard reopened.active?.plan.courses.first == edited, reopened.active?.plan.courses.last?.isExam == true,
              try Published.read().timetable.plan.courses.first?.name == edited.name else {
            throw Failure(reason: "Edit did not survive reopening or reach the widget")
        }

        // The exam ends before the lecture. History appears only at the last end time.
        library.openToday()
        try await wait("The daily agenda must replace the week board") { board == nil }
        guard let lastEnd = library.activity.current.map(\.end).max() else {
            throw Failure(reason: "Missing final session")
        }
        Self.now = lastEnd
        library.refreshDay(checkNotices: false)
        try await verifyDisclosure(in: window, history: true)
        Self.now = Self.calendar.date(byAdding: .day, value: 1, to: Self.monday)!
        library.refreshDay(checkNotices: false)
        try await wait("An empty tomorrow must not display yesterday's history") {
            !root.tree.compactMap { $0 as? DisclosureHitProbe.Target }
                .contains { $0.convert($0.bounds, to: nil).midX > window.frame.width / 3 }
        }
    }

    private var board: WeekTrackpadInput.CaptureView? {
        NSApp.windows.compactMap(\.contentView).flatMap(\.tree).compactMap { $0 as? WeekTrackpadInput.CaptureView }.first
    }
}

private extension NSView {
    var tree: [NSView] { [self] + subviews.flatMap(\.tree) }
}

struct DisclosureHitProbe: NSViewRepresentable {
    final class Target: NSView {
        var expanded = false
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    let expanded: Bool
    func makeNSView(context: Context) -> Target { Target() }
    func updateNSView(_ view: Target, context: Context) { view.expanded = expanded }
}

struct TimeColumnProbe: NSViewRepresentable {
    final class Target: NSView {
        var ring = false
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    let ring: Bool
    func makeNSView(context: Context) -> Target { Target() }
    func updateNSView(_ view: Target, context: Context) { view.ring = ring }
}
