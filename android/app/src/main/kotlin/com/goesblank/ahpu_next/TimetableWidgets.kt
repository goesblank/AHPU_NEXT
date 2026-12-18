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
import java.util.Calendar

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

/** 按渲染当刻系统时钟与跨天校验动态计算出的小组件展示态。 */
private data class WidgetRuntimeState(
    val payload: WidgetPayload,
    val nowMinutes: Int,
    val todayDayOfWeek: Int,
    val isStaleCrossDay: Boolean,
    val todayTitle: String,
    val tomorrowTitle: String,
    val activeTodayExams: List<WidgetExam>,
    val activeTodayCourses: List<WidgetCourse>,
    val finishedTodayCount: Int,
    val effectiveTomorrow: List<WidgetCourse>,
    val tomorrowHasEarlyEight: Boolean,
    val effectiveWeather: WidgetWeather,
) {
    val allFinishedToday: Boolean
        get() = activeTodayCourses.isEmpty() && activeTodayExams.isEmpty()

    val showTomorrowFocus: Boolean
        get() = !isStaleCrossDay && allFinishedToday && effectiveTomorrow.isNotEmpty()
}

private fun resolveWidgetRuntimeState(payload: WidgetPayload): WidgetRuntimeState {
    val cal = Calendar.getInstance()
    val todayIso = WidgetRefreshScheduler.formatIsoDate(cal)
    val nowMin = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)
    val calDow = cal.get(Calendar.DAY_OF_WEEK)
    val todayDow = if (calDow == Calendar.SUNDAY) 7 else calDow - 1

    if (!payload.hasData) {
        return WidgetRuntimeState(
            payload = payload,
            nowMinutes = nowMin,
            todayDayOfWeek = todayDow,
            isStaleCrossDay = false,
            todayTitle = payload.todayTitle,
            tomorrowTitle = payload.tomorrowTitle,
            activeTodayExams = emptyList(),
            activeTodayCourses = emptyList(),
            finishedTodayCount = 0,
            effectiveTomorrow = emptyList(),
            tomorrowHasEarlyEight = false,
            effectiveWeather = payload.weather,
        )
    }

    val isSameDay = payload.payloadDate.isEmpty() || payload.payloadDate == todayIso
    val isNextDay = !isSameDay &&
        payload.tomorrowDate.isNotEmpty() &&
        payload.tomorrowDate == todayIso

    if (isSameDay) {
        val activeCourses = payload.today.filter { it.endMinutes <= 0 || it.endMinutes > nowMin }
        val activeExams = payload.todayExams.filter { it.endMinutes <= 0 || it.endMinutes > nowMin }
        return WidgetRuntimeState(
            payload = payload,
            nowMinutes = nowMin,
            todayDayOfWeek = todayDow,
            isStaleCrossDay = false,
            todayTitle = payload.todayTitle,
            tomorrowTitle = payload.tomorrowTitle,
            activeTodayExams = activeExams,
            activeTodayCourses = activeCourses,
            finishedTodayCount = (payload.today.size - activeCourses.size).coerceAtLeast(0),
            effectiveTomorrow = payload.tomorrow,
            tomorrowHasEarlyEight = payload.tomorrowHasEarlyEight,
            effectiveWeather = payload.weather,
        )
    }

    if (isNextDay) {
        // 刚好跨过零点（昨日 payloadDate，今日 == tomorrowDate）：无缝将昨日的 tomorrow 提升为今日课表
        val promotedToday = payload.tomorrow
        val activeCourses = promotedToday.filter { it.endMinutes <= 0 || it.endMinutes > nowMin }
        val derivedTomorrow = if (todayDow in 1..6) {
            payload.weekDays.firstOrNull { it.dayOfWeek == todayDow + 1 }?.courses.orEmpty()
        } else {
            emptyList()
        }
        return WidgetRuntimeState(
            payload = payload,
            nowMinutes = nowMin,
            todayDayOfWeek = todayDow,
            isStaleCrossDay = false,
            todayTitle = payload.tomorrowTitle.replace("明天", "今天"),
            tomorrowTitle = "明天",
            activeTodayExams = emptyList(),
            activeTodayCourses = activeCourses,
            finishedTodayCount = (promotedToday.size - activeCourses.size).coerceAtLeast(0),
            effectiveTomorrow = derivedTomorrow,
            tomorrowHasEarlyEight = derivedTomorrow.any { it.startNode == 1 },
            effectiveWeather = payload.weather.copy(tip = ""),
        )
    }

    // 跨天超过 1 天且未打开 App：明确标记过期，绝不把旧日期课程错当今天显示
    return WidgetRuntimeState(
        payload = payload,
        nowMinutes = nowMin,
        todayDayOfWeek = todayDow,
        isStaleCrossDay = true,
        todayTitle = "课表已跨天",
        tomorrowTitle = "明天",
        activeTodayExams = emptyList(),
        activeTodayCourses = emptyList(),
        finishedTodayCount = 0,
        effectiveTomorrow = emptyList(),
        tomorrowHasEarlyEight = false,
        effectiveWeather = payload.weather.copy(tip = ""),
    )
}

