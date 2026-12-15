import Foundation
import Observation
import WidgetKit

enum LibraryPage: String, Hashable, CaseIterable {
    case agenda, week, courses, pending

    var symbol: String {
        switch self {
        case .agenda: "sun.max"
        case .week: "calendar"
        case .courses: "books.vertical"
        case .pending: "clock.badge.questionmark"
        }
    }
}

struct WeekNavigationRequest: Equatable {
    let date: Date
    let sequence: UInt
}

@MainActor
@Observable
final class TimetableLibrary {
    private(set) var index = TimetableIndex()
    private(set) var active: SavedTimetable?
    private(set) var engine: ScheduleEngine?
    private(set) var storageIssue: String?
    private(set) var activity = ScheduleActivity(instant: .now)
    var today: Date { activity.instant }
    private(set) var weekNavigationRequest: WeekNavigationRequest?
    private(set) var viewingDate = Date()
    var sheet: EditorSheet?
    var error: String?
    var showingImporter = false
    var readingImport = false
    var page: LibraryPage = .week {
        didSet { if page != oldValue { inspected = nil } }
    }
    var inspected: Int?
    var selectedMeeting: ScheduledLesson?
    var agendaDate: Date?
    var search = ""
    let reminders = CourseReminders()

    var canChange: Bool { storageIssue == nil && !readingImport && sheet == nil && !showingImporter }
    var canExport: Bool { canChange && active?.plan.courses.isEmpty == false }

    var pendingCount: Int {
        active?.plan.courses.reduce(0) { $0 + $1.lessons.filter(\.unscheduled).count } ?? 0
    }

    func inspect(_ index: Int, meeting: ScheduledLesson? = nil) {
        guard active?.plan.courses.indices.contains(index) == true else { return }
        selectedMeeting = meeting
        inspected = index
    }

    func go(to date: Date) {
        inspected = nil
        if page == .agenda { agendaDate = date }
        else { page = .week; navigate(to: date) }
    }

    func openToday() {
        page = .agenda
        agendaDate = nil
        inspected = nil
    }

    func openReminder(date: String, plan: String) {
        guard let id = UUID(uuidString: plan), index.timetables.contains(where: { $0.id == id }) else { return }
        if index.activeID != id { select(id) }
        guard active?.id == id, let engine, let day = ScheduleDate.parse(date, calendar: engine.calendar) else { return }
        page = .agenda
        inspected = nil
        agendaDate = engine.calendar.isDate(day, inSameDayAs: today) ? nil : day
    }
    private var storage: TimetableStorage?
    @ObservationIgnored private var holidayTask: Task<Void, Never>?
    private(set) var holidayReport = HolidayUpdate.Report.previous
    private(set) var checkingHolidays = false
    private(set) var holidayUpdateFailed = false

    init() { load() }

    func load() {
        do {
            let storage = try TimetableStorage.forApp()
            let selection = try storage.loadSelection()
            self.storage = storage
            apply(selection)
            storageIssue = nil
            updateWidgets(using: storage, forceReload: false)
        } catch {
            storageIssue = error.localizedDescription
        }
    }

