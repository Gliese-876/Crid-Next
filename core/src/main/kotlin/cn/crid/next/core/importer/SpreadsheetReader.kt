package cn.crid.next.core.importer

import jxl.DateCell
import jxl.Workbook
import jxl.WorkbookSettings
import org.jsoup.Jsoup
import org.jsoup.nodes.Element
import org.xml.sax.Attributes
import org.xml.sax.InputSource
import org.xml.sax.ext.DefaultHandler2
import java.io.ByteArrayInputStream
import java.io.InputStream
import java.time.LocalTime
import java.time.ZoneOffset
import java.util.BitSet
import java.util.zip.ZipInputStream
import javax.xml.parsers.SAXParserFactory

internal data class TableCell(val row: Int, val column: Int, val text: String, val columnSpan: Int = 1, val blocks: List<String> = emptyList())
internal data class Table(
    val name: String, val cells: List<TableCell>, val sourceSemester: String? = null, val date1904: Boolean = false,
) {
    val rows: Map<Int, List<TableCell>> = cells.groupBy { it.row }
}

/** Reads data only: no formula evaluation, network requests, macros or external entities. */
internal object SpreadsheetReader {
    const val MAX_FILE_BYTES = 15 * 1024 * 1024
    const val MAX_CELLS = 200_000
    const val MAX_ROWS = 4096
    const val MAX_COLUMNS = 128
    private val biffSignature = byteArrayOf(0xD0.toByte(), 0xCF.toByte(), 0x11, 0xE0.toByte(), 0xA1.toByte(), 0xB1.toByte(), 0x1A, 0xE1.toByte())
    private val htmlSignature = Regex("<(?:!DOCTYPE\\s+html|html|table)\\b", RegexOption.IGNORE_CASE)
    private val semesterHeading = Regex("[（(]?\\s*\\d{4}\\s*[-－–—]\\s*\\d{4}\\s*学年\\s*(?:春季|秋季|夏季|冬季)学期\\s*[）)]?")
    private val recordBreak = Regex("<br\\b[^>]*>", RegexOption.IGNORE_CASE)
    private val worksheetPath = Regex("xl/worksheets/sheet\\d+\\.xml")
    private val cellAddress = Regex("([A-Z]+)(\\d+)")

    fun read(bytes: ByteArray): List<Table> {
        require(bytes.isNotEmpty()) { "文件为空，请重新选择。" }
        require(bytes.size <= MAX_FILE_BYTES) { "文件过大，请选择不超过 15 MB 的课表文件。" }
        return when {
            bytes.size >= biffSignature.size && biffSignature.indices.all { bytes[it] == biffSignature[it] } -> biff(bytes)
            bytes.size > 4 && bytes[0] == 0x50.toByte() && bytes[1] == 0x4B.toByte() -> xlsx(bytes)
            String(bytes, 0, minOf(bytes.size, 4096), Charsets.ISO_8859_1).contains(htmlSignature) -> html(bytes)
            else -> throw IllegalArgumentException("尚不支持此文件格式。请选择 XLS、XLSX、HTML 课表或 Crid Next 数据文件。")
        }
    }

    private fun biff(bytes: ByteArray): List<Table> {
        val settings = WorkbookSettings().apply { setSuppressWarnings(true); encoding = "GB18030" }
        val workbook = Workbook.getWorkbook(ByteArrayInputStream(bytes), settings)
        try {
            require(workbook.numberOfSheets <= 64) { "工作表数量过多。" }
            return workbook.sheets.map { sheet ->
                require(sheet.rows <= MAX_ROWS && sheet.columns <= MAX_COLUMNS && sheet.rows.toLong() * sheet.columns <= MAX_CELLS) { "工作表范围过大。" }
                val merged = sheet.mergedCells.associateBy { it.topLeft.row to it.topLeft.column }
                Table(sheet.name, (0 until sheet.rows).flatMap { row ->
                    (0 until sheet.columns).mapNotNull { col ->
                        val cell = sheet.getCell(col, row)
                        val text = if (cell is DateCell) excelClock(cell) else cell.contents.trim()
                        if (text.isEmpty()) null else TableCell(row, col, text, merged[row to col]?.let { it.bottomRight.column - it.topLeft.column + 1 } ?: 1)
                    }
                })
            }
        } finally { workbook.close() }
    }

    /** JExcel stores local spreadsheet clock values in UTC regardless of the device time zone. */
    private fun excelClock(cell: DateCell): String {
        val value = cell.date.toInstant().atOffset(ZoneOffset.UTC)
        return when {
            cell.isTime -> value.toLocalTime().toString()
            value.toLocalTime() == LocalTime.MIDNIGHT -> value.toLocalDate().toString()
            else -> value.toLocalDateTime().toString()
        }
    }

