import SwiftUI

extension LibraryPage {
    var label: LocalizedStringKey {
        switch self {
        case .week: "Week"
        case .agenda: "Today"
        case .courses: "Courses"
        case .pending: "Unscheduled"
        }
    }
}

private enum SidebarMetrics {
    static let icon: CGFloat = 20
    static let gap: CGFloat = 8
    static let action: CGFloat = 24
    static let row: CGFloat = 28
    static let inset: CGFloat = 16
}

private struct SidebarIcon: View {
    let name: String

    private var opticalSize: CGFloat {
        switch name {
        case "sun.max": 17
        case "calendar": 16
        case "books.vertical": 17
        case "clock.badge.questionmark": 18
        case "plus": 14
        case "gearshape": 16
        default: 15
        }
    }

    var body: some View {
        Image(systemName: name)
            .resizable()
            .scaledToFit()
            .fontWeight(.medium)
            .frame(width: opticalSize, height: opticalSize)
            .frame(width: SidebarMetrics.icon, height: SidebarMetrics.icon)
            .accessibilityHidden(true)
    }
}

struct LibrarySidebar: View {
    @Bindable var library: TimetableLibrary
    @Binding var removal: LibraryRemoval?
    @State private var collapsed = Set<UUID>()

    var body: some View {
        List(selection: Binding<LibraryPage?>(get: { library.page }, set: { page in
            if let page {
                if page == .agenda { library.openToday() }
                else { library.page = page }
            }
        })) {
            ForEach(LibraryPage.allCases, id: \.self) { page in
                HStack(spacing: SidebarMetrics.gap) {
                    SidebarIcon(name: page.symbol)
                        .foregroundStyle(library.page == page ? AnyShapeStyle(.primary) : AnyShapeStyle(.tint))
                    Text(page.label).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: SidebarMetrics.row)
                .contentShape(Rectangle())
                .badge(page == .pending ? library.pendingCount : 0)
                .tag(page)
            }
            ForEach(library.index.terms) { term in
                let plans = library.index.plans(in: term.id)
                semesterRow(term, plans: plans)
                    .padding(.top, 10)
                    .selectionDisabled()
                if !collapsed.contains(term.id) {
                    if plans.isEmpty {
                        Button {
                            library.selectSemester(term.id)
                            library.sheet = .plan(term, nil)
                        } label: {
                            HStack(spacing: SidebarMetrics.gap) {
                                SidebarIcon(name: "plus")
                                Text("New Timetable…")
                            }
                            .frame(maxWidth: .infinity, minHeight: SidebarMetrics.row, alignment: .leading)
                            .contentShape(Rectangle()).foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain).selectionDisabled()
                    } else {
                        ForEach(plans) { plan in planRow(plan, in: term).selectionDisabled() }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .onChange(of: library.index.selectedSemesterID) { _, value in
            if let value { collapsed.remove(value) }
        }
        .safeAreaBar(edge: .bottom, spacing: 0) { sidebarActions }
    }

    private func semesterRow(_ term: AcademicTerm, plans: [TimetableReference]) -> some View {
        HStack(spacing: 4) {
            DisclosureRow(expanded: Binding(get: { !collapsed.contains(term.id) }, set: { expand in
                if expand { collapsed.remove(term.id) } else { collapsed.insert(term.id) }
            }), symbolWidth: SidebarMetrics.icon) {
                Text(term.name).font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(term.name)
            }
            Menu {
                Button("New Timetable…", systemImage: "plus") { library.sheet = .plan(term, nil) }
                Button("Edit Semester…", systemImage: "pencil") { library.sheet = .semester(term, false) }
                Divider()
                Button("Delete Semester…", systemImage: "trash", role: .destructive) {
                    removal = .semester(term, plans)
                }
            } label: {
                Image(systemName: "ellipsis").font(.body.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: SidebarMetrics.action, height: SidebarMetrics.action)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: SidebarMetrics.action, height: SidebarMetrics.action)
            .accessibilityLabel("Semester Options")
            .help("Semester Options")
        }
        .frame(minHeight: SidebarMetrics.row)
    }

    private func planRow(_ plan: TimetableReference, in term: AcademicTerm) -> some View {
        let selected = plan.id == library.index.activeID
        return Button {
            if selected { library.showToday() } else { library.select(plan.id) }
        } label: {
            HStack(spacing: SidebarMetrics.gap) {
                SidebarIcon(name: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                Text(plan.name).lineLimit(1).truncationMode(.middle)
                    .fontWeight(selected ? .medium : .regular)
                Spacer(minLength: 0)
            }
            .frame(minHeight: SidebarMetrics.row).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(plan.name)
        .contextMenu {
            Button("Rename Timetable…", systemImage: "pencil") { library.sheet = .plan(term, plan) }
            Button("New Timetable…", systemImage: "plus") { library.sheet = .plan(term, nil) }
            Button("Edit Semester…", systemImage: "calendar") { library.sheet = .semester(term, false) }
            Divider()
            Button("Delete Timetable…", systemImage: "trash", role: .destructive) { removal = .plan(plan) }
        }
    }

    private var sidebarActions: some View {
        HStack(spacing: 4) {
            Menu {
                Button("New Semester…", systemImage: "calendar.badge.plus", action: library.createSemester)
                Button("New Timetable…", systemImage: "plus", action: library.createTimetable)
                Divider()
                Button("Import Timetable…", systemImage: "square.and.arrow.down") { library.showingImporter = true }
                Button("Get BNU Timetable…", systemImage: "building.columns") { library.sheet = .campus(exams: false) }
            } label: {
                HStack(spacing: SidebarMetrics.gap) {
                    SidebarIcon(name: "plus")
                    Text("New")
                    Image(systemName: "chevron.down").font(.caption2).foregroundStyle(.secondary)
                }
                .frame(minHeight: SidebarMetrics.row)
                .contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .fixedSize().disabled(!library.canChange)
            Spacer()
            SettingsLink {
                SidebarIcon(name: "gearshape").frame(width: SidebarMetrics.action, height: SidebarMetrics.action)
            }
            .accessibilityLabel("App Settings…")
            .buttonStyle(.plain).help("App Settings…")
        }
        .padding(.horizontal, SidebarMetrics.inset).padding(.vertical, 10)
    }
}

struct WorkspaceToolbar: ToolbarContent {
    @Bindable var library: TimetableLibrary
    @Binding var removal: LibraryRemoval?
    @State private var choosingDate = false

    private var dates: Bool { library.page == .week || library.page == .agenda }
    private var selectedDate: Date { library.page == .week ? library.viewingDate : library.agendaDate ?? library.today }

    var body: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            if dates, let engine = library.engine {
                Button { choosingDate.toggle() } label: {
                    CalendarHeading(engine: engine, date: selectedDate, weekly: library.page == .week)
                }
                .buttonStyle(.plain)
                .help("Go to Date…")
                .popover(isPresented: $choosingDate) {
                    DatePicker("Go to Date", selection: Binding(get: { selectedDate }, set: { date in
                        library.go(to: date)
                        choosingDate = false
                    }), displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .environment(\.calendar, engine.calendar)
                    .labelsHidden()
                    .padding(12)
                }
            } else {
                Text(library.page.label).font(.headline).padding(.leading, MacMetrics.toolbarInset)
            }
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarSpacer(.flexible, placement: .primaryAction)
        if dates && library.active != nil {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { move(-1) } label: {
                    Label(library.page == .week ? "Previous Week" : "Previous Day", systemImage: "chevron.left")
                }.help(library.page == .week ? "Previous Week" : "Previous Day")
                Button("Today") {
                    if library.page == .week { library.showToday() } else { library.openToday() }
                }.help("Go to Today")
                Button { move(1) } label: {
                    Label(library.page == .week ? "Next Week" : "Next Day", systemImage: "chevron.right")
                }.help(library.page == .week ? "Next Week" : "Next Day")
            }
            ToolbarSpacer(.fixed, placement: .primaryAction)
        }
        if library.active != nil {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { library.sheet = .course(nil) } label: { Label("Add Course", systemImage: "plus") }
                    .help("Add Course")
                Button(action: library.exportTimetable) { Label("Export Timetable…", systemImage: "square.and.arrow.up") }
                    .disabled(!library.canExport).help("Export Timetable…")
            }
            ToolbarSpacer(.fixed, placement: .primaryAction)
        }
        ToolbarItem(placement: .primaryAction) {
            Menu("Timetable Actions", systemImage: "ellipsis") {
                Button("Import Timetable…", systemImage: "square.and.arrow.down") { library.showingImporter = true }
                Button("Get BNU Timetable…", systemImage: "building.columns") { library.sheet = .campus(exams: false) }
                Button("Import Exams…", systemImage: "doc.text") { library.sheet = .campus(exams: true) }
                if let term = library.index.selectedTerm {
                    Divider()
                    Button("Edit Semester…", systemImage: "calendar") { library.sheet = .semester(term, false) }
                    if let plan = library.index.active {
                        Button("Rename Timetable…", systemImage: "pencil") { library.sheet = .plan(term, plan) }
                        Button("Delete Timetable…", systemImage: "trash", role: .destructive) { removal = .plan(plan) }
                    }
                }
                Divider()
                SettingsLink { Label("App Settings…", systemImage: "gearshape") }
            }
            .menuIndicator(.hidden)
            .help("Timetable Actions")
        }
    }

    private func move(_ amount: Int) {
        if library.page == .week { library.moveWeek(by: amount) }
        else if let date = library.engine?.calendar.date(byAdding: .day, value: amount, to: selectedDate) { library.go(to: date) }
    }
}

private struct CalendarHeading: View {
    let engine: ScheduleEngine
    let date: Date
    let weekly: Bool

    var body: some View {
        let first = weekly ? engine.weekStart(containing: date) : date
        let last = engine.calendar.date(byAdding: .day, value: 6, to: first) ?? first
        let week = engine.weekNumber(on: first) ?? (weekly ? engine.weekNumber(on: last) : nil)
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                if weekly, let week { Text("Week \(week)") }
                else { Text(first, format: .dateTime.month(.wide).day().weekday(.abbreviated)) }
                Image(systemName: "chevron.down").font(.caption2).foregroundStyle(.secondary)
            }
            .font(.headline)
            Group {
                if weekly {
                    Text(first..<last, format: .interval.year().month(.abbreviated).day())
                } else if let week { Text("Week \(week)") }
                else { Text("Outside the Teaching Term") }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1).fixedSize().padding(.leading, MacMetrics.toolbarInset).contentShape(Rectangle())
    }
}
