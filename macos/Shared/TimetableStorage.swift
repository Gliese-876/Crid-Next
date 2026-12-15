#if os(macOS)
import Darwin
import Foundation

struct AcademicTerm: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var schedule: ScheduleTerm

    static func suggestedName(for term: ScheduleTerm) -> String {
        let year = String(term.startDate.prefix(4))
        let month = Int(term.startDate.dropFirst(5).prefix(2)) ?? 1
        return month < 7 ? String(crid: "Spring \(year)") : String(crid: "Autumn \(year)")
    }
}

struct TimetableReference: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let revision: UUID
    let name: String
    var semesterID: UUID?
}

struct TimetableIndex: Codable, Sendable {
    var timetables: [TimetableReference] = []
    var activeID: UUID?
    var holidaySettings: HolidaySettings?
    var semesters: [AcademicTerm]?
    var selectedSemesterID: UUID?
    var widgetInterface: WidgetInterface?

    var terms: [AcademicTerm] { semesters ?? [] }
    var selectedTerm: AcademicTerm? { terms.first { $0.id == selectedSemesterID } }
    func plans(in term: UUID) -> [TimetableReference] { timetables.filter { $0.semesterID == term } }


    var holidays: HolidaySettings { holidaySettings ?? HolidaySettings() }

    var active: TimetableReference? {
        timetables.first { $0.id == activeID }
    }
}

struct TimetableSelection: Sendable {
    let index: TimetableIndex
    let timetable: SavedTimetable?
}

extension SavedTimetable {
    mutating func setCourse(_ course: Course, at position: Int?) throws {
        if let position, !plan.courses.indices.contains(position) { throw StorageError.changed }
        try PlanCodec.validate(course, at: position ?? plan.courses.count, in: term)
        if let position { plan.courses[position] = course }
        else { plan.courses.append(course) }
    }
}

/// A reader opens the index and a single immutable revision. An atomic index
/// replacement publishes the new selection only after its data is on disk.
struct TimetableStorage: Sendable {
    let directory: URL

    static func forApp() throws -> TimetableStorage {
        if let shared = try sharedStorage() { return shared }
        let support = try FileManager.default.url(for: .applicationSupportDirectory,
                                                  in: .userDomainMask, appropriateFor: nil, create: true)
        return TimetableStorage(directory: support.appending(path: "Crid Next", directoryHint: .isDirectory))
    }

    static func loadActive() throws -> (timetable: SavedTimetable, holidays: HolidaySettings, interface: WidgetInterface)? {
        if let shared = try sharedStorage() {
            let selection = try shared.loadSelection()
            return selection.timetable.map { ($0, selection.index.holidays, selection.index.widgetInterface ?? WidgetInterface()) }
        }
        guard let snapshot = localWidgetSnapshotURL else { return nil }
        let data: Data
        do { data = try Data(contentsOf: snapshot) }
        catch where Self.isMissing(error) { return nil }
        guard let active = try? JSONDecoder().decode(LocalWidgetSnapshot.self, from: data) else {
            throw StorageError.invalidData
        }
        return (active.timetable, active.holidaySettings ?? HolidaySettings(), active.interface ?? WidgetInterface())
    }

    /// Standalone builds share only a compact snapshot when no App Group is configured.
    /// The full library stays in the app's sandbox, and the widget can only read this file.
    func publishLocalWidgetSnapshot(current: TimetableSelection) throws -> Bool {
        guard let snapshot = Self.localWidgetSnapshotURL else { return false }
        do {
            return try withWriteLock {
                let index = try loadIndex()
                guard let reference = index.active else {
                    do { try FileManager.default.removeItem(at: snapshot) }
                    catch where Self.isMissing(error) { return false }
                    return true
                }
                let previous = try? Data(contentsOf: snapshot, options: .mappedIfSafe)
                let previousState = previous.flatMap { try? JSONDecoder().decode(LocalWidgetRevision.self, from: $0) }
                guard previousState?.revision != reference.revision ||
                        previousState?.holidaySettings != index.holidaySettings ||
                        previousState?.interface != index.widgetInterface else { return false }
                // The app already decoded or saved this revision. A different writer
                // can change the selection before we acquire the file lock.
                let active: SavedTimetable
                if current.index.active == reference, let ready = current.timetable, ready.id == reference.id {
                    active = ready
                } else if let latest = try selection(in: index).timetable {
                    active = latest
                } else {
                    throw StorageError.invalidData
                }
                try FileManager.default.createDirectory(at: snapshot.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true,
                                                        attributes: [.posixPermissions: 0o700])
                let updated = LocalWidgetSnapshot(revision: reference.revision, timetable: Self.widgetSnapshot(of: active),
                                                  holidaySettings: index.holidaySettings, interface: index.widgetInterface)
                let data = try JSONEncoder().encode(updated)
                try data.write(to: snapshot, options: .atomic)
                return true
            }
        } catch {
            throw StorageError.widgetSnapshotUnavailable
        }
    }

