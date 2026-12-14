import AppKit
import EventKit
import SwiftUI
import UniformTypeIdentifiers

/// Coalesce bursts of navigation. Ask the allocator to return unused
/// backing buffers off the main thread once the interface is quiet.
@MainActor
enum IdleMemory {
    private static var pending: Task<Void, Never>?

    static func reclaimLater() {
        pending?.cancel()
        pending = Task.detached(priority: .utility) {
            do { try await Task.sleep(for: .milliseconds(950)) }
            catch { return }
            guard !Task.isCancelled else { return }
            malloc_zone_pressure_relief(nil, 0)
        }
    }
}

@main
struct CridNextApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var library = TimetableLibrary()

    var body: some Scene {
        Window("Crid Next", id: "timetable") {
            TimetableWindow(library: library)
                .modifier(AppMotionPolicy())
                .frame(minWidth: 920, minHeight: 530)
        }
        .defaultSize(width: 1120, height: 760)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Timetable…", action: library.createTimetable)
                    .keyboardShortcut("n")
                    .disabled(library.storageIssue != nil || library.readingImport)
                Button("Get BNU Timetable…") { library.sheet = .campus(exams: false) }
                    .disabled(library.storageIssue != nil || library.readingImport)
                Button("Import Exams…") { library.sheet = .campus(exams: true) }
                    .disabled(library.storageIssue != nil || library.readingImport)
                Button("Import Timetable…") { library.showingImporter = true }
                    .keyboardShortcut("o")
                    .disabled(library.storageIssue != nil || library.readingImport)
                Button("Export Timetable…", action: library.exportTimetable)
                    .keyboardShortcut("e")
                    .disabled(library.active?.plan.courses.isEmpty != false || library.readingImport)
            }
            CommandMenu("Timetable") {
                Button("Today", action: library.showToday)
                    .keyboardShortcut("t")
                Button("Previous Week") { library.moveWeek(by: -1) }
                    .keyboardShortcut(.leftArrow, modifiers: .command)
                Button("Next Week") { library.moveWeek(by: 1) }
                    .keyboardShortcut(.rightArrow, modifiers: .command)
            }
        }
        Settings {
            AppSettingsEditor(library: library)
                .modifier(AppMotionPolicy())
        }
        .defaultSize(width: 540, height: 500)
        .windowResizability(.contentSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        AppAppearance.load().apply(to: .shared)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

enum AppAppearance: String {
    static let defaultsKey = "appAppearance"

    case system, light, dark

    static func load(from defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: defaultsKey).flatMap(Self.init(rawValue:)) ?? .system
    }

    @MainActor
    func apply(to application: NSApplication) {
        application.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

struct TimetableFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    static let importTypes: [UTType] = [.json, .html] + ["xls", "xlsx"].compactMap { UTType(filenameExtension: $0) }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }

    enum ImportResult: Sendable {
        case timetable(PlanPackage, ScheduleTerm?, [String])
        case worksheets(Data, filename: String, names: [String])
    }

    enum CampusSource: Sendable {
        case examTable(String)
        case timetableHTML(String)
        case export(URL)

        func read() throws -> ImportResult {
            switch self {
            case .export(let url): return try TimetableFile.read(from: url, campusOnly: true)
            case .examTable(let text):
                let exam = try CampusTimetableParser.parsePastedExams(text)
                return .timetable(exam.plan, exam.suggestedTerm, exam.warnings)
            case .timetableHTML(let html):
                let campus = try CampusTimetableParser.parse(Data(html.utf8), filename: String(localized: "Timetable"))
                guard !campus.plan.courses.contains(where: \.isExam) else { throw CampusFileError.unsupported }
                return .timetable(campus.plan, campus.suggestedTerm, campus.warnings)
            }
        }
    }

    static func read(from url: URL, campusOnly: Bool = false) throws -> ImportResult {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var data = try file.read(upToCount: 4096) ?? Data()
        let prefix = data.dropFirst(data.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0)
        let first = prefix.first(where: { ![0x20, 0x09, 0x0D, 0x0A].contains($0) })
        let isJSON = url.pathExtension.lowercased() == "json" || first == 0x7B
        if campusOnly && isJSON { throw CampusFileError.unsupported }
        // The JSON codec applies Android's text limit after UTF-8 decoding.
        let maxBytes = isJSON ? 30_000_003 : CampusSpreadsheet.maxBytes
        data.append(try file.read(upToCount: maxBytes + 1 - data.count) ?? Data())
        guard data.count <= maxBytes else { throw EditorError.oversizedFile }
        if isJSON { return .timetable(try PlanCodec.decode(data), nil, []) }
        let filename = url.deletingPathExtension().lastPathComponent
        do {
            let campus = try CampusTimetableParser.parse(data, filename: filename)
            return .timetable(campus.plan, campus.suggestedTerm, campus.warnings)
        } catch CampusFileError.chooseWorksheet(let names) {
            return .worksheets(data, filename: filename, names: names)
        }
    }
}