    private fun html(bytes: ByteArray): List<Table> {
        val document = Jsoup.parse(ByteArrayInputStream(bytes), null, "")
        document.select("script, style, input, button, .choice").remove()
        return document.select("table").filter { it.parents().none { p -> p.tagName() == "table" } }.mapIndexed { index, element ->
            // Rows arrive in order, so each column needs only the end of its current span.
            val occupiedUntil = IntArray(MAX_COLUMNS)
            var occupied = 0
            val cells = mutableListOf<TableCell>()
            val rows = element.select("tr").filter { it.closest("table") == element }
            require(rows.size <= MAX_ROWS) { "表格行数过多。" }
            rows.forEachIndexed { rowIndex, row ->
                var col = 0
                row.children().filter { it.tagName() == "td" || it.tagName() == "th" }.forEach { cell ->
                    while (col < MAX_COLUMNS && occupiedUntil[col] > rowIndex) col++
                    val width = span(cell.attr("colspan"), MAX_COLUMNS - col)
                    val end = rowIndex + span(cell.attr("rowspan"), MAX_ROWS - rowIndex)
                    for (column in col until col + width) {
                        occupied += (end - maxOf(rowIndex, occupiedUntil[column])).coerceAtLeast(0)
                        occupiedUntil[column] = maxOf(end, occupiedUntil[column])
                    }
                    require(occupied <= MAX_CELLS) { "表格范围过大。" }
                    cells += htmlCell(cell, rowIndex, col, width)
                    col += width
                }
            }
            Table("表格 ${index + 1}", cells, precedingSemester(element))
        }
    }

    private fun span(attribute: String, remaining: Int): Int {
        val value = attribute.trim()
        val size = value.toIntOrNull()?.coerceAtLeast(1)
            ?: if (value.isNotEmpty() && value.all { it in '0'..'9' }) Int.MAX_VALUE else 1
        require(size <= remaining) { "表格跨度过大。" }
        return size
    }

    /** Read an explicit heading before this table; never infer dates from hidden form fields. */
    private fun precedingSemester(table: Element): String? =
        generateSequence<Element>(table.previousElementSibling()) { it.previousElementSibling() }
            .takeWhile { it.tagName() != "table" && it.select("table").isEmpty() }
            .flatMap { it.getAllElements().asSequence() }
            .filter(::visibleHeading)
            .map { it.ownText().trim() }
            .firstOrNull { semesterHeading.matches(it) }

    private val nonHeadingTags = setOf("select", "option", "optgroup", "textarea", "input", "button", "output",
        "datalist", "meter", "progress", "template", "script", "style", "noscript")
    private val hiddenHeadingStyle = Regex("(?:^|;)\\s*(?:display\\s*:\\s*none|visibility\\s*:\\s*(?:hidden|collapse))\\s*(?:!\\s*important\\s*)?(?=;|$)", RegexOption.IGNORE_CASE)

    /** Hidden ancestors and form choices are not document headings, including selected options. */
    private fun visibleHeading(element: Element): Boolean =
        generateSequence<Element>(element) { it.parent() }.none { ancestor ->
            ancestor.tagName() in nonHeadingTags || ancestor.hasAttr("hidden") ||
                ancestor.attr("aria-hidden").trim().equals("true", ignoreCase = true) ||
                hiddenHeadingStyle.containsMatchIn(ancestor.attr("style"))
        }

    private fun htmlCell(cell: Element, row: Int, column: Int, width: Int): TableCell {
        // Jsoup's wholeText already preserves line breaks in text-only cells with <br> tags.
        val plain = (0 until cell.childrenSize()).all { cell.child(it).normalName() == "br" }
        val blocks = if (plain) emptyList() else cell.select(".xkinfo > div").map(::recordText)
        val content = if (plain) cell else cell.clone().also { clone ->
            clone.select("br").forEach { it.before("\n") }
            clone.select("div, p").forEach { it.appendText("\n") }
        }
        val text = content.wholeText().replace('\u00a0', ' ').lineSequence()
            .map { it.trim() }.filter { it.isNotBlank() }.joinToString("\n")
        return TableCell(row, column, text, width, blocks)
    }

    // A blank field between two BR elements is meaningful (e.g. a missing teacher).
    private fun recordText(element: Element): String = element.html().split(recordBreak)
        .joinToString("\n") { Jsoup.parseBodyFragment(it).text().trim() }

