import AppKit
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

@main
struct CridNextApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var library = TimetableLibrary()
    @AppStorage("interfaceLanguage") private var language = AppLanguage.system
    @AppStorage(AppAppearance.defaultsKey) private var appearance = AppAppearance.system

    var body: some Scene {
        Window("Crid Next", id: "timetable") {
            TimetableWindow(library: library)
                .focusedSceneValue(\.timetableActions, MenuAvailability(library: library))
                .onChange(of: WidgetInterface(appearance: appearance, language: language), initial: true) { _, settings in
                    library.updateInterface(settings)
                }
                .modifier(AppMotionPolicy())
                .environment(\.locale, language.locale)
                .frame(minWidth: 820, minHeight: 510)
        }
        .defaultSize(width: 1200, height: 780)
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            SidebarCommands()
            TimetableFileCommands(library: library)
            CommandMenu("Timetable") {
                Button("Today", action: library.showToday).keyboardShortcut("t")
                Button("Previous Week") { library.moveWeek(by: -1) }.keyboardShortcut(.leftArrow, modifiers: .command)
                Button("Next Week") { library.moveWeek(by: 1) }.keyboardShortcut(.rightArrow, modifiers: .command)
                Divider()
                Button("Today’s Schedule", action: library.openToday).keyboardShortcut("1")
                Button("Week") { library.page = .week }.keyboardShortcut("2")
                Button("Courses") { library.page = .courses }.keyboardShortcut("3")
                Button("Unscheduled") { library.page = .pending }.keyboardShortcut("4")
            }
        }
        Settings {
            AppSettingsEditor(library: library)
                .disclosureGroupStyle(FullRowDisclosureStyle())
                .modifier(AppMotionPolicy())
                .environment(\.locale, language.locale)
        }
    }
}

private extension FocusedValues {
    @Entry var timetableActions: MenuAvailability?
}

private struct TimetableFileCommands: Commands {
    @FocusedValue(\.timetableActions) private var selection
    let library: TimetableLibrary

    var body: some Commands {
        let status = selection ?? MenuAvailability(library: library)
        CommandGroup(replacing: .newItem) {
            FileActions(library: library, availability: status)
        }
    }
}

/// Keep the file menu in sync with the single timetable window and its current selection.
private struct MenuAvailability: Equatable {
    var change = true
    var add = false
    var edit = false
    var export = false

    @MainActor init(library: TimetableLibrary) {
        change = library.canChange
        add = change && library.active != nil
        edit = add && library.inspected != nil
        export = library.canExport
    }
}

private struct FileActions: View {
    let library: TimetableLibrary
    let availability: MenuAvailability

