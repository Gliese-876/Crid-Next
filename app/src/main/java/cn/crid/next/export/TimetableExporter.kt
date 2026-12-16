package cn.crid.next.export

import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Drawable
import cn.crid.next.R
import android.graphics.DashPathEffect
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import android.net.Uri
import android.provider.DocumentsContract
import cn.crid.next.core.*
import cn.crid.next.ui.OpticalAlignment
import cn.crid.next.ui.MinuteSpan
import cn.crid.next.ui.TodayAgendaScale
import cn.crid.next.ui.TodayPeriod
import cn.crid.next.ui.UiText
import cn.crid.next.ui.cridColorScheme
import cn.crid.next.ui.minuteOfDay
import cn.crid.next.ui.timetableGroups
import cn.crid.next.ui.todayAgendaHeights
import cn.crid.next.ui.todayPeriod
import cn.crid.next.ui.todayReferenceDuration
import androidx.compose.ui.graphics.toArgb
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import java.time.LocalDate
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.Locale
import kotlin.math.ceil
import kotlin.math.roundToInt

enum class ExportView { DAY, WEEK, MONTH, SEMESTER }
enum class ExportFormat { PNG, PDF }

data class ExportRequest(
    val semester: Semester,
    val plan: Plan,
    val settings: Settings,
    val calendar: HolidayCalendar,
    val view: ExportView,
    val from: LocalDate,
    val to: LocalDate,
    val format: ExportFormat,
    val pngScale: Int = 2,
)

/** One day/week/month/semester per page; PDF and PNG share every measured coordinate. */
class TimetableExporter(context: Context) {
    private val app = context.applicationContext
    private val resolver = app.contentResolver
    private val systemLocale = context.resources.configuration.locales[0]
    private val systemDark = context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
    private var forceStreamPng = false
    internal constructor(context: Context, streamPng: Boolean) : this(context) { forceStreamPng = streamPng }

    fun estimate(request: ExportRequest): Int = estimate(listOf(request))
    fun estimate(requests: List<ExportRequest>, checkpoint: () -> Unit = {}): Int = documents(requests, checkpoint).sumOf { it.pages.size }

    /** Preview reuses the already measured pages. Only the visible page needs pixels. */
    internal class Preview(val count: Int, private val render: (Int, Int) -> Bitmap) {
        fun page(index: Int, longestSide: Int): Bitmap {
            require(index in 0 until count && longestSide in 1..2560)
            return render(index, longestSide)
        }
    }

