package cn.crid.next.ui

import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import cn.crid.next.core.Occurrence
import cn.crid.next.core.courseLocationSpacing
import cn.crid.next.core.courseNameSpacing
import cn.crid.next.core.displayCourses
import cn.crid.next.core.isInProgress
import cn.crid.next.core.upcoming
import java.time.Duration
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZonedDateTime

internal enum class TodayCoursePhase { BEFORE_CLASS, IN_CLASS, BREAK, FINISHED, EMPTY, PAST_DAY, FUTURE_DAY }

internal data class TodayCourseStatus(
    val phase: TodayCoursePhase,
    val date: LocalDate,
    val today: LocalDate,
    val total: Int,
    val current: List<Occurrence>,
    val next: List<Occurrence>,
    val minutesToNext: Long?,
    val examCount: Int = 0,
)

/** When classes and exams start together, the limited preview should never hide an exam. */
private fun List<Occurrence>.examsFirst(): List<Occurrence> =
    if (size > 1 && any { it.course.isExam }) sortedBy { !it.course.isExam } else this

/** Both the timeline and the changing minute-by-minute summary refer to the same sessions. */
internal class DayAgenda(
    private val date: LocalDate, occurrences: List<Occurrence>,
    followingDay: () -> List<Occurrence> = { emptyList() },
) {
    private val cards = displayCourses(occurrences.filter { it.date == date && it.isActual })
    val items = cards.map { it.representative }
    private val examCount = items.count { it.course.isExam }
    private val following by lazy(LazyThreadSafetyMode.NONE) {
        val future = displayCourses(followingDay().filter { it.date > date && it.isActual })
        val first = future.firstOrNull()?.representative
        if (first == null) emptyList() else future.takeWhile {
            it.representative.date == first.date && it.representative.start == first.start
        }.map { it.representative }.examsFirst()
    }

    fun status(today: LocalDate, now: LocalTime, localClock: ZonedDateTime? = null): TodayCourseStatus {
        val current = mutableListOf<Occurrence>()
        val upcoming = mutableListOf<Occurrence>()
        // A card spanning a break can resume after a different class starts.
        // Compare actual starts before choosing the next group.
        if (date >= today) for (card in cards) {
            val item = card.representative
            if (upcoming.isNotEmpty() && item.start > upcoming.first().start) break
            if (date == today && card.isInProgress(today, now)) {
                current += item
                continue
            }
            val candidate = if (date > today) item else card.upcoming(today, now) ?: continue
            if (upcoming.isNotEmpty() && candidate.start < upcoming.first().start) upcoming.clear()
            if (upcoming.isEmpty() || candidate.start == upcoming.first().start) upcoming += candidate
        }
        val next = if (upcoming.isEmpty() && date == today) following else upcoming.examsFirst()
        val phase = when {
            items.isEmpty() -> TodayCoursePhase.EMPTY
            date < today -> TodayCoursePhase.PAST_DAY
            date > today -> TodayCoursePhase.FUTURE_DAY
            current.isNotEmpty() -> TodayCoursePhase.IN_CLASS
            upcoming.isEmpty() -> TodayCoursePhase.FINISHED
            items.first().start <= now -> TodayCoursePhase.BREAK
            else -> TodayCoursePhase.BEFORE_CLASS
        }
        val minutes = if (date == today && upcoming.isNotEmpty()) {
            // Round up so the final seconds before a lesson never read as zero minutes.
            val start = upcoming.first().start
            // A clock change between now and class can add or remove a wall-clock hour.
            val wait = if (localClock == null) Duration.between(now, start)
                else Duration.between(localClock, localClock.with(start))
            (wait.seconds + 59L + if (wait.nano > 0) 1L else 0L) / 60L
        } else null
        return TodayCourseStatus(phase, date, today, items.size, current.examsFirst(), next, minutes, examCount)
    }
}

