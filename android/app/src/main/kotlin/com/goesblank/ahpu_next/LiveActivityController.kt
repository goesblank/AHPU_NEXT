package com.goesblank.ahpu_next

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import java.util.Calendar
import java.util.Locale
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.roundToInt

/**
 * 课表实况通知广播接收器（状态接力刷新 / 主动收起本次 / 30 秒预览结束 / 重启与跨天恢复）。
 */
class LiveActivityReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        val appCtx = context.applicationContext
        when (action) {
            LiveActivityController.ACTION_REFRESH,
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_DATE_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            Intent.ACTION_TIME_CHANGED -> {
                if (action == Intent.ACTION_DATE_CHANGED ||
                    action == Intent.ACTION_MY_PACKAGE_REPLACED
                ) {
                    // 仅清理课程/考试的当日收起状态；低电费 24h 分桶冷却独立持久化不受午夜重置影响
                    LiveActivityController.clearDismissed(appCtx)
                }
                LiveActivityController.sync(appCtx, WidgetStore.load(appCtx))
            }

            LiveActivityController.ACTION_DISMISS -> {
                val isPreview = intent.getBooleanExtra(LiveActivityController.EXTRA_IS_PREVIEW, false)
                val eventKey = intent.getStringExtra(LiveActivityController.EXTRA_EVENT_KEY).orEmpty()
                if (isPreview) {
                    LiveActivityController.clearPreviewState(appCtx)
                    LiveActivityController.cancelNotification(appCtx)
                    LiveActivityController.sync(appCtx, WidgetStore.load(appCtx))
                } else {
                    if (eventKey.isNotEmpty()) {
                        LiveActivityController.markDismissed(appCtx, eventKey)
                    }
                    LiveActivityController.cancelNotification(appCtx)
                    LiveActivityController.scheduleNextTick(appCtx, WidgetStore.load(appCtx))
                }
            }

            LiveActivityController.ACTION_PREVIEW_END -> {
                LiveActivityController.clearPreviewState(appCtx)
                LiveActivityController.cancelNotification(appCtx)
                LiveActivityController.sync(appCtx, WidgetStore.load(appCtx))
            }
        }
    }
}

/**
 * Android 16 原生实况通知（Live Updates）与低版本置顶倒计时/提醒卡统一引擎。
 *
 * 严格遵循 Android 标准通知规范（仅使用标准 Notification / ProgressStyle / AlarmManager API，
 * 不接厂商私有推送 SDK、无私有保活手段、无自定义 RemoteViews）：
 * - 统一 5 态优先级：EXAM_ONGOING > CLASS_ONGOING > EXAM_UPCOMING > CLASS_UPCOMING > LOW_ELECTRICITY > IDLE
 * - 7 天离线课表/考试快照（含放假调休），连续多日未开 App 依然稳定接力
 * - 自适应高频滴答：剩余 <= 10 分钟每 1 分钟刷新，其余时段每 2 分钟刷新，消除胶囊时间冻结
 * - 胶囊短文案支持智能/倒计时/教室时间三模式，严格硬限 <= 5 可见字符
 * - 课前与考前同步挂载 ProgressStyle 趋近进度条，课中附带同日下节预告，subText 明确倒计时语义
 * - 低电费支持 22:30-07:30 夜间免打扰与 24h 5 元分桶冷却，仅点击「收起本次」静默
 */
object LiveActivityController {
    const val CHANNEL_ID = "ahpu_next_live_timetable"
    const val LIVE_NOTIF_ID = 4201
    const val ACTION_REFRESH = "com.goesblank.ahpu_next.ACTION_LIVE_ACTIVITY_REFRESH"
    const val ACTION_DISMISS = "com.goesblank.ahpu_next.ACTION_LIVE_ACTIVITY_DISMISS"
    const val ACTION_PREVIEW_END = "com.goesblank.ahpu_next.ACTION_LIVE_ACTIVITY_PREVIEW_END"
    const val EXTRA_EVENT_KEY = "event_key"
    const val EXTRA_IS_PREVIEW = "is_preview"
    const val EXTRA_TARGET_ROUTE = "ahpu_target_route"

    const val ROUTE_TIMETABLE = "/apps/timetable"
    const val ROUTE_EXAMS = "/apps/exams"
    const val ROUTE_ELECTRICITY = "/apps/electricity"

    private const val PREFS_STATE = "ahpu_next_live_state"
    private const val KEY_DISMISSED_EVENT = "dismissed_event_key"
    private const val KEY_ELEC_DISMISSED_AT_MS = "elec_dismissed_at_ms"
    private const val KEY_ELEC_DISMISSED_BUCKET = "elec_dismissed_bucket"
    private const val KEY_PREVIEW_UNTIL_MS = "preview_until_ms"

    private const val REQ_ALARM_REFRESH = 91401
    private const val REQ_ALARM_PREVIEW_END = 91402
    private const val REQ_ACTION_DISMISS = 91410
    private const val REQ_CONTENT_TIMETABLE = 91421
    private const val REQ_CONTENT_EXAMS = 91422
    private const val REQ_CONTENT_ELECTRICITY = 91423

    private const val EXAM_LEAD_MINUTES = 60
    private const val CONTINUOUS_CLASS_GAP_MINUTES = 15
    private const val PREVIEW_DURATION_MS = 30_000L
    private const val ELEC_QUIET_START_MIN = 22 * 60 + 30 // 22:30
    private const val ELEC_QUIET_END_MIN = 7 * 60 + 30 // 07:30
    private const val ELEC_DISMISS_COOLDOWN_MS = 24L * 60L * 60L * 1000L

    private const val COLOR_EXAM_RED = 0xFFDC2626.toInt()
    private const val COLOR_ELEC_AMBER = 0xFFEA580C.toInt()
    private const val COLOR_ELEC_CRITICAL = 0xFFDC2626.toInt()
    private const val COLOR_DEFAULT_ACCENT = 0xFF0082EF.toInt()

    private enum class LiveKind {
        EXAM_ONGOING,
        CLASS_ONGOING,
        EXAM_UPCOMING,
        CLASS_UPCOMING,
        LOW_ELECTRICITY,
    }

