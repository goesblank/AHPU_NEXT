package com.goesblank.ahpu_next

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import org.json.JSONArray
import org.json.JSONObject

/**
 * 原生课表提醒调度与广播接收器（上课前提醒 + 每晚次日课表提醒 + 重启自动恢复）。
 */
class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED) {
            ReminderScheduler.rescheduleFromStore(context)
            return
        }
        val title = intent.getStringExtra(EXTRA_TITLE) ?: return
        val body = intent.getStringExtra(EXTRA_BODY) ?: ""
        val notifId = intent.getIntExtra(EXTRA_ID, 1001)

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "课表与考试提醒",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "上课前提醒与次日课表安排推送"
            }
            nm.createNotificationChannel(channel)
        }

        val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
        val contentPi = if (launchIntent != null) {
            PendingIntent.getActivity(
                context,
                notifId,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        } else {
            null
        }

        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
        if (contentPi != null) {
            builder.setContentIntent(contentPi)
        }
        runCatching { nm.notify(notifId, builder.build()) }
    }

    companion object {
        const val CHANNEL_ID = "ahpu_next_timetable_reminders"
        const val ACTION_FIRE = "com.goesblank.ahpu_next.ACTION_TIMETABLE_REMINDER"
        const val EXTRA_ID = "id"
        const val EXTRA_TITLE = "title"
        const val EXTRA_BODY = "body"
    }
}

object ReminderScheduler {
    private const val PREFS_NAME = "ahpu_next_reminders"
    private const val KEY_PAYLOAD = "payload_json"
    private const val KEY_IDS = "scheduled_ids"

    fun sync(context: Context, payloadJson: String) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        cancelExisting(context, prefs.getString(KEY_IDS, "") ?: "")
        prefs.edit().putString(KEY_PAYLOAD, payloadJson).apply()
        scheduleJson(context, payloadJson)
    }

    fun rescheduleFromStore(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_PAYLOAD, null) ?: return
        scheduleJson(context, raw)
    }

    private fun cancelExisting(context: Context, rawIds: String) {
        if (rawIds.isBlank()) return
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        rawIds.split(",").forEach { token ->
            val id = token.toIntOrNull() ?: return@forEach
            val intent = Intent(context, ReminderReceiver::class.java).apply {
                action = ReminderReceiver.ACTION_FIRE
            }
            val pi = PendingIntent.getBroadcast(
                context,
                id,
                intent,
                PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
            )
            if (pi != null) {
                am.cancel(pi)
                pi.cancel()
            }
        }
    }

    private fun scheduleJson(context: Context, payloadJson: String) {
        val root = runCatching { JSONObject(payloadJson) }.getOrNull() ?: return
        val enabled = root.optBoolean("enabled", false)
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        if (!enabled) {
            prefs.edit().putString(KEY_IDS, "").apply()
            return
        }
        val alarms: JSONArray = root.optJSONArray("alarms") ?: return
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val nowMs = System.currentTimeMillis()
        val ids = ArrayList<Int>()

        for (i in 0 until alarms.length()) {
            val obj = alarms.optJSONObject(i) ?: continue
            val triggerAt = obj.optLong("triggerAtMs", 0L)
            if (triggerAt <= nowMs) continue
            val id = obj.optInt("id", 2000 + i)
            val title = obj.optString("title", "课表提醒")
            val body = obj.optString("body", "")
            val intent = Intent(context, ReminderReceiver::class.java).apply {
                action = ReminderReceiver.ACTION_FIRE
                putExtra(ReminderReceiver.EXTRA_ID, id)
                putExtra(ReminderReceiver.EXTRA_TITLE, title)
                putExtra(ReminderReceiver.EXTRA_BODY, body)
            }
            val pi = PendingIntent.getBroadcast(
                context,
                id,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val scheduled = runCatching {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pi)
                } else {
                    am.setExact(AlarmManager.RTC_WAKEUP, triggerAt, pi)
                }
                true
            }.getOrElse {
                runCatching {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pi)
                    } else {
                        am.set(AlarmManager.RTC_WAKEUP, triggerAt, pi)
                    }
                    true
                }.getOrDefault(false)
            }
            if (scheduled) ids.add(id)
        }
        prefs.edit().putString(KEY_IDS, ids.joinToString(",")).apply()
    }
}