private struct TimetableWindow: View {
    @Bindable var library: TimetableLibrary
    @Environment(\.scenePhase) private var phase
    @State private var confirmDelete = false
    @State private var titleLimit: CGFloat?

    var body: some View {
        Group {
            if let issue = library.storageIssue {
                ContentUnavailableView {
                    Label("Timetables Unavailable", systemImage: "exclamationmark.folder")
                } description: {
                    Text(issue)
                } actions: {
                    Button("Try Again", action: library.load)
                }
            } else if let timetable = library.active, let engine = library.engine {
                WeekBoard(library: library, timetableID: timetable.id, engine: engine)
            } else {
                welcomeView
            }
        }
        .disabled(library.readingImport)
        // Leave room for the app title and the other toolbar items. A normal
        // name keeps its intrinsic size, even on a very wide display.
        .onGeometryChange(for: CGFloat.self) { floor($0.size.width / 3) } action: { width in
            if width > 0 { titleLimit = width }
        }
        .overlay {
            if library.readingImport {
                ProgressView("Importing Timetable…")
                    .padding(20)
                    .background(.regularMaterial, in: .rect(cornerRadius: 18))
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                timetableMenu
            }
            .sharedBackgroundVisibility(.hidden)
            if library.active != nil {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        library.sheet = .allCourses
                    } label: {
                        Label("Courses", systemImage: "list.bullet")
                    }
                    .help("Manage Courses")
                    .disabled(library.readingImport)
                    Button {
                        library.sheet = .course(nil)
                    } label: {
                        Label("Add Course", systemImage: "plus")
                    }
                    .help("Add Course")
                    .disabled(library.readingImport)
                }
                ToolbarSpacer(.fixed, placement: .primaryAction)
            }
            ToolbarItem(placement: .primaryAction) { actionsMenu }
                .sharedBackgroundVisibility(.hidden)
        }
        .fileImporter(isPresented: $library.showingImporter, allowedContentTypes: TimetableFile.importTypes) { result in
            switch result {
            case .success(let url): library.importTimetable(from: url)
            case .failure(let error): library.error = error.localizedDescription
            }
        }
        .fileExporter(isPresented: $library.showingExporter, document: library.exportDocument,
                      contentType: .json, defaultFilename: exportFilename) { result in
            library.exportDocument = nil
            if case .failure(let error) = result { library.error = error.localizedDescription }
        }
        .sheet(item: $library.sheet) { editor in
            switch editor {
            case .setup(let timetable, let isNew, let fromImport, let warnings):
                TermEditor(timetable: timetable, isNew: isNew, fromImport: fromImport,
                           importWarnings: warnings, save: library.save)
            case .campus(let exams):
                CampusImportSheet(exams: exams, importFile: library.importTimetable,
                                  importTable: library.importCampusTable, showError: { library.error = $0 })
            case .exams(let new, let addition, let warnings):
                ExamReviewSheet(timetable: new, addition: addition, warnings: warnings) {
                    library.sheet = .setup(new, isNew: true, fromImport: true, warnings: warnings)
                } add: { result in
                    try library.saveExams(result, from: new.plan)
                }
            case .worksheets(let data, let filename, let names, let examsOnly):
                WorksheetPicker(names: names) { name in
                    try await library.importWorksheet(name, from: data, filename: filename, examsOnly: examsOnly)
                }
            case .course(let position):
                if let timetable = library.active {
                    CourseEditor(in: timetable, at: position, activity: library.activity,
                                 save: library.saveCourse, remove: library.removeCourse)
                }
            case .allCourses:
                CourseList(library: library)
            }
        }
        .alert("Crid Next", isPresented: Binding(get: { library.error != nil },
                                                 set: { if !$0 { library.error = nil } })) {
            Button("OK") { library.error = nil }
        } message: {
            Text(library.error ?? "")
        }
        .confirmationDialog("Delete this timetable?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Timetable", role: .destructive, action: library.deleteActive)
            Button("Cancel", role: .cancel) {}
        } message: {
            if let name = library.active?.plan.name {
                Text("“\(name)” and its courses will be removed from this Mac.")
            }
        }
        .task(id: library.holidayQuery) { await library.readHolidays() }
        .onChange(of: library.viewingDate) { IdleMemory.reclaimLater() }
        .onChange(of: library.sheet == nil) {
            if library.sheet == nil { IdleMemory.reclaimLater() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in
            library.calendars.calendarChanged()
        }
        .task(id: library.activity.instant) { await library.waitForScheduleChange() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemClockDidChange)) { _ in library.refreshDay() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
            library.refreshDay()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in library.refreshDay() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in library.refreshDay() }
        .onChange(of: phase) {
            if phase == .background { IdleMemory.reclaimLater() }
            if phase == .active {
                library.refreshDay()
                library.calendars.checkCalendarPermission()
            }
        }
        .onOpenURL { url in
            if url.scheme == "crid-next-mac", url.host == "timetable" { library.showToday() }
        }
    }

    private var timetableMenu: some View {
        Menu {
            ForEach(library.index.timetables) { reference in
                Button {
                    library.select(reference.id)
                } label: {
                    if reference.id == library.index.activeID { Label(reference.name, systemImage: "checkmark") }
                    else { Text(reference.name) }
                }
            }
            if !library.index.timetables.isEmpty { Divider() }
            Button("New Timetable…", action: library.createTimetable)
            Button("Get BNU Timetable…") { library.sheet = .campus(exams: false) }
            Button("Import Timetable…") { library.showingImporter = true }
            Button("Import Exams…") { library.sheet = .campus(exams: true) }
        } label: {
            Label {
                if let timetable = library.active {
                    Text(timetable.plan.name).lineLimit(1).truncationMode(.middle)
                } else { Text("Timetables") }
            } icon: {
                Image(systemName: "calendar")
            }
            .labelStyle(.titleAndIcon)
        }
        .menuIndicator(.visible)
        .menuStyle(.borderlessButton)
        .frame(maxWidth: titleLimit)
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .glassEffect(.regular.interactive(), in: .capsule)
        .help("Switch Timetable")
        .disabled(library.storageIssue != nil || library.readingImport)
    }

    private var actionsMenu: some View {
        Menu {
            if library.storageIssue == nil {
                Button("Import Timetable…") { library.showingImporter = true }
                Button("Import Exams…") { library.sheet = .campus(exams: true) }
                Button("Export Timetable…", action: library.exportTimetable)
                    .disabled(library.active?.plan.courses.isEmpty != false)
                if let timetable = library.active {
                    Divider()
                    Button("Timetable Settings…") {
                        library.sheet = .setup(timetable, isNew: false, fromImport: false)
                    }
                    Button("Delete Timetable…", role: .destructive) { confirmDelete = true }
                }
                Divider()
            }
            SettingsLink { Text("App Settings…") }
        } label: {
            Label("Timetable Actions", systemImage: "ellipsis")
        }
        .labelStyle(.iconOnly)
        .menuIndicator(.hidden)
        .menuStyle(.borderlessButton)
        .padding(.horizontal, 8)
        .padding(.vertical, 11)
        .aspectRatio(1, contentMode: .fit)
        .glassEffect(.regular.interactive(), in: .circle)
        .help("Timetable Actions")
        .disabled(library.readingImport)
    }

    private var welcomeView: some View {
        ContentUnavailableView {
            Label("Your Timetables", systemImage: "calendar")
        } description: {
            Text("Import a timetable or create one to get started.")
        } actions: {
            GlassEffectContainer(spacing: 8) {
                ViewThatFits(in: .horizontal) {
                    HStack { welcomeActions }
                    VStack { welcomeActions }
                }
                .buttonStyle(.glass)
            }
        }
    }

    @ViewBuilder private var welcomeActions: some View {
        Button("New Timetable…", action: library.createTimetable)
        Button("Import Timetable…") { library.showingImporter = true }
        Button("Import from Campus…") { library.sheet = .campus(exams: false) }
            .buttonStyle(.glassProminent)
            .help("Get BNU Timetable…")
    }

    private var exportFilename: String {
        let name = library.active?.plan.name ?? "Crid Next"
        return String(name.replacingOccurrences(of: "/", with: "-").prefix(80))
    }
}

/// Standard controls keep their platform transitions. Suppress implicit
/// movement throughout the window, including content presented in sheets.
private struct AppMotionPolicy: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transaction { transaction in
            if reduceMotion {
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        }
    }
}
