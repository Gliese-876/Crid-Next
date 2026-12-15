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
    @State private var choosingFile = false
    @State private var issue: String?
    @State private var portal: CampusPortal?
    @State private var importing = false

    @State var exams: Bool
    let library: TimetableLibrary

    // Open the HTTPS form of the CAS link supplied by the Beijing portal.
    private let beijing = URL(string: "https://cas.bnu.edu.cn/cas/login?service=https%3A%2F%2Fss.bnu.edu.cn%2Fwww%2Fpublic%2Fhome%2Fcas-bnu")!
    private let zhuhai = URL(string: "https://jwxt.bnuzh.edu.cn/caslogin")!

    var body: some View {
        if let portal {
            CampusPortalView(portal: portal, exams: exams, library: library) { self.portal = nil }
        } else {
            options
        }
    }

    private var options: some View {
        VStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(spacing: 10) {
                    Image(systemName: "building.columns")
                        .font(.system(size: 30, weight: .medium))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text("Import from Campus")
                        .font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                }
                .frame(maxWidth: .infinity)
                Picker("Import", selection: $exams) {
                    Text("Timetable").tag(false)
                    Text("Exam Schedule").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: .infinity)
                Group {
                    if exams {
                        Text("Choose your campus and open the exam schedule. You can also copy the table with its header row and paste it here.")
                    } else {
                        Text("Choose your campus and sign in. Export your timetable as a list or weekly grid to preview it here.")
                    }
                }
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 10) {
                        Button("Beijing Campus") { portal = CampusPortal(url: beijing) }
                        Button("Zhuhai Campus") { portal = CampusPortal(url: zhuhai) }
                    }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                }
                .frame(maxWidth: .infinity)
                if exams {
                    Button("Paste Exam Table", systemImage: "doc.on.clipboard") {
                        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
                            issue = EditorError.missingExams.localizedDescription
                            return
                        }
                        importing = true
                        Task {
                            defer { importing = false }
                            do { try await library.importExamTable(text) }
                            catch { issue = error.localizedDescription }
                        }
                    }
                    .frame(maxWidth: .infinity)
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
        .frame(width: 465)
        .disabled(importing)
        .onChange(of: exams) { issue = nil }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: TimetableFile.importTypes) { result in
            switch result {
            case .success(let file): library.importTimetable(from: file, examsOnly: exams)
            case .failure(let error):
                dismiss()
                library.error = error.localizedDescription
            }
        }
        .fileDialogDefaultDirectory(FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first)
    }
}
