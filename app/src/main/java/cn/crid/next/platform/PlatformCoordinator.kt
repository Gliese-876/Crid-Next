package cn.crid.next.platform

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.UserManager
import cn.crid.next.R
import cn.crid.next.core.AppState
import cn.crid.next.core.HolidayCalendar
import cn.crid.next.core.ScheduleEngine
import cn.crid.next.data.AppRepository
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/** Coordinates current reminders, periodic jobs and widget refreshes. */
object PlatformCoordinator {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val mutex = Mutex()

    fun refresh(context: Context) {
        val app = context.applicationContext
        scope.launch { runCatching { refreshNow(app) } }
    }

    // Read the latest published state under the same lock as scheduled refreshes.
    fun refreshWidgets(context: Context) {
        val app = context.applicationContext
        scope.launch {
            runCatching {
                mutex.withLock {
                    val repository = AppRepository.get(app)
                    CourseWidgets.updateAll(app, repository.state.value, repository.holidays.value)
                }
            }
        }
    }

    suspend fun refreshNow(context: Context) = mutex.withLock {
        val repository = AppRepository.get(context)
        val revision = repository.reminderRevision
        val state = repository.state.value
        val holidays = repository.holidays.value
        ReminderScheduler.schedule(context, state, holidays, isCurrent = {
            !repository.reminderCommitPending && revision == repository.reminderRevision
        })
        // Repair system-discarded background jobs only after time-critical reminder registration.
        runCatching { PlatformJobs.ensureScheduled(context) }
        val ids = runCatching { CourseWidgets.activeIds(context) }.getOrNull()
        val widgets = if (ids != null && ids.isNotEmpty()) WidgetSchedule(state, holidays) else null
        runCatching {
            val now = Instant.now()
            val zone = ZoneId.systemDefault()
            val today = now.atZone(zone).toLocalDate()
            val semester = state.semester
            val plan = state.plan
            val events = when {
                widgets != null -> widgets.occurrences(today)
                semester == null || plan == null -> emptyList()
                // Retain the existing recovery checks if reminders are on or the host is unavailable.
                ids == null || state.settings.remindersEnabled ->
                    ScheduleEngine.occurrences(semester, plan, today, state.settings, holidays)
                else -> emptyList()
            }
            val refresh = nextRefreshAt(now, zone, events, ReminderScheduler.status.value?.recheckAt())
            scheduleNextRefresh(context, refresh.time, exact = widgets != null && refresh.atClassBoundary)
        }
        if (ids != null && widgets != null) CourseWidgets.update(context, ids, state, holidays, widgets)
    }

    private fun scheduleNextRefresh(context: Context, next: Instant, exact: Boolean) {
        val pending = PendingIntent.getBroadcast(context, 8102,
            Intent(context, ScheduleRefreshReceiver::class.java).setAction(ACTION_DATE_REFRESH),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        // Only an installed widget needs its active marker to change at the lesson boundary.
        // Keep this separate from waking reminders and leave midnight and recovery checks inexact.
        val alarms = context.getSystemService(AlarmManager::class.java)
        if (exact && ReminderDelivery.exactAlarmsAllowed(context)) {
            try {
                alarms.setExact(AlarmManager.RTC, next.toEpochMilli(), pending)
                return
            } catch (_: SecurityException) {
                // The permission may have changed since the check.
            }
        }
        alarms.set(AlarmManager.RTC, next.toEpochMilli(), pending)
    }

    fun publishWidgetPreviews(context: Context) {
        val app = context.applicationContext
        scope.launch { runCatching { CourseWidgets.publishPreviews(app) } }
    }

    internal fun receiveWidgetUpdate(receiver: BroadcastReceiver, context: Context, dispatch: () -> Unit) {
        receive(receiver, context) {
            mutex.withLock { dispatch() }
            PlatformJobs.ensureScheduled(context.applicationContext)
        }
    }

    internal fun receive(receiver: BroadcastReceiver, context: Context, block: suspend () -> Unit) {
        val pending = receiver.goAsync()
        scope.launch {
            try { runCatching { block() } } finally { pending.finish() }
        }
    }

    const val ACTION_DATE_REFRESH = "cn.crid.next.action.DATE_REFRESH"
}

class ScheduleRefreshReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val allowed = setOf(Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED, Intent.ACTION_DATE_CHANGED,
            AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED,
            PlatformCoordinator.ACTION_DATE_REFRESH)
        if (intent.action !in allowed) return
        PlatformCoordinator.receive(this, context) {
            try { PlatformCoordinator.refreshNow(context.applicationContext) }
            finally {
                if (intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
                    runCatching { PlatformJobs.removeUnavailableServices(context.applicationContext) }
                }
            }
        }
    }
}

