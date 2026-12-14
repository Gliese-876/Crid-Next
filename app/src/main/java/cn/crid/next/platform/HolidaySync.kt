package cn.crid.next.platform

import android.net.Network
import cn.crid.next.core.HolidayCalendar
import cn.crid.next.core.HolidayDay
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.URL
import java.text.Normalizer
import java.time.Instant
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import javax.net.ssl.HttpsURLConnection
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.coroutines.coroutineContext

/** Only a complete, signed State Council notice can replace the saved dates for its year. */
object HolidaySync {
    private const val MAX_RESPONSE_BYTES = 1_048_576
    private const val TIMEOUT_MS = 5_000
    private val sources = mapOf(
        2026 to listOf(HolidayDefaults.SOURCE,
            "https://www.beijing.gov.cn/zhengce/zhengcefagui/202511/t20251104_4258873.html"),
        2027 to listOf(HolidayDefaults.SOURCE_2027,
            "https://www.xinhuanet.com/politics/20261105/f90cd6ad4df94ab4833b141e52ccfc13/c.html"),
    )
    private const val DIRECTORY = "https://www.shanghai.gov.cn/gwyxx/index.html"
    private val allowedHosts = setOf("www.gov.cn", "www.shanghai.gov.cn", "www.beijing.gov.cn", "www.xinhuanet.com",
        "raw.githubusercontent.com")
    private val paper = Regex("""https://www\.gov\.cn/zhengce/(?:zhengceku|content)/[0-9]{6}/content_[0-9]{6,10}\.htm""")

    internal fun governmentListing(html: String, year: Int): List<String> {
        if (html.length > MAX_RESPONSE_BYTES) return emptyList()
        val link = Regex("""<a\b[^>]{0,1024}?\bhref\s*=\s*["'](${paper.pattern})["'][^>]{0,1024}>\s*""" +
            """国务院办公厅关于${year}年部分节假日安排的通知\s*</a>""")
        return link.findAll(html).map { it.groupValues[1] }.distinct().take(2).toList()
    }

    // The public annual index only locates new government papers. Never import its dates or follow arbitrary URLs.
    internal fun officialPapers(index: String, year: Int): List<String> = runCatching {
        if (index.length > 65_536) return emptyList()
        val body = Json.parseToJsonElement(index).jsonObject
        if (body["year"]?.jsonPrimitive?.intOrNull != year) return emptyList()
        body["papers"]?.jsonArray.orEmpty().map { it.jsonPrimitive.content }.filter(paper::matches).distinct().take(2)
    }.getOrDefault(emptyList())

    internal suspend fun fetchYear(year: Int, network: Network?): HolidayCalendar? = withContext(Dispatchers.IO) {
        if (HolidayDefaults.statutory(year).isEmpty()) return@withContext null
        suspend fun read(url: String, index: Boolean = false): String? {
            coroutineContext.ensureActive()
            return try {
                download(url, network, index)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: IOException) {
                null
            } catch (_: SecurityException) {
                null
            }
        }
        val urls = sources[year]
            ?: read(DIRECTORY)?.let { governmentListing(it, year) }?.takeIf { it.isNotEmpty() }
            ?: read("https://raw.githubusercontent.com/NateScarlet/holiday-cn/master/$year.json", true)
                ?.let { officialPapers(it, year) }.orEmpty()
        for (source in urls) {
            val html = read(source) ?: continue
            val parsed = parseNotice(html, year) ?: continue
            return@withContext parsed.copy(source = source, syncedAt = Instant.now().toString())
        }
        null
    }

    private suspend fun download(source: String, network: Network?, index: Boolean): String {
        val url = URL(source)
        require(url.protocol == "https" && url.host in allowedHosts && url.port == -1 && url.userInfo == null)
        val connection = (network?.openConnection(url) ?: url.openConnection()) as HttpsURLConnection
        try {
            connection.connectTimeout = TIMEOUT_MS
            connection.readTimeout = TIMEOUT_MS
            connection.instanceFollowRedirects = false
            connection.setRequestProperty("Accept", if (index) "application/json,text/plain" else "text/html,application/xhtml+xml")
            connection.setRequestProperty("Accept-Encoding", "identity")
            connection.setRequestProperty("User-Agent", "CridNext/1.0 (Android; holiday calendar)")
            if (connection.responseCode != 200) throw IOException("Unexpected HTTP status")
            val contentType = connection.contentType.orEmpty().substringBefore(';').trim().lowercase()
            val accepted = if (index) setOf("application/json", "text/plain") else setOf("text/html", "application/xhtml+xml")
            if (contentType !in accepted) throw IOException("Unexpected response type")
            val limit = if (index) 65_536 else MAX_RESPONSE_BYTES
            if (connection.contentLengthLong > limit) throw IOException("Response too large")
            val deadlineNanos = System.nanoTime() + 15_000_000_000L
            val output = ByteArrayOutputStream()
            connection.inputStream.use { input ->
                val buffer = ByteArray(8_192)
                while (true) {
                    coroutineContext.ensureActive()
                    if (System.nanoTime() > deadlineNanos) throw IOException("Response timed out")
                    val count = input.read(buffer)
                    if (count < 0) break
                    if (output.size() + count > limit) throw IOException("Response too large")
                    output.write(buffer, 0, count)
                }
            }
            return output.toString(Charsets.UTF_8.name())
        } finally {
            connection.disconnect()
        }
    }