internal fun TodayCourseStatus.title(text: UiText): String = when (phase) {
    TodayCoursePhase.BEFORE_CLASS -> if (next.firstOrNull()?.course?.isExam == true)
        text.t("考试尚未开始", "Upcoming exam", "考試尚未開始")
        else text.t("今日课程尚未开始", "Classes haven't started yet", "今日課程尚未開始")
    TodayCoursePhase.IN_CLASS -> text.inProgressLabel(current.firstOrNull()?.course?.isExam == true)
    TodayCoursePhase.BREAK -> if (next.firstOrNull()?.course?.isExam == true)
        text.t("下一场是考试", "Exam up next", "下一場是考試") else text.t("课间休息", "Between classes", "課間休息")
    TodayCoursePhase.FINISHED -> if (examCount > 0) text.t("今天的安排已结束", "All done for today", "今天的安排已結束")
        else text.t("今日课程已结束，放松一下吧", "Today's classes are over, time to relax", "今日課程已結束，放鬆一下吧")
    TodayCoursePhase.EMPTY -> if (date == today) text.t("今天，留一点时间给自己", "Today, make a little time for yourself", "今天，留一點時間給自己")
        else text.t("这一天没有课程", "No classes on this day", "這一天沒有課程")
    TodayCoursePhase.PAST_DAY -> if (examCount > 0) text.t("当天的安排已结束", "This day’s events have ended", "當天的安排已結束")
        else text.t("当天课程已结束", "Classes on this day have ended", "當天課程已結束")
    TodayCoursePhase.FUTURE_DAY -> if (examCount > 0) text.t("当天安排", "Schedule for this day", "當天安排")
        else text.t("当天课程安排", "Classes on this day", "當天課程安排")
}

internal fun TodayCourseStatus.nextLabel(text: UiText): String {
    val first = next.firstOrNull() ?: return ""
    if (first.course.isExam) return when {
        date != today -> text.t("首场考试", "First exam", "首場考試")
        first.date == today -> text.t("下一场考试", "Next exam", "下一場考試")
        first.date == today.plusDays(1) -> text.t("明天的考试", "Exam tomorrow", "明天的考試")
        else -> text.date(first.date) + " · " + text.examLabel()
    }
    return when {
        date != today -> text.t("首节课", "First class", "首節課")
        first.date == today -> text.t("下一节", "Next class", "下一節")
        first.date == today.plusDays(1) -> text.t("下一节 · 明天", "Next class · Tomorrow", "下一節 · 明天")
        else -> text.t("下一节 · ", "Next class · ", "下一節 · ") + text.date(first.date)
    }
}

private fun TodayCourseStatus.countLabel(text: UiText): String {
    if (examCount == 0) return text.t("$total 次课", if (total == 1) "1 class" else "$total classes", "$total 次課")
    val exams = if (examCount == 1) "1 exam" else "$examCount exams"
    if (total == examCount) return text.t("$total 场考试", exams, "$total 場考試")
    return text.t("$total 项安排，含 $examCount 场考试", "$total events, including $exams", "$total 項安排，含 $examCount 場考試")
}

private fun List<Occurrence>.additionalLabel(text: UiText, shown: Int, ongoing: Boolean): String {
    val count = size - shown
    val exams = any { it.course.isExam }
    val unit = if (exams) text.t("项安排", if (count == 1) "event" else "events", "項安排")
        else text.t("门课", if (count == 1) "class" else "classes", "門課")
    return if (ongoing) text.t("另有 $count ${unit}同时进行", "$count more $unit in progress", "另有 $count ${unit}同時進行")
        else text.t("同时还有 $count $unit", "$count more $unit at the same time", "同時還有 $count $unit")
}

internal fun todayWaitLabel(minutes: Long, text: UiText): String {
    val hours = minutes / 60
    val rest = minutes % 60
    val duration = when {
        hours == 0L -> text.t("$rest 分钟", "$rest min", "$rest 分鐘")
        rest == 0L -> text.t("$hours 小时", "$hours hr", "$hours 小時")
        else -> text.t("$hours 小时 $rest 分钟", "$hours hr $rest min", "$hours 小時 $rest 分鐘")
    }
    return text.t("还有 $duration", "In $duration", "還有 $duration")
}

