package com.goesblank.ahpu_next

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.action.actionStartActivity
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.color.ColorProvider
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxHeight
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider as GlanceColorProvider

private object WidgetColors {
    val surface = ColorProvider(
        day = Color(0xFFFFFFFF),
        night = Color(0xFF16191F),
    )
    val card = ColorProvider(
        day = Color(0xFFF3F5F9),
        night = Color(0xFF21252E),
    )
    val block = ColorProvider(
        day = Color(0xFFEBEFF6),
        night = Color(0xFF2A2F3A),
    )
    val divider = ColorProvider(
        day = Color(0xFFE4E8F0),
        night = Color(0xFF2E3440),
    )
    val textPrimary = ColorProvider(
        day = Color(0xFF141821),
        night = Color(0xFFF2F5FA),
    )
    val textSecondary = ColorProvider(
        day = Color(0xFF606B7D),
        night = Color(0xFF9BA5B7),
    )
    val weatherAlertBg = ColorProvider(
        day = Color(0xFFFFF3E4),
        night = Color(0xFF332619),
    )
    val weatherAlertText = ColorProvider(
        day = Color(0xFFB55D00),
        night = Color(0xFFFFC17A),
    )
    val severeAlertBg = ColorProvider(
        day = Color(0xFFFFEBEB),
        night = Color(0xFF361D22),
    )
    val severeAlertText = ColorProvider(
        day = Color(0xFFC23030),
        night = Color(0xFFFF9696),
    )

    private val courseBars: List<Color> = listOf(
        Color(0xFF0082EF),
        Color(0xFF10B981),
        Color(0xFFF59E0B),
        Color(0xFF8B5CF6),
        Color(0xFFEC4899),
        Color(0xFF06B6D4),
        Color(0xFFEF4444),
        Color(0xFF6366F1),
    )

    fun courseBar(index: Int): GlanceColorProvider {
        val c = courseBars[kotlin.math.abs(index) % courseBars.size]
        return ColorProvider(day = c, night = c)
    }

    fun accent(argb: Long): GlanceColorProvider {
        val base = Color(argb.toInt())
        return ColorProvider(day = base, night = base)
    }

    fun accentSoft(argb: Long): GlanceColorProvider {
        val base = Color(argb.toInt())
        return ColorProvider(
            day = base.copy(alpha = 0.12f),
            night = base.copy(alpha = 0.24f),
        )
    }
}

/** 2×2 当前 / 下一节课紧凑小组件。 */
class TimetableWidget2x2 : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val payload = WidgetStore.load(context)
        provideContent {
            Widget2x2Content(payload)
        }
    }
}

class TimetableWidget2x2Receiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = TimetableWidget2x2()
}

/** 4×2 今明并排双栏 / 单栏日课表小组件（最大化信息密度，克制联动天气）。 */
class TimetableWidget4x2 : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val payload = WidgetStore.load(context)
        provideContent {
            Widget4x2Content(payload)
        }
    }
}

class TimetableWidget4x2Receiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = TimetableWidget4x2()
}

/** 4×4 今明完整双栏课表小组件（带异常天气轻量底栏）。 */
class TimetableWidget4x4 : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val payload = WidgetStore.load(context)
        provideContent {
            Widget4x4Content(payload)
        }
    }
}

class TimetableWidget4x4Receiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = TimetableWidget4x4()
}

/** 4×6 当周课表总览小组件（均分每日空间，结构化排布）。 */
class TimetableWidget4x6 : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val payload = WidgetStore.load(context)
        provideContent {
            Widget4x6Content(payload)
        }
    }
}

class TimetableWidget4x6Receiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = TimetableWidget4x6()
}

