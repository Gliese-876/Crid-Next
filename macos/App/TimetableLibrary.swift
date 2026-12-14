import Foundation
import Observation
import WidgetKit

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
    var showingExporter = false
    var exportDocument: TimetableFile?
    var readingImport = false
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
        guard let deadline = activity.nextChange else { return }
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
        if checkNotices || dayChanged { checkHolidays() }
        if dayChanged && wasViewingToday { navigate(to: now) }
    }

    func showToday() {
        refreshActivity()
        navigate(to: today)
    }

    func moveWeek(by amount: Int) {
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
        sheet = .setup(SavedTimetable(plan: PlanPackage(name: "", courses: []), term: suggestedTerm()),
                       isNew: true, fromImport: false)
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
        case .timetable(let plan, let term, let warnings):
            try presentImported(plan, term: term, warnings: warnings, examsOnly: examsOnly)
        case .worksheets(let data, let filename, let names):
            sheet = .worksheets(data, filename: filename, names: names, examsOnly: examsOnly)
        }
    }

    func importWorksheet(_ name: String, from data: Data, filename: String, examsOnly: Bool) async throws {
        let imported = try await Task.detached(priority: .userInitiated) {
            try CampusTimetableParser.parse(data, filename: filename, worksheet: name)
        }.value
        try Task.checkCancellation()
        try presentImported(imported.plan, term: imported.suggestedTerm, warnings: imported.warnings, examsOnly: examsOnly)
    }

    func importExamTable(_ text: String) async throws {
        let imported = try await Task.detached(priority: .userInitiated) {
            try CampusTimetableParser.parsePastedExams(text)
        }.value
        try Task.checkCancellation()
        guard case .campus = sheet else { return }
        try presentImported(imported.plan, term: imported.suggestedTerm, warnings: imported.warnings, examsOnly: true)
    }

    private func presentImported(_ plan: PlanPackage, term: ScheduleTerm?, warnings: [String], examsOnly: Bool) throws {
        let exams = plan.courses.allSatisfy(\.isExam)
        if examsOnly, !exams { throw EditorError.missingExams }
        let preferred = exams ? term?.ifCompatible(with: plan) : term
        let new = SavedTimetable(plan: plan, term: preferred ?? active?.term.ifCompatible(with: plan) ?? suggestedTerm(for: plan))
        if exams {
            let addition = active.map { current in Result { try ExamImport(plan, addingTo: current) } }
            sheet = .exams(new, addition, warnings)
        } else {
            sheet = .setup(new, isNew: true, fromImport: true, warnings: warnings)
        }
    }

    func saveExams(_ addition: ExamImport, from plan: PlanPackage) throws {
        if addition.additions > 0 { try save(addition.timetable, isNew: false) }
        showNextExam(in: plan)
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
        guard let active else { return }
        perform {
            exportDocument = TimetableFile(data: try PlanCodec.encode(active.plan))
            showingExporter = true
        }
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

    func deleteActive() {
        guard let reference = index.active else { return }
        perform {
            let storage = try openStorage()
            apply(try storage.delete(reference))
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
        try timetable.setCourse(course, at: position)
        try save(timetable, isNew: false)
    }

    func removeCourse(at position: Int) throws {
        guard var timetable = active, timetable.plan.courses.indices.contains(position) else { throw StorageError.changed }
        timetable.plan.courses.remove(at: position)
        try save(timetable, isNew: false)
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
        if switched {
            navigate(to: today)
            if let engine, engine.weekNumber(on: today) == nil, let active,
               let start = ScheduleDate.parse(active.term.startDate, calendar: engine.calendar) {
                navigate(to: start)
            }
        }
    }

    private func openStorage() throws -> TimetableStorage {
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
            self.error = String(localized: "Unable to update desktop widgets. Reopen Crid Next to try again.")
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

enum EditorSheet: Identifiable {
    case setup(SavedTimetable, isNew: Bool, fromImport: Bool, warnings: [String] = [])
    case campus(exams: Bool)
    case exams(SavedTimetable, Result<ExamImport, Error>?, [String])
    case worksheets(Data, filename: String, names: [String], examsOnly: Bool)
    case course(Int?)
    case allCourses

    var id: String {
        switch self {
        case .setup: "term"
        case .campus: "campus"
        case .exams: "exams"
        case .worksheets: "worksheets"
        case .course(let position): "course-\(position ?? -1)"
        case .allCourses: "courses"
        }
    }
}

enum EditorError: LocalizedError {
    case missingName, missingWeekday, invalidWeeks, invalidTime, invalidPeriods, oversizedFile, missingExams

    var errorDescription: String? {
        switch self {
        case .missingName: String(localized: "Enter a timetable name.")
        case .missingWeekday: String(localized: "Choose a day for this meeting.")
        case .invalidWeeks: String(localized: "Enter teaching weeks such as 1–4, 7, 9.")
        case .invalidTime: String(localized: "Enter a valid time range in 24-hour format, such as 08:00–09:40.")
        case .invalidPeriods: String(localized: "The last period must be the same as or later than the first period.")
        case .oversizedFile: String(localized: "The timetable file is too large.")
        case .missingExams: String(localized: "Choose an exam schedule with course names, dates and times.")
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
