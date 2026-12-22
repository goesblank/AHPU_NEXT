package com.goesblank.ahpu_next

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

data class WidgetCourse(
    val name: String,
    val room: String,
    val teacher: String,
    val startNode: Int,
    val endNode: Int,
    val timeRange: String,
    val startTime: String = "",
    val endTime: String = "",
    val startMinutes: Int = 0,
    val endMinutes: Int = 0,
    val isEndingCourse: Boolean = false,
    val colorIndex: Int = 0,
)

data class WidgetExam(
    val courseName: String,
    val timeRange: String,
    val room: String,
    val seat: String,
    val startMinutes: Int = 0,
    val endMinutes: Int = 0,
    val dateText: String = "",
    val daysLeft: Int = 0,
)

data class WidgetDay(
    val dayOfWeek: Int,
    val label: String,
    val dateText: String = "",
    val isToday: Boolean,
    val courses: List<WidgetCourse>,
    val exams: List<WidgetExam> = emptyList(),
)

data class WidgetWeather(
    val enabled: Boolean,
    val tempText: String,
    val condLabel: String,
    val tomorrowText: String,
    val campusShort: String,
    val tip: String,
    val isSevere: Boolean,
)

data class WidgetElectricity(
    val hasData: Boolean = false,
    val balanceYuan: Double = 0.0,
    val buildingName: String = "",
    val roomLabel: String = "",
    val recordedAt: String = "",
)

data class WidgetPrefs(
    val layoutMode: String = LAYOUT_FOCUS_TIMELINE,
    val dualColumn: Boolean = false,
    val compactStyle: String = COMPACT_FOCUS_TIME,
    val weekStyle: String = WEEK_BENTO_ROWS,
    val themeMode: String = THEME_SYSTEM,
    val pureBlackDark: Boolean = false,
    val opacity: Float = 0.90f,
    val syncPalette: Boolean = true,
    val showTomorrow: Boolean = true,
    val showWeather: Boolean = true,
    val showTeacher: Boolean = false,
    val showRoom: Boolean = true,
    val showNodes: Boolean = true,
    val showRemaining: Boolean = true,
    val liveUpdatesEnabled: Boolean = false,
    val liveUpdatesLeadMinutes: Int = 20,
    val liveUpdatesShowExam: Boolean = true,
    val liveElectricityEnabled: Boolean = true,
    val liveElectricityThresholdYuan: Double = 20.0,
) {
    val effectiveLayoutMode: String
        get() = when (layoutMode) {
            LAYOUT_FOCUS_TIMELINE, LAYOUT_DUAL_COLUMN, LAYOUT_AGENDA_LIST -> layoutMode
            else -> if (dualColumn) LAYOUT_DUAL_COLUMN else LAYOUT_FOCUS_TIMELINE
        }

    companion object {
        const val LAYOUT_FOCUS_TIMELINE = "focusTimeline"
        const val LAYOUT_DUAL_COLUMN = "dualColumn"
        const val LAYOUT_AGENDA_LIST = "agendaList"

        const val COMPACT_FOCUS_TIME = "focusTime"
        const val COMPACT_DUAL_STACK = "compactStack"

        const val WEEK_BENTO_ROWS = "bentoRows"
        const val WEEK_COLOR_GRID = "colorGrid"

        const val THEME_SYSTEM = "system"
        const val THEME_LIGHT = "light"
        const val THEME_DARK = "dark"
    }
}

data class WidgetPayload(
    val payloadDate: String,
    val tomorrowDate: String,
    val termCode: String,
    val weekLabel: String,
    val todayTitle: String,
    val todayShortTitle: String,
    val todayCompactDate: String,
    val tomorrowTitle: String,
    val tomorrowShortTitle: String,
    val tomorrowCompactDate: String,
    val todayRemainingCount: Int,
    val tomorrowHasEarlyEight: Boolean,
    val nextDayTitle: String,
    val nextDayHasEarlyEight: Boolean,
    val accentArgb: Long,
    val paletteArgbs: List<Long>,
    val prefs: WidgetPrefs,
    val weather: WidgetWeather,
    val electricity: WidgetElectricity = WidgetElectricity(),
    val todayExams: List<WidgetExam>,
    val tomorrowExams: List<WidgetExam>,
    val upcomingExams: List<WidgetExam>,
    val today: List<WidgetCourse>,
    val tomorrow: List<WidgetCourse>,
    val nextDayCourses: List<WidgetCourse>,
    val weekDays: List<WidgetDay>,
    val hasData: Boolean,
)