private fun formatCourseMeta(
    course: WidgetCourse,
    prefs: WidgetPrefs,
    compact: Boolean,
): String {
    val parts = ArrayList<String>(4)
    if (prefs.showNodes) {
        parts.add("${course.startNode}-${course.endNode}节")
    }
    val timeText = if (compact) course.startTime else course.timeRange
    if (timeText.isNotEmpty()) {
        parts.add(timeText)
    }
    if (prefs.showRoom && course.room.isNotEmpty()) {
        parts.add(course.room)
    }
    if (prefs.showTeacher && !compact && course.teacher.isNotEmpty()) {
        parts.add(course.teacher)
    }
    return parts.joinToString(" · ")
}

@Composable
private fun WidgetHeader(
    title: String,
    payload: WidgetPayload,
    compact: Boolean = false,
) {
    Row(
        modifier = GlanceModifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = title,
            style = TextStyle(
                color = WidgetColors.textPrimary,
                fontSize = if (compact) 11.sp else 12.sp,
                fontWeight = FontWeight.Bold,
            ),
            maxLines = 1,
            modifier = GlanceModifier.defaultWeight(),
        )
        if (payload.weather.enabled && payload.weather.tempText.isNotEmpty()) {
            Spacer(modifier = GlanceModifier.width(4.dp))
            Box(
                modifier = GlanceModifier
                    .background(WidgetColors.card)
                    .cornerRadius(99.dp)
                    .padding(horizontal = 6.dp, vertical = 2.dp),
            ) {
                val badgeText = if (compact) {
                    payload.weather.tempText
                } else {
                    "${payload.weather.condLabel} ${payload.weather.tempText}".trim()
                }
                Text(
                    text = badgeText,
                    style = TextStyle(
                        color = WidgetColors.textSecondary,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Medium,
                    ),
                    maxLines = 1,
                )
            }
        }
    }
}

@Composable
private fun WeatherTipStrip(weather: WidgetWeather) {
    if (!weather.enabled || weather.tip.isEmpty()) return
    Spacer(modifier = GlanceModifier.height(6.dp))
    Box(
        modifier = GlanceModifier
            .fillMaxWidth()
            .background(
                if (weather.isSevere) WidgetColors.severeAlertBg else WidgetColors.weatherAlertBg,
            )
            .cornerRadius(10.dp)
            .padding(horizontal = 8.dp, vertical = 4.dp),
    ) {
        Text(
            text = weather.tip,
            style = TextStyle(
                color = if (weather.isSevere) {
                    WidgetColors.severeAlertText
                } else {
                    WidgetColors.weatherAlertText
                },
                fontSize = 10.sp,
                fontWeight = FontWeight.Medium,
            ),
            maxLines = 1,
        )
    }
}

