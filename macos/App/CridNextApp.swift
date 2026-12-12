import AppKit
import EventKit
import SwiftUI
import UniformTypeIdentifiers

// Select SwiftUI's property wrapper explicitly. The macOS 27 Command Line Tools
// ship the State macro declaration without the SwiftUIMacros compiler plug-in.
typealias ViewState<Value> = SwiftUI.State<Value>

@main
struct CridNextApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ViewState private var library = TimetableLibrary()

    var body: some Scene {
        Window("Crid Next", id: "timetable") {
            TimetableWindow(library: library)
                .frame(minWidth: 920, minHeight: 530)
        }
        .defaultSize(width: 1120, height: 760)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Timetable…", action: library.createTimetable)
                    .keyboardShortcut("n")
                    .disabled(library.storageIssue != nil)
                Button("Get BNU Timetable…") { library.sheet = .campus }
                    .disabled(library.storageIssue != nil || library.readingImport)
                Button("Import Timetable…") { library.showingImporter = true }
                    .keyboardShortcut("o")
                    .disabled(library.storageIssue != nil || library.readingImport)
                Button("Export Timetable…", action: library.exportTimetable)
                    .keyboardShortcut("e")
                    .disabled(library.active?.plan.courses.isEmpty != false)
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
        }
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

    static func read(from url: URL) throws -> ImportResult {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var data = try file.read(upToCount: 4096) ?? Data()
        let prefix = data.dropFirst(data.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0)
        let first = prefix.first(where: { ![0x20, 0x09, 0x0D, 0x0A].contains($0) })
        let isJSON = url.pathExtension.lowercased() == "json" || first == 0x7B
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
    @ViewState private var confirmDelete = false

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
                WeekBoard(timetable: timetable, engine: engine, viewingDate: library.viewingDate,
                          today: library.today, navigationRequest: library.weekNavigationRequest,
                          previous: { library.moveWeek(by: -1) },
                          goToToday: library.showToday, next: { library.moveWeek(by: 1) },
                          viewScrolledWeek: library.viewScrolledWeek,
                          editCourse: { library.sheet = .course($0) })
            } else {
                welcomeView
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                timetableMenu
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarItemGroup(placement: .primaryAction) {
                if library.active != nil {
                    Button {
                        library.sheet = .allCourses
                    } label: {
                        Label("Courses", systemImage: "list.bullet")
                    }
                    .help("Manage Courses")
                    Button {
                        library.sheet = .course(nil)
                    } label: {
                        Label("Add Course", systemImage: "plus")
                    }
                    .help("Add Course")
                }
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
            case .campus:
                CampusImportSheet(importFile: library.importTimetable, showError: { library.error = $0 })
            case .worksheets(let data, let filename, let names):
                WorksheetPicker(names: names) { name in
                    try await library.importWorksheet(name, from: data, filename: filename)
                }
            case .course(let position):
                if let timetable = library.active {
                    courseEditor(in: timetable, at: position)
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
        .task(id: library.today) { await library.waitForChange() }
        .task(id: library.holidayQuery) { await library.readHolidays() }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in
            library.calendars.calendarChanged()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in library.refreshDay() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemClockDidChange)) { _ in library.refreshDay() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in library.refreshDay() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in library.refreshDay() }
        .onChange(of: phase) {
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
        GlassToolbarMenu {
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
            Button("Get BNU Timetable…") { library.sheet = .campus }
                .disabled(library.readingImport)
            Button("Import Timetable…") { library.showingImporter = true }
                .disabled(library.readingImport)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "calendar").accessibilityHidden(true)
                Group {
                    if let timetable = library.active { Text(timetable.plan.name) }
                    else { Text("Timetables") }
                }
                .lineLimit(1)
                .frame(maxWidth: 190, alignment: .leading)
            }
        }
        .help("Switch Timetable")
        .disabled(library.storageIssue != nil)
    }

    private var actionsMenu: some View {
        GlassToolbarMenu {
            if library.storageIssue == nil {
                Button("Import Timetable…") { library.showingImporter = true }
                    .disabled(library.readingImport)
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
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("Timetable Actions")
        .help("Timetable Actions")
    }

    private var welcomeView: some View {
        ContentUnavailableView {
            Label("Your Timetables", systemImage: "calendar")
        } description: {
            Text("Import a timetable or create one to get started.")
        } actions: {
            HStack(spacing: 10) {
                Button("New Timetable…", action: library.createTimetable)
                    .buttonStyle(.glass)
                Button("Import Timetable…") { library.showingImporter = true }
                    .buttonStyle(.glass)
                    .disabled(library.readingImport)
                Button("Get BNU Timetable…") { library.sheet = .campus }
                    .buttonStyle(.glassProminent)
                    .disabled(library.readingImport)
            }
        }
    }

    private var exportFilename: String {
        let name = library.active?.plan.name ?? "Crid Next"
        return String(name.replacingOccurrences(of: "/", with: "-").prefix(80))
    }

    private func courseEditor(in timetable: SavedTimetable, at position: Int?) -> some View {
        let course = position.flatMap { timetable.plan.courses.indices.contains($0) ? timetable.plan.courses[$0] : nil }
        return CourseEditor(course: course, position: position, term: timetable.term, save: library.saveCourse,
                            remove: library.removeCourse)
    }
}

private struct GlassToolbarMenu<Content: View, Label: View>: View {
    @ViewBuilder let content: () -> Content
    @ViewBuilder let label: () -> Label

    var body: some View {
        Menu(content: content, label: label)
            .menuStyle(.borderlessButton)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .glassEffect(.regular.interactive(), in: .capsule)
            .padding(.horizontal, 4)
    }
}
