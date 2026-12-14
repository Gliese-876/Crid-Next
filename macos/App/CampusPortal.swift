import SwiftUI
import WebKit

@MainActor
@Observable
final class CampusPortal: NSObject, WKNavigationDelegate, WKDownloadDelegate {
    let view: WKWebView
    let zhuhai: Bool
    var host: String
    var loading = true
    var issue: String?

    let exams: Bool
    private(set) var downloaded: URL?
    private(set) var transfer: WKDownload?
    @ObservationIgnored private var destination: URL?
    @ObservationIgnored private var observation: NSKeyValueObservation?

    init(url: URL, exams: Bool) {
        self.exams = exams
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        view = WKWebView(frame: .zero, configuration: configuration)
        host = url.host ?? ""
        zhuhai = url.host == "jwxt.bnuzh.edu.cn"
        super.init()
        view.navigationDelegate = self
        view.load(URLRequest(url: url))
    }

    static func allows(_ url: URL?) -> Bool {
        guard let url, let domain = url.host?.lowercased(), url.scheme == "https",
              url.port == nil || url.port == 443, url.user == nil, url.password == nil else { return false }
        return ["bnu.edu.cn", "bnuzh.edu.cn"].contains { domain == $0 || domain.hasSuffix("." + $0) }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        if action.request.url?.absoluteString == "about:blank", action.targetFrame?.isMainFrame == false {
            decisionHandler(.allow)
            return
        }
        guard Self.allows(action.request.url) else {
            if action.targetFrame?.isMainFrame != false { issue = String(localized: "Open the university portal over HTTPS to continue.") }
            decisionHandler(.cancel)
            return
        }
        if action.shouldPerformDownload {
            decisionHandler(.download)
        } else if action.targetFrame == nil {
            decisionHandler(.cancel)
            webView.load(action.request)
        } else {
            decisionHandler(.allow)
        }
    }

    static func isExport(_ response: URLResponse) -> Bool {
        let ext = ((response.suggestedFilename ?? "") as NSString).pathExtension.lowercased()
        let type = response.mimeType?.lowercased() ?? ""
        return ["xls", "xlsx"].contains(ext) || type == "application/vnd.ms-excel" ||
            type == "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" ||
            (["htm", "html"].contains(ext) && (response as? HTTPURLResponse)?
                .value(forHTTPHeaderField: "Content-Disposition")?.lowercased().contains("attachment") == true)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void) {
        let response = navigationResponse.response
        if !Self.allows(response.url) {
            decisionHandler(.cancel)
        } else if Self.isExport(response) {
            decisionHandler(.download)
        } else {
            decisionHandler(navigationResponse.canShowMIMEType ? .allow : .cancel)
        }
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        begin(download)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        begin(download)
    }

    private func begin(_ download: WKDownload) {
        loading = false
        guard transfer == nil, destination == nil else { download.cancel(nil); return }
        transfer = download
        download.delegate = self
    }

