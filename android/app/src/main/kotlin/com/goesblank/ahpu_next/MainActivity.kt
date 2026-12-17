package com.goesblank.ahpu_next

import android.content.ComponentName
import android.content.pm.PackageManager
import android.os.Build
import android.webkit.CookieManager
import androidx.glance.appwidget.updateAll
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

/**
 * AHPU Next Android 宿主入口。
 *
 * 提供精简原生桥接（原地切换 8 款桌面图标与基础平台信息），后续阶段继续按需挂载提醒、定位与小组件同步。
 */
class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL_NAME = "com.goesblank.ahpu_next/native"
        private const val NAMESPACE = "com.goesblank.ahpu_next"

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
                            CoroutineScope(Dispatchers.IO).launch {
                                runCatching { TimetableWidget2x2().updateAll(applicationContext) }
                                runCatching { TimetableWidget4x2().updateAll(applicationContext) }
                                runCatching { TimetableWidget4x4().updateAll(applicationContext) }
                                runCatching { TimetableWidget4x6().updateAll(applicationContext) }
                            }
                            result.success(true)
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
}