@Composable
internal fun TodayStatusCard(status: TodayCourseStatus, week: Int?, text: UiText,
    onSelect: (Occurrence, ModalOrigin) -> Unit) {
    val colors = MaterialTheme.colorScheme
    val glass = LocalLiquidGlassDark.current != null
    val (container, accent) = when {
        glass -> colors.surfaceContainer to colors.primary
        status.phase == TodayCoursePhase.IN_CLASS -> colors.primaryContainer to colors.onPrimaryContainer
        status.minutesToNext != null -> colors.secondaryContainer to colors.onSecondaryContainer
        else -> colors.surfaceContainer to colors.onSurface
    }
    Surface(color = container, shape = appCardShape(featured = true),
        modifier = Modifier.fillMaxWidth().testTag("today_summary")) {
        Column(Modifier.animateContentSize(AppMotion.pageSpring()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                VisualCenterText(if (week == null) text.t("学期之外", "Outside the semester", "學期之外") else text.t("第 $week 周", "Week $week", "第 $week 週"),
                    modifier = alignByVisualCenter(Modifier.weight(1f)), style = MaterialTheme.typography.titleSmall,
                    color = accent, fontWeight = FontWeight.SemiBold)
                Row(alignByVisualCenter().semantics(mergeDescendants = true) {
                    contentDescription = status.countLabel(text)
                }, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                    AppGlyph("course", MaterialTheme.colorScheme.onSurfaceVariant, alignByVisualCenter(Modifier.size(18.dp)))
                    VisualCenterText(status.total.toString(), modifier = alignByVisualCenter(), style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
                }
            }
            Text(status.title(text), modifier = Modifier.fillMaxWidth().testTag("today_status_title").semantics { heading() },
                style = if (glass) MaterialTheme.typography.titleLarge else MaterialTheme.typography.headlineSmallEmphasized,
                fontWeight = FontWeight.SemiBold)
            status.current.take(2).forEachIndexed { index, occurrence ->
                StatusCourse(occurrence, "today_current_$index", text, onSelect)
            }
            if (status.current.size > 2) Text(status.current.additionalLabel(text, 2, ongoing = true),
                modifier = Modifier.fillMaxWidth().testTag("today_current_more"), style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (status.next.isNotEmpty()) {
                if (status.current.isNotEmpty()) HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
                Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    // An upcoming-exam headline already identifies the next event.
                    if (!status.next.first().course.isExam || status.phase !in listOf(TodayCoursePhase.BEFORE_CLASS, TodayCoursePhase.BREAK)) {
                        Text(status.nextLabel(text), modifier = Modifier.fillMaxWidth().testTag("today_next_label"),
                            style = MaterialTheme.typography.labelLarge, color = accent)
                    }
                    StatusCourse(status.next.first(), "today_next_0", text, onSelect)
                    status.minutesToNext?.let { minutes ->
                        val showBadge = !glass && LocalDensity.current.fontScale < 1.3f
                        val wait = if (!showBadge) Modifier.fillMaxWidth() else Modifier.background(colors.primary, MaterialTheme.shapes.large)
                            .padding(horizontal = 12.dp, vertical = 5.dp)
                        Text(todayWaitLabel(minutes, text), modifier = wait.testTag("today_next_wait"),
                            style = MaterialTheme.typography.labelLarge,
                            color = if (showBadge) colors.onPrimary else accent)
                    }
                    if (status.next.size > 1) Text(status.next.additionalLabel(text, 1, ongoing = false),
                        modifier = Modifier.fillMaxWidth().testTag("today_next_more"), style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            } else if (status.phase in setOf(TodayCoursePhase.FINISHED, TodayCoursePhase.IN_CLASS)) {
                Text(if (status.examCount > 0) text.t("本学期暂无后续安排", "No more events this semester", "本學期暫無後續安排")
                    else text.t("本学期暂无后续课程", "No more classes this semester", "本學期暫無後續課程"),
                    modifier = Modifier.fillMaxWidth().testTag("today_next_empty"), style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

@Composable
private fun StatusCourse(occurrence: Occurrence, tag: String, text: UiText, onSelect: (Occurrence, ModalOrigin) -> Unit) {
    val origin = rememberModalOrigin()
    val exam = occurrence.course.isExam
    Column(Modifier.fillMaxWidth().heightIn(min = 48.dp).modalOrigin(origin).clip(MaterialTheme.shapes.small)
        .examPattern(exam)
        .clickable(onClick = hapticClick { origin.capture(); onSelect(occurrence, origin) }).testTag(tag)
        .padding(horizontal = if (exam) 8.dp else 0.dp, vertical = if (exam) 8.dp else 2.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp)) {
        occurrence.badge?.let { EventBadge(it, text) }
        Text(courseNameSpacing(occurrence.course.name), modifier = Modifier.fillMaxWidth().testTag("${tag}_name"),
            style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold,
            maxLines = 2, overflow = TextOverflow.Ellipsis)
        Text(listOfNotNull("${occurrence.start}–${occurrence.end}",
            occurrence.lesson.location.takeIf { it.isNotBlank() }?.let(::courseLocationSpacing),
            if (exam) occurrence.lesson.examSeat()?.let(text::seatLabel) else null).joinToString(" · "),
            modifier = Modifier.fillMaxWidth().testTag("${tag}_detail"), style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}
