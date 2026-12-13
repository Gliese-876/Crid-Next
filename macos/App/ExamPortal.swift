import SwiftUI
import WebKit

@MainActor
@Observable
final class ExamPortal: NSObject, WKNavigationDelegate {
    let view: WKWebView
    let zhuhai: Bool
    var host: String
    var loading = true
    var issue: String?

    init(url: URL) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        view = WKWebView(frame: .zero, configuration: configuration)
        host = url.host ?? ""
        zhuhai = url.host == "jwxt.bnuzh.edu.cn"
        super.init()
        view.navigationDelegate = self
        view.load(URLRequest(url: url))
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        if action.request.url?.absoluteString == "about:blank", action.targetFrame?.isMainFrame == false {
            decisionHandler(.allow)
            return
        }
        guard let url = action.request.url, let domain = url.host?.lowercased(),
              ["bnu.edu.cn", "bnuzh.edu.cn"].contains(where: { domain == $0 || domain.hasSuffix("." + $0) }),
              url.scheme == "https", url.port == nil || url.port == 443, url.user == nil, url.password == nil else {
            if action.targetFrame?.isMainFrame != false { issue = String(localized: "Open your university’s exam schedule to continue.") }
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
            issue = String(localized: "The campus portal could not load. Reload the page or paste the exam table.")
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        self.webView(webView, didFailProvisionalNavigation: navigation, withError: error)
    }

    func collect(_ completion: @escaping (String) -> Void) {
        view.evaluateJavaScript(Self.tableScript, in: nil, in: .defaultClient) { [weak self] result in
            guard let self else { return }
            guard case .success(let value) = result, let text = value as? String, !text.isEmpty else {
                issue = String(localized: "No exam table is visible. Search for your exams and try again.")
                return
            }
            issue = nil
            completion(text)
        }
    }

    // Only return text from recognised exam columns. Keep navigation, sign-in forms and unrelated tables in WebKit.
    static let tableScript = #"""
    (() => {
        if (!["https://jwxt.bnuzh.edu.cn", "https://ss.bnu.edu.cn", "https://zyfw.prsc.bnu.edu.cn"].includes(location.origin)) return "";
        const columns = new Set("考试轮次名称 课程 课程名 课程名称 考试科目 考试课程 课程代码 课程号 课程编号 学分 类别 考核方式 考试方式 考试类型 考试时间 考试日期 考试日期时间 考试起止时间 考试开始时间 考试结束时间 开始时间 结束时间 开考时间 考试地点 考场 考场名称 考场地点 考试教室 校区 教学楼 座位号 座号 考试座位号 考场座位号".split(" "));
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
                        const labels = Array.from(row.cells, c => c.innerText.replace(/\s/g, ""));
                        if (!labels.some(l => ["课程","课程名","课程名称","考试科目","考试课程"].includes(l)) ||
                            !labels.some(l => /考试时间|考试日期|考试起止时间|开考时间|考试开始时间/.test(l))) continue;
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

struct ExamPortalView: View {
    let portal: ExamPortal
    let close: () -> Void
    let read: (String) async throws -> Void
    @State private var importing = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Back", systemImage: "chevron.left", action: close).keyboardShortcut(.cancelAction)
                    .disabled(importing)
                Button("Reload", systemImage: "arrow.clockwise") { portal.view.reload() }.labelStyle(.iconOnly)
                Label(portal.host, systemImage: "lock").lineLimit(1).foregroundStyle(.secondary)
                if portal.loading || importing { ProgressView().controlSize(.small) }
                Spacer()
                Button("Import Exams from This Page") {
                    portal.collect { text in
                        importing = true
                        Task {
                            defer { importing = false }
                            do { try await read(text) }
                            catch { portal.issue = error.localizedDescription }
                        }
                    }
                }
                .buttonStyle(.glassProminent)
                .disabled(portal.loading || importing)
            }
            .controlSize(.large)
            .padding(12)
            Group {
                if let issue = portal.issue {
                    EditorIssue(message: issue)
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
            PortalWebView(view: portal.view)
        }
        .frame(width: 880, height: 564)
    }

    private struct PortalWebView: NSViewRepresentable {
        let view: WKWebView
        func makeNSView(context: Context) -> WKWebView { view }
        func updateNSView(_ view: WKWebView, context: Context) {}
        static func dismantleNSView(_ view: WKWebView, coordinator: Void) { view.stopLoading() }
    }
}
