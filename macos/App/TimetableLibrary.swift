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
    private(set) var today = Date()
    private(set) var weekNavigationRequest: WeekNavigationRequest?
    private(set) var viewingDate = Date()
    var sheet: EditorSheet?
    var error: String?
    var showingImporter = false
    var showingExporter = false
    var exportDocument: TimetableFile?
    var readingImport = false
    private var storage: TimetableStorage?
    let calendars = CalendarIntegration()

    init() { load() }

    func load() {
        do {
            let storage = try TimetableStorage.forApp()
            let selection = try storage.loadSelection()
            self.storage = storage
            apply(selection)
            storageIssue = nil
            updateWidgets(using: storage, forceReload: CommandLine.arguments.contains("--reload-widgets"))
        } catch {
            storageIssue = error.localizedDescription
        }
    }

    func refreshDay() {
        let now = Date()
        let calendar = engine?.calendar ?? Calendar(identifier: .gregorian)
        let wasViewingToday = ScheduleDate.weekStart(containing: viewingDate, calendar: calendar)
            == ScheduleDate.weekStart(containing: today, calendar: calendar)
        let timeZoneChanged = calendar.timeZone != TimeZone.current
        if timeZoneChanged, let active {
            engine = ScheduleEngine(timetable: active, holidays: index.holidays)
        }
        let dayChanged = timeZoneChanged || !calendar.isDate(today, inSameDayAs: now)
        today = now
        if dayChanged && wasViewingToday { navigate(to: now) }
    }

    func waitForChange() async {
        guard let boundary = engine?.nextChange(after: today) else { return }
        do {
            while boundary > Date.now {
                try await Task.sleep(for: .seconds(max(0, boundary.timeIntervalSinceNow)))
            }
            try Task.checkCancellation()
            refreshDay()
        } catch { /* The window closed, or a new schedule or wall clock superseded this wait. */ }
    }

    func showToday() {
        today = Date()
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

    func importTimetable(from url: URL) {
        guard !readingImport else { return }
        if case .campus = sheet { sheet = nil }
        readingImport = true
        Task {
            defer { readingImport = false }
            do {
                let imported = try await Task.detached(priority: .userInitiated) { try TimetableFile.read(from: url) }.value
                switch imported {
                case .timetable(let plan, let term, let warnings):
                    presentImported(plan, term: term, warnings: warnings)
                case .worksheets(let data, let filename, let names):
                    sheet = .worksheets(data, filename: filename, names: names)
                }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    func importWorksheet(_ name: String, from data: Data, filename: String) async throws {
        let imported = try await Task.detached(priority: .userInitiated) {
            try CampusTimetableParser.parse(data, filename: filename, worksheet: name)
        }.value
        try Task.checkCancellation()
        presentImported(imported.plan, term: imported.suggestedTerm, warnings: imported.warnings)
    }

    private func presentImported(_ plan: PlanPackage, term: ScheduleTerm?, warnings: [String]) {
        let term = term ?? active?.term.ifCompatible(with: plan) ?? suggestedTerm(for: plan)
        sheet = .setup(SavedTimetable(plan: plan, term: term), isNew: true, fromImport: true, warnings: warnings)
    }

    func exportTimetable() {
        guard let active else { return }
        perform {
            exportDocument = TimetableFile(data: try PlanCodec.encode(active.plan))
            showingExporter = true
        }
    }

    func select(_ id: UUID) {
        guard id != index.activeID else { return }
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
        let storage = try openStorage()
        var updated = settings
        if !updated.enabled { updated.calendarDays = nil }
        apply(try storage.saveHolidays(updated))
        updateWidgets(using: storage)
    }

    private func apply(_ selection: TimetableSelection) {
        let switched = active?.id != selection.timetable?.id
        index = selection.index
        active = selection.timetable
        engine = active.map { ScheduleEngine(timetable: $0, holidays: selection.index.holidays) }
        if switched {
            showToday()
            if let engine, engine.weekNumber(on: today) == nil, let active,
               let start = ScheduleDate.parse(active.term.startDate, calendar: engine.calendar) {
                navigate(to: start)
            }
        } else {
            refreshDay()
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
            let published = try storage.publishLocalWidgetSnapshot()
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
    case campus
    case worksheets(Data, filename: String, names: [String])
    case course(Int?)
    case allCourses

    var id: String {
        switch self {
        case .setup: "term"
        case .campus: "campus"
        case .worksheets: "worksheets"
        case .course(let position): "course-\(position ?? -1)"
        case .allCourses: "courses"
        }
    }
}

enum EditorError: LocalizedError {
    case missingName, missingWeekday, invalidWeeks, invalidTime, invalidPeriods, oversizedFile

    var errorDescription: String? {
        switch self {
        case .missingName: String(localized: "Enter a timetable name.")
        case .missingWeekday: String(localized: "Choose a day for this meeting.")
        case .invalidWeeks: String(localized: "Enter teaching weeks such as 1–4, 7, 9.")
        case .invalidTime: String(localized: "Enter a valid time range in 24-hour format, such as 08:00–09:40.")
        case .invalidPeriods: String(localized: "The last period must be the same as or later than the first period.")
        case .oversizedFile: String(localized: "The timetable file is too large.")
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
