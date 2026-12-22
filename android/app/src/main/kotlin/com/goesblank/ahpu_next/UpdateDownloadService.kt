package com.goesblank.ahpu_next

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import java.io.File

/**
 * 应用内更新后台下载前台保活服务与系统通知栏进度/直装控制器。
 *
 * - 下载进行中时以前台 `dataSync` 服务保活并展示实时进度条，切后台不中断；
 * - 下载完成后自动停止前台服务，并推送可点击直装的高优先级通知（经 FileProvider 唤起系统安装器）。
 */
class UpdateDownloadService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        UpdateDownloadNotifier.ensureChannels(applicationContext)
        if (intent == null || intent.action == ACTION_STOP) {
            val stopPlaceholder = UpdateDownloadNotifier.buildProgressNotification(
                context = applicationContext,
                title = "正在完成更新",
                body = "",
                progress = 0,
                maxProgress = 1,
                indeterminate = true,
            )
            startForegroundCompat(stopPlaceholder)
            stopForegroundCompat()
            stopSelf(startId)
            return START_NOT_STICKY
        }

        val title = intent.getStringExtra(EXTRA_TITLE) ?: "正在下载 AHPU Next 更新"
        val body = intent.getStringExtra(EXTRA_BODY) ?: "正在后台下载安装包…"
        val progress = intent.getIntExtra(EXTRA_PROGRESS, 0)
        val maxProgress = intent.getIntExtra(EXTRA_MAX_PROGRESS, 100)
        val indeterminate = intent.getBooleanExtra(EXTRA_INDETERMINATE, true)

        val notification = UpdateDownloadNotifier.buildProgressNotification(
            context = applicationContext,
            title = title,
            body = body,
            progress = progress,
            maxProgress = maxProgress,
            indeterminate = indeterminate,
        )

        val started = startForegroundCompat(notification)
        if (!started) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            runCatching { nm?.notify(ONGOING_NOTIF_ID, notification) }
            stopSelf(startId)
        }
        return START_NOT_STICKY
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        stopForegroundCompat()
        stopSelf(startId)
    }

    override fun onDestroy() {
        stopForegroundCompat()
        super.onDestroy()
    }

    private fun startForegroundCompat(notification: Notification): Boolean = runCatching {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                ONGOING_NOTIF_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
            )
        } else {
            startForeground(ONGOING_NOTIF_ID, notification)
        }
        true
    }.getOrDefault(false)

    private fun stopForegroundCompat() {
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        }
    }

    companion object {
        const val ACTION_UPDATE = "com.goesblank.ahpu_next.ACTION_UPDATE_DOWNLOAD_PROGRESS"
        const val ACTION_STOP = "com.goesblank.ahpu_next.ACTION_UPDATE_DOWNLOAD_STOP"
        const val EXTRA_TITLE = "title"
        const val EXTRA_BODY = "body"
        const val EXTRA_PROGRESS = "progress"
        const val EXTRA_MAX_PROGRESS = "maxProgress"
        const val EXTRA_INDETERMINATE = "indeterminate"
        const val ONGOING_NOTIF_ID = 3101
    }
}

object UpdateDownloadNotifier {
    private const val PROGRESS_CHANNEL_ID = "ahpu_next_update_download"
    private const val READY_CHANNEL_ID = "ahpu_next_update_ready"
    private const val DONE_NOTIF_ID = 3102