    func waitForScheduleChange() async {
        guard var deadline = activity.nextChange else { return }
        #if !WINDOW_JOURNEY
        if !activity.current.isEmpty {
            let nextMinute = Date(timeIntervalSince1970: (floor(today.timeIntervalSince1970 / 60) + 1) * 60)
            deadline = min(deadline, nextMinute)
        }
        #endif
        do {
            while deadline > Date.now {
                try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow)))
            }
            try Task.checkCancellation()
            refreshDay(checkNotices: false)
        } catch {
            // A new clock reading or a timetable change replaced this deadline.
            return
        }
    }

    private func refreshActivity(at instant: Date = .now) {
        activity = engine?.activity(at: instant) ?? ScheduleActivity(instant: instant)
    }

    func refreshDay(checkNotices: Bool = true) {
        let now = Date()
        let calendar = engine?.calendar ?? Calendar(identifier: .gregorian)
        let wasViewingToday = ScheduleDate.weekStart(containing: viewingDate, calendar: calendar)
            == ScheduleDate.weekStart(containing: today, calendar: calendar)
        let timeZoneChanged = calendar.timeZone != TimeZone.current
        if timeZoneChanged, let active {
            engine = ScheduleEngine(timetable: active, holidays: index.holidays)
            WidgetCenter.shared.reloadAllTimelines()
        }
        let dayChanged = timeZoneChanged || !calendar.isDate(today, inSameDayAs: now)
        refreshActivity(at: now)
        if checkNotices || dayChanged {
            checkHolidays()
            reminders.update(engine: engine, id: active?.id)
        } else if reminders.enabled, let next = reminders.nextDelivery, next <= now { reminders.refresh() }
        if dayChanged && wasViewingToday { navigate(to: now) }
    }

    func showToday() {
        page = .week
        inspected = nil
        refreshActivity()
        navigate(to: today)
    }

    func moveWeek(by amount: Int) {
        page = .week
        inspected = nil
        guard amount != 0, let engine,
              let next = engine.calendar.date(byAdding: .day, value: amount * 7, to: viewingDate) else { return }
        navigate(to: next)
    }

    func viewScrolledWeek(_ week: Date) {
        guard let engine, engine.weekStart(containing: viewingDate) != week else { return }
        viewingDate = week
    }

    private func navigate(to date: Date) {
        viewingDate = date
        weekNavigationRequest = WeekNavigationRequest(date: date, sequence: (weekNavigationRequest?.sequence ?? 0) &+ 1)
    }

    func createTimetable() {
        if let semester = index.selectedTerm { sheet = .plan(semester, nil) }
        else { sheet = .setup(SavedTimetable(plan: PlanPackage(name: "", courses: []), term: suggestedTerm()),
                              isNew: true, fromImport: false) }
    }

    func createPlanWithTerm(name: String, term: AcademicTerm) throws {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw EditorError.missingName }
        try term.schedule.validate()
        let plan = SavedTimetable(plan: PlanPackage(name: title, courses: []), term: term.schedule)
        let storage = try openStorage()
        apply(try storage.save(plan, replacing: nil, newSemesterName: term.name))
        page = .week
        updateWidgets(using: storage)
    }

    func createSemester() {
        let term = suggestedTerm()
        sheet = .semester(AcademicTerm(name: AcademicTerm.suggestedName(for: term), schedule: term), true)
    }

    func selectSemester(_ id: UUID) {
        guard index.selectedSemesterID != id else { return }
        perform {
            let storage = try openStorage()
            apply(try storage.selectSemester(id))
            updateWidgets(using: storage)
        }
    }

    func saveSemester(_ semester: AcademicTerm, replacing expected: AcademicTerm?) async throws {
        let storage = try openStorage()
        let updated = try await Task.detached(priority: .userInitiated) {
            try storage.saveSemester(semester, replacing: expected)
        }.value
        apply(updated)
        updateWidgets(using: storage)
    }

    func savePlan(name: String, in term: AcademicTerm, replacing target: TimetableReference?) async throws {
        let storage = try openStorage()
        let updated = try await Task.detached(priority: .userInitiated) {
            let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { throw EditorError.missingName }
            var plan = try target.map(storage.load) ?? SavedTimetable(plan: PlanPackage(name: title, courses: []), term: term.schedule)
            plan.plan.name = title
            return try storage.save(plan, replacing: target, semester: term)
        }.value
        apply(updated)
        if target == nil { page = .week }
        updateWidgets(using: storage)
    }

    func remove(_ removal: LibraryRemoval) {
        perform {
            let storage = try openStorage()
            switch removal {
            case .semester(let term, let plans):
                apply(try storage.deleteSemester(term, plans: plans))
            case .plan(let reference):
                apply(try storage.delete(reference))
            }
            updateWidgets(using: storage)
        }
    }

    func commitImport(_ result: SavedTimetable, replacing target: TimetableReference?,
                      in term: AcademicTerm?, newSemesterName: String?, source: PlanPackage) async throws {
        let storage = try openStorage()
        let updated = try await Task.detached(priority: .userInitiated) {
            try PlanCodec.validate(result.plan, term: result.term)
            return try storage.save(result, replacing: target, semester: term, newSemesterName: newSemesterName)
        }.value
        apply(updated)
        page = .week
        inspected = nil
        if source.courses.allSatisfy(\.isExam) { showNextExam(in: source) }
        updateWidgets(using: storage)
    }

    func importTimetable(from url: URL, examsOnly: Bool = false) {
        guard !readingImport else { return }
        sheet = nil
        readingImport = true
        Task {
            defer { readingImport = false }
            do {
                try await readImport(from: url, examsOnly: examsOnly)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    func readImport(from url: URL, examsOnly: Bool, campusFilename: String? = nil) async throws {
        let imported = try await Task.detached(priority: .userInitiated) {
            try TimetableFile.read(from: url, campusFilename: campusFilename)
        }.value
        try Task.checkCancellation()
        if campusFilename != nil {
            guard case .campus = sheet else { return }
        }
        switch imported {
        case .timetable(let plan, let term, let warnings, let origin):
            try presentImported(plan, term: term, warnings: warnings, origin: origin, examsOnly: examsOnly)
        case .worksheets(let data, let filename, let names):
            sheet = .worksheets(data, filename: filename, names: names, examsOnly: examsOnly)
        }
    }

    func importWorksheet(_ name: String, from data: Data, filename: String, examsOnly: Bool) async throws {
        let imported = try await Task.detached(priority: .userInitiated) {
            try CampusTimetableParser.parse(data, filename: filename, worksheet: name)
        }.value
        try Task.checkCancellation()
        try presentImported(imported.plan, term: imported.suggestedTerm, warnings: imported.warnings,
                            origin: imported.sourceTerm, examsOnly: examsOnly)
    }

    func importExamTable(_ text: String) async throws {
        let imported = try await Task.detached(priority: .userInitiated) {
            try CampusTimetableParser.parsePastedExams(text)
        }.value
        try Task.checkCancellation()
        guard case .campus = sheet else { return }
        try presentImported(imported.plan, term: imported.suggestedTerm, warnings: imported.warnings,
                            origin: imported.sourceTerm, examsOnly: true)
    }

    private func presentImported(_ plan: PlanPackage, term: ScheduleTerm?, warnings: [String],
                                 origin: CampusTerm?, examsOnly: Bool) throws {
        let exams = plan.courses.allSatisfy(\.isExam)
        if examsOnly, !exams { throw EditorError.missingExams }
        let preferred = exams ? term?.ifCompatible(with: plan) : term
        let new = SavedTimetable(plan: plan, term: preferred ?? index.selectedTerm?.schedule.ifCompatible(with: plan) ?? suggestedTerm(for: plan))
        if exams {
            sheet = .exams(new, warnings, origin: origin)
        } else {
            sheet = .setup(new, isNew: true, fromImport: true, warnings: warnings, origin: origin)
        }
    }

    private func showNextExam(in plan: PlanPackage) {
        if let engine {
            let dates = plan.courses.lazy.flatMap(\.lessons).compactMap { lesson in
                lesson.date.flatMap { ScheduleDate.parse($0, calendar: engine.calendar) }
            }
            let today = engine.calendar.startOfDay(for: Date())
            if let target = dates.filter({ $0 >= today }).min() ?? dates.min() { navigate(to: target) }
        }
    }

    func exportTimetable() {
        if active != nil { sheet = .export }
    }

    func select(_ id: UUID) {
        if id == index.activeID {
            showToday()
            return
        }
        perform {
            let storage = try openStorage()
            apply(try storage.select(id))
            updateWidgets(using: storage)
        }
    }

    func save(_ timetable: SavedTimetable, isNew: Bool) throws {
        guard isNew || index.activeID == timetable.id else { throw StorageError.changed }
        guard !timetable.plan.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw EditorError.missingName
        }
        try timetable.term.validate()
        if !timetable.plan.courses.isEmpty { try PlanCodec.validate(timetable.plan) }
        let storage = try openStorage()
        let updated = try storage.save(timetable, replacing: isNew ? nil : index.active)
        apply(updated)
        if isNew, !timetable.plan.courses.isEmpty, timetable.plan.courses.allSatisfy(\.isExam) {
            showNextExam(in: timetable.plan)
        }
        updateWidgets(using: storage)
    }

    func saveCourse(_ course: Course, at position: Int?) throws {
        guard var timetable = active else { throw StorageError.changed }
        let key = CampusCourseIdentity.key(course.name)
        if timetable.plan.courses.enumerated().contains(where: { index, existing in
            index != position && existing.isExam == course.isExam && CampusCourseIdentity.key(existing.name) == key
        }) {
            throw EditorError.duplicateName
        }
        try timetable.setCourse(course, at: position)
        try save(timetable, isNew: false)
        selectedMeeting = nil
    }

    func removeCourse(at position: Int) throws {
        guard var timetable = active, timetable.plan.courses.indices.contains(position) else { throw StorageError.changed }
        timetable.plan.courses.remove(at: position)
        try save(timetable, isNew: false)
        inspected = nil
        selectedMeeting = nil
    }

    func removeMeeting(course position: Int, lesson index: Int) throws {
        guard let active, active.plan.courses.indices.contains(position),
              active.plan.courses[position].lessons.indices.contains(index) else {
            throw StorageError.changed
        }
        var course = active.plan.courses[position]
        if course.lessons.count == 1 { try removeCourse(at: position); return }
        course.lessons.remove(at: index)
        try saveCourse(course, at: position)
        selectedMeeting = nil
    }

    func updateInterface(_ value: WidgetInterface) {
        guard (index.widgetInterface ?? WidgetInterface()) != value, let storage else { return }
        perform {
            let updated = try storage.saveInterface(value)
            if updated.active != index.active { apply(try storage.loadSelection()) }
            else { index = updated }
            updateWidgets(using: storage)
            reminders.refresh()
        }
    }

    func saveHolidays(_ settings: HolidaySettings) throws {
        let previous = index.holidays
        var updated = settings
        // A settings window can stay open during a refresh. A newer downloaded year must survive the edit.
        updated.archive = previous.archive
        if !updated.useCalendar { updated.archive?.inferred = [] }
        try storeHolidays(updated)
        if previous.enabled != updated.enabled || previous.automatic != updated.automatic || previous.useCalendar != updated.useCalendar {
            holidayTask?.cancel()
            holidayTask = nil
            checkingHolidays = false
            checkHolidays(ignoreAge: updated.useCalendar && !previous.useCalendar)
        }
    }

    private func storeHolidays(_ settings: HolidaySettings) throws {
        let storage = try openStorage()
        apply(try storage.saveHolidays(settings))
        updateWidgets(using: storage)
    }

    func checkHolidays(manual: Bool = false, ignoreAge: Bool = false) {
        guard storageIssue == nil, storage != nil else { return }
        var settings = index.holidays
        let allowed = settings.useCalendar && HolidayUpdate.authorized
        if !allowed, settings.archive?.inferred.isEmpty == false {
            settings.archive?.inferred = []
            do { try storeHolidays(settings) }
            catch { holidayUpdateFailed = true; return }
        }
        let now = Date()
        let years = HolidayUpdate.targetYears(at: now)
        guard settings.enabled, !checkingHolidays,
              manual || (settings.automatic && (ignoreAge || holidayReport?.isFresh(for: years, at: now) != true)) else { return }
        checkingHolidays = true
        holidayUpdateFailed = false
        let archive = settings.archive ?? HolidayArchive()
        holidayTask = Task { [weak self] in
            do {
                var (updated, report) = try await HolidayUpdate.refresh(archive, years: years, useCalendar: allowed)
                try Task.checkCancellation()
                guard let self else { return }
                var current = self.index.holidays
                if !current.useCalendar || !HolidayUpdate.authorized { updated.inferred.removeAll() }
                if updated != (current.archive ?? HolidayArchive()) {
                    current.archive = updated
                    try self.storeHolidays(current)
                }
                self.holidayReport = report
                report.save()
            } catch {
                guard !Task.isCancelled else { return }
                self?.holidayUpdateFailed = true
            }
            self?.checkingHolidays = false
            self?.holidayTask = nil
        }
    }

    private func apply(_ selection: TimetableSelection) {
        let switched = active?.id != selection.timetable?.id
        index = selection.index
        active = selection.timetable
        engine = active.map { ScheduleEngine(timetable: $0, holidays: selection.index.holidays) }
        refreshActivity()
        reminders.update(engine: engine, id: active?.id)
        if switched {
            inspected = nil
            selectedMeeting = nil
            agendaDate = nil
            search = ""
            navigate(to: today)
            if let engine, engine.weekNumber(on: today) == nil, let active,
               let start = ScheduleDate.parse(active.term.startDate, calendar: engine.calendar) {
                navigate(to: start)
            }
        }
    }

    func openStorage() throws -> TimetableStorage {
        guard let storage else { throw StorageError.appGroupUnavailable }
        return storage
    }

    private func perform(_ action: () throws -> Void) {
        do { try action() }
        catch { self.error = error.localizedDescription }
    }

    private func updateWidgets(using storage: TimetableStorage, forceReload: Bool = true) {
        do {
            let published = try storage.publishLocalWidgetSnapshot(
                current: TimetableSelection(index: index, timetable: active))
            let defaults = UserDefaults.standard
            let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
            let buildChanged = build != defaults.string(forKey: "lastWidgetReloadBuild")
            if forceReload || published || buildChanged { WidgetCenter.shared.reloadAllTimelines() }
            if buildChanged { defaults.set(build, forKey: "lastWidgetReloadBuild") }
        } catch {
            self.error = String(crid: "Unable to update desktop widgets. Reopen Crid Next to try again.")
        }
    }

    private func suggestedTerm(for plan: PlanPackage? = nil) -> ScheduleTerm {
        let calendar = Calendar(identifier: .gregorian)
        let now = calendar.startOfDay(for: Date())
        let lessons = plan?.courses.flatMap(\.lessons) ?? []
        let dates = lessons.compactMap { $0.date.flatMap { ScheduleDate.parse($0, calendar: calendar) } }
        let firstDatedLesson = dates.min()
        let firstDay = lessons.contains { $0.date == nil } ? min(now, firstDatedLesson ?? now) : firstDatedLesson ?? now
        let weekday = calendar.component(.weekday, from: firstDay)
        let start = calendar.date(byAdding: .day, value: -((weekday + 5) % 7), to: firstDay) ?? firstDay
        let longestRecurrence = lessons.lazy.flatMap(\.weeks).max() ?? 0
        let weeks = max(16, min(366, longestRecurrence))
        let defaultEnd = calendar.date(byAdding: .day, value: weeks * 7 - 1, to: start) ?? start
        let end = max(defaultEnd, dates.max() ?? start)
        return ScheduleTerm(startDate: ScheduleDate.format(start, calendar: calendar),
                            endDate: ScheduleDate.format(end, calendar: calendar),
                            periods: ScheduleTerm.defaultPeriods)
    }
}

enum LibraryRemoval {
    case semester(AcademicTerm, [TimetableReference])
    case plan(TimetableReference)
}

enum EditorSheet: Identifiable {
    case semester(AcademicTerm, Bool)
    case plan(AcademicTerm, TimetableReference?)
    case meeting(Int, Int?)
    case export
    case setup(SavedTimetable, isNew: Bool, fromImport: Bool, warnings: [String] = [], origin: CampusTerm? = nil)
    case campus(exams: Bool)
    case exams(SavedTimetable, [String], origin: CampusTerm? = nil)
    case worksheets(Data, filename: String, names: [String], examsOnly: Bool)
    case course(Int?)

    var id: String {
        switch self {
        case .semester: "semester"
        case .plan: "plan"
        case .meeting: "meeting"
        case .export: "export"
        case .setup: "term"
        case .campus: "campus"
        case .exams: "exams"
        case .worksheets: "worksheets"
        case .course(let position): "course-\(position ?? -1)"
        }
    }
}

enum EditorError: LocalizedError {
    case duplicateName, missingName, missingWeekday, invalidWeeks, invalidTime, invalidPeriods, oversizedFile, missingExams

    var errorDescription: String? {
        switch self {
        case .duplicateName: String(crid: "A course with this name already exists. Edit it or choose a different name.")
        case .missingName: String(crid: "Enter a timetable name.")
        case .missingWeekday: String(crid: "Choose a day for this meeting.")
        case .invalidWeeks: String(crid: "Enter teaching weeks such as 1–4, 7, 9.")
        case .invalidTime: String(crid: "Enter a valid time range in 24-hour format, such as 08:00–09:40.")
        case .invalidPeriods: String(crid: "The last period must be the same as or later than the first period.")
        case .oversizedFile: String(crid: "The timetable file is too large.")
        case .missingExams: String(crid: "Choose an exam schedule with course names, dates and times.")
        }
    }
}

private extension ScheduleTerm {
    func ifCompatible(with plan: PlanPackage) -> ScheduleTerm? {
        do {
            try PlanCodec.validate(plan, term: self)
            return self
        } catch {
            return nil
        }
    }
}
