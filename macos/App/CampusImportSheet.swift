import SwiftUI
import UniformTypeIdentifiers

struct WorksheetPicker: View {
    @Environment(\.dismiss) private var dismiss
    @ViewState private var selected: String
    @ViewState private var importing = false
    @ViewState private var issue: String?
    let names: [String]
    let select: (String) async throws -> Void

    init(names: [String], select: @escaping (String) async throws -> Void) {
        self.names = names
        self.select = select
        _selected = State(initialValue: names.first ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Worksheet", selection: $selected) {
                ForEach(names, id: \.self) { name in Text(verbatim: name).tag(name) }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            EditorFooter(issue: issue, actionTitle: "Import") { dismiss() } commit: {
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
    @ViewState private var choosingFile = false
    @ViewState private var issue: String?

    let importFile: (URL) -> Void
    let showError: (String) -> Void

    // Open the HTTPS form of the CAS link supplied by the Beijing portal.
    private let beijing = URL(string: "https://cas.bnu.edu.cn/cas/login?service=https%3A%2F%2Fss.bnu.edu.cn%2Fwww%2Fpublic%2Fhome%2Fcas-bnu")!
    private let zhuhai = URL(string: "https://jwxt.bnuzh.edu.cn/caslogin")!

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("Get BNU Timetable", systemImage: "building.columns")
                .font(.title2.weight(.semibold))
            Text("Sign in to your campus portal in the browser. Export the student timetable as a list or weekly grid.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("Beijing Campus") { openPortal(beijing) }
                Button("Zhuhai Campus") { openPortal(zhuhai) }
            }
            .buttonStyle(.glass)
            if let issue {
                Text(issue).foregroundStyle(.red).font(.callout)
            }
            Divider()
            HStack {
                Button("Cancel", action: dismiss.callAsFunction).keyboardShortcut(.cancelAction)
                Spacer()
                Button("Import Downloaded Timetable…") { choosingFile = true }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 465)
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: TimetableFile.importTypes) { result in
            switch result {
            case .success(let file): importFile(file)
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
