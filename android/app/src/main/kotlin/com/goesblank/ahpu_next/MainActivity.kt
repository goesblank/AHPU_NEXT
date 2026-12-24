package com.goesblank.ahpu_next

import android.Manifest
import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import android.provider.Settings
import android.webkit.CookieManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.datastore.preferences.core.longPreferencesKey
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.state.updateAppWidgetState
import androidx.glance.appwidget.updateAll
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.Proxy
import java.net.URL
import java.util.Locale
import java.util.zip.GZIPInputStream
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * AHPU Next Android 宿主入口。
 *
 * 提供精简原生桥接（原地切换 8 款桌面图标与基础平台信息），后续阶段继续按需挂载提醒、定位与小组件同步。
 */
class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL_NAME = "com.goesblank.ahpu_next/native"
        private const val NAMESPACE = "com.goesblank.ahpu_next"
        private const val MAX_NATIVE_HTTP_BYTES = 2 * 1024 * 1024
        private const val MAX_NATIVE_DOWNLOAD_BYTES = 200L * 1024 * 1024
        private const val MAX_PICKED_SKIN_BYTES = 25L * 1024 * 1024
        private const val MAX_PICKED_IMAGE_BYTES = 12L * 1024 * 1024
        private const val REQ_POST_NOTIFICATIONS = 10086
        private const val REQ_PICK_SKIN_FILE = 10087
        private const val REQ_PICK_IMAGE_FILE = 10088
        private val WIDGET_SYNC_REV_KEY = longPreferencesKey("ahpu_widget_sync_rev")
        private val ALLOWED_ROUTES = setOf(
            LiveActivityController.ROUTE_TIMETABLE,
            LiveActivityController.ROUTE_EXAMS,
            LiveActivityController.ROUTE_ELECTRICITY,
        )

        private val ICON_ALIASES = linkedMapOf(
            "default" to "$NAMESPACE.DefaultIcon",
            "alt" to "$NAMESPACE.AltIcon",
            "mascot" to "$NAMESPACE.MascotIcon",
            "mascot_color" to "$NAMESPACE.MascotColorIcon",
            "starry" to "$NAMESPACE.StarryIcon",
            "crest_ivory" to "$NAMESPACE.CrestIvoryIcon",
            "crest_crimson" to "$NAMESPACE.CrestCrimsonIcon",
            "crest_minimal" to "$NAMESPACE.CrestMinimalIcon",
        )
    }

    private var nativeChannel: MethodChannel? = null
    private var pendingTargetRoute: String? = null
    private var pendingIncomingSkinPath: String? = null
    private var pendingNotifPermissionResult: MethodChannel.Result? = null
    private var pendingPickFileResult: MethodChannel.Result? = null
    private val ioScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    override fun onDestroy() {
        ioScope.cancel()
        nativeChannel?.setMethodCallHandler(null)
        nativeChannel = null
        pendingNotifPermissionResult = null
        pendingPickFileResult = null
        super.onDestroy()
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQ_PICK_SKIN_FILE || requestCode == REQ_PICK_IMAGE_FILE) {
            val cb = pendingPickFileResult
            pendingPickFileResult = null
            if (cb == null) return
            val isSkin = requestCode == REQ_PICK_SKIN_FILE
            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                cb.success(mapOf("ok" to false, "cancelled" to true))
                return
            }
            val uri = data.data!!
            ioScope.launch {
                val payload = copyPickedDocumentToCache(uri, isSkin = isSkin)
                withContext(Dispatchers.Main) {
                    if (!isFinishing && !isDestroyed) {
                        runCatching { cb.success(payload) }
                    }
                }
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun queryDisplayName(uri: Uri): String {
        return runCatching {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) c.getString(0)?.trim().orEmpty() else ""
            }.orEmpty()
        }.getOrDefault("")
    }

    private fun copyPickedDocumentToCache(uri: Uri, isSkin: Boolean): Map<String, Any?> {
        return try {
            val displayName = queryDisplayName(uri)
            val maxBytes = if (isSkin) MAX_PICKED_SKIN_BYTES else MAX_PICKED_IMAGE_BYTES
            val ext = if (isSkin) {
                ".ahputheme"
            } else {
                val lower = displayName.lowercase(Locale.ROOT)
                when {
                    lower.endsWith(".png") -> ".png"
                    lower.endsWith(".webp") -> ".webp"
                    lower.endsWith(".jpeg") -> ".jpeg"
                    lower.endsWith(".jpg") -> ".jpg"
                    else -> ".png"
                }
            }
            val prefix = if (isSkin) "picked_skin_" else "picked_img_"
            // 清理历史挑选缓存（皮肤保留最近 3 份，图片保留最近 20 份）
            runCatching {
                val limit = if (isSkin) 3 else 20
                val old = cacheDir.listFiles { f -> f.isFile && f.name.startsWith(prefix) }
                if (old != null && old.size > limit) {
                    old.sortedByDescending { it.lastModified() }
                        .drop(limit)
                        .forEach { runCatching { it.delete() } }
                }
            }

            val outFile = File(cacheDir, "$prefix${System.currentTimeMillis()}$ext")
            val input = contentResolver.openInputStream(uri)
                ?: return mapOf("ok" to false, "error" to "无法读取所选文件，请尝试从本地下载目录选取")

            input.use { stream ->
                FileOutputStream(outFile).use { output ->
                    val buf = ByteArray(16 * 1024)
                    var total = 0L
                    while (true) {
                        val read = stream.read(buf)
                        if (read <= 0) break
                        total += read
                        if (total > maxBytes) {
                            output.close()
                            outFile.delete()
                            val limitMb = (maxBytes / (1024 * 1024)).toInt()
                            return mapOf("ok" to false, "error" to "文件体积超过 ${limitMb} MB 上限")
                        }
                        output.write(buf, 0, read)
                    }
                    output.flush()
                    if (total <= 0L) {
                        outFile.delete()
                        return mapOf("ok" to false, "error" to "所选文件为空")
                    }
                }
            }
            mapOf(
                "ok" to true,
                "path" to outFile.absolutePath,
                "displayName" to displayName,
            )
        } catch (e: SecurityException) {
            mapOf("ok" to false, "error" to "系统文件选择器未授予读取权限，请改从「下载」或「内部存储」目录选取")
        } catch (e: Exception) {
            mapOf("ok" to false, "error" to "读取文件失败：${e.message ?: "未知错误"}")
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_POST_NOTIFICATIONS) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            val cb = pendingNotifPermissionResult
            pendingNotifPermissionResult = null
            cb?.success(granted)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        captureRouteFromIntent(intent, dispatchIfReady = false)
        captureIncomingSkinFromIntent(intent, dispatchIfReady = false)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureRouteFromIntent(intent, dispatchIfReady = true)
        captureIncomingSkinFromIntent(intent, dispatchIfReady = true)
    }

    private fun captureIncomingSkinFromIntent(intent: Intent?, dispatchIfReady: Boolean) {
        val raw = intent?.getStringExtra(SkinImportActivity.EXTRA_INCOMING_SKIN_PATH)?.trim().orEmpty()
        if (raw.isEmpty()) return
        intent?.removeExtra(SkinImportActivity.EXTRA_INCOMING_SKIN_PATH)
        val file = runCatching { File(raw).canonicalFile }.getOrNull() ?: return
        val cacheRoot = runCatching { cacheDir.canonicalFile }.getOrNull() ?: return
        if (!file.exists() || !file.path.startsWith(cacheRoot.path + File.separator)) return
        val ch = nativeChannel
        if (dispatchIfReady && ch != null) {
            pendingIncomingSkinPath = null
            runOnUiThread {
                runCatching { ch.invokeMethod("onIncomingSkinFile", file.path) }
            }
        } else {
            pendingIncomingSkinPath = file.path
        }
    }

    private fun captureRouteFromIntent(intent: Intent?, dispatchIfReady: Boolean) {
        val raw = intent?.getStringExtra(LiveActivityController.EXTRA_TARGET_ROUTE)?.trim().orEmpty()
        if (raw !in ALLOWED_ROUTES) return
        intent?.removeExtra(LiveActivityController.EXTRA_TARGET_ROUTE)
        val ch = nativeChannel
        if (dispatchIfReady && ch != null) {
            pendingTargetRoute = null
            runOnUiThread {
                runCatching { ch.invokeMethod("onNavigateRoute", raw) }
            }
        } else {
            pendingTargetRoute = raw
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
        nativeChannel = channel
        channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAppIcon" -> result.success(resolveActiveIconKey())
                    "setAppIcon" -> {
                        val key = call.argument<String>("key")
                        if (key == null || !ICON_ALIASES.containsKey(key)) {
                            result.error("INVALID_ICON", "未知的图标标识: $key", null)
                        } else {
                            val ok = runCatching {
                                applyIconAlias(key)
                                true
                            }.getOrElse { err ->
                                result.error("ICON_SWITCH_FAILED", err.message, null)
                                return@setMethodCallHandler
                            }
                            result.success(ok)
                        }
                    }
                    "getPlatformInfo" -> result.success(
                        mapOf(
                            "sdkInt" to Build.VERSION.SDK_INT,
                            "packageName" to applicationContext.packageName,
                        ),
                    )
                    "syncWidgets" -> {
                        val payloadJson = call.argument<String>("payloadJson")
                        if (payloadJson.isNullOrBlank()) {
                            result.success(false)
                        } else {
                            val appCtx = applicationContext
                            ioScope.launch {
                                WidgetStore.save(appCtx, payloadJson)
                                val parsed = WidgetStore.load(appCtx)
                                WidgetRefreshScheduler.scheduleNextRefresh(appCtx, parsed)
                                LiveActivityController.sync(appCtx, parsed)
                                forceRefreshWidget(TimetableWidget2x2())
                                forceRefreshWidget(TimetableWidget4x2())
                                forceRefreshWidget(TimetableWidget4x4())
                                forceRefreshWidget(TimetableWidget4x6())
                            }
                            result.success(true)
                        }
                    }
                    "getSystemProxy" -> {
                        result.success(resolveSystemProxy())
                    }
                    "nativeHttpGet" -> {
                        val targetUrl = call.argument<String>("url").orEmpty().trim()
                        val rawHeaders = call.argument<Map<*, *>>("headers")
                        val timeoutMs = (call.argument<Int>("timeoutMs") ?: 6000).coerceIn(1500, 25000)
                        val proxyMode = call.argument<String>("proxyMode").orEmpty().trim().lowercase(Locale.ROOT)
                        if (!targetUrl.startsWith("https://") && !targetUrl.startsWith("http://")) {
                            result.success(mapOf("error" to "invalid_url"))
                        } else {
                            val headerMap = LinkedHashMap<String, String>()
                            rawHeaders?.forEach { (k, v) ->
                                val key = k?.toString()?.trim().orEmpty()
                                val value = v?.toString()?.trim().orEmpty()
                                if (key.isNotEmpty() && value.isNotEmpty()) {
                                    headerMap[key] = value
                                }
                            }
                            ioScope.launch {
                                val res = executeNativeHttpGetWithFallback(
                                    urlString = targetUrl,
                                    headers = headerMap,
                                    timeoutMs = timeoutMs,
                                    proxyMode = proxyMode,
                                )
                                withContext(Dispatchers.Main) {
                                    if (!isFinishing && !isDestroyed) {
                                        runCatching { result.success(res) }
                                    }
                                }
                            }
                        }
                    }
                    "nativeDownloadFile" -> {
                        val targetUrl = call.argument<String>("url").orEmpty().trim()
                        val savePath = call.argument<String>("savePath").orEmpty().trim()
                        val rawHeaders = call.argument<Map<*, *>>("headers")
                        val timeoutMs = (call.argument<Int>("timeoutMs") ?: 120000).coerceIn(5000, 300000)
                        if (!targetUrl.startsWith("https://") && !targetUrl.startsWith("http://")) {
                            result.success(mapOf("ok" to false, "error" to "invalid_url"))
                        } else {
                            val headerMap = LinkedHashMap<String, String>()
                            rawHeaders?.forEach { (k, v) ->
                                val key = k?.toString()?.trim().orEmpty()
                                val value = v?.toString()?.trim().orEmpty()
                                if (key.isNotEmpty() && value.isNotEmpty()) {
                                    headerMap[key] = value
                                }
                            }
                            ioScope.launch {
                                val res = executeNativeDownloadFile(
                                    urlString = targetUrl,
                                    savePath = savePath,
                                    headers = headerMap,
                                    timeoutMs = timeoutMs,
                                )
                                withContext(Dispatchers.Main) {
                                    if (!isFinishing && !isDestroyed) {
                                        runCatching { result.success(res) }
                                    }
                                }
                            }
                        }
                    }
                    "getWebViewCookies" -> {
                        val url = call.argument<String>("url")
                        if (url.isNullOrBlank()) {
                            result.success("")
                        } else {
                            val cm = CookieManager.getInstance()
                            cm.flush()
                            result.success(cm.getCookie(url) ?: "")
                        }
                    }
                    "flushWebViewCookies" -> {
                        CookieManager.getInstance().flush()
                        result.success(true)
                    }
                    "pinWidget" -> {
                        val size = call.argument<String>("size") ?: "4x2"
                        result.success(requestPinWidget(size))
                    }
                    "syncReminders" -> {
                        val payloadJson = call.argument<String>("payloadJson")
                        if (payloadJson.isNullOrBlank()) {
                            result.success(false)
                        } else {
                            ReminderScheduler.sync(applicationContext, payloadJson)
                            result.success(true)
                        }
                    }
                    "requestNotificationPermission" -> {
                        if (Build.VERSION.SDK_INT >= 33) {
                            val granted = ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.POST_NOTIFICATIONS,
                            ) == PackageManager.PERMISSION_GRANTED
                            if (granted) {
                                result.success(true)
                            } else if (pendingNotifPermissionResult != null) {
                                result.success(false)
                            } else {
                                pendingNotifPermissionResult = result
                                ActivityCompat.requestPermissions(
                                    this,
                                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                    REQ_POST_NOTIFICATIONS,
                                )
                            }
                        } else {
                            result.success(true)
                        }
                    }
                    "openNotificationSettings" -> {
                        val opened = runCatching {
                            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                }
                            } else {
                                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                    data = Uri.parse("package:$packageName")
                                }
                            }
                            startActivity(intent)
                            true
                        }.getOrDefault(false)
                        result.success(opened)
                    }
                    "openBatterySettings" -> {
                        val opened = runCatching {
                            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                data = Uri.parse("package:$packageName")
                            }
                            startActivity(intent)
                            true
                        }.getOrDefault(false)
                        result.success(opened)
                    }
                    "openExternalUrl" -> {
                        val url = call.argument<String>("url").orEmpty().trim()
                        val allowed = url.startsWith("https://") ||
                            url.startsWith("http://") ||
                            url.startsWith("mqqapi://card/show_pslcard") ||
                            url.startsWith("mqqopensdkapi://bizAgent/qm/qr")
                        val opened = if (allowed) {
                            runCatching {
                                val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(intent)
                                true
                            }.getOrDefault(false)
                        } else {
                            false
                        }
                        result.success(opened)
                    }
                    "canRequestPackageInstalls" -> {
                        val allowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            packageManager.canRequestPackageInstalls()
                        } else {
                            true
                        }
                        result.success(allowed)
                    }
                    "openInstallUnknownAppsSettings" -> {
                        val opened = runCatching {
                            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                                    data = Uri.parse("package:$packageName")
                                }
                            } else {
                                Intent(Settings.ACTION_SECURITY_SETTINGS)
                            }
                            startActivity(intent)
                            true
                        }.getOrDefault(false)
                        result.success(opened)
                    }
                    "installApk" -> {
                        val path = call.argument<String>("filePath").orEmpty().trim()
                        result.success(launchApkInstaller(path))
                    }
                    "updateDownloadNotification" -> {
                        val state = call.argument<String>("state").orEmpty().trim()
                        val title = call.argument<String>("title").orEmpty()
                        val body = call.argument<String>("body").orEmpty()
                        val progress = call.argument<Int>("progress") ?: 0
                        val maxProgress = call.argument<Int>("maxProgress") ?: 100
                        val indeterminate = call.argument<Boolean>("indeterminate") ?: true
                        val apkPath = call.argument<String>("apkPath").orEmpty().trim()
                        UpdateDownloadNotifier.handle(
                            context = applicationContext,
                            state = state,
                            title = title,
                            body = body,
                            progress = progress,
                            maxProgress = maxProgress,
                            indeterminate = indeterminate,
                            apkPath = apkPath,
                        )
                        result.success(true)
                    }
                    "getLiveUpdateCapability" -> {
                        result.success(LiveActivityController.getCapability(applicationContext))
                    }
                    "getLiveUpdateStatus" -> {
                        result.success(LiveActivityController.getStatus(applicationContext))
                    }
                    "restoreLiveUpdate" -> {
                        result.success(LiveActivityController.restoreAndSync(applicationContext))
                    }
                    "openLiveUpdateSettings" -> {
                        val opened = runCatching {
                            startActivity(LiveActivityController.buildPromotionSettingsIntent(this))
                            true
                        }.getOrElse {
                            runCatching {
                                val fallback = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                    Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                                        putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                    }
                                } else {
                                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                        data = Uri.parse("package:$packageName")
                                    }
                                }
                                startActivity(fallback)
                                true
                            }.getOrDefault(false)
                        }
                        result.success(opened)
                    }
                    "openExactAlarmSettings" -> {
                        val opened = runCatching {
                            startActivity(LiveActivityController.buildExactAlarmSettingsIntent(this))
                            true
                        }.getOrElse {
                            runCatching {
                                val fallback = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                    data = Uri.parse("package:$packageName")
                                }
                                startActivity(fallback)
                                true
                            }.getOrDefault(false)
                        }
                        result.success(opened)
                    }
                    "previewLiveUpdate" -> {
                        val scenario = call.argument<String>("scenario") ?: "class_upcoming"
                        val useRealSchedule = call.argument<Boolean>("useRealSchedule") ?: false
                        val ok = if (useRealSchedule) {
                            LiveActivityController.showRealNextPreview(applicationContext)
                        } else {
                            LiveActivityController.showPreview(applicationContext, scenario)
                        }
                        result.success(ok)
                    }
                    "consumePendingRoute" -> {
                        val route = pendingTargetRoute
                        pendingTargetRoute = null
                        result.success(route)
                    }
                    "consumePendingSkinPath" -> {
                        val skinPath = pendingIncomingSkinPath
                        pendingIncomingSkinPath = null
                        result.success(skinPath)
                    }
                    "pickSkinFile" -> {
                        if (pendingPickFileResult != null) {
                            result.success(mapOf("ok" to false, "error" to "已有正在进行的文件选择任务"))
                        } else {
                            pendingPickFileResult = result
                            val launched = runCatching {
                                val pickIntent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                    addCategory(Intent.CATEGORY_OPENABLE)
                                    type = "*/*"
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                }
                                @Suppress("DEPRECATION")
                                startActivityForResult(pickIntent, REQ_PICK_SKIN_FILE)
                                true
                            }.getOrDefault(false)
                            if (!launched) {
                                pendingPickFileResult = null
                                result.success(mapOf("ok" to false, "error" to "无法拉起系统文件选择器"))
                            }
                        }
                    }
                    "pickImageFile" -> {
                        if (pendingPickFileResult != null) {
                            result.success(mapOf("ok" to false, "error" to "已有正在进行的图片选择任务"))
                        } else {
                            pendingPickFileResult = result
                            val launched = runCatching {
                                val pickIntent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                    addCategory(Intent.CATEGORY_OPENABLE)
                                    type = "image/*"
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                }
                                @Suppress("DEPRECATION")
                                startActivityForResult(pickIntent, REQ_PICK_IMAGE_FILE)
                                true
                            }.getOrDefault(false)
                            if (!launched) {
                                pendingPickFileResult = null
                                result.success(mapOf("ok" to false, "error" to "无法拉起系统相册/文件选择器"))
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun resolveActiveIconKey(): String {
        val pm = applicationContext.packageManager
        val pkg = applicationContext.packageName
        for ((key, className) in ICON_ALIASES) {
            val state = pm.getComponentEnabledSetting(ComponentName(pkg, className))
            if (state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED) {
                return key
            }
        }
        return "default"
    }

    private fun applyIconAlias(targetKey: String) {
        if (resolveActiveIconKey() == targetKey) return
        val pm = applicationContext.packageManager
        val pkg = applicationContext.packageName
        val targetClass = ICON_ALIASES[targetKey] ?: return
        // 先启用目标 alias，再禁用其余 alias，确保系统桌面上始终有且仅有一个入口
        pm.setComponentEnabledSetting(
            ComponentName(pkg, targetClass),
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
            PackageManager.DONT_KILL_APP,
        )
        for ((key, className) in ICON_ALIASES) {
            if (key == targetKey) continue
            pm.setComponentEnabledSetting(
                ComponentName(pkg, className),
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                PackageManager.DONT_KILL_APP,
            )
        }
    }

    private fun requestPinWidget(sizeKey: String): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return "manual"
        val awm = AppWidgetManager.getInstance(applicationContext)
        if (!awm.isRequestPinAppWidgetSupported) return "manual"
        val cls: Class<*> = when (sizeKey) {
            "2x2" -> TimetableWidget2x2Receiver::class.java
            "4x4" -> TimetableWidget4x4Receiver::class.java
            "4x6" -> TimetableWidget4x6Receiver::class.java
            else -> TimetableWidget4x2Receiver::class.java
        }
        val provider = ComponentName(applicationContext, cls)
        val ok = runCatching { awm.requestPinAppWidget(provider, null, null) }.getOrDefault(false)
        return if (ok) "requested" else "manual"
    }

    private suspend fun forceRefreshWidget(widget: GlanceAppWidget) {
        val manager = GlanceAppWidgetManager(applicationContext)
        val ids = runCatching { manager.getGlanceIds(widget.javaClass) }.getOrDefault(emptyList())
        if (ids.isEmpty()) {
            runCatching { widget.updateAll(applicationContext) }
            return
        }
        val rev = System.currentTimeMillis()
        for (id in ids) {
            runCatching {
                updateAppWidgetState(applicationContext, id) { prefs ->
                    prefs[WIDGET_SYNC_REV_KEY] = rev
                }
            }
            runCatching { widget.update(applicationContext, id) }
        }
    }

    private fun isVpnTransportActive(): Boolean {
        return runCatching {
            val cm = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
                ?: return@runCatching false
            val active = cm.activeNetwork
            val caps = if (active != null) cm.getNetworkCapabilities(active) else null
            if (caps?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true) {
                return@runCatching true
            }
            @Suppress("DEPRECATION")
            cm.allNetworks.any { net ->
                cm.getNetworkCapabilities(net)?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true
            }
        }.getOrDefault(false)
    }

    private fun resolveSystemProxy(): Map<String, Any?> {
        val hasVpn = isVpnTransportActive()
        var isPac = false
        runCatching {
            val cm = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            val proxy = cm?.defaultProxy
            if (proxy != null) {
                val pacStr = proxy.pacFileUrl?.toString()?.trim().orEmpty()
                if (pacStr.isNotEmpty() && pacStr != "null") {
                    isPac = true
                }
                val host = proxy.host?.trim().orEmpty()
                val port = proxy.port
                if (!isPac && host.isNotEmpty() && port > 0) {
                    val normalizedHost = if (host.equals("localhost", ignoreCase = true)) "127.0.0.1" else host
                    return mapOf(
                        "host" to normalizedHost,
                        "port" to port,
                        "hasVpn" to hasVpn,
                        "isPac" to false,
                    )
                }
            }
        }
        val propHost = (System.getProperty("https.proxyHost") ?: System.getProperty("http.proxyHost"))
            ?.trim()
            .orEmpty()
        val propPort = (System.getProperty("https.proxyPort") ?: System.getProperty("http.proxyPort"))
            ?.trim()
            ?.toIntOrNull()
            ?: -1
        return if (!isPac && propHost.isNotEmpty() && propPort > 0) {
            val normalizedHost = if (propHost.equals("localhost", ignoreCase = true)) "127.0.0.1" else propHost
            mapOf(
                "host" to normalizedHost,
                "port" to propPort,
                "hasVpn" to hasVpn,
                "isPac" to false,
            )
        } else {
            mapOf(
                "hasVpn" to hasVpn,
                "isPac" to isPac,
            )
        }
    }

    private fun executeNativeHttpGetWithFallback(
        urlString: String,
        headers: Map<String, String>,
        timeoutMs: Int,
        proxyMode: String,
    ): Map<String, Any?> {
        if (proxyMode == "direct") {
            return executeNativeHttpGet(
                urlString = urlString,
                headers = headers,
                timeoutMs = timeoutMs,
                useNoProxy = true,
                routeLabel = "direct",
            )
        }
        val proxyInfo = resolveSystemProxy()
        val hasExplicitProxy = (proxyInfo["host"] as? String)?.isNotEmpty() == true
        val firstTimeout = if (hasExplicitProxy) (timeoutMs * 2 / 3).coerceIn(2500, 5000) else timeoutMs
        val primary = executeNativeHttpGet(
            urlString = urlString,
            headers = headers,
            timeoutMs = firstTimeout,
            useNoProxy = false,
            routeLabel = "auto",
        )
        val primaryStatus = (primary["statusCode"] as? Int) ?: 0
        if (primary["error"] == null && primaryStatus in 200..299) {
            return primary
        }
        // 若系统代理存在且默认路由失败（如 VPN 挂起/无效 setHttpProxy），回退 Proxy.NO_PROXY 走系统默认路由/TUN
        if (hasExplicitProxy || proxyInfo["hasVpn"] == true) {
            val fallbackTimeout = (timeoutMs - 1000).coerceIn(2500, 5000)
            val fallback = executeNativeHttpGet(
                urlString = urlString,
                headers = headers,
                timeoutMs = fallbackTimeout,
                useNoProxy = true,
                routeLabel = "direct",
            )
            val fallbackStatus = (fallback["statusCode"] as? Int) ?: 0
            if (fallback["error"] == null && fallbackStatus in 200..299) {
                return fallback
            }
            val firstErr = primary["error"]?.toString().orEmpty()
            val secondErr = fallback["error"]?.toString().orEmpty()
            return mapOf(
                "error" to listOf(
                    if (firstErr.isNotEmpty()) "auto=$firstErr" else "auto=http_$primaryStatus",
                    if (secondErr.isNotEmpty()) "direct=$secondErr" else "direct=http_$fallbackStatus",
                ).joinToString("; "),
                "route" to "auto+direct",
                "elapsedMs" to (((primary["elapsedMs"] as? Long) ?: 0L) + ((fallback["elapsedMs"] as? Long) ?: 0L)),
            )
        }
        return primary
    }

    private fun openConfiguredConnection(
        url: URL,
        headers: Map<String, String>,
        connectTimeoutMs: Int,
        readTimeoutMs: Int,
        useNoProxy: Boolean,
        acceptGzip: Boolean,
    ): HttpURLConnection {
        val raw = if (useNoProxy) url.openConnection(Proxy.NO_PROXY) else url.openConnection()
        return (raw as HttpURLConnection).apply {
            requestMethod = "GET"
            instanceFollowRedirects = false
            connectTimeout = connectTimeoutMs
            readTimeout = readTimeoutMs
            useCaches = false
            if (acceptGzip) {
                setRequestProperty("Accept-Encoding", "gzip")
            }
            for ((k, v) in headers) {
                setRequestProperty(k, v)
            }
        }
    }

    private fun executeNativeHttpGet(
        urlString: String,
        headers: Map<String, String>,
        timeoutMs: Int,
        useNoProxy: Boolean,
        routeLabel: String,
    ): Map<String, Any?> {
        val startMs = System.currentTimeMillis()
        return try {
            var currentUrl = urlString
            var activeHeaders = LinkedHashMap(headers)
            var redirects = 0
            while (redirects < 6) {
                val parsedUrl = URL(currentUrl)
                val proto = parsedUrl.protocol.lowercase(Locale.ROOT)
                if (proto != "http" && proto != "https") {
                    return mapOf(
                        "error" to "disallowed_protocol",
                        "route" to routeLabel,
                        "elapsedMs" to (System.currentTimeMillis() - startMs),
                    )
                }
                val conn = openConfiguredConnection(
                    url = parsedUrl,
                    headers = activeHeaders,
                    connectTimeoutMs = timeoutMs,
                    readTimeoutMs = timeoutMs,
                    useNoProxy = useNoProxy,
                    acceptGzip = true,
                )
                try {
                    val code = conn.responseCode
                    if (code in setOf(301, 302, 303, 307, 308)) {
                        val loc = conn.getHeaderField("Location")?.trim().orEmpty()
                        if (loc.isNotEmpty()) {
                            val nextUrl = URL(parsedUrl, loc)
                            val nextProto = nextUrl.protocol.lowercase(Locale.ROOT)
                            if (nextProto != "http" && nextProto != "https") {
                                return mapOf(
                                    "error" to "disallowed_redirect_protocol",
                                    "route" to routeLabel,
                                    "elapsedMs" to (System.currentTimeMillis() - startMs),
                                )
                            }
                            if (proto == "https" && nextProto == "http") {
                                return mapOf(
                                    "error" to "insecure_redirect_downgrade",
                                    "route" to routeLabel,
                                    "elapsedMs" to (System.currentTimeMillis() - startMs),
                                )
                            }
                            if (!nextUrl.host.equals(parsedUrl.host, ignoreCase = true)) {
                                activeHeaders = LinkedHashMap(activeHeaders).apply {
                                    keys.removeAll {
                                        it.equals("Cookie", ignoreCase = true) ||
                                            it.equals("Authorization", ignoreCase = true)
                                    }
                                }
                            }
                            currentUrl = nextUrl.toString()
                            redirects++
                            continue
                        }
                    }
                    val rawStream = if (code in 200..399) conn.inputStream else conn.errorStream
                    var truncated = false
                    val body = if (rawStream != null) {
                        val enc = conn.contentEncoding.orEmpty().lowercase(Locale.ROOT)
                        val input = if (enc.contains("gzip")) {
                            GZIPInputStream(BufferedInputStream(rawStream))
                        } else {
                            BufferedInputStream(rawStream)
                        }
                        input.use { stream ->
                            val out = ByteArrayOutputStream()
                            val buf = ByteArray(8192)
                            var total = 0
                            while (true) {
                                val read = stream.read(buf)
                                if (read <= 0) break
                                val allowed = (MAX_NATIVE_HTTP_BYTES - total).coerceAtLeast(0)
                                if (allowed > 0) {
                                    val chunk = read.coerceAtMost(allowed)
                                    out.write(buf, 0, chunk)
                                    total += chunk
                                }
                                if (read > allowed || total >= MAX_NATIVE_HTTP_BYTES) {
                                    truncated = true
                                    break
                                }
                            }
                            out.toString(Charsets.UTF_8.name())
                        }
                    } else {
                        ""
                    }
                    return mapOf(
                        "statusCode" to code,
                        "body" to body,
                        "truncated" to truncated,
                        "finalUrl" to currentUrl,
                        "route" to routeLabel,
                        "elapsedMs" to (System.currentTimeMillis() - startMs),
                    )
                } finally {
                    conn.disconnect()
                }
            }
            mapOf(
                "error" to "too_many_redirects",
                "route" to routeLabel,
                "elapsedMs" to (System.currentTimeMillis() - startMs),
            )
        } catch (t: Throwable) {
            mapOf(
                "error" to "${t.javaClass.simpleName}: ${t.message ?: ""}".trim(),
                "route" to routeLabel,
                "elapsedMs" to (System.currentTimeMillis() - startMs),
            )
        }
    }

    private fun executeNativeDownloadFile(
        urlString: String,
        savePath: String,
        headers: Map<String, String>,
        timeoutMs: Int,
    ): Map<String, Any?> {
        if (savePath.isBlank()) {
            return mapOf("ok" to false, "error" to "invalid_save_path")
        }
        val targetFile = runCatching { File(savePath).canonicalFile }.getOrNull()
            ?: return mapOf("ok" to false, "error" to "invalid_save_path")
        val cacheRoot = applicationContext.cacheDir.canonicalPath
        val filesRoot = applicationContext.filesDir.canonicalPath
        if (!targetFile.path.startsWith("$cacheRoot${File.separator}") &&
            !targetFile.path.startsWith("$filesRoot${File.separator}")
        ) {
            return mapOf("ok" to false, "error" to "disallowed_save_path")
        }

        val routes = listOf(false to "auto", true to "direct")
        var lastError = "download_failed"
        for ((useNoProxy, routeLabel) in routes) {
            val res = runCatching {
                targetFile.parentFile?.mkdirs()
                if (targetFile.exists()) targetFile.delete()
                var currentUrl = urlString
                var activeHeaders = LinkedHashMap(headers)
                var redirects = 0
                while (redirects < 8) {
                    val parsedUrl = URL(currentUrl)
                    val proto = parsedUrl.protocol.lowercase(Locale.ROOT)
                    if (proto != "http" && proto != "https") {
                        lastError = "$routeLabel:disallowed_protocol"
                        return@runCatching null
                    }
                    val conn = openConfiguredConnection(
                        url = parsedUrl,
                        headers = activeHeaders,
                        connectTimeoutMs = 15000.coerceAtMost(timeoutMs),
                        readTimeoutMs = timeoutMs,
                        useNoProxy = useNoProxy,
                        acceptGzip = false,
                    )
                    try {
                        val code = conn.responseCode
                        if (code in setOf(301, 302, 303, 307, 308)) {
                            val loc = conn.getHeaderField("Location")?.trim().orEmpty()
                            if (loc.isNotEmpty()) {
                                val nextUrl = URL(parsedUrl, loc)
                                val nextProto = nextUrl.protocol.lowercase(Locale.ROOT)
                                if (nextProto != "http" && nextProto != "https") {
                                    lastError = "$routeLabel:disallowed_redirect_protocol"
                                    return@runCatching null
                                }
                                if (proto == "https" && nextProto == "http") {
                                    lastError = "$routeLabel:insecure_redirect_downgrade"
                                    return@runCatching null
                                }
                                if (!nextUrl.host.equals(parsedUrl.host, ignoreCase = true)) {
                                    activeHeaders = LinkedHashMap(activeHeaders).apply {
                                        keys.removeAll {
                                            it.equals("Cookie", ignoreCase = true) ||
                                                it.equals("Authorization", ignoreCase = true)
                                        }
                                    }
                                }
                                currentUrl = nextUrl.toString()
                                redirects++
                                continue
                            }
                        }
                        if (code !in 200..299) {
                            lastError = "$routeLabel:http_$code"
                            return@runCatching null
                        }
                        var totalBytes = 0L
                        BufferedInputStream(conn.inputStream).use { input ->
                            FileOutputStream(targetFile).use { output ->
                                val buf = ByteArray(16384)
                                while (true) {
                                    val n = input.read(buf)
                                    if (n <= 0) break
                                    totalBytes += n
                                    if (totalBytes > MAX_NATIVE_DOWNLOAD_BYTES) {
                                        throw IllegalStateException("file_too_large")
                                    }
                                    output.write(buf, 0, n)
                                }
                                output.flush()
                            }
                        }
                        if (totalBytes <= 0L) {
                            runCatching { targetFile.delete() }
                            lastError = "$routeLabel:empty_body"
                            return@runCatching null
                        }
                        return@runCatching mapOf(
                            "ok" to true,
                            "bytes" to totalBytes,
                            "route" to routeLabel,
                        )
                    } finally {
                        conn.disconnect()
                    }
                }
                lastError = "$routeLabel:too_many_redirects"
                null
            }.getOrElse { t ->
                runCatching { if (targetFile.exists()) targetFile.delete() }
                lastError = "$routeLabel:${t.javaClass.simpleName}: ${t.message ?: ""}".trim()
                null
            }
            if (res != null) return res
        }
        return mapOf("ok" to false, "error" to lastError)
    }

    private fun launchApkInstaller(filePath: String): Boolean {
        if (filePath.isBlank()) return false
        return runCatching {
            val file = File(filePath).canonicalFile
            if (!file.isFile || !file.name.endsWith(".apk", ignoreCase = true)) {
                return false
            }
            val cacheRoot = applicationContext.cacheDir.canonicalPath
            val filesRoot = applicationContext.filesDir.canonicalPath
            val allowedDir = file.path.startsWith("$cacheRoot${File.separator}") ||
                file.path.startsWith("$filesRoot${File.separator}")
            if (!allowedDir) return false
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                !packageManager.canRequestPackageInstalls()
            ) {
                return false
            }

            val authority = "${applicationContext.packageName}.fileprovider"
            val contentUri = FileProvider.getUriForFile(applicationContext, authority, file)
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(contentUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        }.getOrDefault(false)
    }
}