    var body: some View {
        Button("New Timetable…", action: library.createTimetable)
            .keyboardShortcut("n").disabled(!availability.change)
        Button("New Semester…", action: library.createSemester)
            .keyboardShortcut("n", modifiers: [.command, .shift]).disabled(!availability.change)
        Divider()
        Button("Add Course…") { library.sheet = .course(nil) }
            .keyboardShortcut("k").disabled(!availability.add)
        Button("Edit Course…") {
            if let selected = library.inspected { library.sheet = .course(selected) }
        }
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(!availability.edit)
        Divider()
        Button("Import Timetable…") { library.showingImporter = true }
            .keyboardShortcut("o").disabled(!availability.change)
        Button("Get BNU Timetable…") { library.sheet = .campus(exams: false) }
            .disabled(!availability.change)
        Button("Import Exams…") { library.sheet = .campus(exams: true) }
            .keyboardShortcut("o", modifiers: [.command, .shift]).disabled(!availability.change)
        Button("Export Timetable…", action: library.exportTimetable)
            .keyboardShortcut("e").disabled(!availability.export)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        AppAppearance.load().apply(to: .shared)
        #if !WINDOW_JOURNEY
        UNUserNotificationCenter.current().delegate = self
        #endif
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

extension AppAppearance {
    @MainActor
    func apply(to application: NSApplication) {
        application.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

enum TimetableFile {
    static let importTypes: [UTType] = [.json, .html] + ["xls", "xlsx"].compactMap { UTType(filenameExtension: $0) }

    enum ImportResult: Sendable {
        case timetable(PlanPackage, ScheduleTerm?, [String], CampusTerm?)
        case worksheets(Data, filename: String, names: [String])
    }

    static func read(from url: URL, campusFilename: String? = nil) throws -> ImportResult {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var data = try file.read(upToCount: 4096) ?? Data()
        let prefix = data.dropFirst(data.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0)
        let first = prefix.first(where: { ![0x20, 0x09, 0x0D, 0x0A].contains($0) })
        let isJSON = campusFilename == nil && (url.pathExtension.lowercased() == "json" || first == 0x7B)
        // The JSON codec applies Android's text limit after UTF-8 decoding.
        let maxBytes = isJSON ? 30_000_003 : CampusSpreadsheet.maxBytes
        data.append(try file.read(upToCount: maxBytes + 1 - data.count) ?? Data())
        guard data.count <= maxBytes else { throw EditorError.oversizedFile }
        if isJSON { return .timetable(try PlanCodec.decode(data), nil, [], nil) }
        let filename = campusFilename ?? url.deletingPathExtension().lastPathComponent
        do {
            let campus = try CampusTimetableParser.parse(data, filename: filename)
            return .timetable(campus.plan, campus.suggestedTerm, campus.warnings, campus.sourceTerm)
        } catch CampusFileError.chooseWorksheet(let names) {
            return .worksheets(data, filename: filename, names: names)
        }
    }
}

private struct TimetableWindow: View {
    @Bindable var library: TimetableLibrary
    @Environment(\.scenePhase) private var phase
    @State private var removal: LibraryRemoval?
    @State private var visibility: NavigationSplitViewVisibility = .all
    @State private var narrowWindow = false
    @State private var restoreSidebar = false

    var body: some View {
        NavigationSplitView(columnVisibility: $visibility) {
            LibrarySidebar(library: library, removal: $removal)
                .navigationSplitViewColumnWidth(min: 188, ideal: 212, max: 310)
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        } detail: {
            workspace
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .textBackgroundColor).ignoresSafeArea())
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                .toolbar { WorkspaceToolbar(library: library, removal: $removal) }
        }
        .navigationSplitViewStyle(.balanced)
        .navigationTitle(library.active?.plan.name ?? "Crid Next")
        .inspector(isPresented: Binding(get: { library.inspected != nil },
                                        set: { if !$0 { library.inspected = nil; library.selectedMeeting = nil } })) {
            if let selected = library.inspected, let active = library.active,
               active.plan.courses.indices.contains(selected) {
                CourseInspector(library: library, timetable: active, index: selected)
                    .id(selected)
                    .disclosureGroupStyle(FullRowDisclosureStyle())
                    .inspectorColumnWidth(min: 264, ideal: 294, max: 420)
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width < 1024 } action: { narrowWindow = $0 }
        .onChange(of: narrowWindow && library.inspected != nil) { _, constrained in
            // Keep all seven days legible while inspecting at small window sizes.
            // Restore only a sidebar that was open before the inspector appeared.
            if constrained {
                restoreSidebar = visibility != .detailOnly
                if restoreSidebar { visibility = .detailOnly }
            } else if restoreSidebar {
                restoreSidebar = false
                visibility = .all
            }
        }
        .disabled(library.readingImport)
        .overlay {
            if library.readingImport {
                ProgressView("Importing Timetable…").padding(24)
                    .background(.regularMaterial, in: .rect(cornerRadius: 16))
            }
        }
        .fileImporter(isPresented: $library.showingImporter, allowedContentTypes: TimetableFile.importTypes) { result in
            switch result {
            case .success(let url): library.importTimetable(from: url)
            case .failure(let error): library.error = error.localizedDescription
            }
        }
        .sheet(item: $library.sheet) { sheet in
            editor(sheet).disclosureGroupStyle(FullRowDisclosureStyle())
        }
        .alert("Crid Next", isPresented: Binding(get: { library.error != nil }, set: { if !$0 { library.error = nil } })) {
            Button("OK") { library.error = nil }
        } message: {
            Text(library.error ?? "")
        }
        .confirmationDialog("Delete from this Mac?", isPresented: Binding(
            get: { removal != nil }, set: { if !$0 { removal = nil } }), titleVisibility: .visible, presenting: removal) { target in
            Button("Delete", role: .destructive) { library.remove(target) }
            Button("Cancel", role: .cancel) {}
        } message: { target in
            switch target {
            case .semester(let term, let plans):
                Text("“\(term.name)” and its \(plans.count) timetables will be removed.")
            case .plan(let plan):
                Text("“\(plan.name)” and its courses will be removed from this Mac.")
            }
        }
        .task { library.checkHolidays() }
        .task(id: library.activity.instant) { await library.waitForScheduleChange() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemClockDidChange)) { _ in library.refreshDay() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
            library.refreshDay()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in library.refreshDay() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in library.refreshDay() }
        .onChange(of: phase) { if phase == .active { library.refreshDay() } }
        .onReceive(NotificationCenter.default.publisher(for: .reminderOpened)) { note in
            if let date = note.userInfo?["date"] as? String, let id = note.userInfo?["timetable"] as? String {
                library.openReminder(date: date, plan: id)
            }
        }
        .dropDestination(for: URL.self, isEnabled: library.canChange) { urls, _ in
            if urls.count == 1, let first = urls.first, first.isFileURL { library.importTimetable(from: first) }
            else { library.error = String(crid: "Choose one local timetable at a time.") }
        }
        .onOpenURL(perform: openURL)
    }

    private func openURL(_ url: URL) {
        if url.isFileURL {
            if library.canChange { library.importTimetable(from: url) }
            else { library.error = String(crid: "Finish the current edit before opening another file.") }
            return
        }
        guard url.scheme == "crid-next-mac" else { return }
        switch url.host() {
        case "today":
            library.openToday()
            let parameters = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            let day = parameters?.first(where: { $0.name == "date" })?.value
            if let day, let calendar = library.engine?.calendar,
               let date = ScheduleDate.parse(day, calendar: calendar),
               !calendar.isDate(date, inSameDayAs: library.today) { library.go(to: date) }
        case "timetable": library.showToday()
        default: break
        }
    }

    @ViewBuilder private var workspace: some View {
        if let issue = library.storageIssue {
            ContentUnavailableView {
                Label("Timetables Unavailable", systemImage: "exclamationmark.folder")
            } description: { Text(issue) } actions: { Button("Try Again", action: library.load) }
        } else if let timetable = library.active, let engine = library.engine {
            switch library.page {
            case .week: WeekBoard(library: library, timetableID: timetable.id, engine: engine)
            case .agenda: AgendaView(library: library, engine: engine)
            case .courses, .pending: CourseBrowser(library: library, timetable: timetable)
            }
        } else {
            VStack(spacing: 10) {
                if library.index.terms.isEmpty {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable().scaledToFit().frame(width: 86, height: 86)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "calendar.badge.plus")
                        .font(.system(size: 36)).foregroundStyle(.secondary).accessibilityHidden(true)
                }
                Text(library.index.selectedTerm?.name ?? String(crid: "Your Timetables"))
                    .font(.title.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
                Text("Import a timetable or create one to get started.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { initialActions }.fixedSize()
                    VStack(spacing: 8) { initialActions }
                }
                .controlSize(.large)
                .padding(.top, 10)
            }
            .padding(24)
        }
    }

    @ViewBuilder private var initialActions: some View {
        Button("New Timetable…", action: library.createTimetable)
        Button("Import Timetable…") { library.showingImporter = true }
        Button("Import from Campus…") {
            library.sheet = .campus(exams: false)
        }
        .buttonStyle(.borderedProminent)
    }

    @ViewBuilder
    private func editor(_ editor: EditorSheet) -> some View {
        switch editor {
        case .setup(let timetable, _, let importing, let warnings, let origin):
            if importing { ImportReview(library: library, timetable: timetable, warnings: warnings, origin: origin) }
            else {
                TermEditor(library: library, semester: AcademicTerm(name: AcademicTerm.suggestedName(for: timetable.term),
                                                                   schedule: timetable.term), isNew: true, includePlan: true)
            }
        case .semester(let semester, let isNew):
            TermEditor(library: library, semester: semester, isNew: isNew)
        case .plan(let term, let original):
            PlanNameEditor(library: library, term: term, original: original)
        case .campus(let exams):
            CampusImportSheet(exams: exams, library: library)
        case .exams(let timetable, let warnings, let origin):
            ImportReview(library: library, timetable: timetable, warnings: warnings, origin: origin)
        case .worksheets(let data, let filename, let names, let examsOnly):
            WorksheetPicker(names: names) { name in
                try await library.importWorksheet(name, from: data, filename: filename, examsOnly: examsOnly)
            }
        case .course(let position):
            if let timetable = library.active {
                CourseEditor(in: timetable, at: position, activity: library.activity,
                             save: library.saveCourse, remove: library.removeCourse)
            }
        case .meeting(let position, let lesson):
            if let active = library.active, active.plan.courses.indices.contains(position) {
                let course = active.plan.courses[position]
                LessonEditor(lesson: lesson.map { course.lessons[$0] }, term: active.term, isExam: course.isExam) { entry in
                    var updated = course
                    if let lesson { updated.lessons[lesson] = entry }
                    else { updated.lessons.append(entry) }
                    try library.saveCourse(updated, at: position)
                } remove: {
                    if let lesson { try library.removeMeeting(course: position, lesson: lesson) }
                }
            }
        case .export:
            if let active = library.active { ExportSheet(library: library, timetable: active) }
        }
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
