import java.net.URI

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "com.goesblank.ahpu_next"
    compileSdk = maxOf(flutter.compileSdkVersion, 36)
    ndkVersion = flutter.ndkVersion

    buildFeatures {
        compose = true
    }

    val signingKeyPath = System.getenv("SIGNING_KEY_PATH")
    val signingStorePassword = System.getenv("KEYSTORE_PASSWORD")
    val signingKeyAlias = System.getenv("KEY_ALIAS")
    val signingKeyPassword = System.getenv("KEY_PASSWORD")
    val debugApplicationIdSuffix = System.getenv("APP_ID_SUFFIX") ?: ".debug"
    val releaseApplicationIdSuffix = System.getenv("APP_ID_SUFFIX")?.takeIf { it.isNotBlank() }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.goesblank.ahpu_next"
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        ndk {
            abiFilters.clear()
            abiFilters.add("arm64-v8a")
        }
    }

    packaging {
        jniLibs {
            excludes += listOf(
                "lib/armeabi-v7a/**",
                "lib/x86/**",
                "lib/x86_64/**",
                "**/armeabi-v7a/**",
                "**/x86/**",
                "**/x86_64/**",
            )
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = debugApplicationIdSuffix
            signingConfig = signingConfigs.getByName("debug")
        }

        release {
            if (releaseApplicationIdSuffix != null) {
                applicationIdSuffix = releaseApplicationIdSuffix
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
            signingConfig = if (listOf(
                    signingKeyPath,
                    signingStorePassword,
                    signingKeyAlias,
                    signingKeyPassword,
                ).all { !it.isNullOrBlank() }
            ) {
                signingConfigs.create("release") {
                    storeFile = file(signingKeyPath!!)
                    storePassword = signingStorePassword
                    keyAlias = signingKeyAlias
                    keyPassword = signingKeyPassword
                }
            } else {
                logger.warn(
                    "Release signing secrets are missing; falling back to debug signing only for local builds.",
                )
                signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("androidx.core:core-ktx:1.17.0")
    implementation("androidx.webkit:webkit:1.15.0")
    implementation("androidx.glance:glance-appwidget:1.2.0")
    implementation("androidx.glance:glance-material3:1.2.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
}

// 从 lib/core/config/campus_config.dart 解析 hex 编码主机清单，构建期动态生成 network_security_config.xml
val campusConfigFile = rootProject.file("../lib/core/config/campus_config.dart")
if (!campusConfigFile.isFile) {
    throw GradleException("Missing campus config file: ${campusConfigFile.absolutePath}")
}
val campusConfigText = campusConfigFile.readText()

fun decodeCampusHex(constantName: String): String {
    val pattern = Regex("${Regex.escape(constantName)}\\s*=\\s*'([^']*)'")
    val match = pattern.find(campusConfigText)
        ?: throw GradleException("Missing $constantName in ${campusConfigFile.name}")
    val hex = match.groupValues[1]
    require(hex.length % 2 == 0) { "Invalid hex length for $constantName" }
    return hex.chunked(2).map { it.toInt(16).toChar() }.joinToString("")
}

val campusCleartextHosts: List<String> = decodeCampusHex("_cleartextHostsHex")
    .split(",")
    .map { it.trim() }
    .filter { it.isNotEmpty() }
    .map { raw ->
        if (raw.contains("://")) requireNotNull(URI(raw).host) else raw
    }

abstract class GenerateNetworkSecurityConfigTask : DefaultTask() {
    @get:Input
    abstract val cleartextHosts: ListProperty<String>

    @get:Input
    abstract val debugMode: Property<Boolean>

    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    private fun escapeXml(raw: String): String =
        raw.replace("&", "&amp;")
            .replace("<", "&lt;")
            .replace(">", "&gt;")
            .replace("\"", "&quot;")
            .replace("'", "&apos;")

    @TaskAction
    fun generate() {
        val hosts = cleartextHosts.get()
        val xml = buildString {
            appendLine("""<?xml version="1.0" encoding="utf-8"?>""")
            appendLine("<network-security-config>")
            if (debugMode.get()) {
                appendLine("    <base-config>")
                appendLine("        <trust-anchors>")
                appendLine("""            <certificates src="system" />""")
                appendLine("""            <certificates src="user" />""")
                appendLine("        </trust-anchors>")
                appendLine("    </base-config>")
                appendLine("""    <domain-config cleartextTrafficPermitted="true">""")
                for (host in hosts) {
                    appendLine("""        <domain includeSubdomains="false">${escapeXml(host)}</domain>""")
                }
                appendLine("""        <domain includeSubdomains="false">127.0.0.1</domain>""")
                appendLine("""        <domain includeSubdomains="false">localhost</domain>""")
                appendLine("""        <domain includeSubdomains="false">10.0.2.2</domain>""")
                appendLine("    </domain-config>")
            } else {
                appendLine("""    <base-config cleartextTrafficPermitted="false">""")
                appendLine("        <trust-anchors>")
                appendLine("""            <certificates src="system" />""")
                appendLine("        </trust-anchors>")
                appendLine("    </base-config>")
                appendLine("""    <domain-config cleartextTrafficPermitted="true">""")
                for (host in hosts) {
                    appendLine("""        <domain includeSubdomains="false">${escapeXml(host)}</domain>""")
                }
                appendLine("""        <domain includeSubdomains="false">127.0.0.1</domain>""")
                appendLine("    </domain-config>")
            }
            appendLine("</network-security-config>")
        }
        val xmlDir = outputDir.get().asFile.resolve("xml")
        xmlDir.mkdirs()
        xmlDir.resolve("network_security_config.xml").writeText(xml, Charsets.UTF_8)
    }
}

androidComponents.onVariants { variant ->
    val debugVariant = variant.buildType == "debug"
    val task = tasks.register<GenerateNetworkSecurityConfigTask>(
        "generate${variant.name.replaceFirstChar { it.uppercase() }}NetworkSecurityConfig",
    ) {
        inputs.file(campusConfigFile)
        cleartextHosts.set(campusCleartextHosts)
        debugMode.set(debugVariant)
        outputDir.set(layout.buildDirectory.dir("generated/nsc/${variant.name}"))
    }
    variant.sources.res?.addGeneratedSourceDirectory(
        task,
        GenerateNetworkSecurityConfigTask::outputDir,
    )
}
