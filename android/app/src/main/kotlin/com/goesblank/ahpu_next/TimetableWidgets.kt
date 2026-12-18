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
        day = Color(0xFFF6F8FC),
        night = Color(0xFF141820),
    )
    val card = ColorProvider(
        day = Color(0xFFFFFFFF),
        night = Color(0xFF1C222E),
    )
    val block = ColorProvider(
        day = Color(0xFFEDF2FA),
        night = Color(0xFF242B38),
    )
    val textPrimary = ColorProvider(
        day = Color(0xFF131926),
        night = Color(0xFFF1F5FB),
    )
    val textSecondary = ColorProvider(
        day = Color(0xFF5D697D),
        night = Color(0xFF9AA6BA),
    )
    val weatherAlertBg = ColorProvider(
        day = Color(0xFFFFF2E2),
        night = Color(0xFF332619),
    )
    val weatherAlertText = ColorProvider(
        day = Color(0xFFB55D00),
        night = Color(0xFFFFC17A),
    )
    val severeAlertBg = ColorProvider(
        day = Color(0xFFFFEAEA),
        night = Color(0xFF361D22),
    )
    val severeAlertText = ColorProvider(
        day = Color(0xFFC23030),
        night = Color(0xFFFF9696),
    )

    fun accent(argb: Long): GlanceColorProvider {
        val base = Color(argb.toInt())
        return ColorProvider(day = base, night = base)
    }

    fun accentSoft(argb: Long): GlanceColorProvider {
        val base = Color(argb.toInt())
        return ColorProvider(
            day = base.copy(alpha = 0.12f),
            night = base.copy(alpha = 0.22f),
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

/** 4×2 今明并排双栏课表小组件（保持克制的天气角标联动）。 */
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

/** 4×6 当周课表总览小组件。 */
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
                fontSize = if (compact) 12.sp else 13.sp,
                fontWeight = FontWeight.Bold,
            ),
            maxLines = 1,
            modifier = GlanceModifier.defaultWeight(),
        )
        if (payload.weather.enabled && payload.weather.tempText.isNotEmpty()) {
            Spacer(modifier = GlanceModifier.width(6.dp))
            Box(
                modifier = GlanceModifier
                    .background(WidgetColors.block)
                    .cornerRadius(99.dp)
                    .padding(horizontal = 7.dp, vertical = 2.dp),
            ) {
                val badgeText = if (compact) {
                    payload.weather.tempText
                } else {
                    "${payload.weather.tempText} ${payload.weather.condLabel}".trim()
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
private fun Widget2x2Content(payload: WidgetPayload) {
    val accent = WidgetColors.accent(payload.accentArgb)
    val accentSoft = WidgetColors.accentSoft(payload.accentArgb)
    val primaryCourse = payload.today.firstOrNull() ?: payload.tomorrow.firstOrNull()
    val isTomorrowFallback = payload.today.isEmpty() && payload.tomorrow.isNotEmpty()

    Column(
        modifier = GlanceModifier
            .fillMaxSize()
            .background(WidgetColors.surface)
            .cornerRadius(22.dp)
            .clickable(actionStartActivity<MainActivity>())
            .padding(12.dp),
    ) {
        WidgetHeader(
            title = payload.weekLabel,
            payload = payload,
            compact = true,
        )
        Spacer(modifier = GlanceModifier.height(8.dp))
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
                    text = "打开 AHPU Next 同步课表",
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
                        text = "好好休息一下",
                        style = TextStyle(
                            color = WidgetColors.textSecondary,
                            fontSize = 11.sp,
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
                    .padding(10.dp),
            ) {
                Box(
                    modifier = GlanceModifier
                        .background(accentSoft)
                        .cornerRadius(99.dp)
                        .padding(horizontal = 6.dp, vertical = 2.dp),
                ) {
                    Text(
                        text = if (isTomorrowFallback) {
                            "明天 · 第${primaryCourse.startNode}-${primaryCourse.endNode}节"
                        } else {
                            "第${primaryCourse.startNode}-${primaryCourse.endNode}节"
                        },
                        style = TextStyle(
                            color = accent,
                            fontSize = 10.sp,
                            fontWeight = FontWeight.Bold,
                        ),
                        maxLines = 1,
                    )
                }
                Spacer(modifier = GlanceModifier.height(6.dp))
                Text(
                    text = primaryCourse.name,
                    style = TextStyle(
                        color = WidgetColors.textPrimary,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Bold,
                    ),
                    maxLines = 2,
                )
                Spacer(modifier = GlanceModifier.height(4.dp))
                val meta = listOf(primaryCourse.timeRange, primaryCourse.room)
                    .filter { it.isNotEmpty() }
                    .joinToString(" · ")
                Text(
                    text = meta.ifEmpty { "地点待定" },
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

@Composable
private fun Widget4x2Content(payload: WidgetPayload) {
    Column(
        modifier = GlanceModifier
            .fillMaxSize()
            .background(WidgetColors.surface)
            .cornerRadius(22.dp)
            .clickable(actionStartActivity<MainActivity>())
            .padding(12.dp),
    ) {
        WidgetHeader(
            title = if (payload.prefs.dualColumn) {
                "${payload.weekLabel} · 今明课表"
            } else {
                "${payload.weekLabel} · ${payload.todayTitle}"
            },
            payload = payload,
        )
        Spacer(modifier = GlanceModifier.height(6.dp))
        if (payload.prefs.dualColumn) {
            Row(
                modifier = GlanceModifier
                    .fillMaxWidth()
                    .defaultWeight(),
            ) {
                DayCourseColumn(
                    title = payload.todayTitle,
                    courses = payload.today,
                    accentArgb = payload.accentArgb,
                    prefs = payload.prefs,
                    maxItems = 2,
                    compact = true,
                    highlight = true,
                    modifier = GlanceModifier.defaultWeight(),
                )
                Spacer(modifier = GlanceModifier.width(8.dp))
                DayCourseColumn(
                    title = payload.tomorrowTitle,
                    courses = payload.tomorrow,
                    accentArgb = payload.accentArgb,
                    prefs = payload.prefs,
                    maxItems = 2,
                    compact = true,
                    highlight = false,
                    modifier = GlanceModifier.defaultWeight(),
                )
            }
        } else {
            DayCourseColumn(
                title = payload.todayTitle,
                courses = payload.today,
                accentArgb = payload.accentArgb,
                prefs = payload.prefs,
                maxItems = 3,
                compact = false,
                highlight = true,
                modifier = GlanceModifier.fillMaxWidth().defaultWeight(),
            )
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
            .padding(14.dp),
    ) {
        WidgetHeader(
            title = "${payload.weekLabel} · 课表速览",
            payload = payload,
        )
        Spacer(modifier = GlanceModifier.height(8.dp))
        if (payload.prefs.dualColumn) {
            Row(
                modifier = GlanceModifier
                    .fillMaxWidth()
                    .defaultWeight(),
            ) {
                DayCourseColumn(
                    title = payload.todayTitle,
                    courses = payload.today,
                    accentArgb = payload.accentArgb,
                    prefs = payload.prefs,
                    maxItems = 5,
                    compact = false,
                    highlight = true,
                    modifier = GlanceModifier.defaultWeight(),
                )
                Spacer(modifier = GlanceModifier.width(8.dp))
                DayCourseColumn(
                    title = payload.tomorrowTitle,
                    courses = payload.tomorrow,
                    accentArgb = payload.accentArgb,
                    prefs = payload.prefs,
                    maxItems = 5,
                    compact = false,
                    highlight = false,
                    modifier = GlanceModifier.defaultWeight(),
                )
            }
        } else {
            DayCourseColumn(
                title = payload.todayTitle,
                courses = payload.today,
                accentArgb = payload.accentArgb,
                prefs = payload.prefs,
                maxItems = 6,
                compact = false,
                highlight = true,
                modifier = GlanceModifier.fillMaxWidth().defaultWeight(),
            )
        }
        WeatherTipStrip(payload.weather)
    }
}

@Composable
private fun DayCourseColumn(
    title: String,
    courses: List<WidgetCourse>,
    accentArgb: Long,
    prefs: WidgetPrefs,
    maxItems: Int,
    compact: Boolean,
    highlight: Boolean,
    modifier: GlanceModifier,
) {
    val accent = WidgetColors.accent(accentArgb)
    Column(
        modifier = modifier
            .fillMaxHeight()
            .background(WidgetColors.card)
            .cornerRadius(16.dp)
            .padding(horizontal = 9.dp, vertical = 8.dp),
    ) {
        Row(
            modifier = GlanceModifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = title,
                style = TextStyle(
                    color = if (highlight) accent else WidgetColors.textSecondary,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold,
                ),
                maxLines = 1,
                modifier = GlanceModifier.defaultWeight(),
            )
            if (prefs.showRemaining && courses.isNotEmpty()) {
                Text(
                    text = "${courses.size}节",
                    style = TextStyle(
                        color = WidgetColors.textSecondary,
                        fontSize = 10.sp,
                    ),
                    maxLines = 1,
                )
            }
        }
        Spacer(modifier = GlanceModifier.height(5.dp))
        if (courses.isEmpty()) {
            Text(
                text = "无课",
                style = TextStyle(
                    color = WidgetColors.textSecondary,
                    fontSize = 11.sp,
                ),
                maxLines = 1,
            )
        } else {
            val visible = courses.take(maxItems)
            visible.forEachIndexed { idx, course ->
                if (idx > 0) {
                    Spacer(modifier = GlanceModifier.height(if (compact) 4.dp else 5.dp))
                }
                Column(
                    modifier = GlanceModifier
                        .fillMaxWidth()
                        .background(WidgetColors.block)
                        .cornerRadius(10.dp)
                        .padding(horizontal = 7.dp, vertical = if (compact) 4.dp else 5.dp),
                ) {
                    Text(
                        text = course.name,
                        style = TextStyle(
                            color = WidgetColors.textPrimary,
                            fontSize = if (compact) 11.sp else 12.sp,
                            fontWeight = FontWeight.Bold,
                        ),
                        maxLines = 1,
                    )
                    val parts = ArrayList<String>(3)
                    if (prefs.showNodes) {
                        parts.add("${course.startNode}-${course.endNode}节")
                    }
                    if (prefs.showRoom && course.room.isNotEmpty()) {
                        parts.add(course.room)
                    }
                    if (prefs.showTeacher && !compact && course.teacher.isNotEmpty()) {
                        parts.add(course.teacher)
                    }
                    val sub = parts.joinToString(" · ")
                    if (sub.isNotEmpty()) {
                        Text(
                            text = sub,
                            style = TextStyle(
                                color = WidgetColors.textSecondary,
                                fontSize = 10.sp,
                            ),
                            maxLines = 1,
                        )
                    }
                }
            }
            if (courses.size > maxItems) {
                Spacer(modifier = GlanceModifier.height(3.dp))
                Text(
                    text = "还有 ${courses.size - maxItems} 门课…",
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
            .padding(14.dp),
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
                    if (idx > 0) Spacer(modifier = GlanceModifier.height(6.dp))
                    Row(
                        modifier = GlanceModifier
                            .fillMaxWidth()
                            .background(if (day.isToday) accentSoft else WidgetColors.card)
                            .cornerRadius(14.dp)
                            .padding(horizontal = 10.dp, vertical = 7.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = day.label,
                            style = TextStyle(
                                color = if (day.isToday) accent else WidgetColors.textPrimary,
                                fontSize = 11.sp,
                                fontWeight = FontWeight.Bold,
                            ),
                            maxLines = 1,
                            modifier = GlanceModifier.width(34.dp),
                        )
                        Spacer(modifier = GlanceModifier.width(6.dp))
                        val summary = if (day.courses.isEmpty()) {
                            "无课"
                        } else {
                            day.courses.take(3).joinToString(" · ") { c ->
                                "${c.startNode}-${c.endNode} ${c.name}"
                            }
                        }
                        Text(
                            text = summary,
                            style = TextStyle(
                                color = if (day.courses.isEmpty()) {
                                    WidgetColors.textSecondary
                                } else {
                                    WidgetColors.textPrimary
                                },
                                fontSize = 11.sp,
                            ),
                            maxLines = 2,
                            modifier = GlanceModifier.defaultWeight(),
                        )
                    }
                }
            }
        }
        WeatherTipStrip(payload.weather)
    }
}