    private data class ResolvedLiveState(
        val kind: LiveKind,
        val eventKey: String,
        val shortChipText: String,
        val subText: String,
        val smallIconRes: Int,
        val title: String,
        val body: String,
        val targetRoute: String,
        val accentColor: Int,
        val chronometerTargetMs: Long? = null,
        val progressMax: Int? = null,
        val progressValue: Int? = null,
        val progressSegments: List<Int> = emptyList(),
        val progressPoints: List<Int> = emptyList(),
        val elecBucket: Int? = null,
    )

    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "课表实况通知",
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description = "课前、课中、考前与宿舍低电费实时状态提醒"
            setSound(null, null)
            enableVibration(false)
            setShowBadge(false)
        }
        nm.createNotificationChannel(channel)
    }

    fun canScheduleExactAlarms(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return false
        return runCatching { am.canScheduleExactAlarms() }.getOrDefault(false)
    }

    fun getCapability(context: Context): Map<String, Any> {
        val nmc = NotificationManagerCompat.from(context)
        val supportsPromoted = Build.VERSION.SDK_INT >= 36
        val canPostPromoted = if (supportsPromoted) {
            runCatching { nmc.canPostPromotedNotifications() }.getOrDefault(false)
        } else {
            false
        }
        return mapOf(
            "sdkInt" to Build.VERSION.SDK_INT,
            "supportsPromoted" to supportsPromoted,
            "canPostPromoted" to canPostPromoted,
            "notificationsEnabled" to nmc.areNotificationsEnabled(),
            "canScheduleExactAlarms" to canScheduleExactAlarms(context),
        )
    }

    fun getStatus(context: Context): Map<String, Any?> {
        val appCtx = context.applicationContext
        val payload = WidgetStore.load(appCtx)
        val nowCal = Calendar.getInstance()
        val nowMs = nowCal.timeInMillis
        val nmc = NotificationManagerCompat.from(appCtx)
        val notificationsEnabled = nmc.areNotificationsEnabled()
        val supportsPromoted = Build.VERSION.SDK_INT >= 36
        val canPostPromoted = if (supportsPromoted) {
            runCatching { nmc.canPostPromotedNotifications() }.getOrDefault(false)
        } else {
            false
        }
        val exactAlarmsAllowed = canScheduleExactAlarms(appCtx)

        val enabled = payload.prefs.liveUpdatesEnabled
        val previewActive = isPreviewActive(appCtx)
        val resolved = if (enabled) resolveState(payload, nowCal) else null
        val isDismissed = if (resolved != null) {
            isStateSilenced(appCtx, resolved, nowMs)
        } else {
            false
        }
        val nextTickMs = if (enabled) computeNextTickMs(appCtx, payload, nowCal) else null
        val nextTriggerText = if (enabled) {
            resolveNextTriggerText(
                context = appCtx,
                payload = payload,
                nowCal = nowCal,
                resolved = resolved,
                isDismissed = isDismissed,
                nextTickMs = nextTickMs,
            )
        } else {
            ""
        }

        val statusCode = when {
            !enabled -> "disabled"
            previewActive -> "preview"
            resolved != null && isDismissed -> "dismissed"
            resolved != null -> "active"
            else -> "idle"
        }

        return mapOf(
            "status" to statusCode,
            "enabled" to enabled,
            "activeKind" to (resolved?.kind?.name?.lowercase(Locale.US) ?: ""),
            "activeTitle" to (resolved?.title ?: ""),
            "activeChip" to (resolved?.shortChipText ?: ""),
            "dismissed" to isDismissed,
            "previewActive" to previewActive,
            "nextTickEpochMs" to (nextTickMs ?: 0L),
            "nextTriggerText" to nextTriggerText,
            "hasPayload" to payload.hasData,
            "sdkInt" to Build.VERSION.SDK_INT,
            "notificationsEnabled" to notificationsEnabled,
            "supportsPromoted" to supportsPromoted,
            "canPostPromoted" to canPostPromoted,
            "canScheduleExactAlarms" to exactAlarmsAllowed,
        )
    }

    /** 清除当前手动收起与低电费冷却标记，立即重新同步实况通知并返回最新状态快照。 */
    fun restoreAndSync(context: Context): Map<String, Any?> {
        val appCtx = context.applicationContext
        clearPreviewState(appCtx)
        clearAllDismissed(appCtx)
        val payload = WidgetStore.load(appCtx)
        sync(appCtx, payload)
        return getStatus(appCtx)
    }

    fun buildPromotionSettingsIntent(context: Context): Intent {
        if (Build.VERSION.SDK_INT >= 36) {
            return Intent(Settings.ACTION_APP_NOTIFICATION_PROMOTION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
            }
        }
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
            }
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.parse("package:${context.packageName}")
            }
        }
    }

    fun buildExactAlarmSettingsIntent(context: Context): Intent {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            return Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM).apply {
                data = Uri.parse("package:${context.packageName}")
            }
        }
        return Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
            data = Uri.parse("package:${context.packageName}")
        }
    }

    fun sync(context: Context, payload: WidgetPayload) {
        val appCtx = context.applicationContext
        if (!payload.prefs.liveUpdatesEnabled) {
            clearAllDismissed(appCtx)
            cancelRefreshAlarm(appCtx)
            if (!isPreviewActive(appCtx)) {
                cancelNotification(appCtx)
            }
            return
        }

        // 若正处于 30 秒真机预览期间，仅更新后续接力闹钟，不覆盖正在展示的预览卡
        if (isPreviewActive(appCtx)) {
            scheduleNextTick(appCtx, payload)
            return
        }

        val nowCal = Calendar.getInstance()
        val nowMs = nowCal.timeInMillis
        val state = resolveState(payload, nowCal)
        if (state == null) {
            cancelNotification(appCtx)
            scheduleNextTick(appCtx, payload, nowCal)
            return
        }

        if (isStateSilenced(appCtx, state, nowMs)) {
            cancelNotification(appCtx)
            scheduleNextTick(appCtx, payload, nowCal)
            return
        }

        // 若已切换到新课程/考试事件，清除旧课程/考试收起标记（保留低电费独立冷却）
        if (state.kind == LiveKind.LOW_ELECTRICITY) {
            clearElectricityDismissed(appCtx)
        } else {
            val dismissedKey = getDismissedKey(appCtx)
            if (dismissedKey.isNotEmpty() && dismissedKey != state.eventKey) {
                clearDismissed(appCtx)
            }
        }

        postNotification(appCtx, state, isPreview = false, payload = payload)
        scheduleNextTick(appCtx, payload, nowCal)
    }

    /** 发送 30 秒真机多场景预览，支持亮屏胶囊与锁屏展开卡完整验证。 */
    fun showPreview(context: Context, scenario: String): Boolean {
        val appCtx = context.applicationContext
        ensureChannel(appCtx)
        val nowMs = System.currentTimeMillis()
        val payload = WidgetStore.load(appCtx)
        val accent = payload.accentArgb.toInt().takeIf { it != 0 } ?: COLOR_DEFAULT_ACCENT
        val chipMode = payload.prefs.liveChipDisplayMode

        val previewState = when (scenario.trim().lowercase(Locale.US)) {
            "class_upcoming" -> ResolvedLiveState(
                kind = LiveKind.CLASS_UPCOMING,
                eventKey = "preview|class_upcoming",
                shortChipText = formatShortChip(
                    kind = LiveKind.CLASS_UPCOMING,
                    chipMode = chipMode,
                    remainMinutes = 15,
                    room = "2教305",
                    startHhMm = "14:00",
                ),
                subText = "距离上课",
                smallIconRes = R.drawable.ic_stat_timetable,
                title = "下节 · 2教305 · 高等数学 A",
                body = "14:00 开始 · 第 5-6 节 · 阴 18°C",
                targetRoute = ROUTE_TIMETABLE,
                accentColor = accent,
                chronometerTargetMs = nowMs + 15 * 60_000L,
                progressMax = 20,
                progressValue = 5,
                progressSegments = listOf(20),
            )

            "exam_upcoming" -> ResolvedLiveState(
                kind = LiveKind.EXAM_UPCOMING,
                eventKey = "preview|exam_upcoming",
                shortChipText = formatShortChip(
                    kind = LiveKind.EXAM_UPCOMING,
                    chipMode = chipMode,
                    remainMinutes = 45,
                    room = "2教305",
                    startHhMm = "09:00",
                ),
                subText = "开考倒计时",
                smallIconRes = R.drawable.ic_stat_exam,
                title = "考前 · 数据结构与算法",
                body = "考场：2教305 · 座位 18 号 · 09:00 开考",
                targetRoute = ROUTE_EXAMS,
                accentColor = COLOR_EXAM_RED,
                chronometerTargetMs = nowMs + 45 * 60_000L,
                progressMax = EXAM_LEAD_MINUTES,
                progressValue = 15,
                progressSegments = listOf(EXAM_LEAD_MINUTES),
            )

            "exam_ongoing" -> ResolvedLiveState(
                kind = LiveKind.EXAM_ONGOING,
                eventKey = "preview|exam_ongoing",
                shortChipText = formatShortChip(
                    kind = LiveKind.EXAM_ONGOING,
                    chipMode = chipMode,
                    remainMinutes = 35,
                    room = "2教305",
                    endHhMm = "11:00",
                ),
                subText = "考试倒计时",
                smallIconRes = R.drawable.ic_stat_exam,
                title = "考试中 · 数据结构与算法",
                body = "考场：2教305 · 座位 18 号 · 09:00-11:00",
                targetRoute = ROUTE_EXAMS,
                accentColor = COLOR_EXAM_RED,
                chronometerTargetMs = nowMs + 35 * 60_000L,
                progressMax = 120,
                progressValue = 85,
                progressSegments = listOf(120),
            )

            "low_electricity" -> {
                val threshold = payload.prefs.liveElectricityThresholdYuan.coerceIn(1.0, 500.0)
                val demoBalance = (threshold * 0.56).coerceAtLeast(0.5).coerceAtMost(11.21)
                val pct = ((demoBalance / threshold) * 100.0).roundToInt().coerceIn(5, 95)
                val building = payload.electricity.buildingName.ifBlank { "梦溪7-1栋" }
                ResolvedLiveState(
                    kind = LiveKind.LOW_ELECTRICITY,
                    eventKey = "preview|low_electricity",
                    shortChipText = formatShortChip(
                        kind = LiveKind.LOW_ELECTRICITY,
                        chipMode = chipMode,
                        balanceYuan = demoBalance,
                    ),
                    subText = "宿舍电费",
                    smallIconRes = R.drawable.ic_stat_electricity,
                    title = "电费偏低 · 剩 ${formatYuan(demoBalance)} 元",
                    body = "低于阈值 ${formatThreshold(threshold)} 元 · $building · 建议及时充值",
                    targetRoute = ROUTE_ELECTRICITY,
                    accentColor = COLOR_ELEC_AMBER,
                    progressMax = 100,
                    progressValue = pct,
                    progressSegments = listOf(100),
                )
            }

            else -> {
                val body = if (payload.prefs.liveShowNextClassHint) {
                    "第 1-2 节 · 08:00-09:40 · 2教305 · 下节 10:00 3教201"
                } else {
                    "第 1-2 节 · 08:00-09:40 · 2教305"
                }
                ResolvedLiveState(
                    kind = LiveKind.CLASS_ONGOING,
                    eventKey = "preview|class_ongoing",
                    shortChipText = formatShortChip(
                        kind = LiveKind.CLASS_ONGOING,
                        chipMode = chipMode,
                        remainMinutes = 24,
                        room = "2教305",
                        endHhMm = "09:40",
                    ),
                    subText = "下课倒计时",
                    smallIconRes = R.drawable.ic_stat_timetable,
                    title = "上课中 · 高等数学 A",
                    body = body,
                    targetRoute = ROUTE_TIMETABLE,
                    accentColor = accent,
                    chronometerTargetMs = nowMs + 24 * 60_000L,
                    progressMax = 100,
                    progressValue = 65,
                    progressSegments = listOf(50, 50),
                    progressPoints = listOf(50),
                )
            }
        }

        return postPreviewState(appCtx, previewState, payload, nowMs)
    }

    /** 使用用户本人当前课表中的真实进行中/下一节课发送 30 秒实况预览；若未来 7 天均无课则平滑回退标准示例。 */
    fun showRealNextPreview(context: Context): Boolean {
        val appCtx = context.applicationContext
        ensureChannel(appCtx)
        val payload = WidgetStore.load(appCtx)
        if (!payload.hasData) {
            return showPreview(appCtx, "class_upcoming")
        }

        val nowCal = Calendar.getInstance()
        val nowMs = nowCal.timeInMillis
        val nowMin = nowCal.get(Calendar.HOUR_OF_DAY) * 60 + nowCal.get(Calendar.MINUTE)
        val todayIso = WidgetRefreshScheduler.formatIsoDate(nowCal)
        val accent = payload.accentArgb.toInt().takeIf { it != 0 } ?: COLOR_DEFAULT_ACCENT
        val chipMode = payload.prefs.liveChipDisplayMode

        // 1. 若此刻正处于真实上课中或今日还有下节课，优先直接渲染真实课程
        val todayCourses = payload.coursesForIsoDate(todayIso).sortedBy { it.startMinutes }
        val ongoingCourse = todayCourses.firstOrNull { c ->
            c.startMinutes > 0 && c.endMinutes > c.startMinutes &&
                nowMin >= c.startMinutes && nowMin < c.endMinutes
        }
        if (ongoingCourse != null) {
            val state = buildClassOngoingState(
                todayIso = todayIso,
                nowCal = nowCal,
                nowMin = nowMin,
                activeCourse = ongoingCourse,
                todayCourses = todayCourses,
                payload = payload,
                accent = accent,
                eventKeyOverride = "preview|real_class_ongoing",
            )
            return postPreviewState(appCtx, state, payload, nowMs)
        }

        val todayNext = todayCourses.firstOrNull { it.startMinutes > nowMin }
        if (todayNext != null) {
            val remain = (todayNext.startMinutes - nowMin).coerceAtLeast(1)
            val startText = todayNext.startTime.ifBlank { formatMinutesHhMm(todayNext.startMinutes) }
            val nodeText = formatNodeRange(todayNext.startNode, todayNext.endNode)
            val leadWindow = maxOf(payload.prefs.liveUpdatesLeadMinutes.coerceIn(5, 60), remain)
            val elapsed = (leadWindow - remain).coerceIn(1, leadWindow)
            val title = if (todayNext.room.isNotBlank()) {
                "下节 · ${todayNext.room} · ${todayNext.name}"
            } else {
                "下节 · ${todayNext.name}"
            }
            val bodyParts = ArrayList<String>(3)
            bodyParts.add("今日 $startText 开始")
            bodyParts.add("第 $nodeText 节")
            val weatherTail = buildCompactWeatherTail(payload.weather)
            if (weatherTail.isNotEmpty()) bodyParts.add(weatherTail)
            val state = ResolvedLiveState(
                kind = LiveKind.CLASS_UPCOMING,
                eventKey = "preview|real_class_upcoming",
                shortChipText = formatShortChip(
                    kind = LiveKind.CLASS_UPCOMING,
                    chipMode = chipMode,
                    remainMinutes = remain.coerceAtMost(99),
                    room = todayNext.room,
                    startHhMm = startText,
                ),
                subText = "距离上课",
                smallIconRes = R.drawable.ic_stat_timetable,
                title = title,
                body = bodyParts.joinToString(" · "),
                targetRoute = ROUTE_TIMETABLE,
                accentColor = accent,
                chronometerTargetMs = minuteOfDayToEpochMs(nowCal, todayNext.startMinutes),
                progressMax = leadWindow,
                progressValue = elapsed,
                progressSegments = listOf(leadWindow),
            )
            return postPreviewState(appCtx, state, payload, nowMs)
        }

        // 2. 今日已无剩余课程：在未来 7 天离线窗口中查找下一节真实课程
        var futureCourse: WidgetCourse? = null
        var futureDayLabel = ""
        for (offset in 1..6) {
            val probeCal = (nowCal.clone() as Calendar).apply { add(Calendar.DAY_OF_YEAR, offset) }
            val probeIso = WidgetRefreshScheduler.formatIsoDate(probeCal)
            val courses = payload.coursesForIsoDate(probeIso)
                .filter { it.startMinutes > 0 }
                .sortedBy { it.startMinutes }
            if (courses.isNotEmpty()) {
                futureCourse = courses.first()
                futureDayLabel = if (offset == 1) {
                    "明天"
                } else {
                    payload.upcomingDays.firstOrNull { it.isoDate == probeIso }?.label
                        ?.takeIf { it.isNotBlank() }
                        ?: probeIso.substring(5)
                }
                break
            }
        }
        if (futureCourse == null && payload.nextDayCourses.isNotEmpty()) {
            futureCourse = payload.nextDayCourses.sortedBy { it.startMinutes }.first()
            futureDayLabel = payload.nextDayTitle.ifBlank { "下个有课日" }
        }

        if (futureCourse != null) {
            val startText = futureCourse.startTime.ifBlank { formatMinutesHhMm(futureCourse.startMinutes) }
            val nodeText = formatNodeRange(futureCourse.startNode, futureCourse.endNode)
            val title = if (futureCourse.room.isNotBlank()) {
                "下节 · ${futureCourse.room} · ${futureCourse.name}"
            } else {
                "下节 · ${futureCourse.name}"
            }
            val bodyParts = ArrayList<String>(3)
            bodyParts.add("$futureDayLabel $startText 开始")
            bodyParts.add("第 $nodeText 节")
            if (futureCourse.teacher.isNotBlank()) bodyParts.add(futureCourse.teacher)
            val state = ResolvedLiveState(
                kind = LiveKind.CLASS_UPCOMING,
                eventKey = "preview|real_future_class",
                shortChipText = formatShortChip(
                    kind = LiveKind.CLASS_UPCOMING,
                    chipMode = chipMode,
                    remainMinutes = 15,
                    room = futureCourse.room,
                    startHhMm = startText,
                ),
                subText = "距离上课",
                smallIconRes = R.drawable.ic_stat_timetable,
                title = title,
                body = bodyParts.joinToString(" · "),
                targetRoute = ROUTE_TIMETABLE,
                accentColor = accent,
                chronometerTargetMs = nowMs + 15 * 60_000L,
                progressMax = 20,
                progressValue = 5,
                progressSegments = listOf(20),
            )
            return postPreviewState(appCtx, state, payload, nowMs)
        }

        // 3. 未来 7 天均无课但有近期考试时展示真实考试预览，否则回退标准课前示例
        val nextExam = payload.upcomingExams.firstOrNull()
        if (nextExam != null) {
            val startText = formatMinutesHhMm(nextExam.startMinutes)
            val state = ResolvedLiveState(
                kind = LiveKind.EXAM_UPCOMING,
                eventKey = "preview|real_exam",
                shortChipText = formatShortChip(
                    kind = LiveKind.EXAM_UPCOMING,
                    chipMode = chipMode,
                    remainMinutes = 45,
                    room = nextExam.room,
                    startHhMm = startText,
                ),
                subText = "开考倒计时",
                smallIconRes = R.drawable.ic_stat_exam,
                title = "考前 · ${nextExam.courseName}",
                body = buildExamBody(
                    nextExam,
                    suffix = if (nextExam.dateText.isNotBlank()) {
                        "${nextExam.dateText} ${nextExam.timeRange.ifBlank { startText }}"
                    } else {
                        "$startText 开考"
                    },
                ),
                targetRoute = ROUTE_EXAMS,
                accentColor = COLOR_EXAM_RED,
                chronometerTargetMs = nowMs + 45 * 60_000L,
                progressMax = EXAM_LEAD_MINUTES,
                progressValue = 15,
                progressSegments = listOf(EXAM_LEAD_MINUTES),
            )
            return postPreviewState(appCtx, state, payload, nowMs)
        }

        return showPreview(appCtx, "class_upcoming")
    }

    private fun postPreviewState(
        appCtx: Context,
        previewState: ResolvedLiveState,
        payload: WidgetPayload,
        nowMs: Long,
    ): Boolean {
        val ok = postNotification(appCtx, previewState, isPreview = true, payload = payload)
        if (ok) {
            val endAt = nowMs + PREVIEW_DURATION_MS
            appCtx.getSharedPreferences(PREFS_STATE, Context.MODE_PRIVATE)
                .edit()
                .putLong(KEY_PREVIEW_UNTIL_MS, endAt)
                .apply()
            schedulePreviewEnd(appCtx, endAt)
        }
        return ok
    }

    fun cancelNotification(context: Context) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        runCatching { nm.cancel(LIVE_NOTIF_ID) }
    }

    fun markDismissed(context: Context, eventKey: String) {
        val prefs = context.getSharedPreferences(PREFS_STATE, Context.MODE_PRIVATE)
        if (eventKey.startsWith("elec|")) {
            val bucket = eventKey.substringAfterLast("|").toIntOrNull()
            val editor = prefs.edit().putLong(KEY_ELEC_DISMISSED_AT_MS, System.currentTimeMillis())
            if (bucket != null) {
                editor.putInt(KEY_ELEC_DISMISSED_BUCKET, bucket)
            } else {
                editor.remove(KEY_ELEC_DISMISSED_BUCKET)
            }
            editor.apply()
        } else {
            prefs.edit().putString(KEY_DISMISSED_EVENT, eventKey).apply()
        }
    }

    /** 清理课程/考试收起状态（不影响低电费独立 24h 分桶冷却）。 */
    fun clearDismissed(context: Context) {
        context.getSharedPreferences(PREFS_STATE, Context.MODE_PRIVATE)
            .edit()
            .remove(KEY_DISMISSED_EVENT)
            .apply()
    }

    fun clearElectricityDismissed(context: Context) {
        context.getSharedPreferences(PREFS_STATE, Context.MODE_PRIVATE)
            .edit()
            .remove(KEY_ELEC_DISMISSED_AT_MS)
            .remove(KEY_ELEC_DISMISSED_BUCKET)
            .apply()
    }

    fun clearAllDismissed(context: Context) {
        context.getSharedPreferences(PREFS_STATE, Context.MODE_PRIVATE)
            .edit()
            .remove(KEY_DISMISSED_EVENT)
            .remove(KEY_ELEC_DISMISSED_AT_MS)
            .remove(KEY_ELEC_DISMISSED_BUCKET)
            .apply()
    }

    fun clearPreviewState(context: Context) {
        context.getSharedPreferences(PREFS_STATE, Context.MODE_PRIVATE)
            .edit()
            .remove(KEY_PREVIEW_UNTIL_MS)
            .apply()
        cancelPreviewEndAlarm(context)
    }

    private fun getDismissedKey(context: Context): String =
        context.getSharedPreferences(PREFS_STATE, Context.MODE_PRIVATE)
            .getString(KEY_DISMISSED_EVENT, "")
            .orEmpty()

    private fun isElectricitySilenced(
        context: Context,
        currentBucket: Int,
        nowMs: Long = System.currentTimeMillis(),
    ): Boolean {
        val prefs = context.getSharedPreferences(PREFS_STATE, Context.MODE_PRIVATE)
        val dismissedAt = prefs.getLong(KEY_ELEC_DISMISSED_AT_MS, 0L)
        if (dismissedAt <= 0L) return false
        val elapsed = nowMs - dismissedAt
        if (elapsed < 0L || elapsed >= ELEC_DISMISS_COOLDOWN_MS) return false
        val dismissedBucket = prefs.getInt(KEY_ELEC_DISMISSED_BUCKET, Int.MIN_VALUE)
        // 余额跌破更低 5 元档位时立即解除静默
        if (dismissedBucket != Int.MIN_VALUE && currentBucket < dismissedBucket) {
            return false
        }
        return true
    }

    private fun isStateSilenced(
        context: Context,
        state: ResolvedLiveState,
        nowMs: Long,
    ): Boolean = if (state.kind == LiveKind.LOW_ELECTRICITY) {
        isElectricitySilenced(context, state.elecBucket ?: 0, nowMs)
    } else {
        getDismissedKey(context) == state.eventKey
    }

    private fun isPreviewActive(context: Context): Boolean {
        val until = context.getSharedPreferences(PREFS_STATE, Context.MODE_PRIVATE)
            .getLong(KEY_PREVIEW_UNTIL_MS, 0L)
        val remain = until - System.currentTimeMillis()
        return remain in 1..PREVIEW_DURATION_MS
    }

    private fun isElectricityQuietNight(nowMin: Int): Boolean =
        nowMin >= ELEC_QUIET_START_MIN || nowMin < ELEC_QUIET_END_MIN

    private fun resolveState(payload: WidgetPayload, nowCal: Calendar): ResolvedLiveState? {
        val todayIso = WidgetRefreshScheduler.formatIsoDate(nowCal)
        val nowMin = nowCal.get(Calendar.HOUR_OF_DAY) * 60 + nowCal.get(Calendar.MINUTE)
        val accent = payload.accentArgb.toInt().takeIf { it != 0 } ?: COLOR_DEFAULT_ACCENT
        val chipMode = payload.prefs.liveChipDisplayMode

        val todayCourses = payload.coursesForIsoDate(todayIso).sortedBy { it.startMinutes }
        val todayExams = payload.examsForIsoDate(todayIso).sortedBy { it.startMinutes }

        // 1. EXAM_ONGOING（最高优先级）
        if (payload.prefs.liveUpdatesShowExam) {
            val activeExam = todayExams.firstOrNull { ex ->
                ex.startMinutes > 0 && ex.endMinutes > ex.startMinutes &&
                    nowMin >= ex.startMinutes && nowMin < ex.endMinutes
            }
            if (activeExam != null) {
                val duration = (activeExam.endMinutes - activeExam.startMinutes).coerceAtLeast(1)
                val elapsed = (nowMin - activeExam.startMinutes).coerceIn(0, duration)
                val remain = (activeExam.endMinutes - nowMin).coerceAtLeast(1)
                val endHhMm = formatMinutesHhMm(activeExam.endMinutes)
                return ResolvedLiveState(
                    kind = LiveKind.EXAM_ONGOING,
                    eventKey = "exam_on|$todayIso|${activeExam.courseName}|${activeExam.startMinutes}",
                    shortChipText = formatShortChip(
                        kind = LiveKind.EXAM_ONGOING,
                        chipMode = chipMode,
                        remainMinutes = remain,
                        room = activeExam.room,
                        endHhMm = endHhMm,
                    ),
                    subText = "考试倒计时",
                    smallIconRes = R.drawable.ic_stat_exam,
                    title = "考试中 · ${activeExam.courseName}",
                    body = buildExamBody(activeExam, suffix = activeExam.timeRange),
                    targetRoute = ROUTE_EXAMS,
                    accentColor = COLOR_EXAM_RED,
                    chronometerTargetMs = minuteOfDayToEpochMs(nowCal, activeExam.endMinutes),
                    progressMax = duration,
                    progressValue = elapsed,
                    progressSegments = listOf(duration),
                )
            }
        }

        // 2. CLASS_ONGOING
        val activeCourse = todayCourses.firstOrNull { c ->
            c.startMinutes > 0 && c.endMinutes > c.startMinutes &&
                nowMin >= c.startMinutes && nowMin < c.endMinutes
        }
        if (activeCourse != null) {
            return buildClassOngoingState(
                todayIso = todayIso,
                nowCal = nowCal,
                nowMin = nowMin,
                activeCourse = activeCourse,
                todayCourses = todayCourses,
                payload = payload,
                accent = accent,
            )
        }

        // 3. EXAM_UPCOMING（考前 <= 60 分钟，附带趋近进度条）
        if (payload.prefs.liveUpdatesShowExam) {
            val upcomingExam = todayExams.firstOrNull { ex ->
                ex.startMinutes > nowMin && (ex.startMinutes - nowMin) <= EXAM_LEAD_MINUTES
            }
            if (upcomingExam != null) {
                val remain = (upcomingExam.startMinutes - nowMin).coerceAtLeast(1)
                val elapsed = (EXAM_LEAD_MINUTES - remain).coerceIn(0, EXAM_LEAD_MINUTES)
                val startText = formatMinutesHhMm(upcomingExam.startMinutes)
                return ResolvedLiveState(
                    kind = LiveKind.EXAM_UPCOMING,
                    eventKey = "exam_pre|$todayIso|${upcomingExam.courseName}|${upcomingExam.startMinutes}",
                    shortChipText = formatShortChip(
                        kind = LiveKind.EXAM_UPCOMING,
                        chipMode = chipMode,
                        remainMinutes = remain,
                        room = upcomingExam.room,
                        startHhMm = startText,
                    ),
                    subText = "开考倒计时",
                    smallIconRes = R.drawable.ic_stat_exam,
                    title = "考前 · ${upcomingExam.courseName}",
                    body = buildExamBody(upcomingExam, suffix = "$startText 开考"),
                    targetRoute = ROUTE_EXAMS,
                    accentColor = COLOR_EXAM_RED,
                    chronometerTargetMs = minuteOfDayToEpochMs(nowCal, upcomingExam.startMinutes),
                    progressMax = EXAM_LEAD_MINUTES,
                    progressValue = elapsed,
                    progressSegments = listOf(EXAM_LEAD_MINUTES),
                )
            }
        }

        // 4. CLASS_UPCOMING（课前 <= liveUpdatesLeadMinutes 或连堂课间 <= 15 分钟无缝衔接，附带趋近进度条）
        val nextCourseIdx = todayCourses.indexOfFirst { it.startMinutes > nowMin }
        if (nextCourseIdx >= 0) {
            val nextCourse = todayCourses[nextCourseIdx]
            val prevCourse = if (nextCourseIdx > 0) todayCourses[nextCourseIdx - 1] else null
            val effectiveLead = resolveEffectiveClassLead(
                baseLead = payload.prefs.liveUpdatesLeadMinutes,
                nextCourse = nextCourse,
                prevCourse = prevCourse,
                nowMin = nowMin,
            )
            val remain = nextCourse.startMinutes - nowMin
            if (remain in 1..effectiveLead) {
                val startText = nextCourse.startTime.ifBlank { formatMinutesHhMm(nextCourse.startMinutes) }
                val window = effectiveLead.coerceAtLeast(1)
                val elapsed = (window - remain).coerceIn(0, window)
                val title = if (nextCourse.room.isNotBlank()) {
                    "下节 · ${nextCourse.room} · ${nextCourse.name}"
                } else {
                    "下节 · ${nextCourse.name}"
                }
                val nodeText = formatNodeRange(nextCourse.startNode, nextCourse.endNode)
                val bodyParts = ArrayList<String>(3)
                bodyParts.add("$startText 开始")
                bodyParts.add("第 $nodeText 节")
                val weatherTail = buildCompactWeatherTail(payload.weather)
                if (weatherTail.isNotEmpty()) bodyParts.add(weatherTail)
                return ResolvedLiveState(
                    kind = LiveKind.CLASS_UPCOMING,
                    eventKey = "class_pre|$todayIso|${nextCourse.name}|${nextCourse.startMinutes}",
                    shortChipText = formatShortChip(
                        kind = LiveKind.CLASS_UPCOMING,
                        chipMode = chipMode,
                        remainMinutes = remain,
                        room = nextCourse.room,
                        startHhMm = startText,
                    ),
                    subText = "距离上课",
                    smallIconRes = R.drawable.ic_stat_timetable,
                    title = title,
                    body = bodyParts.joinToString(" · "),
                    targetRoute = ROUTE_TIMETABLE,
                    accentColor = accent,
                    chronometerTargetMs = minuteOfDayToEpochMs(nowCal, nextCourse.startMinutes),
                    progressMax = window,
                    progressValue = elapsed,
                    progressSegments = listOf(window),
                )
            }
        }

        // 5. LOW_ELECTRICITY（宿舍低电费自定义阈值提醒 + 22:30-07:30 夜间免打扰）
        val elec = payload.electricity
        val threshold = payload.prefs.liveElectricityThresholdYuan.coerceIn(1.0, 500.0)
        if (payload.prefs.liveElectricityEnabled && elec.hasData && elec.balanceYuan < threshold) {
            if (payload.prefs.liveElectricityQuietNight && isElectricityQuietNight(nowMin)) {
                return null
            }
            val balance = elec.balanceYuan
            val bucket = floor(balance / 5.0).toInt()
            val place = elec.buildingName.ifBlank { elec.roomLabel }
            val bodyParts = ArrayList<String>(3)
            bodyParts.add("低于阈值 ${formatThreshold(threshold)} 元")
            if (place.isNotBlank()) bodyParts.add(place)
            bodyParts.add("建议及时充值")
            val pct = if (balance <= 0.0) {
                0
            } else {
                ((balance / threshold) * 100.0).roundToInt().coerceIn(1, 99)
            }
            val color = if (balance <= 5.0) COLOR_ELEC_CRITICAL else COLOR_ELEC_AMBER
            return ResolvedLiveState(
                kind = LiveKind.LOW_ELECTRICITY,
                eventKey = "elec|$place|$bucket",
                shortChipText = formatShortChip(
                    kind = LiveKind.LOW_ELECTRICITY,
                    chipMode = chipMode,
                    balanceYuan = balance,
                ),
                subText = "宿舍电费",
                smallIconRes = R.drawable.ic_stat_electricity,
                title = "电费偏低 · 剩 ${formatYuan(balance)} 元",
                body = bodyParts.joinToString(" · "),
                targetRoute = ROUTE_ELECTRICITY,
                accentColor = color,
                progressMax = 100,
                progressValue = pct,
                progressSegments = listOf(100),
                elecBucket = bucket,
            )
        }

        return null
    }

    private fun buildClassOngoingState(
        todayIso: String,
        nowCal: Calendar,
        nowMin: Int,
        activeCourse: WidgetCourse,
        todayCourses: List<WidgetCourse>,
        payload: WidgetPayload,
        accent: Int,
        eventKeyOverride: String? = null,
    ): ResolvedLiveState {
        val duration = (activeCourse.endMinutes - activeCourse.startMinutes).coerceAtLeast(1)
        val elapsed = (nowMin - activeCourse.startMinutes).coerceIn(0, duration)
        val remain = (activeCourse.endMinutes - nowMin).coerceAtLeast(1)
        val endHhMm = activeCourse.endTime.ifBlank { formatMinutesHhMm(activeCourse.endMinutes) }
        val segCount = (activeCourse.endNode - activeCourse.startNode + 1).coerceIn(1, 4)
        val segments = buildEqualSegments(duration, segCount)
        val points = buildMidPoints(duration, segCount)
        val nodeText = formatNodeRange(activeCourse.startNode, activeCourse.endNode)
        val bodyParts = ArrayList<String>(4)
        bodyParts.add("第 $nodeText 节")
        if (activeCourse.timeRange.isNotBlank()) bodyParts.add(activeCourse.timeRange)
        if (activeCourse.room.isNotBlank()) bodyParts.add(activeCourse.room)
        if (payload.prefs.liveShowNextClassHint) {
            bodyParts.add(buildNextClassHint(todayCourses, activeCourse))
        }
        return ResolvedLiveState(
            kind = LiveKind.CLASS_ONGOING,
            eventKey = eventKeyOverride ?: "class_on|$todayIso|${activeCourse.name}|${activeCourse.startMinutes}",
            shortChipText = formatShortChip(
                kind = LiveKind.CLASS_ONGOING,
                chipMode = payload.prefs.liveChipDisplayMode,
                remainMinutes = remain,
                room = activeCourse.room,
                endHhMm = endHhMm,
            ),
            subText = "下课倒计时",
            smallIconRes = R.drawable.ic_stat_timetable,
            title = "上课中 · ${activeCourse.name}",
            body = bodyParts.joinToString(" · "),
            targetRoute = ROUTE_TIMETABLE,
            accentColor = accent,
            chronometerTargetMs = minuteOfDayToEpochMs(nowCal, activeCourse.endMinutes),
            progressMax = duration,
            progressValue = elapsed,
            progressSegments = segments,
            progressPoints = points,
        )
    }

    private fun buildNextClassHint(
        todayCourses: List<WidgetCourse>,
        activeCourse: WidgetCourse,
    ): String {
        val nextCourse = todayCourses.firstOrNull {
            it.startMinutes >= activeCourse.endMinutes && it !== activeCourse
        } ?: return "今日最后一节"
        val nextStart = nextCourse.startTime.ifBlank { formatMinutesHhMm(nextCourse.startMinutes) }
        val nextRoom = nextCourse.room.trim()
        return if (nextRoom.isNotEmpty()) {
            "下节 $nextStart $nextRoom"
        } else {
            "下节 $nextStart ${nextCourse.name}"
        }
    }

    /** 胶囊短文案格式化器：支持智能/倒计时/教室时间三模式，严格硬限 <= 5 可见字符。 */
    private fun formatShortChip(
        kind: LiveKind,
        chipMode: String,
        remainMinutes: Int = 0,
        room: String = "",
        startHhMm: String = "",
        endHhMm: String = "",
        balanceYuan: Double = 0.0,
    ): String {
        val safeRemain = remainMinutes.coerceAtLeast(1)
        val compactRoom = compactChipRoom(room)
        val raw = when (kind) {
            LiveKind.CLASS_UPCOMING -> when (chipMode) {
                WidgetPrefs.LIVE_CHIP_COUNTDOWN -> "课${safeRemain}m"
                WidgetPrefs.LIVE_CHIP_ROOM_TIME ->
                    compactRoom.ifEmpty { startHhMm.ifEmpty { "课${safeRemain}m" } }
                else -> if (safeRemain > 10) {
                    compactRoom.ifEmpty { startHhMm.ifEmpty { "课${safeRemain}m" } }
                } else {
                    "课${safeRemain}m"
                }
            }

            LiveKind.CLASS_ONGOING -> when (chipMode) {
                WidgetPrefs.LIVE_CHIP_ROOM_TIME ->
                    compactRoom.ifEmpty { endHhMm.ifEmpty { formatRemainClassChip(safeRemain) } }
                else -> formatRemainClassChip(safeRemain)
            }

            LiveKind.EXAM_UPCOMING -> when (chipMode) {
                WidgetPrefs.LIVE_CHIP_COUNTDOWN -> "考${safeRemain}m"
                else -> if (safeRemain < 100) "考 ${safeRemain}m" else "考${safeRemain}m"
            }

            LiveKind.EXAM_ONGOING -> if (safeRemain < 100) "考剩${safeRemain}m" else "考${safeRemain}m"

            LiveKind.LOW_ELECTRICITY -> when {
                balanceYuan <= 0.0 -> "电费欠费"
                balanceYuan < 1.0 -> "电<1元"
                balanceYuan < 100.0 -> "电${balanceYuan.toInt()}元"
                else -> "电${balanceYuan.toInt()}"
            }
        }
        return capShortChip(raw)
    }

    private fun formatRemainClassChip(safeRemain: Int): String =
        if (safeRemain >= 100) "剩${safeRemain}m" else "剩${safeRemain}分"

    private fun compactChipRoom(rawRoom: String): String {
        val trimmed = rawRoom.trim()
        if (trimmed.isEmpty()) return ""
        val noSpaces = trimmed.replace(Regex("\\s+"), "")
        val shortened = noSpaces
            .replace("教学楼", "教")
            .replace("实验楼", "实")
            .replace("阶梯教室", "阶")
            .replace("多媒体教室", "多")
            .replace("号楼", "楼")
        return if (shortened.length in 1..5) shortened else ""
    }

    private fun capShortChip(raw: String): String {
        val trimmed = raw.trim()
        return if (trimmed.length <= 5) trimmed else trimmed.take(5)
    }

    private fun postNotification(
        context: Context,
        state: ResolvedLiveState,
        isPreview: Boolean,
        payload: WidgetPayload? = null,
    ): Boolean {
        ensureChannel(context)
        if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) {
            return false
        }
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return false

        val contentPi = buildRoutePendingIntent(context, state.targetRoute)
        val dismissPi = buildDismissPendingIntent(context, state.eventKey, isPreview)
        val skinAvatar = payload?.let { WidgetStore.loadLiveAvatarCircularBitmap(context, it) }

        val hasProgress = state.progressMax != null && state.progressValue != null && state.progressMax > 0
        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(state.smallIconRes)
            .setSubText(state.subText)
            .setContentTitle(state.title)
            .setContentText(state.body)
            .setColor(state.accentColor)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setAutoCancel(false)
            .setCategory(
                if (hasProgress) {
                    NotificationCompat.CATEGORY_PROGRESS
                } else {
                    NotificationCompat.CATEGORY_STATUS
                },
            )
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setRequestPromotedOngoing(true)
            .setShortCriticalText(state.shortChipText)
            .addAction(0, "收起本次", dismissPi)

        if (skinAvatar != null) {
            builder.setLargeIcon(skinAvatar)
        }

        if (contentPi != null) {
            builder.setContentIntent(contentPi)
        }

        val chronoMs = state.chronometerTargetMs
        if (chronoMs != null) {
            builder
                .setShowWhen(true)
                .setWhen(chronoMs)
                .setUsesChronometer(true)
                .setChronometerCountDown(true)
        } else {
            builder.setShowWhen(false)
        }

        val maxVal = state.progressMax
        val curVal = state.progressValue
        if (maxVal != null && curVal != null && maxVal > 0) {
            val segments = if (state.progressSegments.isNotEmpty()) {
                state.progressSegments.map { len ->
                    NotificationCompat.ProgressStyle.Segment(len.coerceAtLeast(1))
                        .setColor(state.accentColor)
                }
            } else {
                listOf(
                    NotificationCompat.ProgressStyle.Segment(maxVal)
                        .setColor(state.accentColor),
                )
            }
            val progressStyle = NotificationCompat.ProgressStyle()
                .setProgressSegments(segments)
                .setProgress(curVal.coerceIn(0, maxVal))
                .setStyledByProgress(true)
            if (state.progressPoints.isNotEmpty()) {
                val points = state.progressPoints
                    .filter { it in 1 until maxVal }
                    .map { pos ->
                        NotificationCompat.ProgressStyle.Point(pos)
                            .setColor(state.accentColor)
                    }
                if (points.isNotEmpty()) {
                    progressStyle.setProgressPoints(points)
                }
            }
            builder.setStyle(progressStyle)
        } else {
            builder.setStyle(NotificationCompat.BigTextStyle().bigText(state.body))
        }

        return runCatching {
            nm.notify(LIVE_NOTIF_ID, builder.build())
            true
        }.getOrDefault(false)
    }

    fun scheduleNextTick(
        context: Context,
        payload: WidgetPayload,
        nowCal: Calendar = Calendar.getInstance(),
    ) {
        if (!payload.prefs.liveUpdatesEnabled) {
            cancelRefreshAlarm(context)
            return
        }
        val nextMs = computeNextTickMs(context, payload, nowCal) ?: return
        scheduleAlarm(context, REQ_ALARM_REFRESH, ACTION_REFRESH, nextMs)
    }

    private fun computeNextTickMs(
        context: Context,
        payload: WidgetPayload,
        nowCal: Calendar,
    ): Long? {
        val nowMs = nowCal.timeInMillis
        val todayIso = WidgetRefreshScheduler.formatIsoDate(nowCal)
        val nowMin = nowCal.get(Calendar.HOUR_OF_DAY) * 60 + nowCal.get(Calendar.MINUTE)
        val dismissedKey = getDismissedKey(context)
        val candidates = ArrayList<Long>(28)

        val todayCourses = payload.coursesForIsoDate(todayIso).sortedBy { it.startMinutes }
        for (i in todayCourses.indices) {
            val c = todayCourses[i]
            val prev = if (i > 0) todayCourses[i - 1] else null
            val lead = resolveEffectiveClassLead(
                baseLead = payload.prefs.liveUpdatesLeadMinutes,
                nextCourse = c,
                prevCourse = prev,
                nowMin = nowMin,
            )
            if (c.startMinutes > 0) {
                val preMin = (c.startMinutes - lead).coerceAtLeast(0)
                val startMs = minuteOfDayToEpochMs(nowCal, c.startMinutes, extraSeconds = 2)
                addFutureCandidate(candidates, minuteOfDayToEpochMs(nowCal, preMin, extraSeconds = 2), nowMs)
                addFutureCandidate(candidates, startMs, nowMs)
                // CLASS_UPCOMING 自适应高频滴答：剩余 <= 10 分钟每 1 分钟，否则每 2 分钟
                val upcomingKey = "class_pre|$todayIso|${c.name}|${c.startMinutes}"
                val remain = c.startMinutes - nowMin
                if (remain in 1..lead && dismissedKey != upcomingKey) {
                    addAdaptiveTick(candidates, nowCal, nowMs, nowMin, remain, startMs)
                }
            }
            if (c.endMinutes > c.startMinutes) {
                val endMs = minuteOfDayToEpochMs(nowCal, c.endMinutes, extraSeconds = 5)
                addFutureCandidate(candidates, endMs, nowMs)
                val ongoingKey = "class_on|$todayIso|${c.name}|${c.startMinutes}"
                if (nowMin in c.startMinutes until c.endMinutes && dismissedKey != ongoingKey) {
                    val remain = c.endMinutes - nowMin
                    addAdaptiveTick(candidates, nowCal, nowMs, nowMin, remain, endMs)
                }
            }
        }

        if (payload.prefs.liveUpdatesShowExam) {
            val todayExams = payload.examsForIsoDate(todayIso).sortedBy { it.startMinutes }
            for (ex in todayExams) {
                if (ex.startMinutes > 0) {
                    val preMin = (ex.startMinutes - EXAM_LEAD_MINUTES).coerceAtLeast(0)
                    val startMs = minuteOfDayToEpochMs(nowCal, ex.startMinutes, extraSeconds = 2)
                    addFutureCandidate(candidates, minuteOfDayToEpochMs(nowCal, preMin, extraSeconds = 2), nowMs)
                    addFutureCandidate(candidates, startMs, nowMs)
                    val upcomingKey = "exam_pre|$todayIso|${ex.courseName}|${ex.startMinutes}"
                    val remain = ex.startMinutes - nowMin
                    if (remain in 1..EXAM_LEAD_MINUTES && dismissedKey != upcomingKey) {
                        addAdaptiveTick(candidates, nowCal, nowMs, nowMin, remain, startMs)
                    }
                }
                if (ex.endMinutes > ex.startMinutes) {
                    val endMs = minuteOfDayToEpochMs(nowCal, ex.endMinutes, extraSeconds = 5)
                    addFutureCandidate(candidates, endMs, nowMs)
                    val ongoingKey = "exam_on|$todayIso|${ex.courseName}|${ex.startMinutes}"
                    if (nowMin in ex.startMinutes until ex.endMinutes && dismissedKey != ongoingKey) {
                        val remain = ex.endMinutes - nowMin
                        addAdaptiveTick(candidates, nowCal, nowMs, nowMin, remain, endMs)
                    }
                }
            }
        }

        // 低电费夜间免打扰边界调度：夜间 07:30:05 唤醒，白天 22:30:05 自动收起
        val elec = payload.electricity
        val threshold = payload.prefs.liveElectricityThresholdYuan.coerceIn(1.0, 500.0)
        if (payload.prefs.liveElectricityEnabled && elec.hasData && elec.balanceYuan < threshold) {
            if (payload.prefs.liveElectricityQuietNight) {
                if (isElectricityQuietNight(nowMin)) {
                    if (nowMin < ELEC_QUIET_END_MIN) {
                        addFutureCandidate(
                            candidates,
                            minuteOfDayToEpochMs(nowCal, ELEC_QUIET_END_MIN, extraSeconds = 5),
                            nowMs,
                        )
                    } else {
                        val nextMorning = (nowCal.clone() as Calendar).apply {
                            add(Calendar.DAY_OF_YEAR, 1)
                            set(Calendar.HOUR_OF_DAY, ELEC_QUIET_END_MIN / 60)
                            set(Calendar.MINUTE, ELEC_QUIET_END_MIN % 60)
                            set(Calendar.SECOND, 5)
                            set(Calendar.MILLISECOND, 0)
                        }
                        addFutureCandidate(candidates, nextMorning.timeInMillis, nowMs)
                    }
                } else {
                    addFutureCandidate(
                        candidates,
                        minuteOfDayToEpochMs(nowCal, ELEC_QUIET_START_MIN, extraSeconds = 5),
                        nowMs,
                    )
                }
            }
            val elecDismissedAt = context.getSharedPreferences(PREFS_STATE, Context.MODE_PRIVATE)
                .getLong(KEY_ELEC_DISMISSED_AT_MS, 0L)
            if (elecDismissedAt > 0L) {
                addFutureCandidate(candidates, elecDismissedAt + ELEC_DISMISS_COOLDOWN_MS + 5_000L, nowMs)
            }
        }

        // 次日 00:01:05 跨天重置与重新判定
        val nextMidnight = (nowCal.clone() as Calendar).apply {
            add(Calendar.DAY_OF_YEAR, 1)
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 1)
            set(Calendar.SECOND, 5)
            set(Calendar.MILLISECOND, 0)
        }
        candidates.add(nextMidnight.timeInMillis)

        return candidates.minOrNull()
    }

    private fun resolveNextTriggerText(
        context: Context,
        payload: WidgetPayload,
        nowCal: Calendar,
        resolved: ResolvedLiveState?,
        isDismissed: Boolean,
        nextTickMs: Long?,
    ): String {
        if (resolved != null && !isDismissed && nextTickMs != null) {
            return "下次自动刷新 ${formatEpochHhMm(nextTickMs)}"
        }
        val todayIso = WidgetRefreshScheduler.formatIsoDate(nowCal)
        val nowMin = nowCal.get(Calendar.HOUR_OF_DAY) * 60 + nowCal.get(Calendar.MINUTE)
        val baseLead = payload.prefs.liveUpdatesLeadMinutes.coerceIn(5, 60)

        val todayCourses = payload.coursesForIsoDate(todayIso).sortedBy { it.startMinutes }
        val upcomingCourse = todayCourses.firstOrNull { c ->
            val preMin = (c.startMinutes - baseLead).coerceAtLeast(0)
            preMin > nowMin
        }
        if (upcomingCourse != null) {
            val preMin = (upcomingCourse.startMinutes - baseLead).coerceAtLeast(0)
            return "今日 ${formatMinutesHhMm(preMin)} · ${upcomingCourse.name}"
        }

        if (payload.prefs.liveUpdatesShowExam) {
            val upcomingExam = payload.examsForIsoDate(todayIso)
                .sortedBy { it.startMinutes }
                .firstOrNull { ex -> (ex.startMinutes - EXAM_LEAD_MINUTES).coerceAtLeast(0) > nowMin }
            if (upcomingExam != null) {
                val preMin = (upcomingExam.startMinutes - EXAM_LEAD_MINUTES).coerceAtLeast(0)
                return "今日 ${formatMinutesHhMm(preMin)} · ${upcomingExam.courseName}"
            }
        }

        // 夜间低电费静音期：提示 07:30 自动提醒
        val elec = payload.electricity
        val threshold = payload.prefs.liveElectricityThresholdYuan.coerceIn(1.0, 500.0)
        if (payload.prefs.liveElectricityEnabled &&
            payload.prefs.liveElectricityQuietNight &&
            elec.hasData &&
            elec.balanceYuan < threshold &&
            isElectricityQuietNight(nowMin)
        ) {
            val bucket = floor(elec.balanceYuan / 5.0).toInt()
            if (!isElectricitySilenced(context, bucket, nowCal.timeInMillis)) {
                val dayWord = if (nowMin < ELEC_QUIET_END_MIN) "今日" else "明日"
                return "$dayWord 07:30 · 低电费提醒"
            }
        }

        // 扫描未来 6 天离线课表寻找下一次触发时刻
        for (offset in 1..6) {
            val probeCal = (nowCal.clone() as Calendar).apply { add(Calendar.DAY_OF_YEAR, offset) }
            val probeIso = WidgetRefreshScheduler.formatIsoDate(probeCal)
            val firstCourse = payload.coursesForIsoDate(probeIso)
                .filter { it.startMinutes > 0 }
                .sortedBy { it.startMinutes }
                .firstOrNull()
            if (firstCourse != null) {
                val preMin = (firstCourse.startMinutes - baseLead).coerceAtLeast(0)
                val dayTag = if (offset == 1) {
                    "明日"
                } else {
                    payload.upcomingDays.firstOrNull { it.isoDate == probeIso }?.label
                        ?.takeIf { it.isNotBlank() }
                        ?: probeIso.substring(5)
                }
                return "$dayTag ${formatMinutesHhMm(preMin)} · ${firstCourse.name}"
            }
        }

        return if (nextTickMs != null) "次日 ${formatEpochHhMm(nextTickMs)} 跨天检测" else ""
    }

    private fun addAdaptiveTick(
        candidates: MutableList<Long>,
        nowCal: Calendar,
        nowMs: Long,
        nowMin: Int,
        remainMin: Int,
        boundaryMs: Long,
    ) {
        val stepMin = if (remainMin <= 10) 1 else 2
        val targetMin = nowMin + stepMin
        val tickMs = if (targetMin < 24 * 60) {
            minuteOfDayToEpochMs(nowCal, targetMin, extraSeconds = 2)
                .coerceAtLeast(nowMs + 15_000L)
        } else {
            nowMs + stepMin * 60_000L
        }
        if (tickMs < boundaryMs) {
            addFutureCandidate(candidates, tickMs, nowMs)
        }
    }

    private fun schedulePreviewEnd(context: Context, triggerAtMs: Long) {
        scheduleAlarm(context, REQ_ALARM_PREVIEW_END, ACTION_PREVIEW_END, triggerAtMs)
    }

    private fun scheduleAlarm(context: Context, requestCode: Int, action: String, triggerAtMs: Long) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val intent = Intent(context, LiveActivityReceiver::class.java).apply {
            this.action = action
        }
        val pi = PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
            } else {
                am.setExact(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
            }
        }.onFailure {
            runCatching {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                } else {
                    am.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                }
            }
        }
    }

    private fun cancelRefreshAlarm(context: Context) {
        cancelAlarm(context, REQ_ALARM_REFRESH, ACTION_REFRESH)
    }

    private fun cancelPreviewEndAlarm(context: Context) {
        cancelAlarm(context, REQ_ALARM_PREVIEW_END, ACTION_PREVIEW_END)
    }

    private fun cancelAlarm(context: Context, requestCode: Int, action: String) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val intent = Intent(context, LiveActivityReceiver::class.java).apply {
            this.action = action
        }
        val pi = PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
        )
        if (pi != null) {
            am.cancel(pi)
            pi.cancel()
        }
    }

    private fun buildRoutePendingIntent(context: Context, route: String): PendingIntent? {
        val intent = Intent(context, MainActivity::class.java).apply {
            putExtra(EXTRA_TARGET_ROUTE, route)
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP,
            )
        }
        val reqCode = when (route) {
            ROUTE_EXAMS -> REQ_CONTENT_EXAMS
            ROUTE_ELECTRICITY -> REQ_CONTENT_ELECTRICITY
            else -> REQ_CONTENT_TIMETABLE
        }
        return runCatching {
            PendingIntent.getActivity(
                context,
                reqCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }.getOrNull()
    }

    private fun buildDismissPendingIntent(
        context: Context,
        eventKey: String,
        isPreview: Boolean,
    ): PendingIntent {
        val intent = Intent(context, LiveActivityReceiver::class.java).apply {
            action = ACTION_DISMISS
            putExtra(EXTRA_EVENT_KEY, eventKey)
            putExtra(EXTRA_IS_PREVIEW, isPreview)
        }
        return PendingIntent.getBroadcast(
            context,
            REQ_ACTION_DISMISS,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun resolveEffectiveClassLead(
        baseLead: Int,
        nextCourse: WidgetCourse,
        prevCourse: WidgetCourse?,
        nowMin: Int,
    ): Int {
        val safeBase = baseLead.coerceIn(5, 60)
        if (prevCourse != null && prevCourse.endMinutes > 0) {
            val gap = nextCourse.startMinutes - prevCourse.endMinutes
            if (gap in 0..CONTINUOUS_CLASS_GAP_MINUTES && nowMin >= prevCourse.endMinutes) {
                return maxOf(safeBase, gap)
            }
        }
        return safeBase
    }

    private fun buildExamBody(exam: WidgetExam, suffix: String): String {
        val parts = ArrayList<String>(3)
        if (exam.room.isNotBlank()) parts.add("考场：${exam.room}")
        if (exam.seat.isNotBlank()) parts.add("座位 ${exam.seat} 号")
        if (suffix.isNotBlank()) parts.add(suffix)
        return parts.joinToString(" · ").ifBlank { "请提前携带证件前往考场" }
    }

    private fun buildCompactWeatherTail(weather: WidgetWeather): String {
        if (!weather.enabled) return ""
        val cond = weather.condLabel.trim()
        val temp = weather.tempText.trim()
        return when {
            cond.isNotEmpty() && temp.isNotEmpty() -> "$cond $temp"
            cond.isNotEmpty() -> cond
            temp.isNotEmpty() -> temp
            else -> ""
        }
    }

    private fun buildEqualSegments(totalDuration: Int, count: Int): List<Int> {
        val safeTotal = totalDuration.coerceAtLeast(1)
        val safeCount = count.coerceIn(1, minOf(4, safeTotal))
        val base = safeTotal / safeCount
        val rem = safeTotal - base * safeCount
        return List(safeCount) { idx ->
            if (idx == safeCount - 1) base + rem else base
        }
    }

    private fun buildMidPoints(totalDuration: Int, count: Int): List<Int> {
        if (count < 2 || totalDuration < 4) return emptyList()
        val safeCount = count.coerceIn(2, 4)
        val step = totalDuration / safeCount
        if (step <= 0) return emptyList()
        return (1 until safeCount)
            .map { it * step }
            .filter { it in 1 until totalDuration }
    }

    private fun formatNodeRange(startNode: Int, endNode: Int): String =
        if (endNode > startNode) "$startNode-$endNode" else "$startNode"

    private fun formatMinutesHhMm(minutes: Int): String {
        val clamped = minutes.coerceIn(0, 23 * 60 + 59)
        return String.format(Locale.US, "%02d:%02d", clamped / 60, clamped % 60)
    }

    private fun formatEpochHhMm(epochMs: Long): String {
        val cal = Calendar.getInstance().apply { timeInMillis = epochMs }
        return String.format(
            Locale.US,
            "%02d:%02d",
            cal.get(Calendar.HOUR_OF_DAY),
            cal.get(Calendar.MINUTE),
        )
    }

    private fun formatYuan(v: Double): String = String.format(Locale.US, "%.2f", v)

    private fun formatThreshold(v: Double): String {
        val rounded = v.roundToInt().toDouble()
        return if (abs(v - rounded) < 0.01) {
            rounded.toInt().toString()
        } else {
            String.format(Locale.US, "%.1f", v)
        }
    }

    private fun addFutureCandidate(list: MutableList<Long>, ts: Long, nowMs: Long) {
        if (ts > nowMs + 3_000L) list.add(ts)
    }

    private fun minuteOfDayToEpochMs(
        baseCal: Calendar,
        minuteOfDay: Int,
        extraSeconds: Int = 0,
    ): Long {
        val clamped = minuteOfDay.coerceIn(0, 23 * 60 + 59)
        val target = (baseCal.clone() as Calendar).apply {
            set(Calendar.HOUR_OF_DAY, clamped / 60)
            set(Calendar.MINUTE, clamped % 60)
            set(Calendar.SECOND, extraSeconds)
            set(Calendar.MILLISECOND, 0)
        }
        return target.timeInMillis
    }
}