object ReminderScheduler {
    private const val REQUEST = 8101
    internal const val ACTION = "cn.crid.next.action.COURSE_REMINDER"
    internal const val DUE = "due"

    internal enum class Registration { ALARM_CLOCK, EXACT, INEXACT, FAILED }

    internal data class Status(val nextDue: Long?, val mode: Registration?, val firstFailure: Long?) {
        fun recheckAt(): Instant? = listOfNotNull(
            nextDue?.let { Instant.ofEpochMilli(it).plusSeconds(60) },
            firstFailure?.let(Instant::ofEpochMilli),
        ).minOrNull()
    }
    private val currentStatus = MutableStateFlow<Status?>(null)
    internal val status = currentStatus.asStateFlow()

    private fun reminderIntent(context: Context, due: Long) =
        Intent(context, CourseReminderReceiver::class.java).setAction(ACTION)
            .setData(Uri.parse("crid-reminder://due/$due")).putExtra(DUE, due)

    internal fun pending(context: Context, due: Long): PendingIntent = PendingIntent.getBroadcast(
        context, REQUEST, reminderIntent(context, due), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    @Synchronized
    fun schedule(context: Context, state: AppState, calendar: HolidayCalendar, now: Instant = Instant.now(),
        isCurrent: () -> Boolean = { true }) {
        if (!isCurrent()) return
        val manager = context.getSystemService(AlarmManager::class.java)
        ReminderDeviceStore.migrateUnlocked(context)
        val registered = pendingDues(context)
        ReminderDelivery.ensureChannel(context, state.settings.language)
        val enabled = state.settings.remindersEnabled && ReminderDelivery.canDeliver(context)
        val zone = ZoneId.systemDefault()
        val planned = if (enabled) ReminderSnapshot.create(state, calendar, now, zone) else ReminderSnapshot()
        val snapshot = planned.copy(notices = planned.remaining(now, zone, ReminderDeviceStore.delivered(context)))
        ReminderDeviceStore.save(context, snapshot)
        val next = snapshot.notices.map { it.due(zone) }.toSet()

        // Recover missed alarms before submitting a potentially long list of future reminders.
        if (enabled) registered.filter { it <= now.toEpochMilli() }.sorted().forEach { due ->
            deliverCurrent(context, state, calendar, due, now)
        }
        val result = replaceAlarms(context, registered, next, snapshot.alarmClock)
        currentStatus.value = result.takeIf { enabled }
        removeObsoleteNotifications(context, state, calendar, now)
        pruneDeliveries(context, now)

        // Migrate the pre-1.9 single-alarm identity after its independent replacements are ready.
        val legacy = PendingIntent.getBroadcast(context, REQUEST,
            Intent(context, CourseReminderReceiver::class.java).setAction(ACTION),
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE)
        if (legacy != null) { manager.cancel(legacy); legacy.cancel() }
    }

    internal fun showIntent(context: Context, date: String? = null): PendingIntent {
        val intent = launchIntent(context, "today")
        // An advance reminder can arrive the day before the class or exam.
        if (date != null) intent.setData(Uri.parse("crid-reminder://day/$date")).putExtra("date", date)
        return PendingIntent.getActivity(context, REQUEST, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    private fun pendingDues(context: Context): Set<Long> =
        ReminderDeviceStore.registered(context) + ReminderDeviceStore.retryDues(context)

    /** Free obsolete slots first on devices with small per-app alarm limits. Re-submit unchanged
     * times too, since the device may lose registrations without clearing our local index. */
    private fun replaceAlarms(context: Context, previous: Set<Long>, next: Set<Long>, alarmClock: Boolean): Status {
        val manager = context.getSystemService(AlarmManager::class.java)
        (previous - next).forEach { due ->
            // A rejected submission may never have produced a token. If cancellation fails,
            // the receiver still revalidates the plan before showing a notification.
            runCatching {
                val alarm = PendingIntent.getBroadcast(context, REQUEST, reminderIntent(context, due),
                    PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE) ?: return@runCatching
                try { manager.cancel(alarm) } finally { alarm.cancel() }
            }
        }
        val exactAllowed = next.isNotEmpty() && ReminderDelivery.exactAlarmsAllowed(context)
        val registered = linkedSetOf<Long>()
        val retry = linkedSetOf<Long>()
        var nextMode: Registration? = null
        for (due in next.sorted()) {
            val mode = register(context, due, alarmClock, exactAllowed)
            if (mode == Registration.FAILED) retry.add(due)
            else {
                if (registered.isEmpty()) nextMode = mode
                registered.add(due)
            }
        }
        ReminderDeviceStore.setRegistered(context, registered, retry)
        return Status(registered.firstOrNull(), nextMode, retry.firstOrNull())
    }

    internal fun register(context: Context, due: Long, alarmClock: Boolean,
        exactAllowed: Boolean = ReminderDelivery.exactAlarmsAllowed(context)): Registration {
        val manager = context.getSystemService(AlarmManager::class.java)
        val alarm = try { pending(context, due) } catch (_: RuntimeException) { return Registration.FAILED }
        return registerWithFallback(alarmClock, exactAllowed) { mode ->
            when (mode) {
                Registration.ALARM_CLOCK -> manager.setAlarmClock(AlarmManager.AlarmClockInfo(due, showIntent(context)), alarm)
                Registration.EXACT -> manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, due, alarm)
                Registration.INEXACT -> manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, due, alarm)
                Registration.FAILED -> error("No alarm method for a failed registration")
            }
        }
    }

    internal fun registerWithFallback(alarmClock: Boolean, exactAllowed: Boolean,
        submit: (Registration) -> Unit): Registration {
        // Some systems accept ordinary exact reminders but reject a visible alarm clock.
        // A denied permission or a full alarm queue must not abort the rest of the schedule.
        fun accepted(mode: Registration) = try { submit(mode); true } catch (_: RuntimeException) { false }
        return when {
            exactAllowed && alarmClock && accepted(Registration.ALARM_CLOCK) -> Registration.ALARM_CLOCK
            exactAllowed && accepted(Registration.EXACT) -> Registration.EXACT
            accepted(Registration.INEXACT) -> Registration.INEXACT
            else -> Registration.FAILED
        }
    }

    @Synchronized
    internal fun deliver(context: Context, due: Long) {
        val repository = AppRepository.get(context)
        if (repository.reminderCommitPending) return
        ReminderDeviceStore.migrateUnlocked(context)
        deliverCurrent(context, repository.state.value, repository.holidays.value, due, Instant.now())
    }

    internal fun registeredDues(context: Context): Set<Long> = ReminderDeviceStore.registered(context)

    /** Called under this monitor before a repository commit can expose a changed plan. */
    internal fun invalidateSnapshot(context: Context) {
        ReminderDeviceStore.invalidate(context)
        currentStatus.value = null
    }

    /** This path only touches device-protected data, AlarmManager and NotificationManager. */
    @Synchronized
    internal fun restoreLocked(context: Context, now: Instant = Instant.now()) {
        val snapshot = ReminderDeviceStore.snapshot(context)
        val zone = ZoneId.systemDefault()
        ReminderDelivery.ensureChannel(context, snapshot.language)
        val remaining = snapshot.remaining(now, zone, ReminderDeviceStore.delivered(context))
        val future = remaining.map { it.due(zone) }.filter { it > now.toEpochMilli() }.distinct().sorted()
            .take(ReminderPlanner.MAX_PENDING).toSet()
        val next = if (ReminderDelivery.canDeliver(context)) future else emptySet()
        replaceAlarms(context, pendingDues(context), next, snapshot.alarmClock)
        remaining.filter { it.due(zone) <= now.toEpochMilli() }.forEach {
            postNotice(context, it, snapshot.language, now, zone)
        }
        ReminderDeviceStore.save(context, snapshot.copy(notices = snapshot.remaining(now, zone, ReminderDeviceStore.delivered(context))))
        pruneDeliveries(context, now)
    }

    @Synchronized
    internal fun deliverLocked(context: Context, due: Long, now: Instant = Instant.now()) {
        val snapshot = ReminderDeviceStore.snapshot(context)
        val zone = ZoneId.systemDefault()
        snapshot.notices.filter { it.isDue(due, now, zone) }.forEach {
            postNotice(context, it, snapshot.language, now, zone)
        }
        ReminderDeviceStore.save(context, snapshot.copy(notices = snapshot.remaining(now, zone, ReminderDeviceStore.delivered(context))))
    }

    private fun deliverCurrent(context: Context, state: AppState, calendar: HolidayCalendar, due: Long, now: Instant) {
        if (due <= 0 || !state.settings.remindersEnabled || !ReminderDelivery.canDeliver(context)) return
        val zone = ZoneId.systemDefault()
        // Re-evaluate the current plan and holidays, so deleted/moved/rest-day classes never leak through.
        val occurrences = ReminderPlanner.dueOccurrences(state, calendar, due, now, zone)
        if (occurrences.isEmpty()) return
        occurrences.forEach { occurrence ->
            postNotice(context, ReminderNotice.from(state, occurrence), state.settings.language, now, zone)
        }
    }

    private fun postNotice(context: Context, notice: ReminderNotice, language: cn.crid.next.core.Language,
        now: Instant, zone: ZoneId) {
        ReminderDelivery.ensureChannel(context, language)
        if (!ReminderDelivery.canDeliver(context) || notice.id in ReminderDeviceStore.delivered(context) || notice.end(zone) <= now) return
        val localized = PlatformText.context(context, language)
        val title = when {
            notice.isExam -> "${localized.getString(R.string.platform_widget_exam)} · ${notice.title}"
            notice.isMakeup -> "${localized.getString(R.string.platform_widget_makeup)} · ${notice.title}"
            else -> notice.title
        }
        val manager = context.getSystemService(NotificationManager::class.java)
        val notification = Notification.Builder(localized, ReminderDelivery.CHANNEL)
            .setSmallIcon(R.drawable.ic_course_notification)
            .setContentTitle(title).setContentText(notice.details)
            .setStyle(Notification.BigTextStyle().bigText(notice.details))
            .setContentIntent(showIntent(context, notice.startLocal.substringBefore('T')))
            .setAutoCancel(true).setCategory(Notification.CATEGORY_EVENT)
            .setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE).setShowWhen(true)
            .setWhen(notice.start(zone).toEpochMilli())
            .setTimeoutAfter(java.time.Duration.between(now, notice.end(zone)).toMillis())
            .build()
        try {
            manager.notify(notice.id, 0, notification)
            ReminderDeviceStore.setDelivered(context, ReminderDeviceStore.delivered(context) + notice.id)
        } catch (_: SecurityException) { /* Permission revoked; do not mark an undelivered notice. */ }
    }

