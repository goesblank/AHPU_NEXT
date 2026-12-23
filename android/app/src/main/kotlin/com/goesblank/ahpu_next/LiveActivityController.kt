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
 * 严格遵循 Android 标准通知规范（不接厂商私有推送 SDK、无悬浮窗/无障碍权限）：
 * - 统一 5 态优先级：EXAM_ONGOING > CLASS_ONGOING > EXAM_UPCOMING > CLASS_UPCOMING > LOW_ELECTRICITY > IDLE
 * - 胶囊短文案严控 4-5 字符，防止状态栏截断
 * - 进行中挂载系统原生 Chronometer 倒计时兜底，防止国产 ROM 冻结进度刷新导致时间卡死
 * - 两节课间隔 <= 15 分钟时自动连堂无缝衔接，避免反复撤回重弹闪烁
 * - 仅点击「收起本次」按钮才静默当前事件，手动左滑清除后下次同步允许重新挂起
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
    private const val KEY_PREVIEW_UNTIL_MS = "preview_until_ms"
    private const val REQ_ALARM_REFRESH = 91401
    private const val REQ_ALARM_PREVIEW_END = 91402
    private const val REQ_ACTION_DISMISS = 91410
    private const val REQ_CONTENT_TIMETABLE = 91421
    private const val REQ_CONTENT_EXAMS = 91422
    private const val REQ_CONTENT_ELECTRICITY = 91423

    private const val EXAM_LEAD_MINUTES = 60
    private const val CONTINUOUS_CLASS_GAP_MINUTES = 15
    private const val PROGRESS_STEP_MINUTES = 5
    private const val PREVIEW_DURATION_MS = 30_000L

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
        )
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

    fun sync(context: Context, payload: WidgetPayload) {
        val appCtx = context.applicationContext
        if (!payload.prefs.liveUpdatesEnabled) {
            clearDismissed(appCtx)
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
        val state = resolveState(payload, nowCal)
        if (state == null) {
            cancelNotification(appCtx)
            scheduleNextTick(appCtx, payload, nowCal)
            return
        }

        val dismissedKey = getDismissedKey(appCtx)
        if (dismissedKey == state.eventKey) {
            cancelNotification(appCtx)
            scheduleNextTick(appCtx, payload, nowCal)
            return
        }

        // 已切换到新事件，自动清除旧事件的收起标记
        if (dismissedKey.isNotEmpty() && dismissedKey != state.eventKey) {
            clearDismissed(appCtx)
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

        val previewState = when (scenario.trim().lowercase(Locale.US)) {
            "class_upcoming" -> ResolvedLiveState(
                kind = LiveKind.CLASS_UPCOMING,
                eventKey = "preview|class_upcoming",
                shortChipText = "课 15m",
                subText = "课表实况",
                smallIconRes = R.drawable.ic_stat_timetable,
                title = "下节 · 2教305 · 高等数学 A",
                body = "14:00 开始 · 第 5-6 节 · 阴 18°C",
                targetRoute = ROUTE_TIMETABLE,
                accentColor = accent,
                chronometerTargetMs = nowMs + 15 * 60_000L,
            )

            "exam_upcoming" -> ResolvedLiveState(
                kind = LiveKind.EXAM_UPCOMING,
                eventKey = "preview|exam_upcoming",
                shortChipText = "考 45m",
                subText = "考试实况",
                smallIconRes = R.drawable.ic_stat_exam,
                title = "考前 · 数据结构与算法",
                body = "考场：2教305 · 座位 18 号 · 09:00 开考",
                targetRoute = ROUTE_EXAMS,
                accentColor = COLOR_EXAM_RED,
                chronometerTargetMs = nowMs + 45 * 60_000L,
            )

            "exam_ongoing" -> ResolvedLiveState(
                kind = LiveKind.EXAM_ONGOING,
                eventKey = "preview|exam_ongoing",
                shortChipText = "考剩35m",
                subText = "考试实况",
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
                val chip = if (demoBalance < 1.0) "电<1元" else "电${demoBalance.toInt()}元"
                ResolvedLiveState(
                    kind = LiveKind.LOW_ELECTRICITY,
                    eventKey = "preview|low_electricity",
                    shortChipText = chip,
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

            else -> ResolvedLiveState(
                kind = LiveKind.CLASS_ONGOING,
                eventKey = "preview|class_ongoing",
                shortChipText = "剩24分",
                subText = "课表实况",
                smallIconRes = R.drawable.ic_stat_timetable,
                title = "上课中 · 高等数学 A",
                body = "第 1-2 节 · 08:00-09:40 · 2教305",
                targetRoute = ROUTE_TIMETABLE,
                accentColor = accent,
                chronometerTargetMs = nowMs + 24 * 60_000L,
                progressMax = 100,
                progressValue = 65,
                progressSegments = listOf(50, 50),
                progressPoints = listOf(50),
            )
        }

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
        context.getSharedPreferences(PREFS_STATE, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_DISMISSED_EVENT, eventKey)
            .apply()
    }

    fun clearDismissed(context: Context) {
        context.getSharedPreferences(PREFS_STATE, Context.MODE_PRIVATE)
            .edit()
            .remove(KEY_DISMISSED_EVENT)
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

    private fun isPreviewActive(context: Context): Boolean {
        val until = context.getSharedPreferences(PREFS_STATE, Context.MODE_PRIVATE)
            .getLong(KEY_PREVIEW_UNTIL_MS, 0L)
        val remain = until - System.currentTimeMillis()
        return remain in 1..PREVIEW_DURATION_MS
    }

    private fun resolveState(payload: WidgetPayload, nowCal: Calendar): ResolvedLiveState? {
        val todayIso = WidgetRefreshScheduler.formatIsoDate(nowCal)
        val nowMin = nowCal.get(Calendar.HOUR_OF_DAY) * 60 + nowCal.get(Calendar.MINUTE)
        val accent = payload.accentArgb.toInt().takeIf { it != 0 } ?: COLOR_DEFAULT_ACCENT

        val todayCourses = resolveTodayCourses(payload, todayIso).sortedBy { it.startMinutes }
        val todayExams = resolveTodayExams(payload, todayIso).sortedBy { it.startMinutes }

        // 1. EXAM_ONGOING（最高优先级）
        if (payload.prefs.liveUpdatesShowExam) {
            val activeExam = todayExams.firstOrNull { ex ->
                ex.startMinutes > 0 && ex.endMinutes > ex.startMinutes &&
                    nowMin >= ex.startMinutes && nowMin < ex.endMinutes
            }
            if (activeExam != null) {
                val duration = (activeExam.endMinutes - activeExam.startMinutes).coerceAtLeast(1)
                val elapsed = (nowMin - activeExam.startMinutes).coerceIn(0, duration)
                val remain = (activeExam.endMinutes - nowMin).coerceAtLeast(0)
                val chip = "考剩${remain.coerceAtLeast(1)}m"
                return ResolvedLiveState(
                    kind = LiveKind.EXAM_ONGOING,
                    eventKey = "exam_on|$todayIso|${activeExam.courseName}|${activeExam.startMinutes}",
                    shortChipText = chip,
                    subText = "考试实况",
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
            val duration = (activeCourse.endMinutes - activeCourse.startMinutes).coerceAtLeast(1)
            val elapsed = (nowMin - activeCourse.startMinutes).coerceIn(0, duration)
            val remain = (activeCourse.endMinutes - nowMin).coerceAtLeast(0)
            val chip = "剩${remain.coerceAtLeast(1)}分"
            val segCount = (activeCourse.endNode - activeCourse.startNode + 1).coerceIn(1, 4)
            val segments = buildEqualSegments(duration, segCount)
            val points = buildMidPoints(duration, segCount)
            val nodeText = formatNodeRange(activeCourse.startNode, activeCourse.endNode)
            val bodyParts = ArrayList<String>(3)
            bodyParts.add("第 $nodeText 节")
            if (activeCourse.timeRange.isNotBlank()) bodyParts.add(activeCourse.timeRange)
            if (activeCourse.room.isNotBlank()) bodyParts.add(activeCourse.room)
            return ResolvedLiveState(
                kind = LiveKind.CLASS_ONGOING,
                eventKey = "class_on|$todayIso|${activeCourse.name}|${activeCourse.startMinutes}",
                shortChipText = chip,
                subText = "课表实况",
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

        // 3. EXAM_UPCOMING（考前 <= 60 分钟）
        if (payload.prefs.liveUpdatesShowExam) {
            val upcomingExam = todayExams.firstOrNull { ex ->
                ex.startMinutes > nowMin && (ex.startMinutes - nowMin) <= EXAM_LEAD_MINUTES
            }
            if (upcomingExam != null) {
                val remain = (upcomingExam.startMinutes - nowMin).coerceAtLeast(0)
                val chip = "考 ${remain.coerceAtLeast(1)}m"
                val startText = formatMinutesHhMm(upcomingExam.startMinutes)
                return ResolvedLiveState(
                    kind = LiveKind.EXAM_UPCOMING,
                    eventKey = "exam_pre|$todayIso|${upcomingExam.courseName}|${upcomingExam.startMinutes}",
                    shortChipText = chip,
                    subText = "考试实况",
                    smallIconRes = R.drawable.ic_stat_exam,
                    title = "考前 · ${upcomingExam.courseName}",
                    body = buildExamBody(upcomingExam, suffix = "$startText 开考"),
                    targetRoute = ROUTE_EXAMS,
                    accentColor = COLOR_EXAM_RED,
                    chronometerTargetMs = minuteOfDayToEpochMs(nowCal, upcomingExam.startMinutes),
                )
            }
        }

        // 4. CLASS_UPCOMING（课前 <= liveUpdatesLeadMinutes 或连堂课间 <= 15 分钟无缝衔接）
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
                val chip = "课 ${remain}m"
                val title = if (nextCourse.room.isNotBlank()) {
                    "下节 · ${nextCourse.room} · ${nextCourse.name}"
                } else {
                    "下节 · ${nextCourse.name}"
                }
                val startText = nextCourse.startTime.ifBlank { formatMinutesHhMm(nextCourse.startMinutes) }
                val nodeText = formatNodeRange(nextCourse.startNode, nextCourse.endNode)
                val bodyParts = ArrayList<String>(3)
                bodyParts.add("$startText 开始")
                bodyParts.add("第 $nodeText 节")
                val weatherTail = buildCompactWeatherTail(payload.weather)
                if (weatherTail.isNotEmpty()) bodyParts.add(weatherTail)
                return ResolvedLiveState(
                    kind = LiveKind.CLASS_UPCOMING,
                    eventKey = "class_pre|$todayIso|${nextCourse.name}|${nextCourse.startMinutes}",
                    shortChipText = chip,
                    subText = "课表实况",
                    smallIconRes = R.drawable.ic_stat_timetable,
                    title = title,
                    body = bodyParts.joinToString(" · "),
                    targetRoute = ROUTE_TIMETABLE,
                    accentColor = accent,
                    chronometerTargetMs = minuteOfDayToEpochMs(nowCal, nextCourse.startMinutes),
                )
            }
        }

        // 5. LOW_ELECTRICITY（宿舍低电费自定义阈值提醒）
        val elec = payload.electricity
        val threshold = payload.prefs.liveElectricityThresholdYuan.coerceIn(1.0, 500.0)
        if (payload.prefs.liveElectricityEnabled && elec.hasData && elec.balanceYuan < threshold) {
            val balance = elec.balanceYuan
            val chip = when {
                balance <= 0.0 -> "电费欠费"
                balance < 1.0 -> "电<1元"
                else -> "电${balance.toInt()}元"
            }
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
                eventKey = "elec|$todayIso|$place|$bucket",
                shortChipText = chip,
                subText = "宿舍电费",
                smallIconRes = R.drawable.ic_stat_electricity,
                title = "电费偏低 · 剩 ${formatYuan(balance)} 元",
                body = bodyParts.joinToString(" · "),
                targetRoute = ROUTE_ELECTRICITY,
                accentColor = color,
                progressMax = 100,
                progressValue = pct,
                progressSegments = listOf(100),
            )
        }

        return null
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
        val nowMs = nowCal.timeInMillis
        val todayIso = WidgetRefreshScheduler.formatIsoDate(nowCal)
        val nowMin = nowCal.get(Calendar.HOUR_OF_DAY) * 60 + nowCal.get(Calendar.MINUTE)
        val dismissedKey = getDismissedKey(context)
        val candidates = ArrayList<Long>(24)

        val todayCourses = resolveTodayCourses(payload, todayIso).sortedBy { it.startMinutes }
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
                addFutureCandidate(candidates, minuteOfDayToEpochMs(nowCal, preMin, extraSeconds = 2), nowMs)
                addFutureCandidate(candidates, minuteOfDayToEpochMs(nowCal, c.startMinutes, extraSeconds = 2), nowMs)
            }
            if (c.endMinutes > c.startMinutes) {
                addFutureCandidate(candidates, minuteOfDayToEpochMs(nowCal, c.endMinutes, extraSeconds = 5), nowMs)
                val ongoingKey = "class_on|$todayIso|${c.name}|${c.startMinutes}"
                if (nowMin in c.startMinutes until c.endMinutes && dismissedKey != ongoingKey) {
                    val stepMs = nowMs + PROGRESS_STEP_MINUTES * 60_000L
                    val endMs = minuteOfDayToEpochMs(nowCal, c.endMinutes, extraSeconds = 5)
                    if (stepMs < endMs) candidates.add(stepMs)
                }
            }
        }

        if (payload.prefs.liveUpdatesShowExam) {
            val todayExams = resolveTodayExams(payload, todayIso).sortedBy { it.startMinutes }
            for (ex in todayExams) {
                if (ex.startMinutes > 0) {
                    val preMin = (ex.startMinutes - EXAM_LEAD_MINUTES).coerceAtLeast(0)
                    addFutureCandidate(candidates, minuteOfDayToEpochMs(nowCal, preMin, extraSeconds = 2), nowMs)
                    addFutureCandidate(candidates, minuteOfDayToEpochMs(nowCal, ex.startMinutes, extraSeconds = 2), nowMs)
                }
                if (ex.endMinutes > ex.startMinutes) {
                    addFutureCandidate(candidates, minuteOfDayToEpochMs(nowCal, ex.endMinutes, extraSeconds = 5), nowMs)
                    val ongoingKey = "exam_on|$todayIso|${ex.courseName}|${ex.startMinutes}"
                    if (nowMin in ex.startMinutes until ex.endMinutes && dismissedKey != ongoingKey) {
                        val stepMs = nowMs + PROGRESS_STEP_MINUTES * 60_000L
                        val endMs = minuteOfDayToEpochMs(nowCal, ex.endMinutes, extraSeconds = 5)
                        if (stepMs < endMs) candidates.add(stepMs)
                    }
                }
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

        val nextMs = candidates.minOrNull() ?: return
        scheduleAlarm(context, REQ_ALARM_REFRESH, ACTION_REFRESH, nextMs)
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

    private fun resolveTodayCourses(payload: WidgetPayload, todayIso: String): List<WidgetCourse> =
        when {
            !payload.hasData -> emptyList()
            payload.payloadDate.isEmpty() || payload.payloadDate == todayIso -> payload.today
            payload.tomorrowDate == todayIso -> payload.tomorrow
            else -> emptyList()
        }

    private fun resolveTodayExams(payload: WidgetPayload, todayIso: String): List<WidgetExam> =
        when {
            !payload.hasData -> emptyList()
            payload.payloadDate.isEmpty() || payload.payloadDate == todayIso -> payload.todayExams
            payload.tomorrowDate == todayIso -> payload.tomorrowExams
            else -> emptyList()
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

    private fun formatYuan(v: Double): String = String.format(Locale.US, "%.2f", v)

    private fun formatThreshold(v: Double): String {
        val rounded = v.roundToInt().toDouble()
        return if (kotlin.math.abs(v - rounded) < 0.01) {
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