    private static let localWidgetSnapshotURL: URL? = {
        guard let relative = Bundle.main.object(forInfoDictionaryKey: "CridNextLocalWidgetSnapshot") as? String,
              relative == "/Library/Application Support/Crid Next Widget/active.json" else { return nil }
        // Foundation's home directory is the current sandbox. The app and its widget
        // have different containers, but their home-relative entitlements refer to
        // the same account. Resolve that account only for the standalone build.
        var record = passwd()
        var entry: UnsafeMutablePointer<passwd>?
        var storage = [CChar](repeating: 0, count: max(16_384, sysconf(_SC_GETPW_R_SIZE_MAX)))
        return storage.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress,
                  getpwuid_r(getuid(), &record, base, buffer.count, &entry) == 0,
                  let home = entry?.pointee.pw_dir else { return nil }
            return URL(fileURLWithFileSystemRepresentation: home, isDirectory: true, relativeTo: nil)
                .appending(path: String(relative.dropFirst()), directoryHint: .notDirectory)
        }
    }()

    private struct LocalWidgetRevision: Decodable {
        let revision: UUID
        let holidaySettings: HolidaySettings?
        let interface: WidgetInterface?
    }

    private struct LocalWidgetSnapshot: Codable {
        let revision: UUID
        let timetable: SavedTimetable
        let holidaySettings: HolidaySettings?
        let interface: WidgetInterface?
    }

    private static func widgetSnapshot(of timetable: SavedTimetable) -> SavedTimetable {
        let courses = timetable.plan.courses.enumerated().map { index, course in
            let lessons = course.lessons.compactMap { lesson -> Lesson? in
                guard !lesson.unscheduled else { return nil }
                var details = lesson
                details.location = String(lesson.location.prefix(160))
                details.teacher = ""
                details.note = ""
                return details
            }
            return Course(id: String(index), name: course.name, color: course.color, lessons: lessons, isExam: course.isExam)
        }
        let plan = PlanPackage(name: timetable.plan.name, courses: courses)
        return SavedTimetable(id: timetable.id, plan: plan, term: timetable.term)
    }

    private static func sharedStorage() throws -> TimetableStorage? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "CridNextAppGroup") as? String,
              !group.isEmpty else { return nil }
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            throw StorageError.appGroupUnavailable
        }
        return TimetableStorage(directory: container.appending(path: "Crid Next", directoryHint: .isDirectory))
    }

    func loadSelection() throws -> TimetableSelection {
        let index = try loadIndex()
        do {
            return try selection(in: index)
        } catch where Self.isMissing(error) {
            // A concurrent save can have retired the revision a widget read from the old index.
            return try selection(in: loadIndex())
        }
    }

    func load(_ reference: TimetableReference) throws -> SavedTimetable {
        guard try loadIndex().timetables.contains(reference) else { throw StorageError.changed }
        return try read(reference)
    }

    func save(_ timetable: SavedTimetable, replacing expected: TimetableReference?,
              semester: AcademicTerm? = nil, newSemesterName: String? = nil) throws -> TimetableSelection {
        try withWriteLock {
            var index = try loadIndex()
            let position = index.timetables.firstIndex { $0.id == timetable.id }
            let previous = position.map { index.timetables[$0] }
            guard previous == expected else { throw StorageError.changed }
            let termID: UUID
            if let semester {
                guard index.terms.contains(semester), timetable.term == semester.schedule,
                      previous == nil || previous?.semesterID == semester.id else { throw StorageError.changed }
                termID = semester.id
            } else if let existing = previous?.semesterID,
                      let term = index.terms.first(where: { $0.id == existing }) {
                guard timetable.term == term.schedule else { throw StorageError.changed }
                termID = existing
            } else {
                let name = newSemesterName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let term = AcademicTerm(name: name.isEmpty ? AcademicTerm.suggestedName(for: timetable.term) : name,
                                        schedule: timetable.term)
                index.semesters = index.terms + [term]
                termID = term.id
            }
            index.selectedSemesterID = termID
            let reference = TimetableReference(id: timetable.id, revision: UUID(), name: timetable.plan.name, semesterID: termID)
            try JSONEncoder().encode(timetable).write(to: revisionURL(reference), options: .atomic)
            if let position { index.timetables[position] = reference }
            else { index.timetables.append(reference) }
            index.activeID = reference.id
            do {
                try writeIndex(index)
            } catch {
                removeRevision(reference)
                throw error
            }
            if let previous { removeRevision(previous) }
            return TimetableSelection(index: index, timetable: timetable)
        }
    }

    func select(_ id: UUID) throws -> TimetableSelection {
        try withWriteLock {
            var index = try loadIndex()
            guard let target = index.timetables.first(where: { $0.id == id }) else { throw StorageError.changed }
            index.activeID = id
            index.selectedSemesterID = target.semesterID
            let updated = try selection(in: index)
            try writeIndex(index)
            return updated
        }
    }

    func saveInterface(_ value: WidgetInterface) throws -> TimetableIndex {
        try withWriteLock {
            var index = try loadIndex()
            guard value != index.widgetInterface ?? WidgetInterface() else { return index }
            index.widgetInterface = value
            try writeIndex(index)
            return index
        }
    }

    func saveHolidays(_ settings: HolidaySettings) throws -> TimetableSelection {
        try withWriteLock {
            var index = try loadIndex()
            // A revised national notice can retire a date. Preserve the earlier edit but never apply it on a day off.
            try settings.validate(preserving: index.holidays.makeupDays)
            index.holidaySettings = settings
            let updated = try selection(in: index)
            try writeIndex(index)
            return updated
        }
    }

    func delete(_ reference: TimetableReference) throws -> TimetableSelection {
        try withWriteLock {
            var index = try loadIndex()
            guard let position = index.timetables.firstIndex(of: reference) else { throw StorageError.changed }
            index.timetables.remove(at: position)
            if index.activeID == reference.id {
                let next = index.timetables.first(where: { $0.semesterID == reference.semesterID })
                    ?? index.timetables.dropFirst(position).first ?? index.timetables.last
                index.activeID = next?.id
                index.selectedSemesterID = next?.semesterID ?? reference.semesterID
            }
            let updated = try selection(in: index)
            try writeIndex(index)
            removeRevision(reference)
            return updated
        }
    }

    func selectSemester(_ id: UUID) throws -> TimetableSelection {
        try withWriteLock {
            var index = try loadIndex()
            guard index.terms.contains(where: { $0.id == id }) else { throw StorageError.changed }
            index.selectedSemesterID = id
            if index.active?.semesterID != id { index.activeID = index.plans(in: id).first?.id }
            let updated = try selection(in: index)
            try writeIndex(index)
            return updated
        }
    }

    /// Write all affected plans before changing the one published index. A failed
    /// validation or write leaves the old term and every previous revision readable.
    func saveSemester(_ term: AcademicTerm, replacing expected: AcademicTerm?) throws -> TimetableSelection {
        try term.schedule.validate()
        guard !term.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw PlanCodecError.missingName }
        return try withWriteLock {
            var index = try loadIndex()
            var terms = index.terms
            let position = terms.firstIndex { $0.id == term.id }
            guard position.map({ terms[$0] }) == expected else { throw StorageError.changed }
            if let position { terms[position] = term }
            else {
                terms.append(term)
                index.selectedSemesterID = term.id
                index.activeID = nil
            }
            index.semesters = terms
            var staged: [TimetableReference] = []
            var retired: [TimetableReference] = []
            do {
                if let expected, expected.schedule != term.schedule {
                    for i in index.timetables.indices where index.timetables[i].semesterID == term.id {
                        let old = index.timetables[i]
                        var timetable = try read(old)
                        timetable.term = term.schedule
                        if !timetable.plan.courses.isEmpty { try PlanCodec.validate(timetable.plan, term: term.schedule) }
                        let replacement = TimetableReference(id: old.id, revision: UUID(), name: old.name, semesterID: term.id)
                        try JSONEncoder().encode(timetable).write(to: revisionURL(replacement), options: .atomic)
                        index.timetables[i] = replacement
                        staged.append(replacement)
                        retired.append(old)
                    }
                }
                let updated = try selection(in: index)
                try writeIndex(index)
                retired.forEach(removeRevision)
                return updated
            } catch {
                staged.forEach(removeRevision)
                throw error
            }
        }
    }

    func deleteSemester(_ term: AcademicTerm, plans expected: [TimetableReference]) throws -> TimetableSelection {
        try withWriteLock {
            var index = try loadIndex()
            guard index.terms.contains(term), index.plans(in: term.id) == expected else { throw StorageError.changed }
            index.semesters = index.terms.filter { $0.id != term.id }
            index.timetables.removeAll { $0.semesterID == term.id }
            if index.selectedSemesterID == term.id {
                index.selectedSemesterID = index.timetables.first?.semesterID ?? index.terms.first?.id
                index.activeID = index.timetables.first?.id
            }
            let updated = try selection(in: index)
            try writeIndex(index)
            expected.forEach(removeRevision)
            return updated
        }
    }

    private var indexURL: URL { directory.appending(path: "index.json") }

    private func revisionURL(_ reference: TimetableReference) -> URL {
        directory.appending(path: reference.revision.uuidString).appendingPathExtension("json")
    }

    private func loadIndex() throws -> TimetableIndex {
        let data: Data
        do { data = try Data(contentsOf: indexURL) }
        catch where Self.isMissing(error) { return TimetableIndex() }
        guard var index = try? JSONDecoder().decode(TimetableIndex.self, from: data),
              Set(index.timetables.map(\.id)).count == index.timetables.count,
              Set(index.timetables.map(\.revision)).count == index.timetables.count,
              index.activeID == nil || index.active != nil else { throw StorageError.invalidData }
        if index.semesters == nil {
            // Older libraries stored one independent calendar per plan. Do not
            // merge coincidentally equal dates, or write anything during a read.
            guard index.timetables.isEmpty || index.active != nil else { throw StorageError.invalidData }
            index.semesters = try index.timetables.map { reference in
                let schedule = try read(reference).term
                return AcademicTerm(id: reference.id, name: AcademicTerm.suggestedName(for: schedule), schedule: schedule)
            }
            for i in index.timetables.indices { index.timetables[i].semesterID = index.timetables[i].id }
            index.selectedSemesterID = index.activeID
        }
        let ids = Set(index.terms.map(\.id))
        guard ids.count == index.terms.count,
              index.timetables.allSatisfy({ $0.semesterID.map(ids.contains) == true }),
              index.terms.isEmpty ? index.selectedSemesterID == nil : index.selectedTerm != nil,
              index.active == nil || index.active?.semesterID == index.selectedSemesterID,
              index.active != nil || !index.timetables.contains(where: { $0.semesterID == index.selectedSemesterID })
        else { throw StorageError.invalidData }
        return index
    }

    private func writeIndex(_ index: TimetableIndex) throws {
        try JSONEncoder().encode(index).write(to: indexURL, options: .atomic)
    }

    private func selection(in index: TimetableIndex) throws -> TimetableSelection {
        guard let reference = index.active else { return TimetableSelection(index: index, timetable: nil) }
        return TimetableSelection(index: index, timetable: try read(reference))
    }

    private func read(_ reference: TimetableReference) throws -> SavedTimetable {
        let data = try Data(contentsOf: revisionURL(reference))
        guard let timetable = try? JSONDecoder().decode(SavedTimetable.self, from: data),
              timetable.id == reference.id, timetable.plan.name == reference.name else {
            throw StorageError.invalidData
        }
        return timetable
    }

    private func removeRevision(_ reference: TimetableReference) {
        try? FileManager.default.removeItem(at: revisionURL(reference))
    }

    private func withWriteLock<T>(_ operation: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let lock = directory.appending(path: "write.lock")
        let descriptor = lock.withUnsafeFileSystemRepresentation { path in
            path.map { Darwin.open($0, O_CREAT | O_WRONLY | O_CLOEXEC, S_IRUSR | S_IWUSR) } ?? -1
        }
        guard descriptor >= 0 else { throw StorageError.writeFailed }
        defer { close(descriptor) }
        guard flock(descriptor, LOCK_EX) == 0 else { throw StorageError.writeFailed }
        return try operation()
    }

    private static func isMissing(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == NSCocoaErrorDomain && [NSFileReadNoSuchFileError, NSFileNoSuchFileError].contains(nsError.code)
    }
}

enum StorageError: LocalizedError {
    case appGroupUnavailable, invalidData, changed, writeFailed, widgetSnapshotUnavailable

    var errorDescription: String? {
        switch self {
        case .appGroupUnavailable: String(crid: "The shared timetable folder is unavailable.")
        case .invalidData: String(crid: "The local timetable data could not be read.")
        case .changed: String(crid: "The timetable changed. Reopen it and try again.")
        case .writeFailed: String(crid: "The local timetable could not be saved.")
        case .widgetSnapshotUnavailable: String(crid: "The local widgets could not be updated.")
        }
    }
}
#endif
