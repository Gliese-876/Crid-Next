package cn.crid.next.data

import android.content.Context
import android.app.Application
import android.net.Network
import android.net.ConnectivityManager
import android.util.AtomicFile
import cn.crid.next.core.*
import cn.crid.next.platform.HolidayArchive
import cn.crid.next.platform.CalendarHolidays
import cn.crid.next.platform.HolidaySync
import cn.crid.next.platform.PlatformCoordinator
import cn.crid.next.platform.ReminderScheduler
import java.io.File
import java.time.Instant
import java.time.LocalDate
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.decodeFromStream
import kotlinx.serialization.json.encodeToStream
import kotlin.coroutines.coroutineContext

@OptIn(ExperimentalSerializationApi::class)
class AppRepository private constructor(private val context: Application) {
    private val json = Json { encodeDefaults = true; ignoreUnknownKeys = false }
    private val mutex = Mutex()
    private val dataFile = AtomicFile(File(context.filesDir, "timetables-v1.json"))
    private val holidayFile = AtomicFile(File(context.filesDir, "holidays-v2.json"))
    private val holidaySync = Mutex()
    // The retired feature is never read. Its filesystem and Android Keystore
    // cleanup can run independently of loading the timetable and the first frame.
    init { storageMaintenance.launch { removeRetiredAssistantData(context) } }
    private var loadFailure = false
    @Volatile internal var reminderRevision: Long = 0
        private set
    @Volatile internal var reminderCommitPending: Boolean = false
        private set
    private val transactions = AppStateTransactions(loadState(), mutex, onPublished = {
        synchronized(ReminderScheduler) {
            if (reminderCommitPending) { reminderCommitPending = false; reminderRevision++ }
        }
    }, persist = ::persistState)

    private fun persistState(next: AppState) {
        if (refreshForChange(state.value, next) != Refresh.SCHEDULE) {
            write(dataFile, next)
            return
        }
        synchronized(ReminderScheduler) {
            // Invalidate before writing: an immediate reboot must not restore an edited/deleted class.
            ReminderScheduler.invalidateSnapshot(context)
            reminderCommitPending = true
            reminderRevision++
            try { write(dataFile, next) }
            catch (error: Exception) { reminderCommitPending = false; reminderRevision++; throw error }
        }
    }
    val state: StateFlow<AppState> = transactions.state
    @Volatile private var archive = loadHolidays()
    private val mutableHolidays = MutableStateFlow(archive.effective(canReadCalendar()))
    val holidays: StateFlow<HolidayCalendar> = mutableHolidays.asStateFlow()
    val storageNeedsRecovery get() = loadFailure

    private fun loadState(): AppState {
        if (!dataFile.baseFile.exists() && !File(dataFile.baseFile.path + ".bak").exists()) return AppState()
        return try {
            val saved = dataFile.openRead().buffered().use { json.decodeFromStream<AppState>(it) }
            if (saved.settings.theme == ThemeMode.LIQUID_GLASS) {
                saved.copy(settings = saved.settings.copy(theme = ThemeMode.SYSTEM, liquidGlassEnabled = true))
            } else saved
        } catch (_: Exception) { loadFailure = true; AppState() }
    }
    suspend fun update(transform: (AppState) -> AppState) = withContext(Dispatchers.IO) {
        var refresh = Refresh.NONE
        var updateHolidays = false
        val changed = transactions.update { current ->
            check(!loadFailure) { "Saved data could not be read. The original file has been preserved." }
            transform(current).also { next ->
                refresh = refreshForChange(current, next)
                val before = current.settings
                val after = next.settings
                updateHolidays = before.holidayAutoUpdate != after.holidayAutoUpdate ||
                    before.holidayCalendarFallback != after.holidayCalendarFallback ||
                    before.holidaysEnabled != after.holidaysEnabled
            }
        }
        // System scheduling must not turn a successful database commit into a failed import.
        if (changed) runCatching {
            if (updateHolidays) {
                discardCalendarIfNeeded()
                if (state.value.settings.holidaysEnabled && state.value.settings.holidayAutoUpdate) {
                    storageMaintenance.launch { runCatching { refreshHolidays(preferencesChanged = true) } }
                }
            }
            when (refresh) {
                Refresh.SCHEDULE -> PlatformCoordinator.refresh(context)
                Refresh.WIDGETS -> PlatformCoordinator.refreshWidgets(context)
                Refresh.NONE -> Unit
            }
        }
        Unit
    }
    suspend fun saveCourse(target: CourseEditTarget, draft: Course) {
        update { current ->
            requireCourseTargetSelected(current, target)
            CourseEditing.save(current, target, draft)
        }
    }
    suspend fun deleteCourse(target: CourseEditTarget) {
        update { current ->
            requireCourseTargetSelected(current, target)
            CourseEditing.delete(current, target)
        }
    }
    suspend fun deleteLesson(target: CourseEditTarget, courseId: String, lessonIndex: Int) {
        update { current ->
            requireCourseTargetSelected(current, target)
            CourseEditing.deleteLesson(current, target, courseId, lessonIndex)
        }
    }
    private fun loadHolidays(): HolidayArchive = runCatching {
        holidayFile.openRead().buffered().use { json.decodeFromStream<HolidayArchive>(it) }
    }.getOrElse {
        // Retain downloaded amendments and any confirmed mappings from the previous single-year file.
        val legacy = runCatching {
            AtomicFile(File(context.filesDir, "holidays-v1.json")).openRead().buffered()
                .use { json.decodeFromStream<HolidayCalendar>(it) }
        }.getOrNull()
        HolidayArchive(official = listOfNotNull(legacy?.takeIf { it.days.isNotEmpty() }))
    }