    func download(_ download: WKDownload, willPerformHTTPRedirection response: HTTPURLResponse,
                  newRequest request: URLRequest, decisionHandler: @escaping @MainActor @Sendable (WKDownload.RedirectPolicy) -> Void) {
        decisionHandler(Self.allows(request.url) ? .allow : .cancel)
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
                  completionHandler: @escaping @MainActor @Sendable (URL?) -> Void) {
        guard transfer === download, Self.allows(response.url), Self.isExport(response),
              response.expectedContentLength <= CampusSpreadsheet.maxBytes else {
            completionHandler(nil)
            failDownload()
            return
        }
        // Never use a server-provided path. WebKit manages the authenticated request.
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).appendingPathExtension("xls")
        destination = file
        observation = download.progress.observe(\.completedUnitCount, options: [.new]) { [weak self] progress, _ in
            guard progress.completedUnitCount > CampusSpreadsheet.maxBytes else { return }
            Task { @MainActor in
                if self?.destination == file { self?.failDownload() }
            }
        }
        completionHandler(file)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard transfer === download else { return }
        observation = nil
        transfer = nil
        downloaded = destination
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        if transfer === download { failDownload() }
    }

    private func failDownload() {
        discardExport()
        issue = String(localized: "Open a timetable or exam spreadsheet of up to 15 MB.")
    }

    func discardExport() {
        observation = nil
        transfer?.delegate = nil
        transfer?.cancel(nil)
        transfer = nil
        if let destination { try? FileManager.default.removeItem(at: destination) }
        downloaded = nil
        destination = nil
    }

    func close() {
        view.navigationDelegate = nil
        view.stopLoading()
        discardExport()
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
        if (error as? URLError)?.code != .cancelled {
            issue = String(localized: "Unable to load this page. Reload or return to import a file.")
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        self.webView(webView, didFailProvisionalNavigation: navigation, withError: error)
    }

    func collect(_ completion: @escaping (TimetableFile.CampusSource) -> Void) {
        let page = view.url
        guard Self.allows(page) else { return }
        view.evaluateJavaScript(Self.tableScript(exams: exams), in: nil, in: .defaultClient) { [weak self] result in
            guard let self, self.view.url == page, !self.loading else { return }
            guard case .success(let value) = result, let text = value as? String, !text.isEmpty else {
                issue = exams ? String(localized: "No exam table is visible. Search for your exams and try again.")
                    : String(localized: "No timetable found. Open the student list or weekly grid, or export the spreadsheet.")
                return
            }
            issue = nil
            completion(exams ? .examTable(text) : .timetableHTML(text))
        }
    }

    // Only copy recognised table fields. Never serialize the document, forms or session state.
    static func tableScript(exams: Bool) -> String {
        #"""
    (() => {
        if (!["https://jwxt.bnuzh.edu.cn", "https://ss.bnu.edu.cn", "https://zyfw.prsc.bnu.edu.cn", "https://zyfw.bnu.edu.cn"].includes(location.origin)) return "";
        const columns = new Set("考试轮次名称 课程 课程名 课程名称 考试科目 考试课程 课程代码 课程号 课程编号 学分 类别 考核方式 考试方式 考试类型 考试时间 考试日期 考试日期时间 考试起止时间 考试开始时间 考试结束时间 开始时间 结束时间 开考时间 考试地点 考场 考场名称 考场地点 考试教室 校区 教学楼 座位号 座号 考试座位号 考场座位号".split(" "));
        const visible = node => {
            const box = node.getBoundingClientRect();
            return box.width > 0 && box.height > 0 && !node.closest('[hidden],[aria-hidden="true"]') &&
                node.ownerDocument.defaultView.getComputedStyle(node).visibility === "visible";
        };
        const exams = \#(exams ? "true" : "false");
        let semester = "";
        const semesterHeading = page => {
            for (const field of page.querySelectorAll("select")) {
                if (!visible(field)) continue;
                const title = field.selectedOptions[0]?.textContent?.trim() || "";
                if (/^\d{4}\s*[-－–—~～]\s*\d{4}\s*(学年)?\s*[春夏秋冬]季学期$/.test(title)) return title;
            }
            return "";
        };
        const timetable = table => {
            const fields = new Set("课程名称 课程代码及名称 课程代码 学分 任课教师 授课教师 上课时间地点 总学时 上课班号 修读性质 辅修标识 免听标识 修读方式 重修标识 补修标识".split(" "));
            const clean = cell => cell && visible(cell) && !cell.querySelector("input,textarea,select,table,[contenteditable]") ? cell.innerText.trim() : "";
            const escape = text => text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/\r?\n/g, "<br>");
            let labels, grid, html = "<table>", count = 0;
            for (const row of table.rows) {
                if (!visible(row)) continue;
                if (row.cells.length > 128) return "";
                const cells = Array.from(row.cells);
                if (!labels) {
                    const headers = cells.map(cell => clean(cell).normalize("NFKC").replace(/\s/g,"")
                        .replace(/^上课时间[、,]地点$/, "上课时间地点")
                        .replace(/^\[课程(代码|号)\]课程名(称)?$/, "课程代码及名称"));
                    grid = headers.filter(h => /^(周|星期)[一二三四五六日天]$/.test(h)).length >= 5;
                    if (!grid && !(headers.includes("上课时间地点") &&
                        headers.some(h => h === "课程名称" || h === "课程代码及名称"))) continue;
                    labels = headers.map(h => (grid ? /^(周|星期)[一二三四五六日天]$/.test(h) : fields.has(h)) ? h : "");
                    html += "<tr>" + labels.map(h => "<td>"+h+"</td>").join("") + "</tr>";
                    continue;
                }
                let nonempty = false;
                let line = "<tr>";
                for (const [i, cell] of cells.entries()) {
                    const text = labels[i] || (grid && cell.colSpan >= 7) ? clean(cell) : "";
                    if (text.length > 65536) return "";
                    if (text) nonempty = true;
                    line += '<td colspan="'+cell.colSpan+'" rowspan="'+cell.rowSpan+'">'+escape(text)+'</td>';
                }
                if (nonempty) { html += line+"</tr>"; count++; }
                if (html.length > 1000000 || count > 3000) return "";
            }
            return count ? "<div>" + escape(semester) + "</div>" + html + "</table>" : "";
        };
        const pages = [document];
        for (let i = 0; i < pages.length && i < 32; i++) {
            const page = pages[i];
            if (!exams) semester = semesterHeading(page) || semester;
            for (const frame of page.querySelectorAll("iframe,frame")) {
                if (pages.length >= 32) break;
                if (!visible(frame)) continue;
                try {
                    const child = frame.contentDocument;
                    if (child && child.defaultView.origin === location.origin && !pages.includes(child)) pages.push(child);
                } catch {}
            }
            for (const table of page.querySelectorAll("table")) {
                if (!visible(table) || table.rows.length > 4096) continue;
                if (!exams) {
                    const html = timetable(table);
                    if (html) return html;
                    continue;
                }
                let fields = [], lines = [], length = 0;
                for (const row of table.rows) {
                    if (!fields.length) {
                        if (!row.querySelector("th") && row.rowIndex > 8) break;
                        if (!visible(row) || row.cells.length > 128) continue;
                        const labels = Array.from(row.cells, c => c.querySelector("input,textarea,select,table") ? "" :
                            c.innerText.replace(/\s/g, "").replace(/[：:]$/, "").replace(/^\[课程号\]课程名称$/, "课程代码及名称"));
                        if (!labels.some(l => ["课程","课程名","课程名称","课程代码及名称","考试科目","考试课程"].includes(l)) ||
                            !labels.some(l => /考试时间|考试日期|考试起止时间|开考时间|考试开始时间/.test(l))) continue;
                        fields = labels.map((label, column) => ({label, column})).filter(f => columns.has(f.label) || f.label === "课程代码及名称");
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
}

struct CampusPortalView: View {
    let portal: CampusPortal
    let close: () -> Void
    let read: (TimetableFile.CampusSource) async throws -> Void
    @State private var importing = false
    @State private var zoom = 90

    private var portalSize: CGSize {
        let frame = (NSApp.mainWindow?.screen ?? NSScreen.main)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        return CGSize(width: min(1600, frame.width * 0.92), height: min(1100, frame.height * 0.84))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Back", action: close).keyboardShortcut(.cancelAction)
                    .disabled(importing)
                Button("Previous Page", systemImage: "chevron.left") { portal.view.goBack() }
                    .labelStyle(.iconOnly).disabled(!portal.view.canGoBack)
                Button("Reload", systemImage: "arrow.clockwise") { portal.view.reload() }.labelStyle(.iconOnly)
                Label(portal.host, systemImage: "lock").lineLimit(1).foregroundStyle(.secondary)
                if portal.loading || importing || portal.transfer != nil { ProgressView().controlSize(.small) }
                Spacer()
                ControlGroup {
                    Button("Zoom Out", systemImage: "minus.magnifyingglass") { zoom -= 10 }
                        .disabled(zoom <= 50)
                    Button { zoom = 100 } label: { Text(verbatim: "\(zoom)%").monospacedDigit() }
                        .help("Actual Size")
                    Button("Zoom In", systemImage: "plus.magnifyingglass") { zoom += 10 }
                        .disabled(zoom >= 160)
                }
                Button(portal.exams ? "Import Exams from This Page" : "Read Timetable") {
                    portal.collect { source in
                        Task { await preview(source) }
                    }
                }
                .buttonStyle(.glassProminent)
                .disabled(portal.loading || importing || portal.transfer != nil)
            }
            .controlSize(.large)
            .padding(12)
            Group {
                if let issue = portal.issue {
                    EditorIssue(message: issue)
                } else if !portal.exams {
                    Text("Open the student timetable and select the semester. Only the displayed timetable is read.")
                } else if portal.zhuhai {
                    Text("Open Student Apps › Exam Schedule › Exam Schedule Table, then choose Search.")
                } else {
                    Text("Open Student Apps › Exam Schedule. If a separate sign-in page appears, sign in to view your exams.")
                }
            }
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
            PortalWebView(view: portal.view, zoom: zoom)
        }
        .frame(width: portalSize.width, height: portalSize.height)
        .task(id: portal.downloaded) {
            guard let file = portal.downloaded else { return }
            defer { portal.discardExport() }
            await preview(.export(file))
        }
        .onDisappear { portal.close() }
    }

    private func preview(_ source: TimetableFile.CampusSource) async {
        guard !importing else { return }
        importing = true
        defer { importing = false }
        do { try await read(source) }
        catch { portal.issue = error.localizedDescription }
    }

    private struct PortalWebView: NSViewRepresentable {
        let view: WKWebView
        let zoom: Int
        func makeNSView(context: Context) -> WKWebView { view }
        func updateNSView(_ view: WKWebView, context: Context) {
            let value = CGFloat(zoom) / 100
            if view.pageZoom != value { view.pageZoom = value }
        }
        static func dismantleNSView(_ view: WKWebView, coordinator: Void) { view.stopLoading() }
    }
}