/**
 * 桌面小组件本地快照仓库（纯 Android SharedPreferences + org.json，零三方库依赖）。
 */
object WidgetStore {
    private const val PREFS_NAME = "ahpu_next_widgets"
    private const val KEY_PAYLOAD = "payload_json"
    private const val DEFAULT_ACCENT: Long = 0xFF0082EF

    fun save(context: Context, payloadJson: String) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_PAYLOAD, payloadJson)
            .commit()
    }

    fun load(context: Context): WidgetPayload {
        val raw = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getString(KEY_PAYLOAD, null)
            ?.trim()
            .orEmpty()
        if (raw.isEmpty()) {
            return emptyPayload()
        }
        return try {
            parsePayload(JSONObject(raw))
        } catch (t: Throwable) {
            android.util.Log.w("WidgetStore", "Failed to parse widget payload", t)
            emptyPayload()
        }
    }

    private fun parsePayload(root: JSONObject): WidgetPayload {
        val weatherObj = root.optJSONObject("weather")
        val weather = WidgetWeather(
            enabled = weatherObj?.optBoolean("enabled", false) ?: false,
            tempText = weatherObj?.optString("tempText", "").orEmpty(),
            condLabel = weatherObj?.optString("condLabel", "").orEmpty(),
            tomorrowText = weatherObj?.optString("tomorrowText", "").orEmpty(),
            campusShort = weatherObj?.optString("campusShort", "").orEmpty(),
            tip = weatherObj?.optString("tip", "").orEmpty(),
            isSevere = weatherObj?.optBoolean("isSevere", false) ?: false,
        )
        val prefsObj = root.optJSONObject("prefs")
        val legacyDual = prefsObj?.optBoolean("dualColumn", false) ?: false
        val rawLayout = prefsObj?.optString("layoutMode", "").orEmpty()
        val resolvedLayout = when (rawLayout) {
            WidgetPrefs.LAYOUT_FOCUS_TIMELINE,
            WidgetPrefs.LAYOUT_DUAL_COLUMN,
            WidgetPrefs.LAYOUT_AGENDA_LIST -> rawLayout
            else -> if (legacyDual) WidgetPrefs.LAYOUT_DUAL_COLUMN else WidgetPrefs.LAYOUT_FOCUS_TIMELINE
        }
        val rawCompact = prefsObj?.optString("compactStyle", WidgetPrefs.COMPACT_FOCUS_TIME).orEmpty()
        val rawWeek = prefsObj?.optString("weekStyle", WidgetPrefs.WEEK_BENTO_ROWS).orEmpty()
        val rawTheme = prefsObj?.optString("themeMode", WidgetPrefs.THEME_SYSTEM).orEmpty()
        val rawOpacityNum = prefsObj?.optDouble("opacity", 0.90) ?: 0.90
        val rawOpacity = (if (rawOpacityNum.isFinite()) rawOpacityNum else 0.90).toFloat().coerceIn(0.40f, 1.0f)

        val prefs = WidgetPrefs(
            layoutMode = resolvedLayout,
            dualColumn = resolvedLayout == WidgetPrefs.LAYOUT_DUAL_COLUMN,
            compactStyle = if (rawCompact == WidgetPrefs.COMPACT_DUAL_STACK) {
                WidgetPrefs.COMPACT_DUAL_STACK
            } else {
                WidgetPrefs.COMPACT_FOCUS_TIME
            },
            weekStyle = if (rawWeek == WidgetPrefs.WEEK_COLOR_GRID) {
                WidgetPrefs.WEEK_COLOR_GRID
            } else {
                WidgetPrefs.WEEK_BENTO_ROWS
            },
            themeMode = when (rawTheme) {
                WidgetPrefs.THEME_LIGHT -> WidgetPrefs.THEME_LIGHT
                WidgetPrefs.THEME_DARK -> WidgetPrefs.THEME_DARK
                else -> WidgetPrefs.THEME_SYSTEM
            },
            pureBlackDark = prefsObj?.optBoolean("pureBlackDark", false) ?: false,
            opacity = rawOpacity,
            syncPalette = prefsObj?.optBoolean("syncPalette", true) ?: true,
            showTomorrow = prefsObj?.optBoolean("showTomorrow", true) ?: true,
            showWeather = prefsObj?.optBoolean("showWeather", true) ?: true,
            showTeacher = prefsObj?.optBoolean("showTeacher", false) ?: false,
            showRoom = prefsObj?.optBoolean("showRoom", true) ?: true,
            showNodes = prefsObj?.optBoolean("showNodes", true) ?: true,
            showRemaining = prefsObj?.optBoolean("showRemaining", true) ?: true,
            liveUpdatesEnabled = prefsObj?.optBoolean("liveUpdatesEnabled", false) ?: false,
            liveUpdatesLeadMinutes = (prefsObj?.optInt("liveUpdatesLeadMinutes", 20) ?: 20).coerceIn(5, 60),
            liveUpdatesShowExam = prefsObj?.optBoolean("liveUpdatesShowExam", true) ?: true,
            liveElectricityEnabled = prefsObj?.optBoolean("liveElectricityEnabled", true) ?: true,
            liveElectricityThresholdYuan = (prefsObj?.optDouble("liveElectricityThresholdYuan", 20.0) ?: 20.0)
                .let { if (it.isFinite()) it else 20.0 }
                .coerceIn(1.0, 500.0),
        )

        val elecObj = root.optJSONObject("electricity")
        val rawBalance = elecObj?.optDouble("balanceYuan", 0.0) ?: 0.0
        val electricity = WidgetElectricity(
            hasData = elecObj?.optBoolean("hasData", false) ?: false,
            balanceYuan = if (rawBalance.isFinite()) rawBalance else 0.0,
            buildingName = elecObj?.optString("buildingName", "").orEmpty(),
            roomLabel = elecObj?.optString("roomLabel", "").orEmpty(),
            recordedAt = elecObj?.optString("recordedAt", "").orEmpty(),
        )

        val todayList = parseCourses(root.optJSONArray("today"))
        val tomorrowList = parseCourses(root.optJSONArray("tomorrow"))
        val todayTitle = root.optString("todayTitle", "今天")
        val tomorrowTitle = root.optString("tomorrowTitle", "明天")
        val paletteArgbs = parseLongList(root.optJSONArray("paletteArgbs"))

        return WidgetPayload(
            payloadDate = root.optString("payloadDate", "").trim(),
            tomorrowDate = root.optString("tomorrowDate", "").trim(),
            termCode = root.optString("termCode", ""),
            weekLabel = root.optString("weekLabel", "AHPU Next"),
            todayTitle = todayTitle,
            todayShortTitle = root.optString("todayShortTitle", todayTitle.removePrefix("今天 ").trim()),
            todayCompactDate = root.optString("todayCompactDate", ""),
            tomorrowTitle = tomorrowTitle,
            tomorrowShortTitle = root.optString("tomorrowShortTitle", tomorrowTitle.removePrefix("明天 ").trim()),
            tomorrowCompactDate = root.optString("tomorrowCompactDate", ""),
            todayRemainingCount = root.optInt("todayRemainingCount", todayList.size),
            tomorrowHasEarlyEight = root.optBoolean(
                "tomorrowHasEarlyEight",
                tomorrowList.any { it.startNode == 1 },
            ),
            nextDayTitle = root.optString("nextDayTitle", ""),
            nextDayHasEarlyEight = root.optBoolean("nextDayHasEarlyEight", false),
            accentArgb = root.optLong("accentArgb", DEFAULT_ACCENT),
            paletteArgbs = paletteArgbs,
            prefs = prefs,
            weather = weather,
            electricity = electricity,
            todayExams = parseExams(root.optJSONArray("todayExams")),
            tomorrowExams = parseExams(root.optJSONArray("tomorrowExams")),
            upcomingExams = parseExams(root.optJSONArray("upcomingExams")),
            today = todayList,
            tomorrow = tomorrowList,
            nextDayCourses = parseCourses(root.optJSONArray("nextDayCourses")),
            weekDays = parseDays(root.optJSONArray("weekDays")),
            hasData = true,
        )
    }

    private fun parseLongList(arr: JSONArray?): List<Long> {
        if (arr == null || arr.length() == 0) return emptyList()
        val out = ArrayList<Long>(arr.length())
        for (i in 0 until arr.length()) {
            val v = arr.optLong(i, 0L)
            if (v != 0L) out.add(v)
        }
        return out
    }

    private fun parseCourses(arr: JSONArray?): List<WidgetCourse> {
        if (arr == null) return emptyList()
        val list = ArrayList<WidgetCourse>(arr.length())
        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            val range = obj.optString("timeRange", "")
            val fallbackStart = range.substringBefore("-").trim()
            val fallbackEnd = range.substringAfter("-", "").trim()
            val startTime = obj.optString("startTime", fallbackStart)
            val endTime = obj.optString("endTime", fallbackEnd)
            val startMin = obj.optInt("startMinutes", parseHhMmToMinutes(startTime))
            val endMin = obj.optInt("endMinutes", parseHhMmToMinutes(endTime))
            val name = obj.optString("name", "")
            val startNode = obj.optInt("startNode", 1).coerceAtLeast(1)
            val endNode = maxOf(startNode, obj.optInt("endNode", 2))
            list.add(
                WidgetCourse(
                    name = name,
                    room = obj.optString("room", ""),
                    teacher = obj.optString("teacher", ""),
                    startNode = startNode,
                    endNode = endNode,
                    timeRange = range,
                    startTime = startTime,
                    endTime = endTime,
                    startMinutes = startMin,
                    endMinutes = endMin,
                    isEndingCourse = obj.optBoolean("isEndingCourse", false),
                    colorIndex = obj.optInt("colorIndex", (name.hashCode() and 0x7FFFFFFF) % 8),
                ),
            )
        }
        return list
    }

    private fun parseExams(arr: JSONArray?): List<WidgetExam> {
        if (arr == null) return emptyList()
        val list = ArrayList<WidgetExam>(arr.length())
        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            val range = obj.optString("timeRange", "")
            val fallbackStart = range.substringBefore("-").trim()
            val fallbackEnd = range.substringAfter("-", "").trim()
            list.add(
                WidgetExam(
                    courseName = obj.optString("courseName", ""),
                    timeRange = range,
                    room = obj.optString("room", ""),
                    seat = obj.optString("seat", ""),
                    startMinutes = obj.optInt("startMinutes", parseHhMmToMinutes(fallbackStart)),
                    endMinutes = obj.optInt("endMinutes", parseHhMmToMinutes(fallbackEnd)),
                    dateText = obj.optString("dateText", ""),
                    daysLeft = obj.optInt("daysLeft", 0),
                ),
            )
        }
        return list
    }

    private fun parseDays(arr: JSONArray?): List<WidgetDay> {
        if (arr == null) return emptyList()
        val list = ArrayList<WidgetDay>(arr.length())
        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            list.add(
                WidgetDay(
                    dayOfWeek = obj.optInt("dayOfWeek", i + 1),
                    label = obj.optString("label", ""),
                    dateText = obj.optString("dateText", ""),
                    isToday = obj.optBoolean("isToday", false),
                    courses = parseCourses(obj.optJSONArray("courses")),
                    exams = parseExams(obj.optJSONArray("exams")),
                ),
            )
        }
        return list
    }

    private fun parseHhMmToMinutes(hhmm: String): Int {
        val parts = hhmm.trim().split(":")
        if (parts.size != 2) return 0
        val h = parts[0].toIntOrNull() ?: return 0
        val m = parts[1].toIntOrNull() ?: return 0
        if (h !in 0..23 || m !in 0..59) return 0
        return h * 60 + m
    }

    private fun emptyPayload(): WidgetPayload = WidgetPayload(
        payloadDate = "",
        tomorrowDate = "",
        termCode = "",
        weekLabel = "AHPU Next",
        todayTitle = "今天",
        todayShortTitle = "今天",
        todayCompactDate = "",
        tomorrowTitle = "明天",
        tomorrowShortTitle = "明天",
        tomorrowCompactDate = "",
        todayRemainingCount = 0,
        tomorrowHasEarlyEight = false,
        nextDayTitle = "",
        nextDayHasEarlyEight = false,
        accentArgb = DEFAULT_ACCENT,
        paletteArgbs = emptyList(),
        prefs = WidgetPrefs(),
        weather = WidgetWeather(
            enabled = false,
            tempText = "",
            condLabel = "",
            tomorrowText = "",
            campusShort = "",
            tip = "",
            isSevere = false,
        ),
        todayExams = emptyList(),
        tomorrowExams = emptyList(),
        upcomingExams = emptyList(),
        today = emptyList(),
        tomorrow = emptyList(),
        nextDayCourses = emptyList(),
        weekDays = emptyList(),
        hasData = false,
    )
}
