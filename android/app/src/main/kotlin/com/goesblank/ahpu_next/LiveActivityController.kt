package com.goesblank.ahpu_next

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

/**
 * 课表实况通知广播接收器（最小编译骨架，下一步补全完整 5 态引擎与闹钟接力）。
 */
class LiveActivityReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        when (action) {
            LiveActivityController.ACTION_REFRESH,
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_DATE_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED -> {
                LiveActivityController.ensureChannel(context.applicationContext)
            }
            LiveActivityController.ACTION_DISMISS,
            LiveActivityController.ACTION_PREVIEW_END -> {
                LiveActivityController.cancel(context.applicationContext)
            }
        }
    }
}

/**
 * Android 16 原生实况通知（Live Updates）与低版本置顶倒计时卡统一控制器（最小编译骨架）。
 */
object LiveActivityController {
    const val CHANNEL_ID = "ahpu_next_live_timetable"
    const val LIVE_NOTIF_ID = 4201
    const val ACTION_REFRESH = "com.goesblank.ahpu_next.ACTION_LIVE_ACTIVITY_REFRESH"
    const val ACTION_DISMISS = "com.goesblank.ahpu_next.ACTION_LIVE_ACTIVITY_DISMISS"
    const val ACTION_PREVIEW_END = "com.goesblank.ahpu_next.ACTION_LIVE_ACTIVITY_PREVIEW_END"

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
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
        }
    }

    /** 编译期验证 Android 16 ProgressStyle / PromotedOngoing / ShortCriticalText / Chronometer API。 */
    fun buildSkeletonNotification(context: Context): Notification {
        ensureChannel(context)
        val segments = listOf(
            NotificationCompat.ProgressStyle.Segment(50).setColor(0xFF0082EF.toInt()),
            NotificationCompat.ProgressStyle.Segment(50).setColor(0xFF0082EF.toInt()),
        )
        val style = NotificationCompat.ProgressStyle()
            .setProgressSegments(segments)
            .setProgress(65)
            .setStyledByProgress(true)
        return NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_timetable)
            .setContentTitle("上课中 · 课表实况")
            .setContentText("第 1-2 节 · 08:00-09:40")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setAutoCancel(false)
            .setShowWhen(true)
            .setWhen(System.currentTimeMillis() + 24 * 60_000L)
            .setUsesChronometer(true)
            .setChronometerCountDown(true)
            .setRequestPromotedOngoing(true)
            .setShortCriticalText("剩24分")
            .setStyle(style)
            .build()
    }

    fun cancel(context: Context) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        runCatching { nm.cancel(LIVE_NOTIF_ID) }
    }
}