    internal fun isVerifiedNotice(html: String): Boolean = parseNotice(html) != null

    /**
     * Parse all seven date sections, then validate the entire result before replacing any data.
     * Date values come from the fetched notice, so a valid amendment changes the saved calendar.
     * The independently verified statutory dates remain distinct from all additional rest days.
     */
    internal fun parseNotice(html: String, year: Int = 2026): HolidayCalendar? = runCatching {
        if (html.length > MAX_RESPONSE_BYTES) return null
        val visible = html
            .replace(Regex("<!--.*?-->", setOf(RegexOption.DOT_MATCHES_ALL)), "")
            .replace(Regex("<(script|style)\\b[^>]*>.*?</\\1\\s*>", setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL)), "")
            .replace(Regex("<[^>]+>"), "")
            .replace(Regex("&#(x[0-9a-f]+|[0-9]+);", RegexOption.IGNORE_CASE)) { match ->
                val value = match.groupValues[1]
                val code = if (value.startsWith("x", true)) value.drop(1).toIntOrNull(16) else value.toIntOrNull()
                if (code != null && Character.isValidCodePoint(code)) String(Character.toChars(code)) else ""
            }
            .replace("&nbsp;", " ")
            .replace("&ensp;", " ")
            .replace("&emsp;", " ")
        val text = canonical(visible).replace("放假1天,不调休。", "放假,共1天。")
        val statutory = HolidayDefaults.statutory(year)
        if (statutory.isEmpty() || !text.contains("国务院办公厅关于${year}年部分节假日安排的通知")) return null
        val number = when (year) {
            2026 -> "7"
            2027 -> "10"
            else -> "[1-9][0-9]?"
        }
        if (!Regex("国办发明电〔${year - 1}〕${number}号").containsMatchIn(text)) return null
        val headings = sectionHeading.findAll(text).toList()
        val names = headings.flatMap { it.groupValues[2].split("、") }
        if (names.take(5) != HolidayDefaults.names.take(5) || names.size != 7 ||
            names.takeLast(2).toSet() != setOf("中秋节", "国庆节") ||
            headings.joinToString("") { it.groupValues[1] } != "一二三四五六七".take(headings.size)) return null
        val signature = text.indexOf("国务院办公厅", headings.last().range.last + 1)
        if (signature < 0) return null
        val signedDate = Regex("^国务院办公厅(${year - 1}|$year)年(\\d{1,2})月(\\d{1,2})日")
            .find(text.substring(signature)) ?: return null
        if (parseDay(signedDate.groupValues[1], signedDate.groupValues[2], signedDate.groupValues[3], "") == null) return null
        val days = mutableListOf<HolidayDay>()
        headings.forEachIndexed { index, heading ->
            val name = heading.groupValues[2]
            val endIndex = headings.getOrNull(index + 1)?.range?.first ?: signature
            val section = text.substring(heading.range.last + 1, endIndex)
            val rest = restSentence.find(section)?.takeIf { it.range.first == 0 } ?: return null
            val first = parseDay(rest.groupValues[1].ifEmpty { year.toString() }, rest.groupValues[2], rest.groupValues[3], rest.groupValues[4]) ?: return null
            val last = if (rest.groupValues[7].isNotEmpty()) parseDay(rest.groupValues[5].ifEmpty { year.toString() },
                rest.groupValues[6].ifEmpty { first.monthValue.toString() }, rest.groupValues[7], rest.groupValues[8]) ?: return null
                else first
            val count = rest.groupValues[9].toLongOrNull() ?: return null
            if (first.year != year || last.year != year || last.isBefore(first) ||
                count !in 1..16 || ChronoUnit.DAYS.between(first, last) + 1 != count) return null
            val labels = name.split("、")
            val required = labels.flatMap { statutory.getValue(it) }.toSet()
            if (required.isEmpty() || required.any { it.isBefore(first) || it.isAfter(last) }) return null
            generateSequence(first) { it.plusDays(1) }.takeWhile { !it.isAfter(last) }.forEach { date ->
                val label = labels.firstOrNull { date in statutory.getValue(it) } ?: labels.first()
                days += HolidayDay(date.toString(), label, statutory = date in required, extraRest = date !in required)
            }
            var remainder = section.substring(rest.range.last + 1)
            if (remainder.firstOrNull()?.isDigit() == true) {
                val workEnd = remainder.indexOf("上班。")
                if (workEnd < 0) return null
                val workText = remainder.substring(0, workEnd)
                val tokens = workText.split("、")
                if (tokens.isEmpty() || tokens.size > 4) return null
                tokens.forEach { token ->
                    val match = workDate.matchEntire(token) ?: return null
                    val date = parseDay(match.groupValues[1].ifEmpty { year.toString() }, match.groupValues[2], match.groupValues[3], match.groupValues[4]) ?: return null
                    // A workday must be a nearby date in this same supported calendar year.
                    if (date.year != year || date.isBefore(first.minusDays(31)) || date.isAfter(last.plusDays(31))) return null
                    days += HolidayDay(date.toString(), labels.first(), workday = true)
                }
                remainder = remainder.substring(workEnd + "上班。".length)
            }
            // The last section may be followed by general prose. Never ignore another date rule.
            if (index != headings.lastIndex && remainder.isNotEmpty()) return null
            if (unparsedDateRule.containsMatchIn(remainder)) return null
        }
        if (days.map { it.date }.distinct().size != days.size || days.count { it.statutory } != statutory.values.flatten().distinct().size) return null
        HolidayCalendar(year = year, days = days.sortedBy { it.date })
    }.getOrNull()

    internal fun refreshed(current: HolidayCalendar, parsed: HolidayCalendar, source: String, now: Instant): HolidayCalendar {
        val confirmed = current.days.filter { it.workday && it.teachingDate != null }
            .groupBy { it.date }
            .mapValues { (_, entries) ->
                entries.mapNotNull { it.teachingDate }.distinct().singleOrNull()?.takeIf { date ->
                    runCatching { LocalDate.parse(date) }.isSuccess
                }
            }
        return parsed.copy(
            days = parsed.days.map { day -> if (day.workday) day.copy(teachingDate = confirmed[day.date]) else day },
            syncedAt = now.toString(),
            source = source,
        )
    }

    private fun parseDay(year: String, month: String, day: String, note: String): LocalDate? = runCatching {
        val date = LocalDate.of(year.toInt(), month.toInt(), day.toInt())
        val weekday = Regex("周([一二三四五六日天])").findAll(note).toList()
        if (note.contains("周") && (weekday.size != 1 || note.count { it == '周' } != 1)) return null
        if (weekday.isNotEmpty()) {
            val announced = "一二三四五六日".indexOf(weekday.single().groupValues[1].replace("天", "日")) + 1
            if (date.dayOfWeek.value != announced) return null
        }
        date
    }.getOrNull()

    private fun canonical(value: String): String {
        val traditional = "國務辦廳關於節發電號週農曆臘勞動慶調"
        val simplified = "国务办厅关于节发电号周农历腊劳动庆调"
        val normalized = Normalizer.normalize(value, Normalizer.Form.NFKC)
        return buildString(normalized.length) {
            normalized.forEach { char ->
                if (!char.isWhitespace() && char != '\u00a0' && char != '\u200b') {
                    val index = traditional.indexOf(char)
                    append(if (index >= 0) simplified[index] else char)
                }
            }
        }
    }

    private val holidayNames = HolidayDefaults.names + listOf("国庆节、中秋节", "中秋节、国庆节")
    private val sectionHeading = Regex("([一二三四五六七])、(${holidayNames.joinToString("|")}):")
    private val restSentence = Regex(
        "^(?:(\\d{4})年)?(\\d{1,2})月(\\d{1,2})日(?:\\(([^()]{0,50})\\))?" +
            "(?:至(?:(\\d{4})年)?(?:(\\d{1,2})月)?(\\d{1,2})日(?:\\(([^()]{0,50})\\))?)?" +
            "放假(?:调休)?,共(\\d{1,2})天。")
    private val workDate = Regex("(?:(\\d{4})年)?(\\d{1,2})月(\\d{1,2})日(?:\\(([^()]{0,50})\\))?")
    private val unparsedDateRule = Regex("\\d{1,4}[年月日]|放假|上班|调休|补班|补课")
}