    internal fun preview(requests: List<ExportRequest>, checkpoint: () -> Unit = {}): Preview {
        val pages = documents(requests, checkpoint).flatMap { document -> document.pages.map { document to it } }
        return Preview(pages.size) { index, bound ->
            val (document, page) = pages[index]
            val scale = bound.toFloat() / maxOf(page.width, page.height)
            val width = (page.width * scale).roundToInt().coerceAtLeast(1)
            val height = (page.height * scale).roundToInt().coerceAtLeast(1)
            Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).also { bitmap ->
                val canvas = Canvas(bitmap)
                canvas.scale(scale, scale)
                draw(canvas, document, page, index, pages.size)
            }
        }
    }

    suspend fun export(request: ExportRequest, treeUri: Uri): List<Uri> = export(listOf(request), treeUri)
    suspend fun export(requests: List<ExportRequest>, treeUri: Uri): List<Uri> = withContext(Dispatchers.IO) {
        val coroutineContext = currentCoroutineContext()
        val documents = documents(requests) { coroutineContext.ensureActive() }
        val words = documents.first().words
        val pages = documents.flatMap { document -> document.pages.map { document to it } }
        require(DocumentsContract.isTreeUri(treeUri)) { words.chooseFolder }
        val parent = DocumentsContract.buildDocumentUriUsingTree(treeUri, DocumentsContract.getTreeDocumentId(treeUri))
        val created = mutableListOf<Uri>()
        val first = requests.first()
        val stem = (if (requests.size == 1) first.plan.name else "Crid Next").replace(Regex("[\\\\/:*?\"<>|\\p{Cntrl}]"), "_").take(64).ifBlank { "Crid Next" }
        val datedStem = "$stem-${pages.first().second.unit.from}-${pages.last().second.unit.to}"
        try {
            if (first.format == ExportFormat.PDF) {
                currentCoroutineContext().ensureActive()
                val uri = DocumentsContract.createDocument(resolver, parent, "application/pdf", "$datedStem.pdf") ?: error(words.writeFailed)
                created += uri
                val pdf = PdfDocument()
                try {
                    pages.forEachIndexed { index, (document, page) ->
                        currentCoroutineContext().ensureActive()
                        val target = pdf.startPage(PdfDocument.PageInfo.Builder(page.width, page.height, index + 1).create())
                        try { draw(target.canvas, document, page, index, pages.size) }
                        finally { pdf.finishPage(target) }
                    }
                    currentCoroutineContext().ensureActive()
                    resolver.openOutputStream(uri, "w")?.use(pdf::writeTo) ?: error(words.writeFailed)
                } finally { pdf.close() }
            } else {
                pages.forEachIndexed { index, (document, page) ->
                    currentCoroutineContext().ensureActive()
                    val uri = DocumentsContract.createDocument(resolver, parent, "image/png", "$datedStem-${(index + 1).toString().padStart(3, '0')}.png") ?: error(words.writeFailed)
                    created += uri
                    val pixelWidth = page.width * first.pngScale
                    val pixelHeight = page.height * first.pngScale
                    resolver.openOutputStream(uri, "w")?.use { output ->
                        if (!forceStreamPng && pixelWidth.toLong() * pixelHeight <= BITMAP_PIXELS) {
                            val bitmap = Bitmap.createBitmap(pixelWidth, pixelHeight, Bitmap.Config.ARGB_8888)
                            try {
                                val canvas = Canvas(bitmap)
                                canvas.scale(first.pngScale.toFloat(), first.pngScale.toFloat())
                                draw(canvas, document, page, index, pages.size)
                                coroutineContext.ensureActive()
                                check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, output)) { words.writeFailed }
                            } finally { bitmap.recycle() }
                        } else {
                            // Keep rounded-edge antialiasing away from the strip's clip boundary.
                            // Guard rows count toward the same bounded bitmap allocation.
                            val guard = minOf(BAND_GUARD_ROWS, ((BAND_PIXELS / pixelWidth - 1) / 2).coerceAtLeast(0))
                            val bandHeight = minOf(128, (BAND_PIXELS / pixelWidth - guard * 2).coerceAtLeast(1), pixelHeight)
                            val bitmap = Bitmap.createBitmap(pixelWidth, bandHeight + guard * 2, Bitmap.Config.ARGB_8888)
                            try {
                                val pixels = IntArray(pixelWidth)
                                StreamingPng.write(output, pixelWidth, pixelHeight) { appendRow ->
                                    var top = 0
                                    while (top < pixelHeight) {
                                        coroutineContext.ensureActive()
                                        val canvas = Canvas(bitmap)
                                        canvas.translate(0f, (guard - top).toFloat())
                                        canvas.scale(first.pngScale.toFloat(), first.pngScale.toFloat())
                                        draw(canvas, document, page, index, pages.size)
                                        val rows = minOf(bandHeight, pixelHeight - top)
                                        repeat(rows) { row ->
                                            if (row % 32 == 0) coroutineContext.ensureActive()
                                            bitmap.getPixels(pixels, 0, pixelWidth, 0, row + guard, pixelWidth, 1)
                                            appendRow(pixels)
                                        }
                                        top += rows
                                    }
                                }
                            } finally { bitmap.recycle() }
                        }
                    } ?: error(words.writeFailed)
                }
            }
            currentCoroutineContext().ensureActive()
            created.toList()
        } catch (failure: Throwable) {
            created.forEach { runCatching { DocumentsContract.deleteDocument(resolver, it) } }
            throw failure
        }
    }

    private fun documents(requests: List<ExportRequest>, checkpoint: () -> Unit = {}): List<Document> {
        checkpoint()
        require(requests.isNotEmpty())
        require(requests.all { it.format == requests.first().format && it.pngScale == requests.first().pngScale })
        val result = requests.map { checkpoint(); layout(it, checkpoint) }
        require(result.sumOf { it.pages.size } <= MAX_PAGES) { result.first().words.tooManyPages }
        return result
    }

    private data class Line(val text: String, val size: Float, val bold: Boolean = false, val secondary: Boolean = false,
        val gapBefore: Float = 0f, val examSymbol: Boolean = false) {
        val height get() = size * 1.38f
    }
    private data class Card(val occurrence: Occurrence, val records: List<Occurrence>, val span: MinuteSpan,
        val lines: List<Line>, val height: Float, val padding: Float, val outOfWeek: Boolean, val holiday: Boolean, val swatch: CourseSwatch,
        val lane: Int, val lanes: Int, val width: Float)
    private data class Day(val date: LocalDate?, val cards: List<Card>, val rest: Boolean)
    private data class CardPosition(val card: Card, val x: Float, val y: Float, val width: Float, val height: Float)
    private data class AgendaHeading(val period: TodayPeriod, val y: Float)
    private data class PeriodPosition(val period: Period, val top: Float, val bottom: Float)
    private data class Tile(val week: ExportWeek, val days: List<Day>, val periods: List<PeriodPosition>,
        val cards: List<CardPosition>, val headings: List<AgendaHeading>, val width: Float, val height: Float)
    private data class TilePosition(val tile: Tile, val x: Float, val y: Float)
    private data class Page(val unit: ExportUnit, val width: Int, val height: Int, val header: List<Line>, val headerHeight: Float,
        val tiles: List<TilePosition>, val pendingCount: Int, val range: Line, val view: Line) {
        val exams = tiles.sumOf { row -> row.tile.cards.sumOf { it.card.lines.count(Line::examSymbol) } }
    }
    private data class Palette(val dark: Boolean) {
        private val scheme = cridColorScheme(dark)
        val background = scheme.surface.toArgb()
        val ink = scheme.onSurface.toArgb()
        val secondary = scheme.onSurfaceVariant.toArgb()
        val border = scheme.outlineVariant.copy(alpha = .35f).toArgb()
        val heading = scheme.surfaceContainer.toArgb()
        val primary = scheme.primary.toArgb()
        val onPrimary = scheme.onPrimary.toArgb()
        val holidayShade = scheme.onSurface.copy(alpha = .04f).toArgb()
    }
    private data class Document(val request: ExportRequest, val words: Words, val palette: Palette, val pages: List<Page>, val today: LocalDate = LocalDate.now())

    /** Structural evidence comes from the cards actually drawn in the main view. */
    internal data class CardBounds(val left: Float, val top: Float, val right: Float, val bottom: Float, val contentHeight: Float, val durationMinutes: Long)
    internal data class PageInspection(val unit: ExportUnit, val width: Int, val height: Int,
        val courseRecords: List<Pair<LocalDate, Lesson>>, val pendingCount: Int, val weekStarts: List<LocalDate>, val minimumFont: Float,
        val cardBounds: List<CardBounds>, val cardTexts: List<String>, val headerTexts: List<String>, val examSymbols: Int)
    internal fun inspect(request: ExportRequest): List<PageInspection> = layout(request).pages.map { page ->
        val cards = page.tiles.flatMap { it.tile.cards }
        PageInspection(page.unit, page.width, page.height,
            cards.flatMap { it.card.records.map { record -> record.date to record.lesson } },
            page.pendingCount, page.tiles.map { it.tile.week.start },
            (page.header + cards.flatMap { it.card.lines }).minOf { it.size },
            page.tiles.flatMap { tile -> tile.tile.cards.map { position ->
                CardBounds(tile.x + position.x, tile.y + position.y, tile.x + position.x + position.width,
                    tile.y + position.y + position.height, position.card.height,
                    (position.card.span.end - position.card.span.start).toLong())
            } }, cards.map { it.card.lines.joinToString("\n") { line -> line.text } }, page.header.map { it.text }, page.exams)
    }

    private fun layout(request: ExportRequest, checkpoint: () -> Unit = {}): Document {
        checkpoint()
        val words = Words(request.settings.language, systemLocale)
        val text = TextLayout()
        val palette = Palette(when (request.settings.theme) {
            ThemeMode.DARK -> true
            ThemeMode.LIGHT -> false
            ThemeMode.SYSTEM -> systemDark
        })
        require(request.to >= request.from) { words.badDates }
        require(ChronoUnit.DAYS.between(request.from, request.to) < 732) { words.rangeTooLong }
        require(request.plan.semesterId == request.semester.id) { words.wrongPlan }
        if (request.format == ExportFormat.PNG) require(request.pngScale in 1..3) { words.badScale }
        val units = ExportUnits.pages(request.view, request.semester, request.from, request.to, request.settings.weekStartsSunday)
        val schedule = ScheduleEngine.prepare(request.semester, request.plan, request.settings, request.calendar)
        val pages = units.map { unit ->
            checkpoint()
            val prepared = unit.weeks.map { week -> week to week.days.map { date ->
                checkpoint()
                prepareDay(request, schedule, words, palette, text, date, checkpoint)
            } }
            val tiles = if (request.view == ExportView.DAY) {
                prepared.map { (week, days) -> measureAgenda(request, week, days) }
            } else {
                val axes = ExportTimeline.pagePositions(prepared.map { timelineInput(request, it.second) })
                prepared.mapIndexed { index, (week, days) -> measureGrid(request, week, days, axes[index]) }
            }
            val columns = when (request.view) { ExportView.MONTH -> 2; ExportView.SEMESTER -> if (tiles.size > 6) 3 else 2; else -> 1 }.coerceAtMost(tiles.size)
            val tileWidth = tiles.first().width
            val width = ceil(MARGIN * 2 + columns * tileWidth + (columns - 1) * TILE_GAP).toInt()
            val pending = pendingCount(request, unit)
            val scale = if (columns >= 2) 1.5f else 1f
            val view = Line(words.view(request.view), 20f * scale, bold = true)
            val dateRange = if (request.view == ExportView.DAY) words.date(unit.from) else "${unit.from}  –  ${unit.to}"
            val range = Line(dateRange, 20f * scale, secondary = true)
            val textWidth = width - MARGIN * 2
            val header = text.wrap(request.plan.name, textWidth, (if (request.view == ExportView.DAY) 40f else 52f) * scale, true) +
                text.wrap(request.semester.name, textWidth, 22f * scale, secondary = true) +
                if (pending > 0) text.wrap(words.pendingCount(pending), textWidth, 19f * scale, secondary = true) else emptyList()
            val headerHeight = MARGIN + view.height + 14f + header.sumOf { it.height.toDouble() }.toFloat() + 44f
            val positions = mutableListOf<TilePosition>()
            var y = headerHeight
            tiles.chunked(columns).forEach { row ->
                row.forEachIndexed { column, tile -> positions += TilePosition(tile, MARGIN + column * (tileWidth + TILE_GAP), y) }
                y += row.maxOf { it.height } + TILE_GAP
            }
            val height = ceil(y + FOOTER).toInt()
            require(width > 0 && height > 0) { words.tooMuchText }
            if (request.format == ExportFormat.PNG) require(
                width.toLong() * height * request.pngScale * request.pngScale <= MAX_PIXELS &&
                    width.toLong() * request.pngScale <= MAX_PNG_WIDTH && height.toLong() * request.pngScale <= MAX_PNG_HEIGHT
            ) { words.tooManyPixels }
            Page(unit, width, height, header, headerHeight, positions, pending, range, view)
        }
        return Document(request, words, palette, pages)
    }

    private fun prepareDay(request: ExportRequest, schedule: PreparedSchedule, words: Words, palette: Palette,
        text: TextLayout, date: LocalDate?, checkpoint: () -> Unit): Day {
        if (date == null) return Day(null, emptyList(), false)
        val agenda = request.view == ExportView.DAY
        val occurrences = schedule.occurrences(date).let { if (agenda) it.filter { occurrence -> occurrence.isActual } else it }
        val periodStarts = if (agenda) emptySet() else request.semester.periods.mapTo(HashSet()) { LocalTime.parse(it.start) }
        val periodEnds = if (agenda) emptySet() else request.semester.periods.mapTo(HashSet()) { LocalTime.parse(it.end) }
        val padding = if (agenda) DAY_CARD_PAD else CARD_PAD
        fun card(item: Occurrence, records: List<Occurrence>, span: MinuteSpan, items: List<Occurrence>,
            out: Boolean, holiday: Boolean, status: String, lane: Int, lanes: Int): Card {
            checkpoint()
            val width = if (agenda) (DAY_AXIS_WIDTH + DAY_GAP + DAY_CARD_WIDTH + DAY_GAP) / lanes - DAY_AXIS_WIDTH - 2 * DAY_GAP
                else (CARD_WIDTH + GAP) / lanes - GAP
            val textWidth = width - padding * 2
            val lines = mutableListOf<Line>()
            fun title(value: String, gap: Float = 0f, exam: Boolean = false) {
                val size = if (agenda) 30f else 24f
                val wrapped = text.wrap(value, textWidth - if (exam) size * 1.3f else 0f, size, true)
                wrapped.forEachIndexed { index, line ->
                    lines += if (index == 0) line.copy(gapBefore = gap, examSymbol = exam) else line
                }
            }
            fun field(value: String) {
                if (value.isBlank()) return
                val wrapped = text.wrap(value, textWidth, if (agenda) 23f else 19f, secondary = true)
                lines += wrapped.mapIndexed { index, line -> if (index == 0) line.copy(gapBefore = if (agenda) 8f else 5f) else line }
            }
            fun time(entry: Occurrence) = "${entry.start.format(TIME)}–${entry.end.format(TIME)}"
            fun details(entry: Occurrence) {
                if (entry.lesson.location.isNotBlank()) field(words.location + courseLocationSpacing(entry.lesson.location))
                if (entry.lesson.teacher.isNotBlank()) field(words.teacher + courseTextSpacing(entry.lesson.teacher))
            }
            if (items.any { it.course.isExam }) {
                // An overlapping class may share the exam's title. Keep each time and room
                // with its own title, leaving private lesson notes out of shared documents.
                items.forEachIndexed { index, entry ->
                    val gap = if (index == 0) 0f else 12f
                    title(courseNameSpacing(entry.course.name), gap, exam = entry.course.isExam)
                    if (!agenda || items.size > 1) field(time(entry))
                    details(entry)
                }
            } else if (agenda && items.size == 1) {
                title(courseNameSpacing(item.course.name))
                details(item)
            } else {
                // A custom endpoint has no period label, so include every range in title order.
                val showTimes = agenda || items.any { it.start !in periodStarts || it.end !in periodEnds }
                val names = items.map { courseNameSpacing(it.course.name) }
                title((if (showTimes) names else names.distinct()).joinToString(" / "))
                if (showTimes) field(items.joinToString(" / ", transform = ::time))
                field(items.map { courseLocationSpacing(it.lesson.location) }.filter { it.isNotBlank() }.distinct().joinToString(" / "))
                field(items.map { courseTextSpacing(it.lesson.teacher) }.filter { it.isNotBlank() }.distinct().joinToString(" / "))
            }
            // Keep cancellations legible in monochrome print.
            if (!agenda) field(status)
            val height = lines.sumOf { (it.height + it.gapBefore).toDouble() }.toFloat() + padding * 2
            val swatch = CourseColors.swatch(courseColor(item.course), dark = palette.dark, outOfWeek = out,
                holiday = holiday, surface = palette.background, exam = item.course.isExam)
            return Card(item, records, span, lines, height, padding, out, holiday, swatch, lane, lanes, width)
        }
        val cards = if (agenda) timetableGroups(occurrences).flatMap { group ->
            val courses = group.courses
            if (courses.size > 3) {
                listOf(card(group.representative, courses.flatMap { it.occurrences.distinctBy { record -> record.lesson } },
                    group.span, courses.map { it.representative }, false, false, "", 0, 1))
            } else courses.mapIndexed { index, display ->
                val item = display.representative
                card(item, display.occurrences.distinctBy { it.lesson }, MinuteSpan(item.start.minuteOfDay(), item.end.minuteOfDay()),
                    listOf(item), false, false, "", index, courses.size)
            }
        } else timetableGroups(occurrences, maximumLanes = 2).map { group ->
            val items = group.courses.sortedBy { !it.representative.isActual }.map { it.representative }
            val out = group.occurrences.all { OccurrenceStatus.OUT_OF_WEEK in it.statuses }
            val holiday = group.occurrences.all { OccurrenceStatus.HOLIDAY in it.statuses }
            val status = (items.map(words::status).filter { it.isNotBlank() }.distinct() +
                when {
                    group.hasConflict -> listOf("${words.overlap} · ${group.conflictCourseCount}")
                    group.lanes > 1 && group.representative.isActual -> listOf(words.overlap)
                    else -> emptyList()
                }).joinToString(" · ")
            card(group.representative, group.courses.flatMap { it.occurrences.distinctBy { record -> record.lesson } }, group.span,
                items, out, holiday, status, group.lane, group.lanes)
        }
        return Day(date, cards, schedule.isHoliday(date))
    }

    private fun measureAgenda(request: ExportRequest, week: ExportWeek, days: List<Day>): Tile {
        val cards = days.single().cards
        val reference = todayReferenceDuration(request.semester.periods)
        val scale = TodayAgendaScale(reference, 2f, 1f)
        val content = cards.map { card ->
            ceil(card.height - card.padding * 2 + scale.verticalPaddingPixels(card.span.end - card.span.start) * 2).toInt()
        }
        val heights = todayAgendaHeights(cards.map { it.span }, content, 2f, 1f, reference)
        val headings = mutableListOf<AgendaHeading>()
        val positions = mutableListOf<CardPosition>()
        var y = 0f
        for (first in cards.indices) {
            if (cards[first].lane != 0) continue
            val period = todayPeriod(cards[first].occurrence.start)
            if (headings.lastOrNull()?.period != period) {
                if (headings.isNotEmpty()) y += 24f
                headings += AgendaHeading(period, y)
                y += 48f
            }
            val indices = first until first + cards[first].lanes
            for (index in indices) {
                val original = cards[index]
                val padding = scale.verticalPaddingPixels(original.span.end - original.span.start).toFloat()
                val card = original.copy(height = content[index].toFloat(), padding = padding)
                val left = DAY_AXIS_WIDTH + DAY_GAP + card.lane * (card.width + DAY_AXIS_WIDTH + 2 * DAY_GAP)
                positions += CardPosition(card, left, y, card.width, heights[index].toFloat())
            }
            y += indices.maxOf { heights[it] } + DAY_GAP
        }
        return Tile(week, days, emptyList(), positions, headings, DAY_AXIS_WIDTH + DAY_GAP + DAY_CARD_WIDTH, maxOf(120f, y))
    }

    private fun timelineInput(request: ExportRequest, days: List<Day>): ExportTimeline.Input {
        val cards = days.flatMap { it.cards }
        if (cards.isEmpty()) return ExportTimeline.Input(emptyList(), emptyList())
        val periods = request.semester.periods.map { ExportTimeline.Span(LocalTime.parse(it.start).minuteOfDay(),
            LocalTime.parse(it.end).minuteOfDay(), PERIOD_HEIGHT) }
        val periodMinutes = periods.flatMap { listOf(it.start, it.end) }
        return ExportTimeline.Input((cards.flatMap { listOf(it.span.start, it.span.end) } + periodMinutes).distinct().sorted(), cards.map {
            ExportTimeline.Span(it.span.start, it.span.end, it.height + GAP)
        }, periods)
    }

    private fun measureGrid(request: ExportRequest, week: ExportWeek, days: List<Day>, axis: Map<Int, Float>): Tile {
        val cards = days.flatMapIndexed { index, day -> day.cards.map { card ->
            val top = axis.getValue(card.span.start)
            val left = AXIS_WIDTH + GAP + index * (CARD_WIDTH + GAP) + card.lane * (card.width + GAP)
            CardPosition(card, left, TILE_HEADER + top, card.width,
                axis.getValue(card.span.end) - top - GAP)
        } }
        val periods = if (axis.isEmpty()) emptyList() else request.semester.periods.map { period ->
            PeriodPosition(period, axis.getValue(LocalTime.parse(period.start).minuteOfDay()),
                axis.getValue(LocalTime.parse(period.end).minuteOfDay()))
        }
        return Tile(week, days, periods, cards, emptyList(), AXIS_WIDTH + days.size * (CARD_WIDTH + GAP),
            TILE_HEADER + maxOf(100f, axis.values.maxOrNull() ?: 0f) + 14f)
    }

    private fun pendingCount(request: ExportRequest, unit: ExportUnit): Int {
        val weeks = unit.dates.mapNotNull { ScheduleEngine.weekNumber(request.semester, it, request.settings.weekStartsSunday) }.toSet()
        return request.plan.courses.sumOf { course -> course.lessons.count { lesson -> lesson.unscheduled && lesson.weeks.any { it in weeks } } }
    }

    private fun draw(canvas: Canvas, document: Document, page: Page, pageIndex: Int, totalPages: Int) {
        val palette = document.palette
        val agenda = document.request.view == ExportView.DAY
        canvas.drawColor(palette.background)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        val examMark = if (page.exams > 0) app.getDrawable(R.drawable.ms_edit_document)?.mutate() else null
        fun line(value: Line, x: Float, top: Float) = drawLine(canvas, paint, value, x, top, if (value.secondary) palette.secondary else palette.ink)
        fun centered(value: Line, center: Float, top: Float, foreground: Int? = null) {
            paint.textSize = value.size
            paint.typeface = if (value.bold) BOLD_TYPEFACE else REGULAR_TYPEFACE
            val shift = OpticalAlignment.shift(value.text, paint.typeface, paint.textSize)
            drawLine(canvas, paint, value, center - paint.measureText(value.text) / 2 + shift, top,
                foreground ?: if (value.secondary) palette.secondary else palette.ink)
        }
        fun right(label: Line, x: Float, y: Float) {
            paint.typeface = if (label.bold) BOLD_TYPEFACE else REGULAR_TYPEFACE
            paint.textSize = label.size
            line(label, x - paint.measureText(label.text), y)
        }
        val rightEdge = page.width - MARGIN
        var y = drawLine(canvas, paint, page.view, MARGIN, MARGIN, palette.primary) + 14f
        right(page.range, rightEdge, MARGIN)
        page.header.forEach { y = line(it, MARGIN, y) }
        paint.color = palette.border
        paint.strokeWidth = 1.5f
        canvas.drawLine(MARGIN, page.headerHeight - 22f, rightEdge, page.headerHeight - 22f, paint)
        page.tiles.forEach { position ->
            val tile = position.tile
            if (canvas.quickReject(position.x, position.y, position.x + tile.width, position.y + tile.height + 16f)) return@forEach
            if (agenda) {
                tile.headings.forEach {
                    drawLine(canvas, paint, Line(document.words.period(it.period), 23f, true),
                        position.x, position.y + it.y, palette.primary)
                }
                if (tile.cards.isEmpty()) line(Line(document.words.noClasses, 24f, secondary = true), position.x + DAY_AXIS_WIDTH + DAY_GAP, position.y + 24f)
            } else {
                val visibleDate = tile.days.firstNotNullOfOrNull { it.date }
                val week = visibleDate?.let { ScheduleEngine.weekNumber(document.request.semester, it, document.request.settings.weekStartsSunday) }
                val weekName = week?.let(document.words::week) ?: document.words.outsideSemester
                drawLine(canvas, paint, Line(weekName, 28f, true), position.x, position.y, palette.primary)
                if (page.tiles.size > 1) {
                    right(Line("${tile.week.start}  –  ${tile.week.start.plusDays(6)}", 20f, secondary = true),
                        position.x + tile.width, position.y + 5f)
                }
                val bodyY = position.y + TILE_HEADER
                val bandY = position.y + SECTION_TITLE
                paint.style = Paint.Style.FILL
                paint.color = palette.heading
                canvas.drawRoundRect(position.x, bandY, position.x + tile.width, bodyY - 14f, 18f, 18f, paint)
                centered(Line(document.words.periodLabel, 18f, secondary = true), position.x + AXIS_WIDTH / 2, bandY + 23f)
                tile.periods.forEach { period ->
                    val lineY = bodyY + period.top
                    paint.color = palette.border; paint.strokeWidth = 1.3f
                    canvas.drawLine(position.x + AXIS_WIDTH + GAP, lineY, position.x + tile.width, lineY, paint)
                    val labels = listOf(Line(period.period.number.toString(), 21f, true),
                        Line(period.period.start, 16f, secondary = true), Line(period.period.end, 16f, secondary = true))
                    var labelY = bodyY + (period.top + period.bottom - labels.sumOf { it.height.toDouble() }.toFloat()) / 2
                    labels.forEach { label ->
                        centered(label, position.x + AXIS_WIDTH / 2, labelY)
                        labelY += label.height
                    }
                }
                tile.days.forEachIndexed { index, day ->
                    val x = position.x + AXIS_WIDTH + GAP + index * (CARD_WIDTH + GAP)
                    if (day.rest) {
                        val rect = RectF(x, bodyY, x + CARD_WIDTH, position.y + tile.height)
                        paint.color = palette.holidayShade
                        canvas.drawRoundRect(rect, 16f, 16f, paint)
                    }
                    day.date?.let { date ->
                        val today = date == document.today
                        val center = x + CARD_WIDTH / 2
                        val numberX = center - 36f
                        if (today) {
                            paint.style = Paint.Style.FILL
                            paint.color = palette.primary
                            canvas.drawCircle(numberX, bandY + 35f, 26f, paint)
                        }
                        centered(Line(date.dayOfMonth.toString(), 26f, true), numberX, bandY + 17f,
                            if (today) palette.onPrimary else palette.ink)
                        centered(Line(document.words.weekday(date), 21f, secondary = true), center + 34f, bandY + 21f)
                    }
                }
                if (tile.cards.isEmpty()) centered(Line(document.words.noClasses, 24f, secondary = true),
                    position.x + AXIS_WIDTH + (tile.width - AXIS_WIDTH) / 2, bodyY + 24f)
            }
            tile.cards.forEach cardLoop@ { cardPosition ->
                val x = position.x + cardPosition.x
                val top = position.y + cardPosition.y
                if (canvas.quickReject(position.x - 1f, top - 1f, x + cardPosition.width + 1f, top + cardPosition.height + 1f)) return@cardLoop
                if (agenda) {
                    val center = x - DAY_GAP - DAY_AXIS_WIDTH / 2
                    val startY = top + cardPosition.card.padding
                    centered(Line(cardPosition.card.occurrence.start.format(TIME), 26f, true), center, startY)
                    centered(Line(cardPosition.card.occurrence.end.format(TIME), 21f, secondary = true), center, startY + 38f)
                }
                drawCard(canvas, paint, cardPosition.card, x, top, cardPosition.width, cardPosition.height, agenda, examMark)
            }
        }
        paint.color = palette.border
        paint.strokeWidth = 1.5f
        canvas.drawLine(MARGIN, page.height - 78f, rightEdge, page.height - 78f, paint)
        val baseline = page.height - 56f
        drawLine(canvas, paint, Line("Crid Next", 19f, true), MARGIN, baseline, palette.primary)
        if (examMark != null) {
            drawLine(canvas, paint, Line(document.words.examLegend(page.exams), 18f, secondary = true),
                MARGIN + 144f, baseline, palette.secondary, examMark, markSize = 24f)
        }
        right(Line("${pageIndex + 1}  /  $totalPages", 18f, secondary = true), rightEdge, baseline)
    }

    private fun drawSymbol(canvas: Canvas, symbol: Drawable, left: Float, top: Float, size: Float, tint: Int) {
        symbol.setTint(tint)
        symbol.setBounds(left.roundToInt(), top.roundToInt(), (left + size).roundToInt(), (top + size).roundToInt())
        symbol.draw(canvas)
    }

    private fun drawCard(canvas: Canvas, paint: Paint, card: Card, x: Float, top: Float, width: Float, height: Float,
        agenda: Boolean, examMark: Drawable?) {
        if (canvas.quickReject(x - 1f, top - 1f, x + width + 1f, top + height + 1f)) return
        val swatch = card.swatch
        val rect = RectF(x, top, x + width, top + height)
        val radius = if (agenda) 22f else 16f
        paint.style = Paint.Style.FILL; paint.pathEffect = null; paint.color = swatch.fill
        canvas.drawRoundRect(rect, radius, radius, paint)
        if (card.outOfWeek) {
            paint.style = Paint.Style.STROKE; paint.strokeWidth = 2.1f; paint.color = swatch.outline; paint.pathEffect = OUT_OF_WEEK_DASH
            canvas.drawRoundRect(RectF(x + 1.1f, top + 1.1f, x + width - 1.1f, top + height - 1.1f), radius, radius, paint)
        }
        paint.pathEffect = null; paint.style = Paint.Style.FILL
        var y = top + card.padding
        val horizontalPadding = if (agenda) DAY_CARD_PAD else CARD_PAD
        card.lines.forEach { line ->
            y += line.gapBefore
            val left = x + horizontalPadding
            val mark = if (line.examSymbol) examMark else null
            val color = if (line.secondary) androidx.core.graphics.ColorUtils.blendARGB(swatch.content, swatch.fill, .12f)
                else swatch.content
            y = drawLine(canvas, paint, line, left, y, color, mark)
        }
    }

    private fun drawLine(canvas: Canvas, paint: Paint, line: Line, x: Float, top: Float, foreground: Int,
        mark: Drawable? = null, markSize: Float = line.size): Float {
        paint.style = Paint.Style.FILL; paint.pathEffect = null; paint.color = foreground
        paint.textSize = line.size
        paint.typeface = if (line.bold) BOLD_TYPEFACE else REGULAR_TYPEFACE
        val baseline = top - paint.fontMetrics.ascent
        var origin = x
        if (mark != null) {
            // Use the ink in this first line, including the actual typeface and
            // script. The legend uses a larger symbol than its label.
            val ink = Rect()
            paint.getTextBounds(line.text, 0, line.text.length, ink)
            val center = if (ink.isEmpty) top + line.height / 2 else baseline + ink.exactCenterY()
            drawSymbol(canvas, mark, x, center - markSize / 2, markSize, foreground)
            origin += markSize * 1.3f
        }
        canvas.drawText(line.text, origin, baseline, paint)
        return top + line.height
    }

    /** A document reuses identical course labels across weeks; release the cache after layout. */
    private class TextLayout {
        private data class Key(val text: String, val width: Float, val size: Float, val bold: Boolean, val secondary: Boolean)
        private val cache = HashMap<Key, List<Line>>()
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG)

        /** Prefer language-aware line opportunities; split long words at grapheme boundaries. */
        fun wrap(text: String, width: Float, size: Float, bold: Boolean = false, secondary: Boolean = false): List<Line> {
            val key = Key(text, width, size, bold, secondary)
            cache[key]?.let { return it }
            paint.textSize = size
            paint.typeface = if (bold) BOLD_TYPEFACE else REGULAR_TYPEFACE
            val result = text.replace("\r\n", "\n").split('\n').flatMap { paragraph ->
                if (paragraph.isEmpty()) return@flatMap listOf(Line("", size, bold, secondary))
                val characters = java.text.BreakIterator.getCharacterInstance(Locale.ROOT).apply { setText(paragraph) }
                val opportunities = java.text.BreakIterator.getLineInstance(Locale.ROOT).apply { setText(paragraph) }
                val lines = mutableListOf<Line>()
                var start = 0
                while (start < paragraph.length) {
                    var boundary = characters.following(start)
                    var fitted = start
                    while (boundary != java.text.BreakIterator.DONE) {
                        if (paint.measureText(paragraph, start, boundary) > width) {
                            if (fitted == start) fitted = boundary
                            break
                        }
                        fitted = boundary
                        boundary = characters.next()
                    }
                    val preferred = if (fitted == paragraph.length || opportunities.isBoundary(fitted)) fitted else opportunities.preceding(fitted)
                    val end = preferred.takeIf { it > start } ?: fitted
                    lines += Line(paragraph.substring(start, end).trimEnd(), size, bold, secondary)
                    start = end
                    while (start < paragraph.length && paragraph[start].isWhitespace()) start++
                }
                lines
            }
            if (cache.size < 1024) cache[key] = result
            return result
        }
    }

    private fun courseColor(course: Course): Int = course.color.takeIf { it != 0 } ?: CourseColors.colorFor(course.name)
    private class Words(language: Language, system: Locale) {
        private val uiText = UiText(language, system)
        private val english = language == Language.EN || language == Language.SYSTEM && system.language != "zh"
        private val traditional = language == Language.ZH_TW || language == Language.SYSTEM && (system.country in setOf("TW", "HK", "MO") || system.script == "Hant")
        private fun t(cn: String, en: String, tw: String = cn) = if (english) en else if (traditional) tw else cn
        val noClasses = t("无课程", "No classes", "無課程")
        val outsideSemester = t("学期外", "Outside semester", "學期外")
        val overlap = t("时间重叠", "Overlapping time", "時間重疊")
        fun examLegend(count: Int) = t("$count 场考试", if (count == 1) "1 Exam" else "$count Exams", "$count 場考試")
        val periodLabel = t("节次", "Period", "節次")
        fun pendingCount(count: Int) = t("另有 $count 项待排课", "$count unscheduled class ${if (count == 1) "entry" else "entries"}", "另有 $count 項待排課")
        val location = t("地点： ", "Location: ", "地點： ")
        val teacher = t("教师： ", "Teacher: ", "教師： ")
        fun period(period: TodayPeriod) = when (period) {
            TodayPeriod.MORNING -> t("上午", "Morning")
            TodayPeriod.AFTERNOON -> t("下午", "Afternoon")
            TodayPeriod.EVENING -> t("晚上", "Evening")
        }
        val chooseFolder = t("请选择保存文件夹", "Choose a destination folder", "請選擇儲存資料夾")
        val writeFailed = t("无法保存文件，请检查所选位置的写入权限和剩余空间", "Could not save. Check the destination permission and free space.", "無法儲存檔案，請檢查所選位置的寫入權限與剩餘空間")
        val badDates = t("结束日期不能早于起始日期", "The end date must not precede the start date.", "結束日期不能早於起始日期")
        val rangeTooLong = t("一次最多导出两年的日期范围", "Export up to two years at a time.", "一次最多匯出兩年的日期範圍")
        val wrongPlan = t("所选方案不属于此学期", "The selected plan does not belong to this semester.", "所選方案不屬於此學期")
        val badScale = t("请选择 1、2 或 3 倍图片分辨率", "Choose an image resolution of 1×, 2× or 3×.", "請選擇 1、2 或 3 倍圖片解析度")
        val tooManyPixels = t("此分辨率下图片过大，请降低分辨率或选择 PDF", "The image is too large at this resolution. Choose a lower resolution or PDF.", "此解析度下圖片過大，請降低解析度或選擇 PDF")
        val tooMuchText = t("部分课程文字过长，无法完整排入一页，请选择日视图或检查课程内容", "Some course text is too long for a page. Choose day view or check the course details.", "部分課程文字過長，無法完整排入一頁，請選擇日視圖或檢查課程內容")
        val tooManyPages = t("导出超过 750 页，请缩小日期范围", "The export exceeds 750 pages. Choose a shorter date range.", "匯出超過 750 頁，請縮小日期範圍")
        fun view(view: ExportView) = when(view) {
            ExportView.DAY -> t("日课表", "Daily timetable", "日課表")
            ExportView.WEEK -> t("周课表", "Weekly timetable", "週課表")
            ExportView.MONTH -> t("月课表", "Monthly timetable", "月課表")
            ExportView.SEMESTER -> t("学期课表", "Semester timetable", "學期課表")
        }
        fun week(week: Int) = t("第 $week 周", "Week $week", "第 $week 週")
        fun date(date: LocalDate): String = uiText.date(date)
        fun weekday(date: LocalDate): String = uiText.weekday(date)
        fun status(item: Occurrence): String = buildList {
            if (OccurrenceStatus.OUT_OF_WEEK in item.statuses) add(t("非本周", "Not this week", "非本週"))
            if (OccurrenceStatus.HOLIDAY in item.statuses) add(listOf(holidayName(item.holidayName.orEmpty()), t("休假停课", "Holiday · no class", "休假停課")).filter { it.isNotBlank() }.joinToString(" · "))
            if (OccurrenceStatus.MAKEUP in item.statuses) add(t("调休补课", "Make-up class", "調休補課"))
        }.joinToString(" · ")

        private fun holidayName(name: String) = when (name.trim().lowercase(Locale.ROOT)) {
            "元旦", "new year's day" -> t("元旦", "New Year's Day", "元旦")
            "春节", "春節", "spring festival", "chinese new year" -> t("春节", "Spring Festival", "春節")
            "清明节", "清明節", "qingming festival" -> t("清明节", "Qingming Festival", "清明節")
            "劳动节", "勞動節", "labour day", "labor day" -> t("劳动节", "Labour Day", "勞動節")
            "端午节", "端午節", "dragon boat festival" -> t("端午节", "Dragon Boat Festival", "端午節")
            "中秋节", "中秋節", "mid-autumn festival" -> t("中秋节", "Mid-Autumn Festival", "中秋節")
            "国庆节", "國慶節", "national day" -> t("国庆节", "National Day", "國慶節")
            else -> name
        }
    }

    private companion object {
        const val MARGIN = 48f
        const val GAP = 12f
        const val CARD_PAD = 14f
        const val DAY_CARD_PAD = 24f
        const val DAY_AXIS_WIDTH = 108f
        const val DAY_GAP = 16f
        const val SECTION_TITLE = 52f
        const val TILE_HEADER = 136f
        const val TILE_GAP = 40f
        const val AXIS_WIDTH = 84f
        // Reserve three complete lines for the period number and its start and end.
        const val PERIOD_HEIGHT = 76f
        const val CARD_WIDTH = 252f
        const val DAY_CARD_WIDTH = 640f
        const val FOOTER = 88f
        const val BITMAP_PIXELS = 24_000_000L
        const val BAND_PIXELS = 1_048_576
        const val BAND_GUARD_ROWS = 4
        const val MAX_PIXELS = 192_000_000L
        const val MAX_PNG_WIDTH = 16_384
        const val MAX_PNG_HEIGHT = 65_535
        const val MAX_PAGES = 750
        val TIME: DateTimeFormatter = DateTimeFormatter.ofPattern("HH:mm")
        val REGULAR_TYPEFACE: Typeface = Typeface.create("sans-serif", Typeface.NORMAL)
        val BOLD_TYPEFACE: Typeface = Typeface.create("sans-serif", Typeface.BOLD)
        val OUT_OF_WEEK_DASH = DashPathEffect(floatArrayOf(8.75f, 5.25f), 0f)
    }
}
