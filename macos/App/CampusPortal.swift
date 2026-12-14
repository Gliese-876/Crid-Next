import SwiftUI
import WebKit

@MainActor
@Observable
final class CampusPortal: NSObject, WKNavigationDelegate, WKDownloadDelegate {
    let view: WKWebView
    let entry: URL
    var host: String
    var loading = true
    var issue: String?
    private(set) var download: WKDownload?
    @ObservationIgnored private var destination: CampusExport?
    var received: CampusExport?

    init(url: URL) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        view = WKWebView(frame: .zero, configuration: configuration)
        host = url.host ?? ""
        entry = url
        super.init()
        view.navigationDelegate = self
        view.allowsBackForwardNavigationGestures = true
        start()
    }

    func start() {
        view.load(URLRequest(url: entry))
    }

    private static func trusted(_ url: URL?) -> Bool {
        guard let url, let domain = url.host?.lowercased(),
              url.scheme == "https", url.port == nil || url.port == 443,
              url.user == nil, url.password == nil else { return false }
        return ["bnu.edu.cn", "bnuzh.edu.cn"].contains { domain == $0 || domain.hasSuffix("." + $0) }
    }

    private static func trustedExport(_ url: URL?) -> Bool {
        guard let url else { return false }
        if url.scheme == "blob" {
            return trusted(URL(string: String(url.absoluteString.dropFirst("blob:".count))))
        }
        return trusted(url)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        if action.request.url?.absoluteString == "about:blank", action.targetFrame?.isMainFrame == false {
            decisionHandler(.allow)
            return
        }
        if action.shouldPerformDownload, Self.trustedExport(action.request.url) {
            decisionHandler(.download)
            return
        }
        guard Self.trusted(action.request.url) else {
            if action.targetFrame?.isMainFrame != false { issue = String(localized: "This link is outside the campus portal.") }
            decisionHandler(.cancel)
            return
        }
        if action.targetFrame == nil {
            decisionHandler(.cancel)
            webView.load(action.request)
        } else {
            decisionHandler(.allow)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigation: WKNavigationResponse,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void) {
        let response = navigation.response
        if !navigation.isForMainFrame, response.url?.absoluteString == "about:blank" {
            decisionHandler(.allow)
            return
        }
        guard Self.trusted(response.url) else {
            if navigation.isForMainFrame { issue = String(localized: "This link is outside the campus portal.") }
            decisionHandler(.cancel)
            return
        }
        // Some exports are HTML tables served inline under an Excel filename.
        let disposition = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition") ?? ""
        let suffix = response.suggestedFilename.map { ($0 as NSString).pathExtension.lowercased() } ?? ""
        let spreadsheet = ["application/vnd.ms-excel", "application/x-excel",
                           "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"]
        if disposition.lowercased().hasPrefix("attachment") || ["xls", "xlsx"].contains(suffix) ||
            spreadsheet.contains(response.mimeType ?? "") || !navigation.canShowMIMEType {
            decisionHandler(.download)
        } else {
            decisionHandler(.allow)
        }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        issue = nil
        loading = true
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        host = webView.url?.host ?? ""
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loading = false
        if (error as? URLError)?.code != .cancelled, download == nil, received == nil, issue == nil {
            issue = String(localized: "The campus portal could not load. Reload the page or open it in your browser.")
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        self.webView(webView, didFailProvisionalNavigation: navigation, withError: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loading = false
        issue = String(localized: "The campus portal could not load. Reload the page or open it in your browser.")
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        begin(download)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        begin(download)
    }

    private func begin(_ transfer: WKDownload) {
        guard download == nil, received == nil else { transfer.cancel(nil); return }
        loading = false
        issue = nil
        download = transfer
        transfer.delegate = self
    }

    func download(_ download: WKDownload, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                  decisionHandler: @escaping @MainActor @Sendable (WKDownload.RedirectPolicy) -> Void) {
        decisionHandler(download === self.download && Self.trusted(request.url) ? .allow : .cancel)
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
                  completionHandler: @escaping @MainActor @Sendable (URL?) -> Void) {
        guard download === self.download else { completionHandler(nil); return }
        do {
            guard Self.trustedExport(response.url) else { throw CampusFileError.unsupported }
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw CampusFileError.unsupported
            }
            guard response.expectedContentLength <= CampusSpreadsheet.maxBytes else { throw CampusFileError.oversized }
            let file = try CampusExport(suggestedFilename: suggestedFilename)
            destination = file
            completionHandler(file.url)
        } catch {
            self.download = nil
            issue = error.localizedDescription
            completionHandler(nil)
        }
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard download === self.download else { return }
        received = destination
        destination = nil
        self.download = nil
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        guard download === self.download else { return }
        destination = nil
        self.download = nil
        issue = String(localized: "The download did not finish. Export the file again.")
    }

    func cancelDownload() {
        guard let transfer = download else { return }
        download = nil
        // Keep the private directory alive until WebKit has closed its partial file.
        transfer.cancel { [destination] _ in _ = destination }
        destination = nil
    }

    func examTable() async -> String? {
        let page = view.url
        let result = try? await view.evaluateJavaScript(Self.tableScript, in: nil, contentWorld: .defaultClient)
        guard !Task.isCancelled, !loading, page == view.url else { return nil }
        guard let text = result as? String, !text.isEmpty else {
            issue = String(localized: "No exam table is visible. Search for your exams and try again.")
            return nil
        }
        issue = nil
        return text
    }

    // Only return text from recognised exam columns. Keep navigation, sign-in forms and unrelated tables in WebKit.
    static let tableScript = #"""
    (() => {
        if (!["https://jwxt.bnuzh.edu.cn", "https://ss.bnu.edu.cn", "https://zyfw.prsc.bnu.edu.cn", "https://zyfw.bnu.edu.cn"].includes(location.origin)) return "";
        const courses = new Set("课程 课程名 课程名称 考试科目 考试科目名称 考试课程 考试课程名称 课程代码及名称 [课程号]课程名 [课程号]课程名称 [课程代码]课程名 [课程代码]课程名称".split(" "));
        const times = new Set("考试日期 考试时间 考试时段 考试时间段 考试日期时间 考试日期及时间 考试起止时间 考试开始时间 开考时间".split(" "));
        const details = "考试轮次名称 课程代码 课程号 课程编号 学分 类别 考核方式 考试方式 考试类型 日期 时间 时间段 考试结束时间 开始时间 结束时间 考试地点 考场 考场名称 考场地点 考试教室 校区 考试校区 教学楼 座位号 座号 考试座位号 考场座位号";
        const columns = new Set([...courses, ...times, ...details.split(" ")]);
        const visible = node => {
            const box = node.getBoundingClientRect();
            return box.width > 0 && box.height > 0 && !node.closest('[hidden],[aria-hidden="true"]') &&
                node.ownerDocument.defaultView.getComputedStyle(node).visibility === "visible";
        };
        const selector = location.hostname === "jwxt.bnuzh.edu.cn" ? "table#keywords" : "table";
        const pages = [document];
        for (let i = 0; i < pages.length && i < 32; i++) {
            const page = pages[i];
            for (const frame of page.querySelectorAll("iframe,frame")) {
                if (pages.length >= 32) break;
                if (!visible(frame)) continue;
                try {
                    const child = frame.contentDocument;
                    if (child && child.defaultView.origin === location.origin && !pages.includes(child)) pages.push(child);
                } catch {}
            }
            for (const table of page.querySelectorAll(selector)) {
                if (!visible(table) || table.rows.length > 4096) continue;
                let fields = [], lines = [], length = 0;
                for (const row of table.rows) {
                    if (!fields.length) {
                        if (!row.querySelector("th") && row.rowIndex > 8) break;
                        if (row.cells.length > 128) break;
                        const labels = Array.from(row.cells, c => c.innerText.replace(/\s/g, "").replace(/[：:]$/, ""));
                        if (!labels.some(l => courses.has(l)) || !labels.some(l => times.has(l))) continue;
                        fields = labels.map((label, column) => ({label, column})).filter(f => columns.has(f.label));
                        lines.push(fields.map(f => f.label).join("\t"));
                        continue;
                    }
                    if (!visible(row) || row.cells.length < 2) continue;
                    const cells = fields.map(({column}) => {
                        const cell = row.cells[column];
                        if (!cell || !visible(cell) || cell.querySelector("input,textarea,select,table")) return "";
                        return cell.innerText.replace(/[\t\r\n]+/g, " ").trim();
                    });
                    if (!cells.some(Boolean) || cells.every((value, idx) => value === fields[idx].label)) continue;
                    const line = cells.join("\t");
                    length += line.length;
                    if (length > 1000000 || lines.length > 3000) return "";
                    lines.push(line);
                }
                if (lines.length > 1) return lines.join("\n");
            }
        }
        return "";
    })()
    """#
}

// The server-supplied name is only a title suggestion. Never let it choose a path on this Mac.
final class CampusExport: Sendable {
    let url: URL
    let title: String

    init(suggestedFilename: String) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "CridExport-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        url = folder.appending(path: "export")
        title = URL(filePath: suggestedFilename, directoryHint: .notDirectory).deletingPathExtension().lastPathComponent
    }

    deinit { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
}

struct CampusPortalView: View {
    let portal: CampusPortal
    let exams: Bool
    let library: TimetableLibrary
    let close: () -> Void
    @State private var importing = false

    private var busy: Bool { importing || portal.download != nil || portal.received != nil }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Back", systemImage: "chevron.left", action: close).keyboardShortcut(.cancelAction)
                Button("Reload", systemImage: "arrow.clockwise") {
                    if portal.view.reload() == nil { portal.start() }
                }
                .labelStyle(.iconOnly)
                .disabled(busy)
                Label(portal.host, systemImage: "lock").lineLimit(1).foregroundStyle(.secondary)
                if portal.loading || busy { ProgressView().controlSize(.small) }
                Spacer()
                Button("Open in Browser", systemImage: "safari", action: openInBrowser)
                    .disabled(busy)
                if exams {
                    Button("Import Exams from This Page") { importing = true }
                    .buttonStyle(.glassProminent)
                    .disabled(portal.loading || busy)
                }
            }
            .controlSize(.large)
            .padding(12)
            Group {
                if portal.download != nil {
                    HStack {
                        Text("Downloading…")
                        Button("Cancel", action: portal.cancelDownload)
                    }
                } else if let issue = portal.issue {
                    EditorIssue(message: issue)
                } else if !exams {
                    Text("Open your student timetable, select the term and export the list or weekly grid. A preview will appear here.")
                } else if portal.entry.host == "jwxt.bnuzh.edu.cn" {
                    Text("Open Student Apps › Exam Schedule › Exam Schedule Table, then choose Search.")
                } else {
                    Text("Open Student Apps › Exam Schedule. If a separate sign-in page appears, sign in to view your exams.")
                }
            }
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
            PortalWebView(view: portal.view)
        }
        .frame(width: 880, height: 564)
        .task(id: importing) {
            guard importing else { return }
            defer { importing = false }
            guard let text = await portal.examTable() else { return }
            do { try await library.importExamTable(text) }
            catch is CancellationError { return }
            catch { portal.issue = error.localizedDescription }
        }
        .task(id: portal.download) {
            guard let download = portal.download else { return }
            // WebKit can start a transfer before the server specifies its size.
            while !Task.isCancelled, portal.download === download {
                if download.progress.completedUnitCount > CampusSpreadsheet.maxBytes {
                    portal.cancelDownload()
                    portal.issue = CampusFileError.oversized.localizedDescription
                    return
                }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
        .task(id: portal.received?.url) {
            guard let file = portal.received else { return }
            defer { portal.received = nil }
            do {
                try await library.readImport(from: file.url, examsOnly: exams, campusFilename: file.title)
            } catch is CancellationError {
                return
            } catch {
                portal.issue = error.localizedDescription
            }
        }
        .onDisappear {
            portal.view.navigationDelegate = nil
            portal.view.stopLoading()
            portal.cancelDownload()
        }
    }

    private func openInBrowser() {
        // Open a fresh login page, never a URL containing a session ticket.
        if NSWorkspace.shared.open(portal.entry) {
            close()
        } else {
            portal.issue = String(localized: "The campus portal could not be opened in your browser.")
        }
    }

    private struct PortalWebView: NSViewRepresentable {
        let view: WKWebView
        func makeNSView(context: Context) -> WKWebView { view }
        func updateNSView(_ view: WKWebView, context: Context) {}
    }
}
