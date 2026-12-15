import AppKit
import SwiftUI
import UniformTypeIdentifiers

private enum ExportFormat: String, CaseIterable { case pdf, png, data }

private struct ExportOptions: Equatable {
    var format = ExportFormat.pdf
    var scope = ExportScope.week
    var from: Date
    var through: Date
    var scale = 2
    var selected: Set<UUID> = []
    var plans: [UUID: UUID] = [:]
}

struct ExportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @AppStorage("showOtherWeeks") private var otherWeeks = true
    let library: TimetableLibrary
    let timetable: SavedTimetable
    private let calendar: Calendar
    private let first: Date
    private let last: Date
    @State private var options: ExportOptions
    @State private var units: [ExportUnit] = []
    @State private var page = 0
    @State private var image: CGImage?
    @State private var zoom = 1.0
    @State private var error: String?
    @State private var prepared: ExportOptions?
    @State private var writing: Task<Void, Never>?
    @State private var output: [URL] = []
    @State private var generation = UUID()

    init(library: TimetableLibrary, timetable: SavedTimetable) {
        self.library = library
        self.timetable = timetable
        let calendar = ScheduleDate.calendar(in: .current, weekStartsSunday: timetable.term.weekStartsSunday)
        self.calendar = calendar
        let a = ScheduleDate.parse(timetable.term.startDate, calendar: calendar) ?? .now
        let b = ScheduleDate.parse(timetable.term.endDate, calendar: calendar) ?? a
        first = a
        last = max(a, b)
        let focus = min(last, max(a, calendar.startOfDay(for: library.viewingDate)))
        var initial = ExportOptions(from: focus, through: focus)
        if let term = library.index.selectedTerm {
            initial.selected = [term.id]
            initial.plans[term.id] = timetable.id
        }
        _options = State(initialValue: initial)
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: "Export Timetable")
            HSplitView {
                preview.frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
                Form {
                    Section {
                        Picker("Format", selection: $options.format) {
                            Text(verbatim: "PDF").tag(ExportFormat.pdf)
                            Text(verbatim: "PNG").tag(ExportFormat.png)
                            Text("Timetable Data").tag(ExportFormat.data)
                        }
                        .pickerStyle(.segmented)
                        if options.format != .data {
                            Picker("Layout", selection: $options.scope) {
                                Text("Day").tag(ExportScope.day)
                                Text("Week View").tag(ExportScope.week)
                                Text("Month").tag(ExportScope.month)
                                Text("Semester").tag(ExportScope.semester)
                            }
                            if options.format == .png {
                                Picker("Resolution", selection: $options.scale) {
                                    ForEach(1...3, id: \.self) { value in Text(verbatim: "\(value)×").tag(value) }
                                }.pickerStyle(.segmented)
                            }
                        }
                    }
                    if options.format == .data {
                        Section {
                            Text("The timetable includes courses, meetings and notes. Record semester dates and period times separately.")
                        }
                    } else if options.scope == .semester {
                        semesterPicker
                    } else {
                        rangePicker
                    }
                    if options.format != .data {
                        Section {
                            Text("Timetable images and PDFs include rooms and teachers. They omit seat numbers and notes.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    if let error { EditorIssue(message: error) }
                }
                .formStyle(.grouped)
                .frame(minWidth: 338, idealWidth: 365, maxWidth: 430)
                .disabled(writing != nil)
            }
            .padding(.top, 12)
            footer
        }
        .frame(minWidth: 740, idealWidth: 880, minHeight: 485, idealHeight: 570)
        .interactiveDismissDisabled(writing != nil)
        .task(id: options) { await prepare() }
        .task(id: generation) { await drawPreview() }
        .onChange(of: page) { generation = UUID() }
        .onChange(of: scheme) { generation = UUID() }
        .onChange(of: otherWeeks) { prepared = nil; Task { await prepare() } }
        .onDisappear { writing?.cancel() }
    }

    private var rangePicker: some View {
        Section("Range") {
            if options.scope == .week {
                weekPicker("First Week", date: $options.from, start: true)
                weekPicker("Last Week", date: $options.through, start: false)
            } else if options.scope == .month {
                monthPicker("First Month", date: $options.from, start: true)
                monthPicker("Last Month", date: $options.through, start: false)
            } else {
                DatePicker("Start Date", selection: $options.from, in: first...options.through, displayedComponents: .date)
                DatePicker("End Date", selection: $options.through, in: options.from...last, displayedComponents: .date)
            }
        }
    }

    private func weekPicker(_ title: LocalizedStringKey, date: Binding<Date>, start: Bool) -> some View {
        let value = Binding(get: { ScheduleDate.weekNumber(from: first, to: date.wrappedValue, calendar: calendar) },
                            set: { (number: Int) in
            let anchor = ScheduleDate.weekStart(containing: first, calendar: calendar)
            let chosen = calendar.date(byAdding: .day, value: 7 * (number - 1), to: anchor) ?? first
            date.wrappedValue = max(first, min(last, chosen))
            alignRange(start: start)
        })
        return Picker(title, selection: value) {
            ForEach(1...max(1, timetable.term.weekCount), id: \.self) { week in Text("Week \(week)").tag(week) }
        }
    }

    private func monthPicker(_ title: LocalizedStringKey, date: Binding<Date>, start: Bool) -> some View {
        let months = (0..<25).compactMap { offset -> Date? in
            guard let base = calendar.dateInterval(of: .month, for: first)?.start,
                  let month = calendar.date(byAdding: .month, value: offset, to: base), month <= last else { return nil }
            return month
        }
        return Picker(title, selection: Binding(get: { calendar.dateInterval(of: .month, for: date.wrappedValue)?.start ?? first },
            set: { (month: Date) in date.wrappedValue = max(first, month); alignRange(start: start) })) {
            ForEach(months, id: \.self) { month in Text(month, format: .dateTime.year().month(.wide)).tag(month) }
        }
    }

    private func alignRange(start: Bool) {
        if options.from > options.through {
            if start { options.through = options.from } else { options.from = options.through }
        }
    }

    private var semesterPicker: some View {
        Section("Semesters") {
            ForEach(library.index.terms.sorted { $0.schedule.startDate < $1.schedule.startDate }) { term in
                let choices = library.index.plans(in: term.id)
                Toggle(term.name, isOn: Binding(get: { options.selected.contains(term.id) }, set: { selected in
                    if selected { options.selected.insert(term.id) } else { options.selected.remove(term.id) }
                })).disabled(choices.isEmpty)
                if options.selected.contains(term.id) {
                    Picker("Timetable", selection: Binding(get: { options.plans[term.id] ?? choices.first?.id },
                        set: { options.plans[term.id] = $0 })) {
                        ForEach(choices) { plan in Text(plan.name).tag(Optional(plan.id)) }
                    }
                }
            }
        }
    }

    @ViewBuilder private var preview: some View {
        if options.format == .data {
            VStack(spacing: 12) {
                Image(systemName: "doc.text").font(.system(size: 54)).foregroundStyle(.tint)
                Text(timetable.plan.name).font(.title3.weight(.medium))
                Text("\(timetable.plan.courses.count) courses · \(timetable.plan.courses.reduce(0) { $0 + $1.lessons.count }) meetings")
                    .foregroundStyle(.secondary)
            }
            .padding(24)
        } else if let image {
            VStack {
                GeometryReader { proxy in
                    let scale = min((proxy.size.width - 32) / CGFloat(image.width), (proxy.size.height - 32) / CGFloat(image.height)) * zoom
                    ScrollView([.horizontal, .vertical]) {
                        Image(decorative: image, scale: 1)
                            .resizable().interpolation(.high)
                            .frame(width: max(1, CGFloat(image.width) * scale), height: max(1, CGFloat(image.height) * scale))
                            .shadow(color: .black.opacity(0.15), radius: 7, y: 2)
                            .padding(16)
                            .frame(minWidth: proxy.size.width, minHeight: proxy.size.height)
                            .onTapGesture(count: 2) { zoom = zoom == 1 ? 2.5 : 1 }
                    }.scrollBounceBehavior(.basedOnSize).id(page)
                }
                HStack {
                    Button("Previous Page", systemImage: "chevron.left") { page -= 1 }.disabled(page == 0)
                    Text(verbatim: "\(page + 1) / \(units.count)").monospacedDigit()
                    Button("Next Page", systemImage: "chevron.right") { page += 1 }.disabled(page + 1 >= units.count)
                    Spacer()
                    Button("Zoom Out", systemImage: "minus.magnifyingglass") { zoom = max(1, zoom / 1.5) }.disabled(zoom <= 1)
                    Button("Actual Size", systemImage: "arrow.down.right.and.arrow.up.left") { zoom = 1 }
                    Button("Zoom In", systemImage: "plus.magnifyingglass") { zoom = min(6, zoom * 1.5) }.disabled(zoom >= 6)
                }
                .labelStyle(.iconOnly).padding(.horizontal, 20).padding(.bottom, 8)
            }
        } else if error == nil { ProgressView() }
        else { Image(systemName: "doc").font(.largeTitle).foregroundStyle(.tertiary) }
    }

    private var footer: some View {
        HStack {
            if writing != nil { ProgressView().controlSize(.small); Text("Saving…") }
            else if !output.isEmpty {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(output) }
                ShareLink(items: output) { Label("Share", systemImage: "square.and.arrow.up") }
            }
            Spacer()
            Button(writing != nil || output.isEmpty ? "Cancel" : "Done") {
                if let writing { writing.cancel() } else { dismiss() }
            }.keyboardShortcut(.cancelAction)
            Button("Save…", action: save)
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                .disabled(prepared != options || writing != nil)
        }
        .controlSize(.large).padding(.horizontal, 20).padding(.vertical, 14)
    }

    private func prepare() async {
        output = []
        image = nil
        prepared = nil
        error = nil
        units = []
        page = 0
        zoom = 1
        let request = options
        if request.format == .data { prepared = request; return }
        do {
            let stored = try library.openStorage()
            let index = library.index
            let base = timetable
            let include = otherWeeks
            let asOf = library.today
            let pages = try await Task.detached(priority: .userInitiated) {
                var result: [ExportUnit] = []
                let selected = request.scope == .semester ? index.terms.filter { request.selected.contains($0.id) }
                    .sorted { $0.schedule.startDate < $1.schedule.startDate } : [index.selectedTerm].compactMap { $0 }
                for term in selected {
                    let plans = index.plans(in: term.id)
                    let item: SavedTimetable
                    if request.scope == .semester {
                        let id = request.plans[term.id] ?? plans.first?.id
                        guard let plan = plans.first(where: { $0.id == id }) else { throw ExportFailure.empty }
                        item = try stored.load(plan)
                    } else { item = base }
                    result += try ExportUnit.pages(scope: request.scope, from: request.from, through: request.through,
                        semesterName: term.name, timetable: item, holidays: index.holidays, otherWeeks: include, asOf: asOf)
                    guard result.count <= 750 else { throw ExportFailure.dates }
                }
                guard !result.isEmpty else { throw ExportFailure.empty }
                return result
            }.value
            try Task.checkCancellation()
            guard request == options else { return }
            units = pages
            prepared = request
            generation = UUID()
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }

    private func drawPreview() async {
        guard prepared == options, units.indices.contains(page) else { return }
        let unit = units[page], number = page, count = units.count
        let dark = scheme == .dark
        let key = generation
        let symbol = TimetablePage.examSymbol()
        let work = Task.detached(priority: .userInitiated) {
            let layout = try TimetablePage(unit: unit, index: number, count: count, dark: dark)
            return try layout.preview(maximum: 2100, symbol: symbol)
        }
        do {
            let rendered = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
            if !Task.isCancelled && key == generation { image = rendered }
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }

    private func save() {
        let request = options
        let multiple = request.format == .png && units.count > 1
        let panel: NSSavePanel
        if multiple {
            let directory = NSOpenPanel()
            directory.canChooseDirectories = true
            directory.canChooseFiles = false
            directory.allowsMultipleSelection = false
            directory.canCreateDirectories = true
            panel = directory
        } else {
            panel = NSSavePanel()
            panel.allowedContentTypes = [request.format == .pdf ? .pdf : request.format == .png ? .png : .json]
            panel.nameFieldStringValue = String(timetable.plan.name.replacingOccurrences(of: "/", with: "-").prefix(80))
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let plan = timetable.plan
        let pages = units
        let symbol = TimetablePage.examSymbol()
        let night = scheme == .dark
        error = nil
        output = []
        writing = Task {
            defer { writing = nil }
            let work = Task.detached(priority: .userInitiated) {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                switch request.format {
                case .data:
                    let bytes = try PlanCodec.encode(plan)
                    try Task.checkCancellation()
                    try bytes.write(to: url, options: .atomic)
                    return [url]
                case .pdf:
                    try TimetablePage.writePDF(pages, dark: night, to: url, symbol: symbol)
                    return [url]
                case .png:
                    return try TimetablePage.writeImages(pages, dark: night, scale: request.scale, to: url, symbol: symbol)
                }
            }
            do { output = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() } }
            catch is CancellationError {} catch { self.error = error.localizedDescription }
        }
    }
}
