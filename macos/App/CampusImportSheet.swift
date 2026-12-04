import SwiftUI
import UniformTypeIdentifiers

struct CampusImportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var choosingFile = false
    @State private var issue: String?

    let importFile: (URL) -> Void
    let showError: (String) -> Void

    private let beijing = URL(string: "https://ss.bnu.edu.cn/")!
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