private fun isCourseOngoing(course: WidgetCourse, nowMinutes: Int): Boolean {
    return course.startMinutes > 0 &&
        course.endMinutes > course.startMinutes &&
        nowMinutes in course.startMinutes until course.endMinutes
}

/** 2×2 当前 / 下一节课紧凑小组件。 */
class TimetableWidget2x2 : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val payload = WidgetStore.load(context)
        WidgetRefreshScheduler.scheduleNextRefresh(context, payload)
        val runtime = resolveWidgetRuntimeState(payload)
        provideContent {
            Widget2x2Content(runtime)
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
        WidgetRefreshScheduler.scheduleNextRefresh(context, payload)
        val runtime = resolveWidgetRuntimeState(payload)
        provideContent {
            Widget4x2Content(runtime)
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
        WidgetRefreshScheduler.scheduleNextRefresh(context, payload)
        val runtime = resolveWidgetRuntimeState(payload)
        provideContent {
            Widget4x4Content(runtime)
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
        WidgetRefreshScheduler.scheduleNextRefresh(context, payload)
        val runtime = resolveWidgetRuntimeState(payload)
        provideContent {
            Widget4x6Content(runtime)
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
    isOngoing: Boolean = false,
): String {
    val parts = ArrayList<String>(5)
    if (isOngoing) {
        parts.add("上课中")
    }
    if (prefs.showNodes) {
        parts.add("${course.startNode}-${course.endNode}节")
    }
    val timeText = if (compact) {
        if (course.timeRange.isNotEmpty()) course.timeRange else course.startTime
    } else {
        course.timeRange.ifEmpty { course.startTime }
    }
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
    weather: WidgetWeather,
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
        if (weather.enabled && weather.tempText.isNotEmpty()) {
            Spacer(modifier = GlanceModifier.width(4.dp))
            Box(
                modifier = GlanceModifier
                    .background(WidgetColors.card)
                    .cornerRadius(99.dp)
                    .padding(horizontal = 6.dp, vertical = 2.dp),
            ) {
                val badgeText = if (compact) {
                    weather.tempText
                } else {
                    "${weather.condLabel} ${weather.tempText}".trim()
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
    isOngoing: Boolean = false,
    accentArgb: Long = 0xFF0082EF,
) {
    Row(
        modifier = GlanceModifier
            .fillMaxWidth()
            .background(if (isOngoing) WidgetColors.accentSoft(accentArgb) else WidgetColors.card)
            .cornerRadius(if (compact) 9.dp else 11.dp)
            .padding(horizontal = if (compact) 6.dp else 8.dp, vertical = if (compact) 4.dp else 5.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = GlanceModifier
                .width(3.dp)
                .height(if (compact) 24.dp else 28.dp)
                .background(
                    if (isOngoing) WidgetColors.accent(accentArgb) else WidgetColors.courseBar(course.colorIndex),
                )
                .cornerRadius(99.dp),
        ) {}
        Spacer(modifier = GlanceModifier.width(if (compact) 6.dp else 7.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
            Text(
                text = if (course.isEndingCourse) "${course.name} · 结课" else course.name,
                style = TextStyle(
                    color = WidgetColors.textPrimary,
                    fontSize = if (compact) 11.sp else 12.sp,
                    fontWeight = FontWeight.Bold,
                ),
                maxLines = 1,
            )
            val sub = formatCourseMeta(course, prefs, compact = compact, isOngoing = isOngoing)
            if (sub.isNotEmpty()) {
                Text(
                    text = sub,
                    style = TextStyle(
                        color = if (isOngoing) WidgetColors.accent(accentArgb) else WidgetColors.textSecondary,
                        fontSize = if (compact) 9.5.sp else 10.sp,
                    ),
                    maxLines = 1,
                )
            }
        }
    }
}

@Composable
private fun Widget2x2Content(runtime: WidgetRuntimeState) {
    val payload = runtime.payload
    val accent = WidgetColors.accent(payload.accentArgb)
    val accentSoft = WidgetColors.accentSoft(payload.accentArgb)
    val activeExam = runtime.activeTodayExams.firstOrNull()
    val primaryCourse = runtime.activeTodayCourses.firstOrNull()
        ?: runtime.effectiveTomorrow.firstOrNull()
    val isTomorrowFallback = runtime.activeTodayCourses.isEmpty() && runtime.effectiveTomorrow.isNotEmpty()
    val nextCourse = when {
        runtime.activeTodayCourses.size >= 2 -> runtime.activeTodayCourses[1]
        isTomorrowFallback && runtime.effectiveTomorrow.size >= 2 -> runtime.effectiveTomorrow[1]
        else -> null
    }
    val ongoing = primaryCourse != null && !isTomorrowFallback && isCourseOngoing(primaryCourse, runtime.nowMinutes)

    val headerTitle = when {
        runtime.isStaleCrossDay -> "课表已跨天"
        runtime.showTomorrowFocus -> if (runtime.finishedTodayCount > 0) "今日已上完" else "明日课表"
        payload.prefs.showRemaining && runtime.activeTodayCourses.isNotEmpty() ->
            "${payload.weekLabel} · 剩${runtime.activeTodayCourses.size}节"
        else -> payload.weekLabel
    }

    Column(
        modifier = GlanceModifier
            .fillMaxSize()
            .background(WidgetColors.surface)
            .cornerRadius(22.dp)
            .clickable(actionStartActivity<MainActivity>())
            .padding(11.dp),
    ) {
        WidgetHeader(
            title = headerTitle,
            weather = runtime.effectiveWeather,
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
        } else if (runtime.isStaleCrossDay) {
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
                    text = "课表数据已跨天\n点击打开同步今日",
                    style = TextStyle(
                        color = WidgetColors.textSecondary,
                        fontSize = 11.sp,
                    ),
                    maxLines = 2,
                )
            }
        } else if (activeExam != null) {
            Column(
                modifier = GlanceModifier
                    .fillMaxWidth()
                    .defaultWeight()
                    .background(WidgetColors.severeAlertBg)
                    .cornerRadius(14.dp)
                    .padding(9.dp),
            ) {
                Text(
                    text = "今日考试",
                    style = TextStyle(
                        color = WidgetColors.severeAlertText,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold,
                    ),
                    maxLines = 1,
                )
                Spacer(modifier = GlanceModifier.height(4.dp))
                Text(
                    text = activeExam.courseName,
                    style = TextStyle(
                        color = WidgetColors.textPrimary,
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.Bold,
                    ),
                    maxLines = 2,
                )
                Spacer(modifier = GlanceModifier.height(3.dp))
                val examMeta = listOfNotNull(
                    activeExam.timeRange.takeIf { it.isNotEmpty() },
                    activeExam.room.takeIf { it.isNotEmpty() },
                    activeExam.seat.takeIf { it.isNotEmpty() }?.let { "${it}号座" },
                ).joinToString(" · ")
                Text(
                    text = examMeta.ifEmpty { "请核对考场信息" },
                    style = TextStyle(
                        color = WidgetColors.textSecondary,
                        fontSize = 10.sp,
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
                        text = if (runtime.finishedTodayCount > 0) "今日已上完" else "今明均无课",
                        style = TextStyle(
                            color = WidgetColors.textPrimary,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Bold,
                        ),
                        maxLines = 1,
                    )
                    Spacer(modifier = GlanceModifier.height(2.dp))
                    val subMsg = if (payload.nextDayCourses.isNotEmpty() && payload.nextDayTitle.isNotEmpty()) {
                        "${payload.nextDayTitle} · ${payload.nextDayCourses.first().name}"
                    } else {
                        "享受自由时光"
                    }
                    Text(
                        text = subMsg,
                        style = TextStyle(
                            color = WidgetColors.textSecondary,
                            fontSize = 10.sp,
                        ),
                        maxLines = 2,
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
                            .background(
                                if (ongoing) accent else WidgetColors.courseBar(primaryCourse.colorIndex),
                            )
                            .cornerRadius(99.dp),
                    ) {}
                    Spacer(modifier = GlanceModifier.width(5.dp))
                    Box(
                        modifier = GlanceModifier
                            .background(
                                if (isTomorrowFallback && runtime.tomorrowHasEarlyEight) {
                                    WidgetColors.weatherAlertBg
                                } else {
                                    accentSoft
                                },
                            )
                            .cornerRadius(99.dp)
                            .padding(horizontal = 6.dp, vertical = 1.dp),
                    ) {
                        val badge = when {
                            ongoing -> "上课中"
                            isTomorrowFallback && runtime.tomorrowHasEarlyEight -> "明日早八 08:00"
                            isTomorrowFallback -> "明天 ${primaryCourse.startNode}-${primaryCourse.endNode}节"
                            payload.prefs.showNodes -> "${primaryCourse.startNode}-${primaryCourse.endNode}节"
                            else -> primaryCourse.startTime.ifEmpty { "下一节" }
                        }
                        Text(
                            text = badge,
                            style = TextStyle(
                                color = if (isTomorrowFallback && runtime.tomorrowHasEarlyEight) {
                                    WidgetColors.weatherAlertText
                                } else {
                                    accent
                                },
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
                val timeLabel = primaryCourse.timeRange.ifEmpty { primaryCourse.startTime }
                if (timeLabel.isNotEmpty()) metaParts.add(timeLabel)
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
private fun Widget4x2Content(runtime: WidgetRuntimeState) {
    val payload = runtime.payload
    Column(
        modifier = GlanceModifier
            .fillMaxSize()
            .background(WidgetColors.surface)
            .cornerRadius(22.dp)
            .clickable(actionStartActivity<MainActivity>())
            .padding(horizontal = 11.dp, vertical = 10.dp),
    ) {
        if (runtime.isStaleCrossDay) {
            WidgetHeader(
                title = "${payload.weekLabel} · 课表已跨天",
                weather = runtime.effectiveWeather,
            )
            Spacer(modifier = GlanceModifier.height(6.dp))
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
                    text = "已跨过新的一天，点击打开 AHPU Next 同步今日最新课表",
                    style = TextStyle(
                        color = WidgetColors.textSecondary,
                        fontSize = 11.sp,
                    ),
                    maxLines = 2,
                )
            }
        } else if (payload.prefs.dualColumn && !runtime.showTomorrowFocus) {
            val todayWeather = if (runtime.effectiveWeather.enabled && runtime.effectiveWeather.tempText.isNotEmpty()) {
                "${runtime.effectiveWeather.condLabel} ${runtime.effectiveWeather.tempText}".trim()
            } else {
                ""
            }
            val tomorrowWeather = if (runtime.effectiveWeather.enabled) {
                runtime.effectiveWeather.tomorrowText
            } else {
                ""
            }
            Row(
                modifier = GlanceModifier.fillMaxSize(),
            ) {
                CompactDayColumn(
                    title = runtime.todayTitle,
                    badge = todayWeather.ifEmpty {
                        if (payload.prefs.showRemaining && runtime.activeTodayCourses.isNotEmpty()) {
                            "剩${runtime.activeTodayCourses.size}节"
                        } else {
                            ""
                        }
                    },
                    courses = runtime.activeTodayCourses,
                    emptyText = if (runtime.finishedTodayCount > 0) "今日已上完" else "无课安排",
                    accentArgb = payload.accentArgb,
                    prefs = payload.prefs,
                    nowMinutes = runtime.nowMinutes,
                    checkOngoing = true,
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
                    title = runtime.tomorrowTitle,
                    badge = if (runtime.tomorrowHasEarlyEight) {
                        "明日早八"
                    } else {
                        tomorrowWeather.ifEmpty {
                            if (payload.prefs.showRemaining && runtime.effectiveTomorrow.isNotEmpty()) {
                                "${runtime.effectiveTomorrow.size}节"
                            } else {
                                ""
                            }
                        }
                    },
                    courses = runtime.effectiveTomorrow,
                    emptyText = "无课安排",
                    accentArgb = payload.accentArgb,
                    prefs = payload.prefs,
                    nowMinutes = runtime.nowMinutes,
                    checkOngoing = false,
                    maxItems = 2,
                    highlight = false,
                    modifier = GlanceModifier.defaultWeight(),
                )
            }
        } else {
            val showTomorrow = runtime.showTomorrowFocus
            val title = if (showTomorrow) {
                val earlySuffix = if (runtime.tomorrowHasEarlyEight) " · 明日早八" else ""
                val prefix = if (runtime.finishedTodayCount > 0) "今日已上完 · " else ""
                "$prefix${runtime.tomorrowTitle}$earlySuffix"
            } else {
                "${payload.weekLabel} · ${runtime.todayTitle}"
            }
            val listToShow = if (showTomorrow) runtime.effectiveTomorrow else runtime.activeTodayCourses

            WidgetHeader(
                title = title,
                weather = runtime.effectiveWeather,
            )
            Spacer(modifier = GlanceModifier.height(6.dp))
            if (listToShow.isEmpty()) {
                Box(
                    modifier = GlanceModifier
                        .fillMaxWidth()
                        .defaultWeight()
                        .background(WidgetColors.card)
                        .cornerRadius(12.dp)
                        .padding(horizontal = 10.dp),
                    contentAlignment = Alignment.CenterStart,
                ) {
                    val emptyMsg = when {
                        payload.nextDayCourses.isNotEmpty() && payload.nextDayTitle.isNotEmpty() ->
                            "今日无剩余课程 · ${payload.nextDayTitle}共 ${payload.nextDayCourses.size} 节（首节 ${payload.nextDayCourses.first().name}）"
                        runtime.finishedTodayCount > 0 -> "今日课程已全部结束，明天无课，好好休息"
                        else -> "今天没有安排课程，好好休息"
                    }
                    Text(
                        text = emptyMsg,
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
                    listToShow.take(3).forEachIndexed { idx, course ->
                        if (idx > 0) Spacer(modifier = GlanceModifier.height(4.dp))
                        CourseRowCard(
                            course = course,
                            prefs = payload.prefs,
                            compact = true,
                            isOngoing = !showTomorrow && isCourseOngoing(course, runtime.nowMinutes),
                            accentArgb = payload.accentArgb,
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
    emptyText: String,
    accentArgb: Long,
    prefs: WidgetPrefs,
    nowMinutes: Int,
    checkOngoing: Boolean,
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
                        color = if (badge.contains("早八")) {
                            WidgetColors.weatherAlertText
                        } else {
                            WidgetColors.textSecondary
                        },
                        fontSize = 9.5.sp,
                        fontWeight = if (badge.contains("早八")) FontWeight.Bold else FontWeight.Normal,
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
                    text = emptyText,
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
                    isOngoing = checkOngoing && isCourseOngoing(course, nowMinutes),
                    accentArgb = accentArgb,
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
private fun Widget4x4Content(runtime: WidgetRuntimeState) {
    val payload = runtime.payload
    val showTomorrow = runtime.showTomorrowFocus

    Column(
        modifier = GlanceModifier
            .fillMaxSize()
            .background(WidgetColors.surface)
            .cornerRadius(24.dp)
            .clickable(actionStartActivity<MainActivity>())
            .padding(13.dp),
    ) {
        val headerTitle = when {
            runtime.isStaleCrossDay -> "${payload.weekLabel} · 课表已跨天"
            showTomorrow -> {
                val earlySuffix = if (runtime.tomorrowHasEarlyEight) " · 明日早八" else ""
                val prefix = if (runtime.finishedTodayCount > 0) "今日已上完 · " else ""
                "${prefix}明日课表${earlySuffix}"
            }
            payload.prefs.dualColumn -> "${payload.weekLabel} · 今明课表"
            else -> "${payload.weekLabel} · ${runtime.todayTitle}"
        }
        WidgetHeader(
            title = headerTitle,
            weather = runtime.effectiveWeather,
        )
        Spacer(modifier = GlanceModifier.height(8.dp))

        if (runtime.isStaleCrossDay) {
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
                    text = "课表数据已跨天\n点击打开 AHPU Next 自动刷新今日课程",
                    style = TextStyle(
                        color = WidgetColors.textSecondary,
                        fontSize = 12.sp,
                    ),
                )
            }
        } else if (payload.prefs.dualColumn && !showTomorrow) {
            Row(
                modifier = GlanceModifier
                    .fillMaxWidth()
                    .defaultWeight(),
            ) {
                CompactDayColumn(
                    title = runtime.todayTitle,
                    badge = if (payload.prefs.showRemaining && runtime.activeTodayCourses.isNotEmpty()) {
                        "剩${runtime.activeTodayCourses.size}节"
                    } else {
                        ""
                    },
                    courses = runtime.activeTodayCourses,
                    emptyText = if (runtime.finishedTodayCount > 0) "今日已上完" else "无课安排",
                    accentArgb = payload.accentArgb,
                    prefs = payload.prefs,
                    nowMinutes = runtime.nowMinutes,
                    checkOngoing = true,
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
                    title = runtime.tomorrowTitle,
                    badge = if (runtime.tomorrowHasEarlyEight) {
                        "明日早八"
                    } else if (payload.prefs.showRemaining && runtime.effectiveTomorrow.isNotEmpty()) {
                        "${runtime.effectiveTomorrow.size}节"
                    } else {
                        ""
                    },
                    courses = runtime.effectiveTomorrow,
                    emptyText = "无课安排",
                    accentArgb = payload.accentArgb,
                    prefs = payload.prefs,
                    nowMinutes = runtime.nowMinutes,
                    checkOngoing = false,
                    maxItems = 5,
                    highlight = false,
                    modifier = GlanceModifier.defaultWeight(),
                )
            }
        } else {
            val targetCourses = if (showTomorrow) runtime.effectiveTomorrow else runtime.activeTodayCourses
            Column(
                modifier = GlanceModifier
                    .fillMaxWidth()
                    .defaultWeight(),
            ) {
                if (targetCourses.isEmpty()) {
                    Box(
                        modifier = GlanceModifier
                            .fillMaxWidth()
                            .defaultWeight()
                            .background(WidgetColors.card)
                            .cornerRadius(14.dp)
                            .padding(12.dp),
                        contentAlignment = Alignment.CenterStart,
                    ) {
                        val msg = if (runtime.finishedTodayCount > 0) {
                            "今日课程已全部结束，明天无课，好好休息"
                        } else {
                            "今日无课，可提前预习或休息"
                        }
                        Text(
                            text = msg,
                            style = TextStyle(
                                color = WidgetColors.textSecondary,
                                fontSize = 12.sp,
                            ),
                        )
                    }
                } else {
                    targetCourses.take(5).forEachIndexed { idx, course ->
                        if (idx > 0) Spacer(modifier = GlanceModifier.height(5.dp))
                        CourseRowCard(
                            course = course,
                            prefs = payload.prefs,
                            compact = false,
                            isOngoing = !showTomorrow && isCourseOngoing(course, runtime.nowMinutes),
                            accentArgb = payload.accentArgb,
                        )
                    }
                    if (targetCourses.size > 5) {
                        Spacer(modifier = GlanceModifier.height(4.dp))
                        Text(
                            text = "还有 ${targetCourses.size - 5} 门课…",
                            style = TextStyle(
                                color = WidgetColors.textSecondary,
                                fontSize = 10.sp,
                            ),
                            maxLines = 1,
                        )
                    }
                }
                if (!showTomorrow && runtime.effectiveTomorrow.isNotEmpty()) {
                    Spacer(modifier = GlanceModifier.height(6.dp))
                    Box(
                        modifier = GlanceModifier
                            .fillMaxWidth()
                            .background(WidgetColors.block)
                            .cornerRadius(10.dp)
                            .padding(horizontal = 9.dp, vertical = 5.dp),
                    ) {
                        val first = runtime.effectiveTomorrow.first()
                        val earlyHint = if (runtime.tomorrowHasEarlyEight) "（含早八）" else ""
                        Text(
                            text = "明日预告$earlyHint · 共 ${runtime.effectiveTomorrow.size} 节 · 首节 ${first.startTime} ${first.name}",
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
        WeatherTipStrip(runtime.effectiveWeather)
    }
}

@Composable
private fun Widget4x6Content(runtime: WidgetRuntimeState) {
    val payload = runtime.payload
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
            title = if (runtime.isStaleCrossDay) {
                "${payload.weekLabel} · 课表已跨天"
            } else {
                "${payload.weekLabel} · 本周课表"
            },
            weather = runtime.effectiveWeather,
        )
        Spacer(modifier = GlanceModifier.height(8.dp))
        if (daysToShow.isEmpty() || runtime.isStaleCrossDay) {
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
                    text = if (runtime.isStaleCrossDay) {
                        "课表数据已跨天 · 点击打开 AHPU Next 同步本周最新课表"
                    } else {
                        "打开 AHPU Next 同步本学期课表"
                    },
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
                    val highlightToday = day.dayOfWeek == runtime.todayDayOfWeek
                    Row(
                        modifier = GlanceModifier
                            .fillMaxWidth()
                            .defaultWeight()
                            .background(if (highlightToday) accentSoft else WidgetColors.card)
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
                                    color = if (highlightToday) accent else WidgetColors.textPrimary,
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.Bold,
                                ),
                                maxLines = 1,
                            )
                            if (payload.prefs.showRemaining && day.courses.isNotEmpty()) {
                                Text(
                                    text = "${day.courses.size}节",
                                    style = TextStyle(
                                        color = if (highlightToday) accent else WidgetColors.textSecondary,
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
        WeatherTipStrip(runtime.effectiveWeather)
    }
}