    private fun xlsx(bytes: ByteArray): List<Table> {
        val parser = SAXParserFactory.newInstance().apply {
            isNamespaceAware = true
            setFeature("http://xml.org/sax/features/external-general-entities", false)
            setFeature("http://xml.org/sax/features/external-parameter-entities", false)
        }.newSAXParser()
        val sheets = linkedMapOf<String, WorkbookPart>()
        var strings = emptyList<String>()
        var date1904: Boolean? = null
        ZipInputStream(ByteArrayInputStream(bytes)).use { zip ->
            val input = WorkbookInput(zip)
            val buffer = ByteArray(8192)
            var entryCount = 0
            while (true) {
                val name = zip.nextEntry?.name ?: break
                require(++entryCount <= 256) { "文件包含过多压缩项目。" }
                val shared = name == "xl/sharedStrings.xml"
                val workbook = name == "xl/workbook.xml"
                if (workbook || shared || worksheetPath.matches(name)) {
                    val part = WorkbookPart(shared)
                    parser.setProperty("http://xml.org/sax/properties/lexical-handler", part)
                    parser.parse(input, part)
                    when {
                        workbook -> date1904 = part.date1904
                        shared -> strings = part.strings
                        else -> sheets[name] = part
                    }
                }
                // Count even entries we do not parse toward the same decompression limit.
                while (input.read(buffer) != -1) { /* Drain the remaining bytes. */ }
                zip.closeEntry()
            }
        }
        val use1904 = requireNotNull(date1904) { "这不是有效的 XLSX 工作簿。" }
        require(sheets.isNotEmpty()) { "工作簿中没有可读取的工作表。" }
        // A worksheet can precede the shared string table in the archive.
        return sheets.map { (name, part) -> part.table(name.substringAfterLast('/'), strings, use1904) }
    }

    /** The XML parser may close its input after each entry. Only the archive owner closes the zip. */
    private class WorkbookInput(private val zip: ZipInputStream) : InputStream() {
        private var total = 0

        private fun count(size: Int) {
            total += size
            require(total <= 64 * 1024 * 1024) { "文件解压后过大。" }
        }

        override fun read(): Int = zip.read().also { if (it >= 0) count(1) }
        override fun read(buffer: ByteArray, offset: Int, length: Int): Int =
            zip.read(buffer, offset, length).also { if (it > 0) count(it) }
    }

    /** Read rich text runs and cell values without keeping worksheet XML or a document tree. */
    private class WorkbookPart(private val shared: Boolean) : DefaultHandler2() {
        val strings = mutableListOf<String>()
        var date1904 = false
            private set
        private val cells = mutableListOf<TableCell>()
        private val references = BitSet()
        private val item = if (shared) "si" else "c"
        private var count = 0
        private var address: String? = null
        private var type: String? = null
        private var reading = false
        private val value = StringBuilder()

        override fun startDTD(name: String?, publicId: String?, systemId: String?) {
            throw IllegalArgumentException("文件包含不支持的 XML 声明。")
        }

        override fun resolveEntity(name: String?, publicId: String?, baseURI: String?, systemId: String?): InputSource =
            throw IllegalArgumentException("文件包含外部引用。")

        override fun startElement(uri: String, localName: String, qName: String, attributes: Attributes) {
            when (localName) {
                "workbookPr" -> date1904 = when (attributes.getValue("", "date1904")) {
                    null, "0", "false" -> false
                    "1", "true" -> true
                    else -> throw IllegalArgumentException("工作簿中的日期格式无法识别。")
                }
                item -> {
                    require(++count <= MAX_CELLS) { if (shared) "文件文本项目过多。" else "工作表范围过大。" }
                    address = attributes.getValue("", "r")
                    type = attributes.getValue("", "t")
                    value.clear()
                }
                "f" -> if (!shared && address != null) throw IllegalArgumentException("课表含公式，请先在表格软件中将公式转换为值。")
                "t" -> reading = shared || (address != null && type == "inlineStr")
                "v" -> reading = !shared && address != null && type != "inlineStr"
            }
        }

        override fun characters(chars: CharArray, start: Int, length: Int) {
            if (reading) value.append(chars, start, length)
        }

        override fun endElement(uri: String, localName: String, qName: String) {
            when (localName) {
                "t", "v" -> reading = false
                item -> {
                    if (shared) strings += value.toString().trim() else addCell()
                    address = null
                }
            }
        }

        private fun addCell() {
            val match = cellAddress.matchEntire(address ?: return) ?: return
            var column = 0
            for (letter in match.groupValues[1]) {
                column = column * 26 + (letter - 'A' + 1)
                require(column <= MAX_COLUMNS) { "工作表范围过大。" }
            }
            val row = match.groupValues[2].toIntOrNull()
            require(row != null && row in 1..MAX_ROWS) { "工作表范围过大。" }
            if (type == "s") references.set(cells.size) else if (value.isBlank()) return
            cells += TableCell(row - 1, column - 1, value.toString().trim())
        }

        fun table(name: String, sharedStrings: List<String>, use1904: Boolean): Table {
            if (references.isEmpty) return Table(name, cells, date1904 = use1904)
            return Table(name, cells.mapIndexedNotNull { index, cell ->
                if (!references[index]) return@mapIndexedNotNull cell
                val text = sharedStrings.getOrNull(cell.text.toIntOrNull() ?: -1)
                    ?: throw IllegalArgumentException("工作簿文字索引损坏。")
                if (text.isEmpty()) null else cell.copy(text = text)
            }, date1904 = use1904)
        }
    }
}
