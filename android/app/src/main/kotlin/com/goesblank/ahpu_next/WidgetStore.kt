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
)

data class WidgetDay(
    val dayOfWeek: Int,
    val label: String,
    val isToday: Boolean,
    val courses: List<WidgetCourse>,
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

data class WidgetPrefs(
    val dualColumn: Boolean = true,
    val showTeacher: Boolean = true,
    val showRoom: Boolean = true,
    val showNodes: Boolean = true,
    val showRemaining: Boolean = true,
)

data class WidgetPayload(
    val payloadDate: String,
    val tomorrowDate: String,
    val termCode: String,
    val weekLabel: String,
    val todayTitle: String,
    val tomorrowTitle: String,
    val todayRemainingCount: Int,
    val tomorrowHasEarlyEight: Boolean,
    val nextDayTitle: String,
    val nextDayHasEarlyEight: Boolean,
    val accentArgb: Long,
    val prefs: WidgetPrefs,
    val weather: WidgetWeather,
    val todayExams: List<WidgetExam>,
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
            .apply()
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
        } catch (_: Throwable) {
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
        val prefs = WidgetPrefs(
            dualColumn = prefsObj?.optBoolean("dualColumn", true) ?: true,
            showTeacher = prefsObj?.optBoolean("showTeacher", true) ?: true,
            showRoom = prefsObj?.optBoolean("showRoom", true) ?: true,
            showNodes = prefsObj?.optBoolean("showNodes", true) ?: true,
            showRemaining = prefsObj?.optBoolean("showRemaining", true) ?: true,
        )
        val todayList = parseCourses(root.optJSONArray("today"))
        val tomorrowList = parseCourses(root.optJSONArray("tomorrow"))
        return WidgetPayload(
            payloadDate = root.optString("payloadDate", "").trim(),
            tomorrowDate = root.optString("tomorrowDate", "").trim(),
            termCode = root.optString("termCode", ""),
            weekLabel = root.optString("weekLabel", "AHPU Next"),
            todayTitle = root.optString("todayTitle", "今天"),
            tomorrowTitle = root.optString("tomorrowTitle", "明天"),
            todayRemainingCount = root.optInt("todayRemainingCount", todayList.size),
            tomorrowHasEarlyEight = root.optBoolean(
                "tomorrowHasEarlyEight",
                tomorrowList.any { it.startNode == 1 },
            ),
            nextDayTitle = root.optString("nextDayTitle", ""),
            nextDayHasEarlyEight = root.optBoolean("nextDayHasEarlyEight", false),
            accentArgb = root.optLong("accentArgb", DEFAULT_ACCENT),
            prefs = prefs,
            weather = weather,
            todayExams = parseExams(root.optJSONArray("todayExams")),
            today = todayList,
            tomorrow = tomorrowList,
            nextDayCourses = parseCourses(root.optJSONArray("nextDayCourses")),
            weekDays = parseDays(root.optJSONArray("weekDays")),
            hasData = true,
        )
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
            list.add(
                WidgetCourse(
                    name = name,
                    room = obj.optString("room", ""),
                    teacher = obj.optString("teacher", ""),
                    startNode = obj.optInt("startNode", 1),
                    endNode = obj.optInt("endNode", 2),
                    timeRange = range,
                    startTime = startTime,
                    endTime = endTime,
                    startMinutes = startMin,
                    endMinutes = endMin,
                    isEndingCourse = obj.optBoolean("isEndingCourse", false),
                    colorIndex = obj.optInt("colorIndex", kotlin.math.abs(name.hashCode()) % 8),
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
                    isToday = obj.optBoolean("isToday", false),
                    courses = parseCourses(obj.optJSONArray("courses")),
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
        return h * 60 + m
    }

    private fun emptyPayload(): WidgetPayload = WidgetPayload(
        payloadDate = "",
        tomorrowDate = "",
        termCode = "",
        weekLabel = "AHPU Next",
        todayTitle = "今天",
        tomorrowTitle = "明天",
        todayRemainingCount = 0,
        tomorrowHasEarlyEight = false,
        nextDayTitle = "",
        nextDayHasEarlyEight = false,
        accentArgb = DEFAULT_ACCENT,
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
        today = emptyList(),
        tomorrow = emptyList(),
        nextDayCourses = emptyList(),
        weekDays = emptyList(),
        hasData = false,
    )
}