    private fun pruneDeliveries(context: Context, now: Instant) {
        val cutoff = now.atZone(ZoneId.systemDefault()).toLocalDate().minusDays(7)
        val retained = ReminderDeviceStore.delivered(context).filter {
            runCatching { LocalDate.parse(it.substringBefore(':')) }.getOrNull()?.let { date -> !date.isBefore(cutoff) } == true
        }.toSet()
        ReminderDeviceStore.setDelivered(context, retained)
    }

    private fun removeObsoleteNotifications(context: Context, state: AppState, calendar: HolidayCalendar, now: Instant) {
        val manager = context.getSystemService(NotificationManager::class.java)
        val semester = state.semester
        val plan = state.plan
        val zone = ZoneId.systemDefault()
        val validByDate = mutableMapOf<LocalDate, Set<String>>()
        manager.activeNotifications.filter { it.notification.channelId == ReminderDelivery.CHANNEL }.forEach { posted ->
            val date = runCatching { LocalDate.parse(posted.tag.orEmpty().substringBefore(':')) }.getOrNull()
            val valid = if (!state.settings.remindersEnabled || semester == null || plan == null || date == null) false
                else posted.tag in validByDate.getOrPut(date) {
                    ScheduleEngine.occurrences(semester, plan, date, state.settings, calendar)
                        .filter { it.isActual && date.atTime(it.end).atZone(zone).toInstant() > now }
                        .map { ReminderIdentity.deliveryId(state, it) }.toSet()
                }
            if (!valid) manager.cancel(posted.tag, posted.id)
        }
    }
}

class CourseReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ReminderScheduler.ACTION) return
        val due = intent.getLongExtra(ReminderScheduler.DUE, 0)
        PlatformCoordinator.receive(this, context) {
            if (!context.getSystemService(UserManager::class.java).isUserUnlocked) {
                ReminderScheduler.deliverLocked(context.applicationContext, due)
                return@receive
            }
            try { ReminderScheduler.deliver(context.applicationContext, due) }
            finally { PlatformCoordinator.refreshNow(context.applicationContext) }
        }
    }
}

/** Kept separate from the unlocked maintenance receiver to avoid initializing CE-only components. */
class DirectBootReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action !in setOf(Intent.ACTION_LOCKED_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED,
                AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED,
                Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED)) return
        if (context.getSystemService(UserManager::class.java).isUserUnlocked) return
        PlatformCoordinator.receive(this, context) { ReminderScheduler.restoreLocked(context.applicationContext) }
    }
}

internal fun launchIntent(context: Context, route: String): Intent = Intent()
    .setClassName(context.packageName, "cn.crid.next.MainActivity")
    .setAction(Intent.ACTION_VIEW).putExtra("route", route)
    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
