package cn.crid.next.ui

import android.Manifest
import android.content.Intent
import android.net.Uri
import android.provider.Settings as SystemSettings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import cn.crid.next.core.HolidayCalendar
import cn.crid.next.core.MakeupMode
import cn.crid.next.core.Settings
import cn.crid.next.platform.CalendarHolidays
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

@Composable
internal fun HolidayUpdateControls(
    settings: Settings, calendar: HolidayCalendar, text: UiText, update: (Settings) -> Unit,
    refresh: suspend () -> Unit,
) {
    val context = LocalContext.current
    var authorized by remember { mutableStateOf(CalendarHolidays.authorized(context)) }
    var denied by remember { mutableStateOf(false) }
    var refreshing by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    LifecycleResumeEffect(context) {
        authorized = CalendarHolidays.authorized(context)
        if (authorized) denied = false
        onPauseOrDispose {}
    }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        authorized = granted
        denied = !granted
        if (granted) update(settings.copy(holidayCalendarFallback = true))
    }
    HorizontalDivider()
    SwitchRow(text.t("自动更新调休安排", "Update holidays automatically", "自動更新調休安排"),
        text.t("优先使用国务院办公厅发布的放假通知", "Check the State Council’s published holiday notices first",
            "優先使用國務院辦公廳發布的放假通知"),
        settings.holidayAutoUpdate, modifier = Modifier.testTag("holiday_auto")) {
        update(settings.copy(holidayAutoUpdate = it))
    }
    SwitchRow(text.t("从系统日历补充", "Use calendar as a fallback", "從系統日曆補充"),
        text.t("公告暂时无法获取时，在本机识别全天日程中的放假和补课安排。日程不会上传。",
            "If notices are unavailable, check all-day events on this device for holidays and make-up classes. Events stay on this device.",
            "公告暫時無法取得時，在本機識別全天行程中的放假和補課安排。行程不會上傳。"),
        settings.holidayCalendarFallback && authorized, modifier = Modifier.testTag("holiday_calendar")) { enabled ->
        if (enabled && !authorized) permission.launch(Manifest.permission.READ_CALENDAR)
        else update(settings.copy(holidayCalendarFallback = enabled))
    }
    if (!authorized && (denied || settings.holidayCalendarFallback)) {
        Text(text.t("尚未获得日历访问权限，已保留原有放假安排。", "Calendar access is off. Saved holiday notices are still available.",
            "尚未取得日曆存取權限，已保留原有放假安排。"), style = MaterialTheme.typography.bodySmall)
        TextButton(onClick = hapticClick {
            runCatching {
                context.startActivity(Intent(SystemSettings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.fromParts("package", context.packageName, null)))
            }
        }) { Text(text.t("打开权限设置", "Open permission settings", "開啟權限設定")) }
    }
    val summary: @Composable (Modifier) -> Unit = { modifier ->
        Text(holidaySummary(calendar, text), style = MaterialTheme.typography.bodySmall,
            modifier = modifier.testTag("holiday_source"), color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
    val button: @Composable () -> Unit = {
        FilledTonalButton(modifier = Modifier.testTag("holiday_refresh"), enabled = !refreshing, onClick = hapticClick {
            refreshing = true
            failed = false
            scope.launch {
                try { refresh() }
                catch (cancelled: CancellationException) { throw cancelled }
                catch (_: Exception) { failed = true }
                finally { refreshing = false }
            }
        }) {
            Text(if (refreshing) text.t("更新中…", "Checking…") else text.t("立即更新", "Check now"))
        }
    }
    if (LocalDensity.current.fontScale > 1.25f) {
        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            summary(Modifier.fillMaxWidth())
            button()
        }
    } else {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            summary(Modifier.weight(1f))
            button()
        }
    }
    if (settings.holidayCalendarFallback && authorized && calendar.calendarDates.isNotEmpty()) {
        var expanded by remember(calendar.calendarDates) { mutableStateOf(false) }
        TextButton(modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag("holiday_calendar_details"), onClick = hapticClick { expanded = !expanded }) {
            Text(if (expanded) text.t("收起日期", "Hide dates") else
                text.t("查看日历补充的安排", "View dates from calendar", "查看日曆補充的安排"), modifier = Modifier.weight(1f))
            AppGlyph(if (expanded) "collapse" else "expand", MaterialTheme.colorScheme.primary)
        }
        if (expanded) {
            if (settings.makeupMode != MakeupMode.ON && calendar.calendarDates.any { it.teachingDate != null }) {
                Text(text.t("当前调休设置不安排补课。", "Your current settings exclude make-up classes.",
                    "目前的調休設定不安排補課。"), style = MaterialTheme.typography.bodySmall)
            }
            calendar.calendarDates.forEach { day ->
                val source = day.teachingDate
                val label = when {
                    source != null -> text.t("按 $source 的课表上课", "Follow the timetable for $source", "按 $source 的課表上課")
                    day.workday -> text.t("补班日，补课日期未定", "Working day, class schedule unconfirmed", "補班日，補課日期未定")
                    day.statutory -> text.t("法定节假日", "Public holiday", "法定節假日")
                    else -> text.t("调休放假", "Day off", "調休放假")
                }
                Text("${day.date} · $label", style = MaterialTheme.typography.bodyMedium)
            }
        }
    }
    if (failed) Text(text.t("未能更新，稍后可重试。", "Couldn’t update. Try again later.", "未能更新，稍後可重試。"),
        color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
}

internal fun holidaySummary(calendar: HolidayCalendar, text: UiText): String = buildList {
    val years = calendar.receivedYears.joinToString(if (text.isEnglish) ", " else "、")
    when {
        years.isNotEmpty() -> add(text.t("已核对 $years 年公告", "Official notices checked for $years", "已核對 $years 年公告"))
        calendar.checkedAt > 0 -> add(text.t("未能获取新公告，沿用已保存的安排", "No new notice available. Using saved dates.",
            "未能取得新公告，沿用已儲存的安排"))
        calendar.syncedAt != null -> add(text.t("已保存官方公告", "Saved official notice", "已儲存官方公告"))
        else -> add(text.t("内置安排至 ${calendar.year} 年", "Built-in dates through ${calendar.year}", "內建安排至 ${calendar.year} 年"))
    }
    if (calendar.calendarDates.isNotEmpty()) {
        val n = calendar.calendarDates.size
        add(text.t("日历补充了 $n 天", if (n == 1) "1 day from calendar" else "$n days from calendar", "日曆補充了 $n 天"))
    }
    if (calendar.checkedAt > 0) add(Instant.ofEpochMilli(calendar.checkedAt).atZone(ZoneId.systemDefault())
        .format(DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm", text.locale)))
}.joinToString("\n")