    fun ensureChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val progressChannel = NotificationChannel(
            PROGRESS_CHANNEL_ID,
            "应用更新下载进度",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "后台下载新版本安装包时的实时进度提示"
            setShowBadge(false)
        }
        val readyChannel = NotificationChannel(
            READY_CHANNEL_ID,
            "应用更新就绪提醒",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "安装包校验完成可点击安装或下载失败时的提示"
        }
        nm.createNotificationChannel(progressChannel)
        nm.createNotificationChannel(readyChannel)
    }

    fun handle(
        context: Context,
        state: String,
        title: String,
        body: String,
        progress: Int,
        maxProgress: Int,
        indeterminate: Boolean,
        apkPath: String,
    ) {
        val appCtx = context.applicationContext
        ensureChannels(appCtx)
        val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return

        when (state) {
            "downloading", "verifying" -> {
                nm.cancel(DONE_NOTIF_ID)
                val svcIntent = Intent(appCtx, UpdateDownloadService::class.java).apply {
                    action = UpdateDownloadService.ACTION_UPDATE
                    putExtra(UpdateDownloadService.EXTRA_TITLE, title)
                    putExtra(UpdateDownloadService.EXTRA_BODY, body)
                    putExtra(UpdateDownloadService.EXTRA_PROGRESS, progress.coerceAtLeast(0))
                    putExtra(UpdateDownloadService.EXTRA_MAX_PROGRESS, maxProgress.coerceAtLeast(1))
                    putExtra(UpdateDownloadService.EXTRA_INDETERMINATE, indeterminate)
                }
                val started = runCatching {
                    ContextCompat.startForegroundService(appCtx, svcIntent)
                    true
                }.getOrDefault(false)
                if (!started) {
                    val notif = buildProgressNotification(
                        context = appCtx,
                        title = title,
                        body = body,
                        progress = progress,
                        maxProgress = maxProgress,
                        indeterminate = indeterminate,
                    )
                    runCatching { nm.notify(UpdateDownloadService.ONGOING_NOTIF_ID, notif) }
                }
            }

            "completed" -> {
                stopService(appCtx)
                nm.cancel(UpdateDownloadService.ONGOING_NOTIF_ID)
                val tapPi = buildInstallPendingIntent(appCtx, apkPath) ?: buildLaunchPendingIntent(appCtx, DONE_NOTIF_ID)
                val builder = NotificationCompat.Builder(appCtx, READY_CHANNEL_ID)
                    .setSmallIcon(R.drawable.ic_stat_timetable)
                    .setContentTitle(title.ifBlank { "更新下载完成" })
                    .setContentText(body.ifBlank { "安装包已就绪，点击查看并安装" })
                    .setPriority(NotificationCompat.PRIORITY_HIGH)
                    .setAutoCancel(true)
                if (tapPi != null) {
                    builder.setContentIntent(tapPi)
                }
                runCatching { nm.notify(DONE_NOTIF_ID, builder.build()) }
            }

            "failed" -> {
                stopService(appCtx)
                nm.cancel(UpdateDownloadService.ONGOING_NOTIF_ID)
                val tapPi = buildLaunchPendingIntent(appCtx, DONE_NOTIF_ID)
                val builder = NotificationCompat.Builder(appCtx, READY_CHANNEL_ID)
                    .setSmallIcon(R.drawable.ic_stat_timetable)
                    .setContentTitle(title.ifBlank { "应用更新下载失败" })
                    .setContentText(body.ifBlank { "点击返回应用重试下载" })
                    .setPriority(NotificationCompat.PRIORITY_DEFAULT)
                    .setAutoCancel(true)
                if (tapPi != null) {
                    builder.setContentIntent(tapPi)
                }
                runCatching { nm.notify(DONE_NOTIF_ID, builder.build()) }
            }

            else -> {
                stopService(appCtx)
                nm.cancel(UpdateDownloadService.ONGOING_NOTIF_ID)
                nm.cancel(DONE_NOTIF_ID)
            }
        }
    }

    fun buildProgressNotification(
        context: Context,
        title: String,
        body: String,
        progress: Int,
        maxProgress: Int,
        indeterminate: Boolean,
    ): Notification {
        val launchPi = buildLaunchPendingIntent(context, UpdateDownloadService.ONGOING_NOTIF_ID)
        val safeMax = maxProgress.coerceAtLeast(1)
        val safeProgress = progress.coerceIn(0, safeMax)
        val builder = NotificationCompat.Builder(context, PROGRESS_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_timetable)
            .setContentTitle(title.ifBlank { "正在下载应用更新" })
            .setContentText(body)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setProgress(safeMax, safeProgress, indeterminate)
        if (launchPi != null) {
            builder.setContentIntent(launchPi)
        }
        return builder.build()
    }

    private fun stopService(context: Context) {
        val stopIntent = Intent(context, UpdateDownloadService::class.java).apply {
            action = UpdateDownloadService.ACTION_STOP
        }
        val sent = runCatching {
            context.startService(stopIntent)
            true
        }.getOrDefault(false)
        if (!sent) {
            runCatching {
                context.stopService(Intent(context, UpdateDownloadService::class.java))
            }
        }
    }

    private fun buildLaunchPendingIntent(context: Context, requestCode: Int): PendingIntent? {
        val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?: return null
        return PendingIntent.getActivity(
            context,
            requestCode,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun buildInstallPendingIntent(context: Context, apkPath: String): PendingIntent? {
        if (apkPath.isBlank()) return null
        return runCatching {
            val file = File(apkPath).canonicalFile
            if (!file.isFile || !file.name.endsWith(".apk", ignoreCase = true)) {
                return null
            }
            val cacheRoot = context.cacheDir.canonicalPath
            val filesRoot = context.filesDir.canonicalPath
            if (!file.path.startsWith("$cacheRoot${File.separator}") &&
                !file.path.startsWith("$filesRoot${File.separator}")
            ) {
                return null
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                !context.packageManager.canRequestPackageInstalls()
            ) {
                val permIntent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                    data = android.net.Uri.parse("package:${context.packageName}")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                return@runCatching PendingIntent.getActivity(
                    context,
                    DONE_NOTIF_ID,
                    permIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )
            }
            val authority = "${context.packageName}.fileprovider"
            val contentUri = FileProvider.getUriForFile(context, authority, file)
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(contentUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            PendingIntent.getActivity(
                context,
                DONE_NOTIF_ID,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }.getOrNull()
    }
}