    private fun canReadCalendar(): Boolean =
        state.value.settings.holidayCalendarFallback && CalendarHolidays.authorized(context)

    private suspend fun discardCalendarIfNeeded() {
        if (archive.inferred.isEmpty() || canReadCalendar()) return
        mutex.withLock {
            if (archive.inferred.isNotEmpty() && !canReadCalendar()) {
                publishHolidays(archive.copy(inferred = emptyList()))
            }
        }
    }

    /** A network read never holds the timetable write lock. A late result cannot undo a preference change. */
    internal suspend fun refreshHolidays(network: Network? = null, force: Boolean = false,
        offlineOnly: Boolean = false, preferencesChanged: Boolean = false) =
        withContext(Dispatchers.IO) {
            discardCalendarIfNeeded()
            holidaySync.withLock {
                val settings = state.value.settings
                if (!settings.holidaysEnabled || (!force && !settings.holidayAutoUpdate)) return@withLock
                val base = archive
                val years = HolidayArchive.targetYears(LocalDate.now())
                val now = Instant.now()
                val checkAge = !force && !preferencesChanged
                if (checkAge && !base.checkedOffline && !base.due(years, now)) return@withLock
                val useCalendar = canReadCalendar()
                val online = network != null || context.getSystemService(ConnectivityManager::class.java).activeNetwork != null
                if (offlineOnly && (online || !useCalendar)) return@withLock
                if (checkAge && base.checkedOffline && !base.due(years, now, online)) return@withLock
                val result = base.refresh(years, now,
                    fetch = { year -> if (online) HolidaySync.fetchYear(year, network) else null },
                    calendar = if (useCalendar) { year ->
                        if (canReadCalendar() && state.value.settings.holidaysEnabled) CalendarHolidays.read(context, year) else null
                    } else null).copy(checkedOffline = !online)
                mutex.withLock commit@{
                    coroutineContext.ensureActive()
                    val live = state.value.settings
                    if (archive !== base || !live.holidaysEnabled || (!force && !live.holidayAutoUpdate)) return@commit
                    publishHolidays(if (canReadCalendar()) result else result.copy(inferred = emptyList()))
                }
            }
        }

    private fun publishHolidays(updated: HolidayArchive) {
        val visible = updated.effective(canReadCalendar())
        val changed = visible.days != mutableHolidays.value.days
        fun save() {
            write(holidayFile, updated)
            archive = updated
            mutableHolidays.value = visible
        }
        if (!changed) {
            save()
            return
        }
        synchronized(ReminderScheduler) {
            ReminderScheduler.invalidateSnapshot(context)
            reminderRevision++
            try { save() } finally { reminderRevision++ }
        }
        PlatformCoordinator.refresh(context)
    }

    private inline fun <reified T> write(file: AtomicFile, value: T) {
        val stream = file.startWrite()
        try {
            // Keep the stream open until AtomicFile syncs it. Large plans never need a second full byte array.
            json.encodeToStream(value, stream)
            file.finishWrite(stream)
        } catch (failure: Exception) {
            file.failWrite(stream)
            throw failure
        }
    }
    companion object {
        private val storageMaintenance = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        @Volatile private var instance: AppRepository? = null
        internal suspend fun load(context: Context): AppRepository =
            instance ?: withContext(Dispatchers.IO) { get(context) }

        fun get(context: Context): AppRepository = instance ?: synchronized(this) {
            instance ?: AppRepository(context.applicationContext as Application).also { instance = it }
        }
    }
}

internal enum class Refresh { NONE, WIDGETS, SCHEDULE }

internal fun refreshForChange(previous: AppState, next: AppState): Refresh {
    val settings = next.settings
    if (previous.settings == settings) return Refresh.SCHEDULE
    val local = previous.settings.copy(
        holidayAutoUpdate = settings.holidayAutoUpdate,
        holidayCalendarFallback = settings.holidayCalendarFallback,
        hapticFeedbackEnabled = settings.hapticFeedbackEnabled,
        timetableBreakDisplay = settings.timetableBreakDisplay,
    )
    val appearance = local.copy(
        theme = settings.theme,
        liquidGlassEnabled = settings.liquidGlassEnabled,
        liquidGlassTinted = settings.liquidGlassTinted,
        liquidGlassTintPercent = settings.liquidGlassTintPercent,
    )
    return when {
        previous.copy(settings = appearance) != next -> Refresh.SCHEDULE
        local == settings -> Refresh.NONE
        else -> Refresh.WIDGETS
    }
}

internal fun requireCourseTargetSelected(state: AppState, target: CourseEditTarget) {
    if (state.selectedPlanId != target.planId || state.selectedSemesterId != target.semesterId)
        throw CourseEditConflictException("当前方案已切换，请切回原方案继续编辑")
}
