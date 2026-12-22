package com.goesblank.ahpu_next

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.glance.appwidget.updateAll
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import java.util.Calendar
import java.util.Locale

/**
 * 桌面小组件按课程节点与跨天零点自动刷新广播接收器。
 *
 * 突破 Android AppWidget 30 分钟最小刷新限制：在写入小组件数据及每次刷新后，
 * 依据当天剩余课程的上/下课时间点与次日 00:01 预约一次非精确闹钟（免特殊权限），
 * 触发后立即重绘全部 4 个尺寸 Glance 小组件并接力预约下一个时间点。
 */
class WidgetRefreshReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action != ACTION_WIDGET_REFRESH &&
            action != Intent.ACTION_BOOT_COMPLETED &&
            action != Intent.ACTION_MY_PACKAGE_REPLACED &&
            action != Intent.ACTION_DATE_CHANGED &&
            action != Intent.ACTION_TIMEZONE_CHANGED &&
            action != Intent.ACTION_TIME_CHANGED
        ) {
            return
        }
        val appCtx = context.applicationContext
        val pending = goAsync()
        CoroutineScope(Dispatchers.IO).launch {
            try {
                val payload = WidgetStore.load(appCtx)
                runCatching { TimetableWidget2x2().updateAll(appCtx) }
                runCatching { TimetableWidget4x2().updateAll(appCtx) }
                runCatching { TimetableWidget4x4().updateAll(appCtx) }
                runCatching { TimetableWidget4x6().updateAll(appCtx) }
                WidgetRefreshScheduler.scheduleNextRefresh(appCtx, payload)
            } finally {
                pending.finish()
            }
        }
    }

    companion object {
        const val ACTION_WIDGET_REFRESH = "com.goesblank.ahpu_next.ACTION_WIDGET_REFRESH"
    }
}

object WidgetRefreshScheduler {
    private const val REQUEST_CODE = 90421

    fun cancelRefresh(context: Context) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val intent = Intent(context, WidgetRefreshReceiver::class.java).apply {
            action = WidgetRefreshReceiver.ACTION_WIDGET_REFRESH
        }
        val pi = PendingIntent.getBroadcast(
            context,
            REQUEST_CODE,
            intent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
        )
        if (pi != null) {
            am.cancel(pi)
            pi.cancel()
        }
    }

    fun scheduleNextRefresh(context: Context, payload: WidgetPayload) {
        if (!payload.hasData) {
            cancelRefresh(context)
            return
        }
        val nowCal = Calendar.getInstance()
        val nowMs = nowCal.timeInMillis
        val todayIso = formatIsoDate(nowCal)

        val candidates = ArrayList<Long>(16)

        // 当日剩余课程的开始/结束时间点（+1 分钟缓冲确保跨过下课时刻）
        val todayList = when {
            payload.payloadDate.isEmpty() || payload.payloadDate == todayIso -> payload.today
            payload.tomorrowDate == todayIso -> payload.tomorrow
            else -> emptyList()
        }
        for (course in todayList) {
            if (course.startMinutes > 0) {
                val startMs = minuteOfDayToEpochMs(nowCal, course.startMinutes, extraSeconds = 5)
                if (startMs > nowMs + 5_000L) candidates.add(startMs)
            }
            if (course.endMinutes > 0) {
                val endMs = minuteOfDayToEpochMs(nowCal, course.endMinutes + 1, extraSeconds = 5)
                if (endMs > nowMs + 5_000L) candidates.add(endMs)
            }
        }
        val todayExamList = when {
            payload.payloadDate.isEmpty() || payload.payloadDate == todayIso -> payload.todayExams
            payload.tomorrowDate == todayIso -> payload.tomorrowExams
            else -> emptyList()
        }
        for (exam in todayExamList) {
            if (exam.startMinutes > 0) {
                val startMs = minuteOfDayToEpochMs(nowCal, exam.startMinutes, extraSeconds = 5)
                if (startMs > nowMs + 5_000L) candidates.add(startMs)
            }
            if (exam.endMinutes > 0) {
                val endMs = minuteOfDayToEpochMs(nowCal, exam.endMinutes + 1, extraSeconds = 5)
                if (endMs > nowMs + 5_000L) candidates.add(endMs)
            }
        }

        // 兜底预约次日 00:01:05，保证跨天即使未打开 App 也会立即重绘并触发跨天逻辑
        val nextMidnight = (nowCal.clone() as Calendar).apply {
            add(Calendar.DAY_OF_YEAR, 1)
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 1)
            set(Calendar.SECOND, 5)
            set(Calendar.MILLISECOND, 0)
        }
        candidates.add(nextMidnight.timeInMillis)

        val nextTriggerMs = candidates.minOrNull() ?: return
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val intent = Intent(context, WidgetRefreshReceiver::class.java).apply {
            action = WidgetRefreshReceiver.ACTION_WIDGET_REFRESH
        }
        val pi = PendingIntent.getBroadcast(
            context,
            REQUEST_CODE,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setAndAllowWhileIdle(AlarmManager.RTC, nextTriggerMs, pi)
            } else {
                am.set(AlarmManager.RTC, nextTriggerMs, pi)
            }
        }
    }

    fun formatIsoDate(cal: Calendar): String {
        val y = cal.get(Calendar.YEAR)
        val m = cal.get(Calendar.MONTH) + 1
        val d = cal.get(Calendar.DAY_OF_MONTH)
        return String.format(Locale.US, "%04d-%02d-%02d", y, m, d)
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
