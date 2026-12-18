# ============================================================
# AHPU Next — Android R8 / ProGuard 保留规则（兼容 AGP 9+）
# ============================================================

# 保留泛型签名、注解、JS 桥接、内部类与行号（便于真机崩溃栈定位）
-keepattributes Signature
-keepattributes *Annotation*
-keepattributes JavascriptInterface
-keepattributes InnerClasses,EnclosingMethod
-keepattributes SourceFile,LineNumberTable

# --- 1. Flutter 引擎、插件注册表与本应用原生类 ---
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class com.goesblank.ahpu_next.** { *; }

# --- 2. AppStartup / WorkManager / Room（Glance 传递依赖，防 AGP 9 冷启动秒退）---
-keep class androidx.work.impl.WorkDatabase_Impl {
    <init>();
    *;
}
-keep class * extends androidx.room.RoomDatabase {
    <init>();
    *;
}
-keep class * implements androidx.startup.Initializer {
    <init>();
    *;
}
-keep class * extends androidx.work.ListenableWorker {
    <init>(android.content.Context, androidx.work.WorkerParameters);
    *;
}
-keep class * extends androidx.work.InputMerger {
    <init>();
    *;
}
-keep class * extends androidx.work.WorkerFactory {
    <init>();
    *;
}
-keep class androidx.work.** { *; }
-keep class androidx.room.** { *; }
-keep class androidx.startup.** { *; }

# --- 3. Jetpack Glance 桌面小组件与 Protobuf 状态序列化 ---
-keep class * extends androidx.glance.appwidget.GlanceAppWidget { *; }
-keep class * extends androidx.glance.appwidget.GlanceAppWidgetReceiver { *; }
-keep class * implements androidx.glance.appwidget.action.ActionCallback {
    <init>();
    *;
}
-keep class androidx.glance.** { *; }
-keepclassmembers class * extends androidx.glance.appwidget.protobuf.GeneratedMessageLite {
    <fields>;
    <methods>;
}
-keepclassmembers class * extends androidx.datastore.preferences.protobuf.GeneratedMessageLite {
    <fields>;
    <methods>;
}
-dontwarn androidx.glance.**
-dontwarn androidx.datastore.**

# --- 4. flutter_secure_storage (v11) 与 Google Tink 加密模块 ---
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-dontwarn com.it_nomads.fluttersecurestorage.**
-keep class com.google.crypto.tink.** { *; }
-dontwarn com.google.crypto.tink.**

# --- 5. Flutter 社区插件、WebView、相机与扫码 JNI ---
-keep class dev.fluttercommunity.** { *; }
-keep class com.mr.flutter.plugin.filepicker.** { *; }
-keep class androidx.webkit.** { *; }
-keep class androidx.camera.** { *; }
-keep class com.google.zxing.** { *; }
-dontwarn com.google.zxing.**

-keepclasseswithmembernames class * {
    native <methods>;
}
-keepclassmembers class * implements android.os.Parcelable {
    static ** CREATOR;
}

# --- 6. Kotlin 协程与基础类型 ---
-keep class kotlinx.coroutines.** { *; }
-dontwarn kotlinx.coroutines.**
-keep class kotlin.Unit { *; }
-keep class kotlin.Result { *; }

# 忽略第三方依赖中的可选编译期注解告警
-dontwarn com.google.errorprone.annotations.**
-dontwarn javax.annotation.**
-dontwarn org.codehaus.mojo.animal_sniffer.**
-dontwarn com.google.j2objc.annotations.**
