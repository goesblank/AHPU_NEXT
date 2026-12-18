package com.goesblank.ahpu_next

import android.Manifest
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Uri
import android.os.Build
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
import java.net.HttpURLConnection
import java.net.URL
import java.util.zip.GZIPInputStream
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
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
        private val WIDGET_SYNC_REV_KEY = longPreferencesKey("ahpu_widget_sync_rev")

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

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAppIcon" -> result.success(resolveActiveIconKey())
                    "setAppIcon" -> {
                        val key = call.argument<String>("key")
                        if (key == null || !ICON_ALIASES.containsKey(key)) {
                            result.error("INVALID_ICON", "未知的图标标识: $key", null)
                        } else {
                            applyIconAlias(key)
                            result.success(true)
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
                            WidgetStore.save(applicationContext, payloadJson)
                            val parsed = WidgetStore.load(applicationContext)
                            WidgetRefreshScheduler.scheduleNextRefresh(applicationContext, parsed)
                            CoroutineScope(Dispatchers.IO).launch {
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
                        val timeoutMs = (call.argument<Int>("timeoutMs") ?: 8000).coerceIn(1500, 30000)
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
                            CoroutineScope(Dispatchers.IO).launch {
                                val res = executeNativeHttpGet(targetUrl, headerMap, timeoutMs)
                                withContext(Dispatchers.Main) {
                                    result.success(res)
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
                            if (!granted) {
                                ActivityCompat.requestPermissions(
                                    this,
                                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                    10086,
                                )
                            }
                            result.success(granted)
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
                        val opened = if (url.startsWith("https://") || url.startsWith("http://")) {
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

    private fun resolveSystemProxy(): Map<String, Any?> {
        runCatching {
            val cm = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            val proxy = cm?.defaultProxy
            val host = proxy?.host?.trim().orEmpty()
            val port = proxy?.port ?: -1
            if (host.isNotEmpty() && port > 0) {
                return mapOf("host" to host, "port" to port)
            }
        }
        val propHost = (System.getProperty("https.proxyHost") ?: System.getProperty("http.proxyHost"))
            ?.trim()
            .orEmpty()
        val propPort = (System.getProperty("https.proxyPort") ?: System.getProperty("http.proxyPort"))
            ?.trim()
            ?.toIntOrNull()
            ?: -1
        return if (propHost.isNotEmpty() && propPort > 0) {
            mapOf("host" to propHost, "port" to propPort)
        } else {
            emptyMap()
        }
    }

    private fun executeNativeHttpGet(
        urlString: String,
        headers: Map<String, String>,
        timeoutMs: Int,
    ): Map<String, Any?> {
        return try {
            var currentUrl = urlString
            var redirects = 0
            while (redirects < 6) {
                val conn = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                    requestMethod = "GET"
                    instanceFollowRedirects = false
                    connectTimeout = timeoutMs
                    readTimeout = timeoutMs
                    useCaches = false
                    setRequestProperty("Accept-Encoding", "gzip")
                    for ((k, v) in headers) {
                        setRequestProperty(k, v)
                    }
                }
                try {
                    val code = conn.responseCode
                    if (code in setOf(301, 302, 303, 307, 308)) {
                        val loc = conn.getHeaderField("Location")?.trim().orEmpty()
                        if (loc.isNotEmpty()) {
                            currentUrl = URL(URL(currentUrl), loc).toString()
                            redirects++
                            continue
                        }
                    }
                    val rawStream = if (code in 200..399) conn.inputStream else conn.errorStream
                    val body = if (rawStream != null) {
                        val enc = conn.contentEncoding.orEmpty().lowercase()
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
                                    out.write(buf, 0, read.coerceAtMost(allowed))
                                    total += read.coerceAtMost(allowed)
                                }
                                if (total >= MAX_NATIVE_HTTP_BYTES) break
                            }
                            out.toString(Charsets.UTF_8.name())
                        }
                    } else {
                        ""
                    }
                    return mapOf(
                        "statusCode" to code,
                        "body" to body,
                        "finalUrl" to currentUrl,
                    )
                } finally {
                    conn.disconnect()
                }
            }
            mapOf("error" to "too_many_redirects")
        } catch (t: Throwable) {
            mapOf("error" to "${t.javaClass.simpleName}: ${t.message ?: ""}".trim())
        }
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
            val allowedDir = file.path.startsWith(cacheRoot) || file.path.startsWith(filesRoot)
            if (!allowedDir) return false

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