@Composable
private fun CourseRowCard(
    course: WidgetCourse,
    prefs: WidgetPrefs,
    compact: Boolean,
) {
    Row(
        modifier = GlanceModifier
            .fillMaxWidth()
            .background(WidgetColors.card)
            .cornerRadius(if (compact) 9.dp else 11.dp)
            .padding(horizontal = if (compact) 6.dp else 8.dp, vertical = if (compact) 4.dp else 5.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = GlanceModifier
                .width(3.dp)
                .height(if (compact) 24.dp else 28.dp)
                .background(WidgetColors.courseBar(course.colorIndex))
                .cornerRadius(99.dp),
        ) {}
        Spacer(modifier = GlanceModifier.width(if (compact) 6.dp else 7.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
            Text(
                text = course.name,
                style = TextStyle(
                    color = WidgetColors.textPrimary,
                    fontSize = if (compact) 11.sp else 12.sp,
                    fontWeight = FontWeight.Bold,
                ),
                maxLines = 1,
            )
            val sub = formatCourseMeta(course, prefs, compact = compact)
            if (sub.isNotEmpty()) {
                Text(
                    text = sub,
                    style = TextStyle(
                        color = WidgetColors.textSecondary,
                        fontSize = if (compact) 9.5.sp else 10.sp,
                    ),
                    maxLines = 1,
                )
            }
        }
    }
}

@Composable
private fun Widget2x2Content(payload: WidgetPayload) {
    val accent = WidgetColors.accent(payload.accentArgb)
    val accentSoft = WidgetColors.accentSoft(payload.accentArgb)
    val primaryCourse = payload.today.firstOrNull() ?: payload.tomorrow.firstOrNull()
    val nextCourse = if (payload.today.size >= 2) payload.today[1] else null
    val isTomorrowFallback = payload.today.isEmpty() && payload.tomorrow.isNotEmpty()

    Column(
        modifier = GlanceModifier
            .fillMaxSize()
            .background(WidgetColors.surface)
            .cornerRadius(22.dp)
            .clickable(actionStartActivity<MainActivity>())
            .padding(11.dp),
    ) {
        WidgetHeader(
            title = if (payload.prefs.showRemaining && payload.todayRemainingCount > 0) {
                "${payload.weekLabel} · 剩${payload.todayRemainingCount}节"
            } else {
                payload.weekLabel
            },
            payload = payload,
            compact = true,
        )
        Spacer(modifier = GlanceModifier.height(7.dp))
        if (!payload.hasData) {
            Box(
                modifier = GlanceModifier
                    .fillMaxWidth()
                    .defaultWeight()
                    .background(WidgetColors.card)
                    .cornerRadius(14.dp)
                    .padding(10.dp),
                contentAlignment = Alignment.CenterStart,
            ) {
                Text(
                    text = "打开 AHPU Next\n同步本学期课表",
                    style = TextStyle(
                        color = WidgetColors.textSecondary,
                        fontSize = 11.sp,
                    ),
                    maxLines = 2,
                )
            }
        } else if (primaryCourse == null) {
            Box(
                modifier = GlanceModifier
                    .fillMaxWidth()
                    .defaultWeight()
                    .background(WidgetColors.card)
                    .cornerRadius(14.dp)
                    .padding(10.dp),
                contentAlignment = Alignment.CenterStart,
            ) {
                Column {
                    Text(
                        text = "今明均无课",
                        style = TextStyle(
                            color = WidgetColors.textPrimary,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Bold,
                        ),
                        maxLines = 1,
                    )
                    Spacer(modifier = GlanceModifier.height(2.dp))
                    Text(
                        text = "享受自由时光",
                        style = TextStyle(
                            color = WidgetColors.textSecondary,
                            fontSize = 10.sp,
                        ),
                        maxLines = 1,
                    )
                }
            }
        } else {
            Column(
                modifier = GlanceModifier
                    .fillMaxWidth()
                    .defaultWeight()
                    .background(WidgetColors.card)
                    .cornerRadius(14.dp)
                    .padding(9.dp),
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(
                        modifier = GlanceModifier
                            .width(3.dp)
                            .height(12.dp)
                            .background(WidgetColors.courseBar(primaryCourse.colorIndex))
                            .cornerRadius(99.dp),
                    ) {}
                    Spacer(modifier = GlanceModifier.width(5.dp))
                    Box(
                        modifier = GlanceModifier
                            .background(accentSoft)
                            .cornerRadius(99.dp)
                            .padding(horizontal = 6.dp, vertical = 1.dp),
                    ) {
                        val badge = buildString {
                            if (isTomorrowFallback) append("明天 ")
                            if (payload.prefs.showNodes) {
                                append("${primaryCourse.startNode}-${primaryCourse.endNode}节")
                            } else {
                                append(primaryCourse.startTime.ifEmpty { "今日课程" })
                            }
                        }
                        Text(
                            text = badge,
                            style = TextStyle(
                                color = accent,
                                fontSize = 9.5.sp,
                                fontWeight = FontWeight.Bold,
                            ),
                            maxLines = 1,
                        )
                    }
                }
                Spacer(modifier = GlanceModifier.height(5.dp))
                Text(
                    text = primaryCourse.name,
                    style = TextStyle(
                        color = WidgetColors.textPrimary,
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.Bold,
                    ),
                    maxLines = if (nextCourse != null) 1 else 2,
                )
                Spacer(modifier = GlanceModifier.height(3.dp))
                val metaParts = ArrayList<String>(3)
                if (primaryCourse.startTime.isNotEmpty()) metaParts.add(primaryCourse.startTime)
                if (payload.prefs.showRoom && primaryCourse.room.isNotEmpty()) metaParts.add(primaryCourse.room)
                if (payload.prefs.showTeacher && primaryCourse.teacher.isNotEmpty()) metaParts.add(primaryCourse.teacher)
                Text(
                    text = metaParts.joinToString(" · ").ifEmpty { "地点待定" },
                    style = TextStyle(
                        color = WidgetColors.textSecondary,
                        fontSize = 10.sp,
                    ),
                    maxLines = 1,
                )
                if (nextCourse != null) {
                    Spacer(modifier = GlanceModifier.defaultWeight())
                    Box(
                        modifier = GlanceModifier
                            .fillMaxWidth()
                            .background(WidgetColors.block)
                            .cornerRadius(8.dp)
                            .padding(horizontal = 6.dp, vertical = 3.dp),
                    ) {
                        Text(
                            text = "下节 ${nextCourse.startNode}-${nextCourse.endNode} ${nextCourse.name}",
                            style = TextStyle(
                                color = WidgetColors.textSecondary,
                                fontSize = 9.5.sp,
                            ),
                            maxLines = 1,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun Widget4x2Content(payload: WidgetPayload) {
    Column(
        modifier = GlanceModifier
            .fillMaxSize()
            .background(WidgetColors.surface)
            .cornerRadius(22.dp)
            .clickable(actionStartActivity<MainActivity>())
            .padding(horizontal = 11.dp, vertical = 10.dp),
    ) {
        if (payload.prefs.dualColumn) {
            val todayWeather = if (payload.weather.enabled && payload.weather.tempText.isNotEmpty()) {
                "${payload.weather.condLabel} ${payload.weather.tempText}".trim()
            } else {
                ""
            }
            val tomorrowWeather = if (payload.weather.enabled) {
                payload.weather.tomorrowText
            } else {
                ""
            }
            Row(
                modifier = GlanceModifier.fillMaxSize(),
            ) {
                CompactDayColumn(
                    title = payload.todayTitle,
                    badge = todayWeather.ifEmpty {
                        if (payload.prefs.showRemaining && payload.today.isNotEmpty()) {
                            "剩${payload.todayRemainingCount}节"
                        } else {
                            ""
                        }
                    },
                    courses = payload.today,
                    accentArgb = payload.accentArgb,
                    prefs = payload.prefs,
                    maxItems = 2,
                    highlight = true,
                    modifier = GlanceModifier.defaultWeight(),
                )
                Spacer(modifier = GlanceModifier.width(7.dp))
                Box(
                    modifier = GlanceModifier
                        .width(1.dp)
                        .fillMaxHeight()
                        .padding(vertical = 4.dp)
                        .background(WidgetColors.divider),
                ) {}
                Spacer(modifier = GlanceModifier.width(7.dp))
                CompactDayColumn(
                    title = payload.tomorrowTitle,
                    badge = tomorrowWeather.ifEmpty {
                        if (payload.prefs.showRemaining && payload.tomorrow.isNotEmpty()) {
                            "${payload.tomorrow.size}节"
                        } else {
                            ""
                        }
                    },
                    courses = payload.tomorrow,
                    accentArgb = payload.accentArgb,
                    prefs = payload.prefs,
                    maxItems = 2,
                    highlight = false,
                    modifier = GlanceModifier.defaultWeight(),
                )
            }
        } else {
            WidgetHeader(
                title = "${payload.weekLabel} · ${payload.todayTitle}",
                payload = payload,
            )
            Spacer(modifier = GlanceModifier.height(6.dp))
            if (payload.today.isEmpty()) {
                Box(
                    modifier = GlanceModifier
                        .fillMaxWidth()
                        .defaultWeight()
                        .background(WidgetColors.card)
                        .cornerRadius(12.dp)
                        .padding(horizontal = 10.dp),
                    contentAlignment = Alignment.CenterStart,
                ) {
                    Text(
                        text = if (payload.tomorrow.isNotEmpty()) {
                            "今日无课 · 明天共 ${payload.tomorrow.size} 节课（首节 ${payload.tomorrow.first().name}）"
                        } else {
                            "今天没有安排课程，好好休息"
                        },
                        style = TextStyle(
                            color = WidgetColors.textSecondary,
                            fontSize = 11.sp,
                        ),
                        maxLines = 2,
                    )
                }
            } else {
                Column(
                    modifier = GlanceModifier
                        .fillMaxWidth()
                        .defaultWeight(),
                ) {
                    payload.today.take(3).forEachIndexed { idx, course ->
                        if (idx > 0) Spacer(modifier = GlanceModifier.height(4.dp))
                        CourseRowCard(
                            course = course,
                            prefs = payload.prefs,
                            compact = true,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun CompactDayColumn(
    title: String,
    badge: String,
    courses: List<WidgetCourse>,
    accentArgb: Long,
    prefs: WidgetPrefs,
    maxItems: Int,
    highlight: Boolean,
    modifier: GlanceModifier,
) {
    val accent = WidgetColors.accent(accentArgb)
    Column(modifier = modifier.fillMaxHeight()) {
        Row(
            modifier = GlanceModifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = title,
                style = TextStyle(
                    color = if (highlight) accent else WidgetColors.textPrimary,
                    fontSize = 10.5.sp,
                    fontWeight = FontWeight.Bold,
                ),
                maxLines = 1,
                modifier = GlanceModifier.defaultWeight(),
            )
            if (badge.isNotEmpty()) {
                Spacer(modifier = GlanceModifier.width(3.dp))
                Text(
                    text = badge,
                    style = TextStyle(
                        color = WidgetColors.textSecondary,
                        fontSize = 9.5.sp,
                    ),
                    maxLines = 1,
                )
            }
        }
        Spacer(modifier = GlanceModifier.height(5.dp))
        if (courses.isEmpty()) {
            Box(
                modifier = GlanceModifier
                    .fillMaxWidth()
                    .defaultWeight()
                    .background(WidgetColors.card)
                    .cornerRadius(10.dp)
                    .padding(horizontal = 8.dp),
                contentAlignment = Alignment.CenterStart,
            ) {
                Text(
                    text = "无课安排",
                    style = TextStyle(
                        color = WidgetColors.textSecondary,
                        fontSize = 10.5.sp,
                    ),
                    maxLines = 1,
                )
            }
        } else {
            val visible = courses.take(maxItems)
            visible.forEachIndexed { idx, course ->
                if (idx > 0) Spacer(modifier = GlanceModifier.height(4.dp))
                CourseRowCard(
                    course = course,
                    prefs = prefs,
                    compact = true,
                )
            }
            if (courses.size > maxItems) {
                Spacer(modifier = GlanceModifier.height(2.dp))
                Text(
                    text = "+${courses.size - maxItems} 门课",
                    style = TextStyle(
                        color = WidgetColors.textSecondary,
                        fontSize = 9.sp,
                    ),
                    maxLines = 1,
                )
            }
        }
    }
}

@Composable
private fun Widget4x4Content(payload: WidgetPayload) {
    Column(
        modifier = GlanceModifier
            .fillMaxSize()
            .background(WidgetColors.surface)
            .cornerRadius(24.dp)
            .clickable(actionStartActivity<MainActivity>())
            .padding(13.dp),
    ) {
        WidgetHeader(
            title = "${payload.weekLabel} · ${if (payload.prefs.dualColumn) "今明课表" else payload.todayTitle}",
            payload = payload,
        )
        Spacer(modifier = GlanceModifier.height(8.dp))
        if (payload.prefs.dualColumn) {
            Row(
                modifier = GlanceModifier
                    .fillMaxWidth()
                    .defaultWeight(),
            ) {
                CompactDayColumn(
                    title = payload.todayTitle,
                    badge = if (payload.prefs.showRemaining && payload.today.isNotEmpty()) {
                        "${payload.today.size}节"
                    } else {
                        ""
                    },
                    courses = payload.today,
                    accentArgb = payload.accentArgb,
                    prefs = payload.prefs,
                    maxItems = 5,
                    highlight = true,
                    modifier = GlanceModifier.defaultWeight(),
                )
                Spacer(modifier = GlanceModifier.width(8.dp))
                Box(
                    modifier = GlanceModifier
                        .width(1.dp)
                        .fillMaxHeight()
                        .padding(vertical = 4.dp)
                        .background(WidgetColors.divider),
                ) {}
                Spacer(modifier = GlanceModifier.width(8.dp))
                CompactDayColumn(
                    title = payload.tomorrowTitle,
                    badge = if (payload.prefs.showRemaining && payload.tomorrow.isNotEmpty()) {
                        "${payload.tomorrow.size}节"
                    } else {
                        ""
                    },
                    courses = payload.tomorrow,
                    accentArgb = payload.accentArgb,
                    prefs = payload.prefs,
                    maxItems = 5,
                    highlight = false,
                    modifier = GlanceModifier.defaultWeight(),
                )
            }
        } else {
            Column(
                modifier = GlanceModifier
                    .fillMaxWidth()
                    .defaultWeight(),
            ) {
                if (payload.today.isEmpty()) {
                    Box(
                        modifier = GlanceModifier
                            .fillMaxWidth()
                            .defaultWeight()
                            .background(WidgetColors.card)
                            .cornerRadius(14.dp)
                            .padding(12.dp),
                        contentAlignment = Alignment.CenterStart,
                    ) {
                        Text(
                            text = "今日无课，可提前预习或休息",
                            style = TextStyle(
                                color = WidgetColors.textSecondary,
                                fontSize = 12.sp,
                            ),
                        )
                    }
                } else {
                    payload.today.take(5).forEachIndexed { idx, course ->
                        if (idx > 0) Spacer(modifier = GlanceModifier.height(5.dp))
                        CourseRowCard(
                            course = course,
                            prefs = payload.prefs,
                            compact = false,
                        )
                    }
                    if (payload.today.size > 5) {
                        Spacer(modifier = GlanceModifier.height(4.dp))
                        Text(
                            text = "还有 ${payload.today.size - 5} 门课…",
                            style = TextStyle(
                                color = WidgetColors.textSecondary,
                                fontSize = 10.sp,
                            ),
                            maxLines = 1,
                        )
                    }
                }
                if (payload.tomorrow.isNotEmpty()) {
                    Spacer(modifier = GlanceModifier.height(6.dp))
                    Box(
                        modifier = GlanceModifier
                            .fillMaxWidth()
                            .background(WidgetColors.block)
                            .cornerRadius(10.dp)
                            .padding(horizontal = 9.dp, vertical = 5.dp),
                    ) {
                        val first = payload.tomorrow.first()
                        Text(
                            text = "明日预告 · 共 ${payload.tomorrow.size} 节 · 首节 ${first.startTime} ${first.name}",
                            style = TextStyle(
                                color = WidgetColors.textSecondary,
                                fontSize = 10.sp,
                            ),
                            maxLines = 1,
                        )
                    }
                }
            }
        }
        WeatherTipStrip(payload.weather)
    }
}

@Composable
private fun Widget4x6Content(payload: WidgetPayload) {
    val accent = WidgetColors.accent(payload.accentArgb)
    val accentSoft = WidgetColors.accentSoft(payload.accentArgb)
    val hasWeekend = payload.weekDays.any { it.dayOfWeek >= 6 && it.courses.isNotEmpty() }
    val daysToShow = if (hasWeekend) {
        payload.weekDays.take(7)
    } else {
        payload.weekDays.filter { it.dayOfWeek <= 5 }.take(5)
    }

    Column(
        modifier = GlanceModifier
            .fillMaxSize()
            .background(WidgetColors.surface)
            .cornerRadius(24.dp)
            .clickable(actionStartActivity<MainActivity>())
            .padding(13.dp),
    ) {
        WidgetHeader(
            title = "${payload.weekLabel} · 本周课表",
            payload = payload,
        )
        Spacer(modifier = GlanceModifier.height(8.dp))
        if (daysToShow.isEmpty()) {
            Box(
                modifier = GlanceModifier
                    .fillMaxWidth()
                    .defaultWeight()
                    .background(WidgetColors.card)
                    .cornerRadius(16.dp)
                    .padding(12.dp),
                contentAlignment = Alignment.CenterStart,
            ) {
                Text(
                    text = "打开 AHPU Next 同步本学期课表",
                    style = TextStyle(
                        color = WidgetColors.textSecondary,
                        fontSize = 12.sp,
                    ),
                )
            }
        } else {
            Column(
                modifier = GlanceModifier
                    .fillMaxWidth()
                    .defaultWeight(),
            ) {
                daysToShow.forEachIndexed { idx, day ->
                    if (idx > 0) Spacer(modifier = GlanceModifier.height(5.dp))
                    Row(
                        modifier = GlanceModifier
                            .fillMaxWidth()
                            .defaultWeight()
                            .background(if (day.isToday) accentSoft else WidgetColors.card)
                            .cornerRadius(13.dp)
                            .padding(horizontal = 9.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(
                            modifier = GlanceModifier.width(38.dp),
                            horizontalAlignment = Alignment.CenterHorizontally,
                        ) {
                            Text(
                                text = day.label,
                                style = TextStyle(
                                    color = if (day.isToday) accent else WidgetColors.textPrimary,
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.Bold,
                                ),
                                maxLines = 1,
                            )
                            if (payload.prefs.showRemaining && day.courses.isNotEmpty()) {
                                Text(
                                    text = "${day.courses.size}节",
                                    style = TextStyle(
                                        color = if (day.isToday) accent else WidgetColors.textSecondary,
                                        fontSize = 9.sp,
                                    ),
                                    maxLines = 1,
                                )
                            }
                        }
                        Spacer(modifier = GlanceModifier.width(7.dp))
                        Box(
                            modifier = GlanceModifier
                                .width(1.dp)
                                .fillMaxHeight()
                                .padding(vertical = 2.dp)
                                .background(WidgetColors.divider),
                        ) {}
                        Spacer(modifier = GlanceModifier.width(8.dp))
                        if (day.courses.isEmpty()) {
                            Text(
                                text = "无课安排",
                                style = TextStyle(
                                    color = WidgetColors.textSecondary,
                                    fontSize = 10.5.sp,
                                ),
                                maxLines = 1,
                                modifier = GlanceModifier.defaultWeight(),
                            )
                        } else {
                            Column(modifier = GlanceModifier.defaultWeight()) {
                                day.courses.take(if (hasWeekend) 2 else 3).forEachIndexed { cIdx, c ->
                                    if (cIdx > 0) Spacer(modifier = GlanceModifier.height(2.dp))
                                    val line = buildString {
                                        if (payload.prefs.showNodes) {
                                            append("${c.startNode}-${c.endNode} ")
                                        }
                                        append(c.name)
                                        if (payload.prefs.showRoom && c.room.isNotEmpty()) {
                                            append(" · ${c.room}")
                                        }
                                    }
                                    Row(verticalAlignment = Alignment.CenterVertically) {
                                        Box(
                                            modifier = GlanceModifier
                                                .width(3.dp)
                                                .height(10.dp)
                                                .background(WidgetColors.courseBar(c.colorIndex))
                                                .cornerRadius(99.dp),
                                        ) {}
                                        Spacer(modifier = GlanceModifier.width(5.dp))
                                        Text(
                                            text = line,
                                            style = TextStyle(
                                                color = WidgetColors.textPrimary,
                                                fontSize = 10.5.sp,
                                                fontWeight = FontWeight.Medium,
                                            ),
                                            maxLines = 1,
                                            modifier = GlanceModifier.defaultWeight(),
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        WeatherTipStrip(payload.weather)
    }
}
