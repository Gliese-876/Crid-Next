package cn.crid.next.ui

import android.net.Uri
import android.webkit.WebView
import cn.crid.next.core.ParseResult
import cn.crid.next.core.importer.TimetableParser
import cn.crid.next.data.CampusDownload
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json
import kotlin.coroutines.resume

private val examHosts = setOf("jwxt.bnuzh.edu.cn", "ss.bnu.edu.cn", "zyfw.prsc.bnu.edu.cn", "zyfw.bnu.edu.cn")

internal fun canReadExamPage(url: String): Boolean =
    CampusDownload.isCampusUrl(url) && Uri.parse(url).host?.lowercase() in examHosts

/** Called only by the reader button. A navigation or a closed WebView invalidates the result. */
internal suspend fun readCampusExams(view: WebView): ParseResult? = withContext(Dispatchers.Main.immediate) {
    val url = view.url?.takeIf(::canReadExamPage) ?: return@withContext null
    val raw = withTimeoutOrNull(8_000) {
        suspendCancellableCoroutine<String?> { continuation ->
            view.evaluateJavascript(examTableScript) { if (continuation.isActive) continuation.resume(it) }
        }
    } ?: return@withContext null
    if (view.url != url || raw == "null") return@withContext null
    if (raw.length > 1_500_000 || raw == "false") {
        return@withContext ParseResult("考试安排", emptyList(), errors = listOf("考试安排表过大，请分次导入。"))
    }
    val parsed = withContext(Dispatchers.Default) {
        val rows = runCatching { Json.decodeFromString<List<List<String>>>(raw) }.getOrNull()
        rows?.let { TimetableParser.parseExamRows(it) }
    }
    parsed.takeIf { view.url == url }
}

// The portal nests the report inside the selected menu and repeats the sticky heading.
// Read only the first visible, populated exam table. Never return forms, links or whole documents.
private val examTableScript = """
    (() => {
      if (location.protocol !== 'https:' || location.port ||
          !${Json.encodeToString(examHosts)}.includes(location.hostname)) return null;
      const allowed = new Set('考试轮次名称 课程 课程名称 课程名 考试课程 课程号 课程代码 课程代码及名称 [课程号]课程名称 学分 类别 考核方式 考试方式 考试时间 考试日期 考试开始时间 考试结束时间 考试地点 考试教室 考场 考场名称 座位号 考试座位号 校区 教学楼'.split(' '));
      const visible = el => !el.closest('[hidden],[aria-hidden="true"]') &&
          el.getClientRects().length && el.offsetWidth && el.offsetHeight &&
          el.ownerDocument.defaultView.getComputedStyle(el).visibility !== 'hidden';
      const docs = [document];
      let budget = 240000;
      for (let i = 0; i < docs.length && i < 32; ++i) {
        const doc = docs[i];
        for (const frame of doc.querySelectorAll('iframe,frame')) {
          if (docs.length >= 32) break;
          try {
            if (visible(frame) && frame.contentDocument && frame.contentWindow.location.origin === location.origin)
              docs.push(frame.contentDocument);
          } catch (_) {}
        }
        for (const table of doc.querySelectorAll('table')) {
          if (!visible(table) || table.rows.length < 2) continue;
          for (let h = 0; h < Math.min(table.rows.length, 10); ++h) {
            const header = table.rows[h];
            if (header.cells.length < 2 || header.cells.length > 64) continue;
            const names = Array.from(header.cells, c => c.querySelector('table') ? '' :
                c.innerText.trim().replace(/\s+/g, '').replace(/[：:]$/, ''));
            if (!names.some(x => ['课程','课程名称','课程名','考试课程','课程代码及名称','[课程号]课程名称'].includes(x)) ||
                !names.some(x => ['考试时间','考试日期','考试开始时间'].includes(x))) continue;
            const indexes = names.map((s,j) => allowed.has(s) ? j : -1).filter(j => j >= 0);
            const rows = [indexes.map(j => names[j])];
            for (let r = h + 1; r < table.rows.length; ++r) {
              const row = table.rows[r];
              if (!visible(row) || row.cells.length === 1) continue;
              if (row.cells.length !== names.length) return null;
              const cells = indexes.map(j => {
                const cell = row.cells[j];
                return visible(cell) && !cell.querySelector('table,input,textarea,select') ?
                    cell.innerText.trim().replace(/\s+/g, ' ') : '';
              });
              if (!cells.some(Boolean) || cells.every((x,k) => x === rows[0][k])) continue;
              budget -= cells.reduce((n,x) => n + x.length, 0);
              if (budget < 0 || rows.length > 500) return false;
              rows.push(cells);
            }
            if (rows.length > 1) return rows;
          }
        }
      }
      return null;
    })()
""".trimIndent()
