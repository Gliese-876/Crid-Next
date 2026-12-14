import SwiftUI
import UniformTypeIdentifiers

struct WorksheetPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selected: String
    @State private var importing = false
    @State private var issue: String?
    let names: [String]
    let select: (String) async throws -> Void

    init(names: [String], select: @escaping (String) async throws -> Void) {
        self.names = names
        self.select = select
        _selected = State(initialValue: names.first ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Worksheet", selection: $selected) {
                    ForEach(names, id: \.self) { name in Text(verbatim: name).tag(name) }
                }
                .controlSize(.large)
                if importing { ProgressView().controlSize(.small) }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            EditorFooter(issue: issue, actionTitle: "Import") { dismiss() } commit: {
                issue = nil
                importing = true
            }
        }
        .frame(width: 420)
        .disabled(importing)
        .task(id: importing) {
            guard importing else { return }
            do { try await select(selected) }
            catch { issue = error.localizedDescription }
            importing = false
        }
    }
}

struct CampusImportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var choosingFile = false
    @State private var portal: CampusPortal?
    @State private var issue: String?
    @State private var importing = false

    @State var exams: Bool
    let importFile: (URL, Bool) -> Void
    let importTable: (TimetableFile.CampusSource, Bool) async throws -> Void
    let showError: (String) -> Void

    // Open the HTTPS form of the CAS link supplied by the Beijing portal.
    private let beijing = URL(string: "https://cas.bnu.edu.cn/cas/login?service=https%3A%2F%2Fss.bnu.edu.cn%2Fwww%2Fpublic%2Fhome%2Fcas-bnu")!
    private let zhuhai = URL(string: "https://jwxt.bnuzh.edu.cn/caslogin")!

    var body: some View {
        if let portal {
            CampusPortalView(portal: portal, close: { self.portal = nil }) { source in
                try await importTable(source, exams)
            }
        } else {
            options
        }
    }

    private var options: some View {
        VStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 16) {
                Label("Import from Campus", systemImage: "building.columns")
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Picker("Import", selection: $exams) {
                    Text("Timetable").tag(false)
                    Text("Exam Schedule").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Group {
                    if exams {
                        Text("Choose your campus and open the exam schedule. You can also copy the table with its header row and paste it here.")
                    } else {
                        Text("Sign in, then open the student timetable. Read the displayed table or export a spreadsheet for preview.")
                    }
                }
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 10) {
                        Button("Beijing Campus") { portal = CampusPortal(url: beijing, exams: exams) }
                        Button("Zhuhai Campus") { portal = CampusPortal(url: zhuhai, exams: exams) }
                        Menu("Open in Browser") {
                            Button("Beijing Campus") { openPortal(beijing) }
                            Button("Zhuhai Campus") { openPortal(zhuhai) }
                        }
                    }
                    .buttonStyle(.glass)
                }
                if exams {
                    Button("Paste Exam Table", systemImage: "doc.on.clipboard") {
                        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
                            issue = EditorError.missingExams.localizedDescription
                            return
                        }
                        importing = true
                        Task {
                            defer { importing = false }
                            do { try await importTable(.examTable(text), true) }
                            catch { issue = error.localizedDescription }
                        }
                    }
                }
                if let issue { EditorIssue(message: issue) }
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            EditorFooter(issue: nil, actionTitle: exams ? "Import Exam File…" : "Import Downloaded Timetable…") {
                dismiss()
            } commit: {
                choosingFile = true
            }
        }
        .frame(minWidth: 460, idealWidth: 520)
        .disabled(importing)
        .onChange(of: exams) { issue = nil }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: TimetableFile.importTypes) { result in
            switch result {
            case .success(let file): importFile(file, exams)
            case .failure(let error):
                dismiss()
                showError(error.localizedDescription)
            }
        }
        .fileDialogDefaultDirectory(FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first)
    }

    private func openPortal(_ url: URL) {
        openURL(url) { accepted in
            issue = accepted ? nil : String(localized: "The campus portal could not be opened in your browser.")
        }
    }
}

struct ExamReviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var issue: String?
    let timetable: SavedTimetable
    let addition: Result<ExamImport, Error>?
    let warnings: [String]
    let create: () -> Void
    let add: (ExamImport) throws -> Void

    private var target: ExamImport? { try? addition?.get() }

    var body: some View {
        Form {
            Section("Exam Schedule") {
                if let target {
                    if target.additions == 0 {
                        Text("These exams are already on “\(target.timetable.plan.name)”.")
                    } else {
                        Text("Add \(target.additions) exams to “\(target.timetable.plan.name)”. Existing classes will stay in place.")
                    }
                    Button("Save as a New Timetable…", action: create)
                } else if case .failure(let error) = addition {
                    EditorIssue(message: error.localizedDescription)
                    Text("You can save these exams in a separate timetable.").foregroundStyle(.secondary)
                }
                let notes = warnings + (target?.warnings ?? [])
                ForEach(notes.indices, id: \.self) { index in
                    Label(notes[index], systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                }
            }
            ForEach(timetable.plan.courses.indices, id: \.self) { index in
                let course = timetable.plan.courses[index]
                Section {
                    ForEach(course.lessons.indices, id: \.self) { position in
                        let exam = course.lessons[position]
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(exam.date ?? "")   \(exam.startTime ?? "")–\(exam.endTime ?? "")").monospacedDigit()
                            if !exam.location.isEmpty { Text(exam.location) }
                            if !exam.note.isEmpty { Text(exam.note).foregroundStyle(.secondary) }
                        }
                    }
                } header: {
                    HStack { ExamBadge(); Text(course.name) }
                }
            }
        }
        .formStyle(.grouped)
        .safeAreaBar(edge: .bottom, spacing: 0) {
            EditorFooter(issue: issue, actionTitle: actionTitle) {
                dismiss()
            } commit: {
                guard let target else { create(); return }
                do {
                    try add(target)
                    dismiss()
                } catch { issue = error.localizedDescription }
            }
        }
        .frame(width: 525, height: 500)
    }

    private var actionTitle: LocalizedStringKey {
        guard let target else { return "New Timetable…" }
        return target.additions == 0 ? "Show Exams" : "Import"
    }
}
