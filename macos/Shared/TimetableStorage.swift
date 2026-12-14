#if os(macOS)
import Darwin
import Foundation

struct TimetableReference: Codable, Equatable, Identifiable {
    let id: UUID
    let revision: UUID
    let name: String
}

struct TimetableIndex: Codable {
    var timetables: [TimetableReference] = []
    var activeID: UUID?
    var holidaySettings: HolidaySettings?

    var holidays: HolidaySettings { holidaySettings ?? HolidaySettings() }

    var active: TimetableReference? {
        timetables.first { $0.id == activeID }
    }
}

struct TimetableSelection {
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
struct TimetableStorage {
    let directory: URL

    static func forApp() throws -> TimetableStorage {
        if let shared = try sharedStorage() { return shared }
        let support = try FileManager.default.url(for: .applicationSupportDirectory,
                                                  in: .userDomainMask, appropriateFor: nil, create: true)
        return TimetableStorage(directory: support.appending(path: "Crid Next", directoryHint: .isDirectory))
    }

    static func loadActive() throws -> (timetable: SavedTimetable, holidays: HolidaySettings)? {
        if let shared = try sharedStorage() {
            let selection = try shared.loadSelection()
            return selection.timetable.map { ($0, selection.index.holidays) }
        }
        guard let snapshot = localWidgetSnapshotURL else { return nil }
        let data: Data
        do { data = try Data(contentsOf: snapshot) }
        catch where Self.isMissing(error) { return nil }
        guard let active = try? JSONDecoder().decode(LocalWidgetSnapshot.self, from: data) else {
            throw StorageError.invalidData
        }
        return (active.timetable, active.holidaySettings ?? HolidaySettings())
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
                guard previousState?.supportsExams != true || previousState?.revision != reference.revision ||
                        previousState?.holidaySettings != index.holidaySettings else { return false }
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
                                                  holidaySettings: index.holidaySettings)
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
        let supportsExams: Bool?
        let revision: UUID
        let holidaySettings: HolidaySettings?
    }

    private struct LocalWidgetSnapshot: Codable {
        var supportsExams: Bool? = true
        let revision: UUID
        let timetable: SavedTimetable
        let holidaySettings: HolidaySettings?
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

    func save(_ timetable: SavedTimetable, replacing expected: TimetableReference?) throws -> TimetableSelection {
        try withWriteLock {
            var index = try loadIndex()
            let position = index.timetables.firstIndex { $0.id == timetable.id }
            let previous = position.map { index.timetables[$0] }
            guard previous == expected else { throw StorageError.changed }
            let reference = TimetableReference(id: timetable.id, revision: UUID(), name: timetable.plan.name)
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
            guard index.timetables.contains(where: { $0.id == id }) else { throw StorageError.changed }
            index.activeID = id
            let updated = try selection(in: index)
            try writeIndex(index)
            return updated
        }
    }

    func saveHolidays(_ settings: HolidaySettings) throws -> TimetableSelection {
        try withWriteLock {
            var index = try loadIndex()
            // A revised national notice can retire a date. Preserve the earlier edit but never apply it on a day off.
            try settings.validate()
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
                index.activeID = index.timetables.dropFirst(position).first?.id ?? index.timetables.last?.id
            }
            let updated = try selection(in: index)
            try writeIndex(index)
            removeRevision(reference)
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
        guard let index = try? JSONDecoder().decode(TimetableIndex.self, from: data),
              Set(index.timetables.map(\.id)).count == index.timetables.count,
              index.timetables.isEmpty ? index.activeID == nil : index.active != nil else {
            throw StorageError.invalidData
        }
        return index
    }

    private func writeIndex(_ index: TimetableIndex) throws {
        try JSONEncoder().encode(index).write(to: indexURL, options: .atomic)
    }

    private func selection(in index: TimetableIndex) throws -> TimetableSelection {
        guard let reference = index.active else { return TimetableSelection(index: index, timetable: nil) }
        let data = try Data(contentsOf: revisionURL(reference))
        guard var timetable = try? JSONDecoder().decode(SavedTimetable.self, from: data),
              timetable.id == reference.id, timetable.plan.name == reference.name else {
            throw StorageError.invalidData
        }
        // Some pre-2.2 local plans used a labelled, fixed-date entry for each
        // final. Only interpret the complete convention, never rewrite on open.
        for i in timetable.plan.courses.indices {
            let course = timetable.plan.courses[i]
            let prefix = "考试 · "
            guard !course.isExam, course.name.hasPrefix(prefix), course.name.count > prefix.count,
                  !course.lessons.isEmpty, course.lessons.allSatisfy({
                      $0.note.hasPrefix("期末考试 · 课程代码 ") && !$0.unscheduled && $0.date != nil &&
                      $0.startTime != nil && $0.endTime != nil && $0.weeks.isEmpty &&
                      $0.startPeriod == nil && $0.endPeriod == nil
                  }) else { continue }
            timetable.plan.courses[i].name = String(course.name.dropFirst(prefix.count))
            timetable.plan.courses[i].isExam = true
        }
        return TimetableSelection(index: index, timetable: timetable)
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
        case .appGroupUnavailable: String(localized: "The shared timetable folder is unavailable.")
        case .invalidData: String(localized: "The local timetable data could not be read.")
        case .changed: String(localized: "The timetable changed. Reopen it and try again.")
        case .writeFailed: String(localized: "The local timetable could not be saved.")
        case .widgetSnapshotUnavailable: String(localized: "The local widgets could not be updated.")
        }
    }
}
#endif
