package com.goesblank.ahpu_next

import android.content.Context
import android.graphics.Bitmap
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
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
import androidx.glance.layout.ContentScale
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
import androidx.glance.text.TextAlign
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider as GlanceColorProvider
import java.util.Calendar

/** 动态小组件主题与通透材质色板（实时响应 跟随系统/浅色/深色、不透明度、课表配色与皮肤壁纸同步）。 */
private class WidgetPalette(
    private val themeMode: String,
    opacity: Float,
    accentArgb: Long,
    paletteArgbs: List<Long>,
    syncPalette: Boolean,
    pureBlackDark: Boolean = false,
    hasSkinBg: Boolean = false,
    skinScrimAlpha: Float = 0.14f,
) {
    private val op = opacity.coerceIn(0.40f, 1.0f)
    private val surfaceDayOp = if (hasSkinBg) (op * 0.24f).coerceIn(0.10f, 0.36f) else op
    private val surfaceNightOp = if (hasSkinBg) (op * 0.50f).coerceIn(0.28f, 0.65f) else op
    private val tileOp = if (hasSkinBg) (op * 0.84f).coerceIn(0.62f, 0.90f) else (op * 0.94f).coerceIn(0.48f, 1.0f)
    private val subOp = if (hasSkinBg) (op * 0.78f).coerceIn(0.56f, 0.86f) else (op * 0.90f).coerceIn(0.46f, 1.0f)
    private val accentColor = if ((accentArgb and 0xFF000000L) == 0L) {
        Color(0xFF0082EF)
    } else {
        Color(accentArgb.toInt())
    }

    private val defaultBars: List<Color> = listOf(
        Color(0xFF0082EF),
        Color(0xFF10B981),
        Color(0xFFF59E0B),
        Color(0xFF8B5CF6),
        Color(0xFFEC4899),
        Color(0xFF06B6D4),
        Color(0xFFEF4444),
        Color(0xFF6366F1),
    )

    private val activeBars: List<Color> = if (syncPalette && paletteArgbs.isNotEmpty()) {
        paletteArgbs.map { Color(it.toInt()) }
    } else {
        defaultBars
    }

    private fun pair(day: Color, night: Color): GlanceColorProvider = when (themeMode) {
        WidgetPrefs.THEME_LIGHT -> ColorProvider(day = day, night = day)
        WidgetPrefs.THEME_DARK -> ColorProvider(day = night, night = night)
        else -> ColorProvider(day = day, night = night)
    }

    val surface: GlanceColorProvider = pair(
        day = Color(0xFFFFFFFF).copy(alpha = surfaceDayOp),
        night = Color(if (pureBlackDark) 0xFF000000 else 0xFF161B26).copy(alpha = surfaceNightOp),
    )
    val skinScrim: GlanceColorProvider = pair(
        day = Color(0xFFFFFFFF).copy(alpha = skinScrimAlpha.coerceIn(0.0f, 0.55f)),
        night = Color(if (pureBlackDark) 0xFF000000 else 0xFF0E131D).copy(
            alpha = (skinScrimAlpha + 0.36f).coerceIn(0.32f, 0.78f),
        ),
    )
    val tile: GlanceColorProvider = pair(
        day = Color(0xFFF2F5FC).copy(alpha = tileOp),
        night = Color(if (pureBlackDark) 0xFF101216 else 0xFF212838).copy(alpha = tileOp),
    )
    val subTile: GlanceColorProvider = pair(
        day = Color(0xFFE9EEFB).copy(alpha = subOp),
        night = Color(if (pureBlackDark) 0xFF1A1D23 else 0xFF293246).copy(alpha = subOp),
    )
    val badgeBg: GlanceColorProvider = pair(
        day = Color(0xFFFFFFFF).copy(alpha = (op + 0.06f).coerceAtMost(1.0f)),
        night = Color(if (pureBlackDark) 0xFF252932 else 0xFF2B3548).copy(alpha = (op + 0.06f).coerceAtMost(1.0f)),
    )
    private val alphaScale = op.coerceIn(0.45f, 1.0f)
    val divider: GlanceColorProvider = pair(
        day = Color(0xFFE3E8F3).copy(alpha = alphaScale),
        night = Color(0xFF2E374B).copy(alpha = alphaScale),
    )
    val textPrimary: GlanceColorProvider = pair(
        day = Color(0xFF141B2B),
        night = Color(0xFFF3F6FC),
    )
    val textSecondary: GlanceColorProvider = pair(
        day = Color(0xFF5D677A),
        night = Color(0xFF9BA8BE),
    )
    val accent: GlanceColorProvider = ColorProvider(day = accentColor, night = accentColor)
    val onAccent: GlanceColorProvider = ColorProvider(day = Color.White, night = Color.White)
    val accentSoft: GlanceColorProvider = pair(
        day = accentColor.copy(alpha = (0.13f * alphaScale).coerceIn(0.08f, 0.2f)),
        night = accentColor.copy(alpha = (0.25f * alphaScale).coerceIn(0.14f, 0.3f)),
    )
    val warnBg: GlanceColorProvider = pair(
        day = Color(0xFFFFF3E4).copy(alpha = alphaScale),
        night = Color(0xFF3A2918).copy(alpha = alphaScale),
    )
    val warnFg: GlanceColorProvider = pair(
        day = Color(0xFFB55D00),
        night = Color(0xFFFFC17A),
    )
    val dangerBg: GlanceColorProvider = pair(
        day = Color(0xFFFFEBEB).copy(alpha = alphaScale),
        night = Color(0xFF3B1E24).copy(alpha = alphaScale),
    )
    val dangerFg: GlanceColorProvider = pair(
        day = Color(0xFFC23030),
        night = Color(0xFFFF9696),
    )

    fun courseBar(index: Int): GlanceColorProvider {
        val c = activeBars[(index and 0x7FFFFFFF) % activeBars.size]
        return ColorProvider(day = c, night = c)
    }

    fun courseSoftBg(index: Int): GlanceColorProvider {
        val c = activeBars[(index and 0x7FFFFFFF) % activeBars.size]
        return pair(
            day = c.copy(alpha = (0.15f * alphaScale).coerceIn(0.08f, 0.22f)),
            night = c.copy(alpha = (0.24f * alphaScale).coerceIn(0.12f, 0.30f)),
        )
    }
}

/** 按渲染当刻系统时钟与跨天校验动态计算出的小组件展示态。 */
private data class WidgetRuntimeState(
    val payload: WidgetPayload,
    val palette: WidgetPalette,
    val nowMinutes: Int,
    val todayDayOfWeek: Int,
    val isStaleCrossDay: Boolean,
    val isStaleWeek: Boolean = false,
    val effectiveNextDayTitle: String = "",
    val effectiveNextDayCourses: List<WidgetCourse> = emptyList(),
    val todayShortTitle: String,
    val todayDualHeader: String,
    val tomorrowDualHeader: String,
    val activeTodayExams: List<WidgetExam>,
    val effectiveTomorrowExams: List<WidgetExam>,
    val upcomingExams: List<WidgetExam>,
    val activeTodayCourses: List<WidgetCourse>,
    val finishedTodayCount: Int,
    val effectiveTomorrow: List<WidgetCourse>,
    val tomorrowHasEarlyEight: Boolean,
    val effectiveWeather: WidgetWeather,
) {
    val allFinishedToday: Boolean
        get() = activeTodayCourses.isEmpty() && activeTodayExams.isEmpty()

    val showTomorrowFocus: Boolean
        get() = !isStaleCrossDay &&
            payload.prefs.showTomorrow &&
            allFinishedToday &&
            (effectiveTomorrow.isNotEmpty() || effectiveTomorrowExams.isNotEmpty())
}

private fun resolveWidgetRuntimeState(
    payload: WidgetPayload,
    hasSkinBg: Boolean = false,
): WidgetRuntimeState {
    val cal = Calendar.getInstance()
    val todayIso = WidgetRefreshScheduler.formatIsoDate(cal)
    val nowMin = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)
    val calDow = cal.get(Calendar.DAY_OF_WEEK)
    val todayDow = if (calDow == Calendar.SUNDAY) 7 else calDow - 1

    val palette = WidgetPalette(
        themeMode = payload.prefs.themeMode,
        opacity = payload.prefs.opacity,
        accentArgb = payload.accentArgb,
        paletteArgbs = payload.paletteArgbs,
        syncPalette = payload.prefs.syncPalette,
        pureBlackDark = payload.prefs.pureBlackDark,
        hasSkinBg = hasSkinBg,
        skinScrimAlpha = payload.skin.scrimAlpha,
    )
    val baseWeather = if (payload.prefs.showWeather) {
        payload.weather
    } else {
        payload.weather.copy(enabled = false, tip = "")
    }

    val defaultTodayDual = if (payload.todayCompactDate.isNotEmpty()) {
        "今天 ${payload.todayCompactDate}"
    } else {
        payload.todayTitle.split(" ").take(2).joinToString(" ")
    }
    val defaultTomorrowDual = if (payload.tomorrowCompactDate.isNotEmpty()) {
        "明天 ${payload.tomorrowCompactDate}"
    } else {
        payload.tomorrowTitle.split(" ").take(2).joinToString(" ")
    }

    if (!payload.hasData) {
        return WidgetRuntimeState(
            payload = payload,
            palette = palette,
            nowMinutes = nowMin,
            todayDayOfWeek = todayDow,
            isStaleCrossDay = false,
            todayShortTitle = payload.todayShortTitle,
            todayDualHeader = defaultTodayDual,
            tomorrowDualHeader = defaultTomorrowDual,
            activeTodayExams = emptyList(),
            effectiveTomorrowExams = emptyList(),
            upcomingExams = emptyList(),
            activeTodayCourses = emptyList(),
            finishedTodayCount = 0,
            effectiveTomorrow = emptyList(),
            tomorrowHasEarlyEight = false,
            effectiveWeather = baseWeather,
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
            palette = palette,
            nowMinutes = nowMin,
            todayDayOfWeek = todayDow,
            isStaleCrossDay = false,
            todayShortTitle = payload.todayShortTitle.ifEmpty { payload.todayTitle },
            todayDualHeader = defaultTodayDual,
            tomorrowDualHeader = defaultTomorrowDual,
            effectiveNextDayTitle = payload.nextDayTitle,
            effectiveNextDayCourses = payload.nextDayCourses,
            activeTodayExams = activeExams,
            effectiveTomorrowExams = payload.tomorrowExams,
            upcomingExams = payload.upcomingExams,
            activeTodayCourses = activeCourses,
            finishedTodayCount = (payload.today.size - activeCourses.size).coerceAtLeast(0),
            effectiveTomorrow = payload.tomorrow,
            tomorrowHasEarlyEight = payload.tomorrowHasEarlyEight,
            effectiveWeather = baseWeather,
        )
    }

    if (isNextDay) {
        val promotedToday = payload.tomorrow
        val activeCourses = promotedToday.filter { it.endMinutes <= 0 || it.endMinutes > nowMin }
        val promotedTodayExams = payload.tomorrowExams.filter { it.endMinutes <= 0 || it.endMinutes > nowMin }
        // 若今天是周一，说明 payloadDate 是上周日，weekDays/weekLabel 均属于上一周
        val isNewWeekFromSunday = todayDow == 1
        val nextDaySlot = if (!isNewWeekFromSunday && todayDow in 2..6) {
            payload.weekDays.firstOrNull { it.dayOfWeek == todayDow + 1 }
        } else {
            null
        }
        val derivedTomorrow = nextDaySlot?.courses.orEmpty()
        val derivedTomorrowExams = nextDaySlot?.exams.orEmpty()
        val shiftedUpcoming = payload.upcomingExams.mapNotNull { ex ->
            val nextLeft = ex.daysLeft - 1
            if (nextLeft < 0) null else ex.copy(daysLeft = nextLeft)
        }
        return WidgetRuntimeState(
            payload = payload,
            palette = palette,
            nowMinutes = nowMin,
            todayDayOfWeek = todayDow,
            isStaleCrossDay = false,
            isStaleWeek = isNewWeekFromSunday,
            effectiveNextDayTitle = "",
            effectiveNextDayCourses = emptyList(),
            todayShortTitle = payload.tomorrowShortTitle.ifEmpty { "今天" },
            todayDualHeader = if (payload.tomorrowCompactDate.isNotEmpty()) {
                "今天 ${payload.tomorrowCompactDate}"
            } else {
                "今天"
            },
            tomorrowDualHeader = "明天",
            activeTodayExams = promotedTodayExams,
            effectiveTomorrowExams = derivedTomorrowExams,
            upcomingExams = shiftedUpcoming,
            activeTodayCourses = activeCourses,
            finishedTodayCount = (promotedToday.size - activeCourses.size).coerceAtLeast(0),
            effectiveTomorrow = derivedTomorrow,
            tomorrowHasEarlyEight = derivedTomorrow.any { it.startNode == 1 },
            effectiveWeather = baseWeather.copy(
                enabled = false,
                tempText = "",
                condLabel = "",
                tomorrowText = "",
                tip = "",
            ),
        )
    }

    return WidgetRuntimeState(
        payload = payload,
        palette = palette,
        nowMinutes = nowMin,
        todayDayOfWeek = todayDow,
        isStaleCrossDay = true,
        isStaleWeek = true,
        effectiveNextDayTitle = "",
        effectiveNextDayCourses = emptyList(),
        todayShortTitle = "课表已跨天",
        todayDualHeader = "课表已跨天",
        tomorrowDualHeader = "明天",
        activeTodayExams = emptyList(),
        effectiveTomorrowExams = emptyList(),
        upcomingExams = emptyList(),
        activeTodayCourses = emptyList(),
        finishedTodayCount = 0,
        effectiveTomorrow = emptyList(),
        tomorrowHasEarlyEight = false,
        effectiveWeather = baseWeather.copy(
            enabled = false,
            tempText = "",
            condLabel = "",
            tomorrowText = "",
            tip = "",
        ),
    )
}

private fun isCourseOngoing(course: WidgetCourse, nowMinutes: Int): Boolean {
    return course.startMinutes > 0 &&
        course.endMinutes > course.startMinutes &&
        nowMinutes in course.startMinutes until course.endMinutes
}

private fun isExamOngoing(exam: WidgetExam, nowMinutes: Int): Boolean {
    return exam.startMinutes > 0 &&
        exam.endMinutes > exam.startMinutes &&
        nowMinutes in exam.startMinutes until exam.endMinutes
}

private fun buildExamMeta(exam: WidgetExam): String {
    return listOfNotNull(
        exam.timeRange.takeIf { it.isNotEmpty() },
        exam.room.takeIf { it.isNotEmpty() },
        exam.seat.takeIf { it.isNotEmpty() }?.let { if (it.contains("座")) it else "${it}号座" },
    ).joinToString(" · ")
}

/** 桌面小组件全覆盖皮肤底图 + 明暗自适应遮罩 + 右下角角色小贴纸统一容器。 */
@Composable
private fun WidgetSkinRootFrame(
    bgBitmap: Bitmap?,
    stickerBitmap: Bitmap?,
    pal: WidgetPalette,
    content: @Composable () -> Unit,
) {
    if (bgBitmap == null && stickerBitmap == null) {
        content()
        return
    }
    Box(
        modifier = GlanceModifier
            .fillMaxSize()
            .cornerRadius(22.dp),
    ) {
        if (bgBitmap != null) {
            Image(
                provider = ImageProvider(bgBitmap),
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = GlanceModifier
                    .fillMaxSize()
                    .cornerRadius(22.dp),
            )
            Box(
                modifier = GlanceModifier
                    .fillMaxSize()
                    .background(pal.skinScrim)
                    .cornerRadius(22.dp),
            ) {}
        }
        content()
        if (stickerBitmap != null) {
            Box(
                modifier = GlanceModifier
                    .fillMaxSize()
                    .padding(end = 6.dp, bottom = 5.dp),
                contentAlignment = Alignment.BottomEnd,
            ) {
                Image(
                    provider = ImageProvider(stickerBitmap),
                    contentDescription = null,
                    contentScale = ContentScale.Fit,
                    modifier = GlanceModifier
                        .width(38.dp)
                        .height(38.dp),
                )
            }
        }
    }
}

/** 2×2 焦点 / 双课紧凑小组件。 */
class TimetableWidget2x2 : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val payload = WidgetStore.load(context)
        val bgBitmap = WidgetStore.loadWidgetBackgroundBitmap(context, payload)
        val stickerBitmap = WidgetStore.loadWidgetStickerBitmap(context, payload)
        val runtime = resolveWidgetRuntimeState(payload, hasSkinBg = bgBitmap != null)
        provideContent {
            WidgetSkinRootFrame(bgBitmap, stickerBitmap, runtime.palette) {
                Widget2x2Content(runtime)
            }
        }
    }
}

class TimetableWidget2x2Receiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = TimetableWidget2x2()
}

/** 4×2 焦点时间轴 / 今明双栏 / 极简清单小组件。 */
class TimetableWidget4x2 : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val payload = WidgetStore.load(context)
        val bgBitmap = WidgetStore.loadWidgetBackgroundBitmap(context, payload)
        val stickerBitmap = WidgetStore.loadWidgetStickerBitmap(context, payload)
        val runtime = resolveWidgetRuntimeState(payload, hasSkinBg = bgBitmap != null)
        provideContent {
            WidgetSkinRootFrame(bgBitmap, stickerBitmap, runtime.palette) {
                Widget4x2Content(runtime)
            }
        }
    }
}

class TimetableWidget4x2Receiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = TimetableWidget4x2()
}

/** 4×4 焦点时间轴 / 今明双栏 / 极简清单完整小组件。 */
class TimetableWidget4x4 : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val payload = WidgetStore.load(context)
        val bgBitmap = WidgetStore.loadWidgetBackgroundBitmap(context, payload)
        val stickerBitmap = WidgetStore.loadWidgetStickerBitmap(context, payload)
        val runtime = resolveWidgetRuntimeState(payload, hasSkinBg = bgBitmap != null)
        provideContent {
            WidgetSkinRootFrame(bgBitmap, stickerBitmap, runtime.palette) {
                Widget4x4Content(runtime)
            }
        }
    }
}

class TimetableWidget4x4Receiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = TimetableWidget4x4()
}

/** 4×6 Bento 日程条 / 彩色周网格本周总览小组件。 */
class TimetableWidget4x6 : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val payload = WidgetStore.load(context)
        val bgBitmap = WidgetStore.loadWidgetBackgroundBitmap(context, payload)
        val stickerBitmap = WidgetStore.loadWidgetStickerBitmap(context, payload)
        val runtime = resolveWidgetRuntimeState(payload, hasSkinBg = bgBitmap != null)
        provideContent {
            WidgetSkinRootFrame(bgBitmap, stickerBitmap, runtime.palette) {
                Widget4x6Content(runtime)
            }
        }
    }
}

class TimetableWidget4x6Receiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = TimetableWidget4x6()
}

// ---------------------------------------------------------------------------
// 共用 Bento 组件
// ---------------------------------------------------------------------------

@Composable
private fun BentoHeader(
    pal: WidgetPalette,
    leftText: String,
    remainBadge: String = "",
    weather: WidgetWeather,
    compactWeather: Boolean = false,
) {
    Row(
        modifier = GlanceModifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = leftText,
            style = TextStyle(
                color = pal.textSecondary,
                fontSize = if (compactWeather) 10.5.sp else 11.sp,
                fontWeight = FontWeight.Medium,
            ),
            maxLines = 1,
            modifier = GlanceModifier.defaultWeight(),
        )
        if (remainBadge.isNotEmpty()) {
            Spacer(modifier = GlanceModifier.width(5.dp))
            Box(
                modifier = GlanceModifier
                    .background(pal.accentSoft)
                    .cornerRadius(99.dp)
                    .padding(horizontal = 6.dp, vertical = 2.dp),
            ) {
                Text(
                    text = remainBadge,
                    style = TextStyle(
                        color = pal.accent,
                        fontSize = 9.5.sp,
                        fontWeight = FontWeight.Bold,
                    ),
                    maxLines = 1,
                )
            }
        }
        if (weather.enabled && weather.tempText.isNotEmpty()) {
            Spacer(modifier = GlanceModifier.width(4.dp))
            Box(
                modifier = GlanceModifier
                    .background(pal.tile)
                    .cornerRadius(99.dp)
                    .padding(horizontal = 6.dp, vertical = 2.dp),
            ) {
                val badge = if (compactWeather) {
                    weather.tempText
                } else {
                    "${weather.condLabel} ${weather.tempText}".trim()
                }
                Text(
                    text = badge,
                    style = TextStyle(
                        color = pal.textSecondary,
                        fontSize = 9.5.sp,
                        fontWeight = FontWeight.Medium,
                    ),
                    maxLines = 1,
                )
            }
        }
    }
}

@Composable
private fun WeatherTipBanner(pal: WidgetPalette, weather: WidgetWeather) {
    if (!weather.enabled || weather.tip.isEmpty()) return
    Spacer(modifier = GlanceModifier.height(6.dp))
    Box(
        modifier = GlanceModifier
            .fillMaxWidth()
            .background(if (weather.isSevere) pal.dangerBg else pal.warnBg)
            .cornerRadius(10.dp)
            .padding(horizontal = 8.dp, vertical = 4.dp),
    ) {
        Text(
            text = weather.tip,
            style = TextStyle(
                color = if (weather.isSevere) pal.dangerFg else pal.warnFg,
                fontSize = 10.sp,
                fontWeight = FontWeight.Medium,
            ),
            maxLines = 1,
        )
    }
}

@Composable
private fun EmptyBentoBox(
    pal: WidgetPalette,
    title: String,
    subtitle: String = "",
    modifier: GlanceModifier = GlanceModifier.fillMaxWidth(),
) {
    Box(
        modifier = modifier
            .background(pal.tile)
            .cornerRadius(14.dp)
            .padding(horizontal = 10.dp, vertical = 10.dp),
        contentAlignment = Alignment.CenterStart,
    ) {
        Column {
            Text(
                text = title,
                style = TextStyle(
                    color = pal.textPrimary,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Bold,
                ),
                maxLines = 1,
            )
            if (subtitle.isNotEmpty()) {
                Spacer(modifier = GlanceModifier.height(2.dp))
                Text(
                    text = subtitle,
                    style = TextStyle(
                        color = pal.textSecondary,
                        fontSize = 10.sp,
                    ),
                    maxLines = 2,
                )
            }
        }
    }
}

private fun buildRoomNodesTag(course: WidgetCourse, prefs: WidgetPrefs): String {
    val parts = ArrayList<String>(2)
    if (prefs.showRoom && course.room.isNotEmpty()) parts.add(course.room)
    if (prefs.showNodes) parts.add("${course.startNode}-${course.endNode}节")
    return parts.joinToString(" · ")
}

private fun buildAgendaMeta(
    course: WidgetCourse,
    prefs: WidgetPrefs,
    isOngoing: Boolean,
): String {
    val parts = ArrayList<String>(5)
    if (isOngoing) parts.add("上课中")
    if (prefs.showNodes) parts.add("${course.startNode}-${course.endNode}节")
    val time = course.timeRange.ifEmpty { course.startTime }
    if (time.isNotEmpty()) parts.add(time)
    if (prefs.showRoom && course.room.isNotEmpty()) parts.add(course.room)
    if (prefs.showTeacher && course.teacher.isNotEmpty()) parts.add(course.teacher)
    return parts.joinToString(" · ")
}

private fun buildDualMeta(
    course: WidgetCourse,
    prefs: WidgetPrefs,
    isOngoing: Boolean,
): String {
    val parts = ArrayList<String>(3)
    if (isOngoing) {
        parts.add("上课中")
    } else if (course.startTime.isNotEmpty()) {
        parts.add(course.startTime)
    }
    if (prefs.showRoom && course.room.isNotEmpty()) {
        parts.add(course.room)
    } else if (prefs.showNodes) {
        parts.add("${course.startNode}-${course.endNode}节")
    }
    return parts.joinToString(" · ")
}

@Composable
private fun TimelineItemCard(
    pal: WidgetPalette,
    course: WidgetCourse,
    prefs: WidgetPrefs,
    highlight: Boolean = false,
) {
    val timeLabel = if (prefs.showNodes) {
        "${course.startTime} · ${course.startNode}-${course.endNode}节"
    } else {
        course.startTime.ifEmpty { course.timeRange }
    }
    val titleLine = if (prefs.showRoom && course.room.isNotEmpty()) {
        "${course.name} · ${course.room}"
    } else {
        course.name
    }
    Row(
        modifier = GlanceModifier
            .fillMaxWidth()
            .background(pal.tile)
            .cornerRadius(12.dp)
            .padding(horizontal = 8.dp, vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = GlanceModifier
                .width(3.dp)
                .height(24.dp)
                .background(if (highlight) pal.accent else pal.courseBar(course.colorIndex))
                .cornerRadius(99.dp),
        ) {}
        Spacer(modifier = GlanceModifier.width(6.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
            Text(
                text = timeLabel,
                style = TextStyle(
                    color = if (highlight) pal.accent else pal.textSecondary,
                    fontSize = 9.5.sp,
                    fontWeight = FontWeight.Bold,
                ),
                maxLines = 1,
            )
            Text(
                text = if (course.isEndingCourse) "$titleLine · 结课" else titleLine,
                style = TextStyle(
                    color = pal.textPrimary,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Medium,
                ),
                maxLines = 1,
            )
        }
    }
}

@Composable
private fun AgendaItemCard(
    pal: WidgetPalette,
    course: WidgetCourse,
    prefs: WidgetPrefs,
    isOngoing: Boolean = false,
    compact: Boolean = false,
) {
    Row(
        modifier = GlanceModifier
            .fillMaxWidth()
            .background(if (isOngoing) pal.accentSoft else pal.tile)
            .cornerRadius(if (compact) 11.dp else 13.dp)
            .padding(horizontal = if (compact) 8.dp else 10.dp, vertical = if (compact) 5.dp else 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = GlanceModifier
                .width(3.5.dp)
                .height(if (compact) 22.dp else 26.dp)
                .background(if (isOngoing) pal.accent else pal.courseBar(course.colorIndex))
                .cornerRadius(99.dp),
        ) {}
        Spacer(modifier = GlanceModifier.width(7.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
            Text(
                text = if (course.isEndingCourse) "${course.name} · 结课" else course.name,
                style = TextStyle(
                    color = pal.textPrimary,
                    fontSize = if (compact) 11.sp else 12.sp,
                    fontWeight = FontWeight.Bold,
                ),
                maxLines = 1,
            )
            val meta = buildAgendaMeta(course, prefs, isOngoing)
            if (meta.isNotEmpty()) {
                Text(
                    text = meta,
                    style = TextStyle(
                        color = if (isOngoing) pal.accent else pal.textSecondary,
                        fontSize = if (compact) 9.5.sp else 10.sp,
                    ),
                    maxLines = 1,
                )
            }
        }
    }
}

@Composable
private fun DualCourseCard(
    pal: WidgetPalette,
    course: WidgetCourse,
    prefs: WidgetPrefs,
    isOngoing: Boolean = false,
) {
    Row(
        modifier = GlanceModifier
            .fillMaxWidth()
            .background(if (isOngoing) pal.accentSoft else pal.tile)
            .cornerRadius(11.dp)
            .padding(horizontal = 7.dp, vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = GlanceModifier
                .width(3.dp)
                .height(22.dp)
                .background(if (isOngoing) pal.accent else pal.courseBar(course.colorIndex))
                .cornerRadius(99.dp),
        ) {}
        Spacer(modifier = GlanceModifier.width(6.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
            Text(
                text = course.name,
                style = TextStyle(
                    color = pal.textPrimary,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold,
                ),
                maxLines = 1,
            )
            val meta = buildDualMeta(course, prefs, isOngoing)
            if (meta.isNotEmpty()) {
                Text(
                    text = meta,
                    style = TextStyle(
                        color = if (isOngoing) pal.accent else pal.textSecondary,
                        fontSize = 9.5.sp,
                    ),
                    maxLines = 1,
                )
            }
        }
    }
}

@Composable
private fun ExamAgendaCard(
    pal: WidgetPalette,
    exam: WidgetExam,
    badgeText: String,
    compact: Boolean = false,
) {
    Row(
        modifier = GlanceModifier
            .fillMaxWidth()
            .background(pal.dangerBg)
            .cornerRadius(if (compact) 11.dp else 13.dp)
            .padding(horizontal = if (compact) 8.dp else 10.dp, vertical = if (compact) 5.dp else 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = GlanceModifier
                .width(3.5.dp)
                .height(if (compact) 22.dp else 26.dp)
                .background(pal.dangerFg)
                .cornerRadius(99.dp),
        ) {}
        Spacer(modifier = GlanceModifier.width(7.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
            Text(
                text = "[$badgeText] ${exam.courseName}",
                style = TextStyle(
                    color = pal.dangerFg,
                    fontSize = if (compact) 11.sp else 12.sp,
                    fontWeight = FontWeight.Bold,
                ),
                maxLines = 1,
            )
            val meta = buildExamMeta(exam)
            if (meta.isNotEmpty()) {
                Text(
                    text = meta,
                    style = TextStyle(
                        color = pal.textSecondary,
                        fontSize = if (compact) 9.5.sp else 10.sp,
                    ),
                    maxLines = 1,
                )
            }
        }
    }
}

@Composable
private fun DualExamCard(
    pal: WidgetPalette,
    exam: WidgetExam,
    isOngoing: Boolean = false,
) {
    Row(
        modifier = GlanceModifier
            .fillMaxWidth()
            .background(pal.dangerBg)
            .cornerRadius(11.dp)
            .padding(horizontal = 7.dp, vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = GlanceModifier
                .width(3.dp)
                .height(22.dp)
                .background(pal.dangerFg)
                .cornerRadius(99.dp),
        ) {}
        Spacer(modifier = GlanceModifier.width(6.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
            Text(
                text = "${if (isOngoing) "●考中" else "考"} ${exam.courseName}",
                style = TextStyle(
                    color = pal.dangerFg,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold,
                ),
                maxLines = 1,
            )
            val meta = listOfNotNull(
                exam.timeRange.takeIf { it.isNotEmpty() },
                exam.room.takeIf { it.isNotEmpty() },
            ).joinToString(" · ")
            if (meta.isNotEmpty()) {
                Text(
                    text = meta,
                    style = TextStyle(
                        color = pal.textSecondary,
                        fontSize = 9.5.sp,
                    ),
                    maxLines = 1,
                )
            }
        }
    }
}

@Composable
private fun DualDayPane(
    pal: WidgetPalette,
    title: String,
    badge: String,
    warnBadge: Boolean,
    dangerBadge: Boolean = false,
    highlightTitle: Boolean,
    exams: List<WidgetExam> = emptyList(),
    courses: List<WidgetCourse>,
    emptyText: String,
    prefs: WidgetPrefs,
    nowMinutes: Int,
    checkOngoing: Boolean,
    maxItems: Int,
    modifier: GlanceModifier,
) {
    Column(modifier = modifier.fillMaxHeight()) {
        Row(
            modifier = GlanceModifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = title,
                style = TextStyle(
                    color = if (highlightTitle) pal.accent else pal.textPrimary,
                    fontSize = 10.5.sp,
                    fontWeight = FontWeight.Bold,
                ),
                maxLines = 1,
                modifier = GlanceModifier.defaultWeight(),
            )
            if (badge.isNotEmpty()) {
                Spacer(modifier = GlanceModifier.width(3.dp))
                Box(
                    modifier = GlanceModifier
                        .background(
                            when {
                                dangerBadge -> pal.dangerBg
                                warnBadge -> pal.warnBg
                                else -> pal.tile
                            },
                        )
                        .cornerRadius(99.dp)
                        .padding(horizontal = 5.dp, vertical = 1.dp),
                ) {
                    Text(
                        text = badge,
                        style = TextStyle(
                            color = when {
                                dangerBadge -> pal.dangerFg
                                warnBadge -> pal.warnFg
                                else -> pal.textSecondary
                            },
                            fontSize = 9.sp,
                            fontWeight = if (warnBadge || dangerBadge) FontWeight.Bold else FontWeight.Medium,
                        ),
                        maxLines = 1,
                    )
                }
            }
        }
        Spacer(modifier = GlanceModifier.height(5.dp))
        val totalItems = exams.size + courses.size
        if (totalItems == 0) {
            EmptyBentoBox(
                pal = pal,
                title = emptyText,
                modifier = GlanceModifier.fillMaxWidth().defaultWeight(),
            )
        } else {
            val shownExams = exams.take(maxItems)
            val remainSlots = (maxItems - shownExams.size).coerceAtLeast(0)
            val shownCourses = courses.take(remainSlots)
            var rendered = 0
            shownExams.forEach { ex ->
                if (rendered > 0) Spacer(modifier = GlanceModifier.height(4.dp))
                DualExamCard(
                    pal = pal,
                    exam = ex,
                    isOngoing = checkOngoing && isExamOngoing(ex, nowMinutes),
                )
                rendered++
            }
            shownCourses.forEach { course ->
                if (rendered > 0) Spacer(modifier = GlanceModifier.height(4.dp))
                DualCourseCard(
                    pal = pal,
                    course = course,
                    prefs = prefs,
                    isOngoing = checkOngoing && isCourseOngoing(course, nowMinutes),
                )
                rendered++
            }
            if (totalItems > maxItems) {
                Spacer(modifier = GlanceModifier.height(2.dp))
                Text(
                    text = "+${totalItems - maxItems} 项安排",
                    style = TextStyle(
                        color = pal.textSecondary,
                        fontSize = 9.sp,
                    ),
                    maxLines = 1,
                )
            }
        }
    }
}

@Composable
private fun TomorrowTeaserBar(
    pal: WidgetPalette,
    courses: List<WidgetCourse>,
    tomorrowExams: List<WidgetExam> = emptyList(),
    hasEarlyEight: Boolean,
    prefs: WidgetPrefs,
) {
    if (!prefs.showTomorrow) return
    if (tomorrowExams.isNotEmpty()) {
        val ex = tomorrowExams.first()
        val loc = if (ex.room.isNotEmpty()) " @${ex.room}" else ""
        Box(
            modifier = GlanceModifier
                .fillMaxWidth()
                .background(pal.dangerBg)
                .cornerRadius(10.dp)
                .padding(horizontal = 8.dp, vertical = 4.dp),
        ) {
            Text(
                text = "明日考试 · ${ex.timeRange} ${ex.courseName}$loc",
                style = TextStyle(
                    color = pal.dangerFg,
                    fontSize = 9.5.sp,
                    fontWeight = FontWeight.Bold,
                ),
                maxLines = 1,
            )
        }
        return
    }
    if (courses.isEmpty()) return
    val first = courses.first()
    val early = prefs.showRemaining && hasEarlyEight
    Box(
        modifier = GlanceModifier
            .fillMaxWidth()
            .background(if (early) pal.warnBg else pal.subTile)
            .cornerRadius(10.dp)
            .padding(horizontal = 8.dp, vertical = 4.dp),
    ) {
        val text = if (early) {
            "明日早八 · ${first.startTime} ${first.name}"
        } else {
            "明日共${courses.size}节 · ${first.startTime} ${first.name}"
        }
        Text(
            text = text,
            style = TextStyle(
                color = if (early) pal.warnFg else pal.textSecondary,
                fontSize = 9.5.sp,
                fontWeight = if (early) FontWeight.Bold else FontWeight.Medium,
            ),
            maxLines = 1,
        )
    }
}

@Composable
private fun UpcomingExamTeaserBar(
    pal: WidgetPalette,
    exam: WidgetExam,
) {
    val dayTag = when {
        exam.daysLeft <= 0 -> "今天"
        exam.daysLeft == 1 -> "明天"
        else -> "${exam.daysLeft}天后"
    }
    val dateSuffix = if (exam.dateText.isNotEmpty()) " (${exam.dateText})" else ""
    Box(
        modifier = GlanceModifier
            .fillMaxWidth()
            .background(pal.dangerBg)
            .cornerRadius(10.dp)
            .padding(horizontal = 8.dp, vertical = 4.dp),
    ) {
        Text(
            text = "近期考试 · $dayTag ${exam.courseName}$dateSuffix",
            style = TextStyle(
                color = pal.dangerFg,
                fontSize = 9.5.sp,
                fontWeight = FontWeight.Bold,
            ),
            maxLines = 1,
        )
    }
}

// ---------------------------------------------------------------------------
// 2×2 小组件（大号时间焦点 / 双课紧凑）
// ---------------------------------------------------------------------------

@Composable
private fun Widget2x2Content(runtime: WidgetRuntimeState) {
    val payload = runtime.payload
    val pal = runtime.palette
    val todayExam = runtime.activeTodayExams.firstOrNull()
    val tomorrowExam = if (todayExam == null && runtime.showTomorrowFocus) {
        runtime.effectiveTomorrowExams.firstOrNull()
    } else {
        null
    }
    val activeExam = todayExam ?: tomorrowExam
    val isTomorrowExam = todayExam == null && tomorrowExam != null
    val pool = when {
        runtime.activeTodayCourses.isNotEmpty() -> runtime.activeTodayCourses
        runtime.showTomorrowFocus -> runtime.effectiveTomorrow
        else -> emptyList()
    }
    val isTomorrowPool = runtime.activeTodayCourses.isEmpty() && runtime.showTomorrowFocus
    val first = pool.firstOrNull()
    val second = if (pool.size >= 2) pool[1] else null
    val ongoing = first != null && !isTomorrowPool && isCourseOngoing(first, runtime.nowMinutes)

    val headerLeft = when {
        runtime.isStaleCrossDay -> "课表已跨天"
        activeExam != null -> if (isTomorrowExam) "明日考试" else "今日考试"
        isTomorrowPool -> if (runtime.finishedTodayCount > 0) "今日已上完" else "明日课表"
        payload.prefs.showRemaining && pool.isNotEmpty() -> "${payload.weekLabel} · 剩${pool.size}节"
        else -> payload.weekLabel
    }

    Column(
        modifier = GlanceModifier
            .fillMaxSize()
            .background(pal.surface)
            .cornerRadius(22.dp)
            .clickable(actionStartActivity<MainActivity>())
            .padding(11.dp),
    ) {
        BentoHeader(
            pal = pal,
            leftText = headerLeft,
            weather = runtime.effectiveWeather,
            compactWeather = true,
        )
        Spacer(modifier = GlanceModifier.height(7.dp))

        if (!payload.hasData) {
            EmptyBentoBox(
                pal = pal,
                title = "AHPU Next",
                subtitle = "点击同步本学期课表",
                modifier = GlanceModifier.fillMaxWidth().defaultWeight(),
            )
        } else if (runtime.isStaleCrossDay) {
            EmptyBentoBox(
                pal = pal,
                title = "课表已跨天",
                subtitle = "点击打开同步今日",
                modifier = GlanceModifier.fillMaxWidth().defaultWeight(),
            )
        } else if (activeExam != null) {
            val examOngoing = !isTomorrowExam && isExamOngoing(activeExam, runtime.nowMinutes)
            val examBadge = when {
                examOngoing -> "● 考试中"
                isTomorrowExam -> "明日考试"
                else -> "今日考试"
            }
            Column(
                modifier = GlanceModifier
                    .fillMaxWidth()
                    .defaultWeight()
                    .background(pal.dangerBg)
                    .cornerRadius(15.dp)
                    .padding(9.dp),
            ) {
                Text(
                    text = examBadge,
                    style = TextStyle(
                        color = pal.dangerFg,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold,
                    ),
                    maxLines = 1,
                )
                Spacer(modifier = GlanceModifier.height(4.dp))
                Text(
                    text = activeExam.courseName,
                    style = TextStyle(
                        color = pal.textPrimary,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Bold,
                    ),
                    maxLines = 2,
                )
                Spacer(modifier = GlanceModifier.height(3.dp))
                val meta = buildExamMeta(activeExam)
                Text(
                    text = meta.ifEmpty { "请核对考场信息" },
                    style = TextStyle(color = pal.textSecondary, fontSize = 10.sp),
                    maxLines = 2,
                )
            }
        } else if (first == null) {
            val nextEx = runtime.upcomingExams.firstOrNull { it.daysLeft in 0..14 }
            val sub = when {
                nextEx != null -> {
                    val dTag = when {
                        nextEx.daysLeft <= 0 -> "今天"
                        nextEx.daysLeft == 1 -> "明天"
                        else -> "${nextEx.daysLeft}天后"
                    }
                    "近期考试 · $dTag ${nextEx.courseName}"
                }
                payload.prefs.showTomorrow && runtime.effectiveNextDayCourses.isNotEmpty() && runtime.effectiveNextDayTitle.isNotEmpty() ->
                    "${runtime.effectiveNextDayTitle} · ${runtime.effectiveNextDayCourses.first().name}"
                else -> "享受自由时光"
            }
            EmptyBentoBox(
                pal = pal,
                title = if (runtime.finishedTodayCount > 0) "今日已上完" else "今日无课",
                subtitle = sub,
                modifier = GlanceModifier.fillMaxWidth().defaultWeight(),
            )
        } else if (payload.prefs.compactStyle == WidgetPrefs.COMPACT_DUAL_STACK) {
            Column(modifier = GlanceModifier.fillMaxWidth().defaultWeight()) {
                TimelineItemCard(
                    pal = pal,
                    course = first,
                    prefs = payload.prefs,
                    highlight = ongoing || !isTomorrowPool,
                )
                if (second != null) {
                    Spacer(modifier = GlanceModifier.height(5.dp))
                    TimelineItemCard(
                        pal = pal,
                        course = second,
                        prefs = payload.prefs,
                    )
                }
            }
        } else {
            val badgeText = when {
                ongoing -> "● 上课中"
                isTomorrowPool && runtime.tomorrowHasEarlyEight && payload.prefs.showRemaining -> "明日早八"
                isTomorrowPool -> "明日首节"
                else -> "下一节"
            }
            val warnMode = isTomorrowPool && runtime.tomorrowHasEarlyEight && payload.prefs.showRemaining
            Column(
                modifier = GlanceModifier
                    .fillMaxWidth()
                    .defaultWeight()
                    .background(pal.tile)
                    .cornerRadius(15.dp)
                    .padding(9.dp),
            ) {
                Box(
                    modifier = GlanceModifier
                        .background(
                            when {
                                ongoing -> pal.accent
                                warnMode -> pal.warnBg
                                else -> pal.accentSoft
                            },
                        )
                        .cornerRadius(99.dp)
                        .padding(horizontal = 6.dp, vertical = 1.5.dp),
                ) {
                    Text(
                        text = badgeText,
                        style = TextStyle(
                            color = when {
                                ongoing -> pal.onAccent
                                warnMode -> pal.warnFg
                                else -> pal.accent
                            },
                            fontSize = 9.sp,
                            fontWeight = FontWeight.Bold,
                        ),
                        maxLines = 1,
                    )
                }
                Spacer(modifier = GlanceModifier.height(4.dp))
                Text(
                    text = first.startTime.ifEmpty { "${first.startNode}-${first.endNode}节" },
                    style = TextStyle(
                        color = pal.accent,
                        fontSize = 20.sp,
                        fontWeight = FontWeight.Bold,
                    ),
                    maxLines = 1,
                )
                Text(
                    text = first.name,
                    style = TextStyle(
                        color = pal.textPrimary,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Bold,
                    ),
                    maxLines = 1,
                )
                Spacer(modifier = GlanceModifier.height(4.dp))
                val roomNodes = buildRoomNodesTag(first, payload.prefs)
                if (roomNodes.isNotEmpty()) {
                    Box(
                        modifier = GlanceModifier
                            .background(pal.badgeBg)
                            .cornerRadius(6.dp)
                            .padding(horizontal = 6.dp, vertical = 2.dp),
                    ) {
                        Text(
                            text = roomNodes,
                            style = TextStyle(
                                color = pal.textPrimary,
                                fontSize = 9.5.sp,
                                fontWeight = FontWeight.Bold,
                            ),
                            maxLines = 1,
                        )
                    }
                }
            }
            if (second != null) {
                Spacer(modifier = GlanceModifier.height(5.dp))
                Text(
                    text = "下节 ${second.startTime} ${second.name}",
                    style = TextStyle(
                        color = pal.textSecondary,
                        fontSize = 9.5.sp,
                    ),
                    maxLines = 1,
                )
            }
        }
    }
}

// ---------------------------------------------------------------------------
// 4×2 小组件（焦点时间轴 / 今明双栏并排 / 极简日程清单）
// ---------------------------------------------------------------------------

@Composable
private fun Widget4x2Content(runtime: WidgetRuntimeState) {
    val payload = runtime.payload
    val pal = runtime.palette
    val mode = payload.prefs.effectiveLayoutMode

    Column(
        modifier = GlanceModifier
            .fillMaxSize()
            .background(pal.surface)
            .cornerRadius(24.dp)
            .clickable(actionStartActivity<MainActivity>())
            .padding(horizontal = 12.dp, vertical = 10.dp),
    ) {
        if (!payload.hasData || runtime.isStaleCrossDay) {
            BentoHeader(
                pal = pal,
                leftText = if (runtime.isStaleCrossDay) "${payload.weekLabel} · 课表已跨天" else payload.weekLabel,
                weather = runtime.effectiveWeather,
            )
            Spacer(modifier = GlanceModifier.height(7.dp))
            EmptyBentoBox(
                pal = pal,
                title = if (runtime.isStaleCrossDay) "课表数据已跨天" else "欢迎使用 AHPU Next",
                subtitle = "点击打开应用同步今日最新课表",
                modifier = GlanceModifier.fillMaxWidth().defaultWeight(),
            )
            return@Column
        }

        if (mode == WidgetPrefs.LAYOUT_DUAL_COLUMN && !runtime.showTomorrowFocus) {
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
            val todayHasExam = runtime.activeTodayExams.isNotEmpty()
            val tomorrowHasExam = runtime.effectiveTomorrowExams.isNotEmpty()
            val early8 = !tomorrowHasExam && payload.prefs.showRemaining && runtime.tomorrowHasEarlyEight
            Row(modifier = GlanceModifier.fillMaxSize()) {
                DualDayPane(
                    pal = pal,
                    title = runtime.todayDualHeader,
                    badge = if (todayHasExam) {
                        "考×${runtime.activeTodayExams.size}"
                    } else {
                        todayWeather.ifEmpty {
                            if (payload.prefs.showRemaining && runtime.activeTodayCourses.isNotEmpty()) {
                                "剩${runtime.activeTodayCourses.size}节"
                            } else {
                                ""
                            }
                        }
                    },
                    warnBadge = false,
                    dangerBadge = todayHasExam,
                    highlightTitle = true,
                    exams = runtime.activeTodayExams,
                    courses = runtime.activeTodayCourses,
                    emptyText = if (runtime.finishedTodayCount > 0) "今日已上完" else "今日无课",
                    prefs = payload.prefs,
                    nowMinutes = runtime.nowMinutes,
                    checkOngoing = true,
                    maxItems = 2,
                    modifier = GlanceModifier.defaultWeight(),
                )
                Spacer(modifier = GlanceModifier.width(7.dp))
                Box(
                    modifier = GlanceModifier
                        .width(1.dp)
                        .fillMaxHeight()
                        .padding(vertical = 4.dp)
                        .background(pal.divider),
                ) {}
                Spacer(modifier = GlanceModifier.width(7.dp))
                DualDayPane(
                    pal = pal,
                    title = runtime.tomorrowDualHeader,
                    badge = when {
                        tomorrowHasExam -> "考×${runtime.effectiveTomorrowExams.size}"
                        early8 -> "早八"
                        else -> tomorrowWeather.ifEmpty {
                            if (payload.prefs.showRemaining && runtime.effectiveTomorrow.isNotEmpty()) {
                                "${runtime.effectiveTomorrow.size}节"
                            } else {
                                ""
                            }
                        }
                    },
                    warnBadge = early8,
                    dangerBadge = tomorrowHasExam,
                    highlightTitle = false,
                    exams = runtime.effectiveTomorrowExams,
                    courses = runtime.effectiveTomorrow,
                    emptyText = "无课安排",
                    prefs = payload.prefs,
                    nowMinutes = runtime.nowMinutes,
                    checkOngoing = false,
                    maxItems = 2,
                    modifier = GlanceModifier.defaultWeight(),
                )
            }
            return@Column
        }

        val showTomorrow = runtime.showTomorrowFocus
        val examsToShow = if (showTomorrow) runtime.effectiveTomorrowExams else runtime.activeTodayExams
        val listToShow = if (showTomorrow) runtime.effectiveTomorrow else runtime.activeTodayCourses
        val headerLeft = if (showTomorrow) {
            val prefix = if (runtime.finishedTodayCount > 0) "今日已上完 · " else ""
            "$prefix${runtime.tomorrowDualHeader}"
        } else {
            "${payload.weekLabel} · ${runtime.todayShortTitle}"
        }
        val remainBadge = when {
            examsToShow.isNotEmpty() -> if (showTomorrow) "明日${examsToShow.size}考" else "今日${examsToShow.size}考"
            showTomorrow && runtime.tomorrowHasEarlyEight && payload.prefs.showRemaining -> "明日早八"
            payload.prefs.showRemaining && listToShow.isNotEmpty() ->
                if (showTomorrow) "共${listToShow.size}节" else "剩${listToShow.size}节"
            else -> ""
        }

        BentoHeader(
            pal = pal,
            leftText = headerLeft,
            remainBadge = remainBadge,
            weather = runtime.effectiveWeather,
        )
        Spacer(modifier = GlanceModifier.height(7.dp))

        if (examsToShow.isEmpty() && listToShow.isEmpty()) {
            val nextEx = runtime.upcomingExams.firstOrNull { it.daysLeft in 0..14 }
            val sub = when {
                nextEx != null -> {
                    val dTag = when {
                        nextEx.daysLeft <= 0 -> "今天"
                        nextEx.daysLeft == 1 -> "明天"
                        else -> "${nextEx.daysLeft}天后"
                    }
                    "近期考试：$dTag ${nextEx.courseName} ${nextEx.dateText}"
                }
                payload.prefs.showTomorrow && runtime.effectiveNextDayCourses.isNotEmpty() && runtime.effectiveNextDayTitle.isNotEmpty() ->
                    "${runtime.effectiveNextDayTitle}共 ${runtime.effectiveNextDayCourses.size} 节 · 首节 ${runtime.effectiveNextDayCourses.first().name}"
                runtime.finishedTodayCount > 0 -> "今日课程已全部结束，好好休息"
                else -> "今天没有课程安排，好好休息"
            }
            EmptyBentoBox(
                pal = pal,
                title = if (runtime.finishedTodayCount > 0) "今日已上完" else "今日无课",
                subtitle = sub,
                modifier = GlanceModifier.fillMaxWidth().defaultWeight(),
            )
            return@Column
        }

        if (mode == WidgetPrefs.LAYOUT_AGENDA_LIST) {
            val shownExams = examsToShow.take(3)
            val shownCourses = listToShow.take((3 - shownExams.size).coerceAtLeast(0))
            Column(modifier = GlanceModifier.fillMaxWidth().defaultWeight()) {
                var idx = 0
                shownExams.forEach { ex ->
                    if (idx > 0) Spacer(modifier = GlanceModifier.height(4.dp))
                    val tag = when {
                        !showTomorrow && isExamOngoing(ex, runtime.nowMinutes) -> "考试中"
                        showTomorrow -> "明日考"
                        else -> "考试"
                    }
                    ExamAgendaCard(pal = pal, exam = ex, badgeText = tag, compact = true)
                    idx++
                }
                shownCourses.forEach { course ->
                    if (idx > 0) Spacer(modifier = GlanceModifier.height(4.dp))
                    AgendaItemCard(
                        pal = pal,
                        course = course,
                        prefs = payload.prefs,
                        isOngoing = !showTomorrow && isCourseOngoing(course, runtime.nowMinutes),
                        compact = true,
                    )
                    idx++
                }
            }
            return@Column
        }

        // 默认：Stitch 4×2 焦点时间轴（若当日/明日有考试，左焦点大卡自动升级为红色考试焦点卡）
        val heroExam = examsToShow.firstOrNull()
        val hasTomorrowFooter = !showTomorrow && payload.prefs.showTomorrow &&
            (runtime.effectiveTomorrow.isNotEmpty() || runtime.effectiveTomorrowExams.isNotEmpty())
        if (heroExam != null) {
            val examOngoing = !showTomorrow && isExamOngoing(heroExam, runtime.nowMinutes)
            val restCourses = listToShow.take(2)
            Row(
                modifier = GlanceModifier
                    .fillMaxWidth()
                    .defaultWeight(),
            ) {
                Column(
                    modifier = GlanceModifier
                        .defaultWeight()
                        .fillMaxHeight()
                        .background(pal.dangerBg)
                        .cornerRadius(16.dp)
                        .padding(9.dp),
                ) {
                    Box(
                        modifier = GlanceModifier
                            .background(pal.dangerFg)
                            .cornerRadius(99.dp)
                            .padding(horizontal = 6.dp, vertical = 1.5.dp),
                    ) {
                        Text(
                            text = when {
                                examOngoing -> "● 考试中"
                                showTomorrow -> "明日考试"
                                else -> "今日考试"
                            },
                            style = TextStyle(
                                color = pal.onAccent,
                                fontSize = 9.sp,
                                fontWeight = FontWeight.Bold,
                            ),
                            maxLines = 1,
                        )
                    }
                    Spacer(modifier = GlanceModifier.height(4.dp))
                    Text(
                        text = heroExam.timeRange.substringBefore("-").ifEmpty { "考试" },
                        style = TextStyle(
                            color = pal.dangerFg,
                            fontSize = 20.sp,
                            fontWeight = FontWeight.Bold,
                        ),
                        maxLines = 1,
                    )
                    Text(
                        text = heroExam.courseName,
                        style = TextStyle(
                            color = pal.textPrimary,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Bold,
                        ),
                        maxLines = 1,
                    )
                    Spacer(modifier = GlanceModifier.defaultWeight())
                    val badge = listOfNotNull(
                        heroExam.room.takeIf { it.isNotEmpty() },
                        heroExam.seat.takeIf { it.isNotEmpty() }?.let { if (it.contains("座")) it else "${it}号座" },
                    ).joinToString(" · ")
                    if (badge.isNotEmpty()) {
                        Box(
                            modifier = GlanceModifier
                                .background(pal.badgeBg)
                                .cornerRadius(7.dp)
                                .padding(horizontal = 6.dp, vertical = 2.dp),
                        ) {
                            Text(
                                text = badge,
                                style = TextStyle(
                                    color = pal.textPrimary,
                                    fontSize = 9.5.sp,
                                    fontWeight = FontWeight.Bold,
                                ),
                                maxLines = 1,
                            )
                        }
                    }
                }
                Spacer(modifier = GlanceModifier.width(7.dp))
                Column(
                    modifier = GlanceModifier
                        .defaultWeight()
                        .fillMaxHeight(),
                ) {
                    if (examsToShow.size > 1) {
                        ExamAgendaCard(
                            pal = pal,
                            exam = examsToShow[1],
                            badgeText = if (showTomorrow) "明日考" else "考试",
                            compact = true,
                        )
                        if (restCourses.isNotEmpty()) {
                            Spacer(modifier = GlanceModifier.height(5.dp))
                            TimelineItemCard(pal = pal, course = restCourses.first(), prefs = payload.prefs)
                        }
                        Spacer(modifier = GlanceModifier.defaultWeight())
                    } else if (restCourses.isEmpty()) {
                        EmptyBentoBox(
                            pal = pal,
                            title = if (showTomorrow) "明日无其他课程" else "今日无其他课程",
                            subtitle = "请带好证件准时赴考",
                            modifier = GlanceModifier.fillMaxWidth().defaultWeight(),
                        )
                    } else {
                        restCourses.forEachIndexed { idx, c ->
                            if (idx > 0) Spacer(modifier = GlanceModifier.height(5.dp))
                            TimelineItemCard(pal = pal, course = c, prefs = payload.prefs, highlight = idx == 0)
                        }
                        Spacer(modifier = GlanceModifier.defaultWeight())
                    }
                    if (hasTomorrowFooter) {
                        Spacer(modifier = GlanceModifier.height(5.dp))
                        TomorrowTeaserBar(
                            pal = pal,
                            courses = runtime.effectiveTomorrow,
                            tomorrowExams = runtime.effectiveTomorrowExams,
                            hasEarlyEight = runtime.tomorrowHasEarlyEight,
                            prefs = payload.prefs,
                        )
                    }
                }
            }
            return@Column
        }

        val hero = listToShow.first()
        val ongoing = !showTomorrow && isCourseOngoing(hero, runtime.nowMinutes)
        val rest = listToShow.drop(1).take(2)
        Row(
            modifier = GlanceModifier
                .fillMaxWidth()
                .defaultWeight(),
        ) {
            Column(
                modifier = GlanceModifier
                    .defaultWeight()
                    .fillMaxHeight()
                    .background(pal.tile)
                    .cornerRadius(16.dp)
                    .padding(9.dp),
            ) {
                val pillText = when {
                    ongoing -> "● 上课中"
                    showTomorrow && runtime.tomorrowHasEarlyEight && payload.prefs.showRemaining -> "明日早八"
                    showTomorrow -> "明日首节"
                    else -> "下一节"
                }
                val isWarn = showTomorrow && runtime.tomorrowHasEarlyEight && payload.prefs.showRemaining
                Box(
                    modifier = GlanceModifier
                        .background(
                            when {
                                ongoing -> pal.accent
                                isWarn -> pal.warnBg
                                else -> pal.accentSoft
                            },
                        )
                        .cornerRadius(99.dp)
                        .padding(horizontal = 6.dp, vertical = 1.5.dp),
                ) {
                    Text(
                        text = pillText,
                        style = TextStyle(
                            color = when {
                                ongoing -> pal.onAccent
                                isWarn -> pal.warnFg
                                else -> pal.accent
                            },
                            fontSize = 9.sp,
                            fontWeight = FontWeight.Bold,
                        ),
                        maxLines = 1,
                    )
                }
                Spacer(modifier = GlanceModifier.height(4.dp))
                Text(
                    text = hero.startTime.ifEmpty { "${hero.startNode}-${hero.endNode}节" },
                    style = TextStyle(
                        color = pal.accent,
                        fontSize = 21.sp,
                        fontWeight = FontWeight.Bold,
                    ),
                    maxLines = 1,
                )
                Text(
                    text = hero.name,
                    style = TextStyle(
                        color = pal.textPrimary,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Bold,
                    ),
                    maxLines = 1,
                )
                Spacer(modifier = GlanceModifier.defaultWeight())
                val badge = buildRoomNodesTag(hero, payload.prefs)
                if (badge.isNotEmpty()) {
                    Box(
                        modifier = GlanceModifier
                            .background(pal.badgeBg)
                            .cornerRadius(7.dp)
                            .padding(horizontal = 6.dp, vertical = 2.dp),
                    ) {
                        Text(
                            text = badge,
                            style = TextStyle(
                                color = pal.textPrimary,
                                fontSize = 9.5.sp,
                                fontWeight = FontWeight.Bold,
                            ),
                            maxLines = 1,
                        )
                    }
                }
            }
            Spacer(modifier = GlanceModifier.width(7.dp))
            Column(
                modifier = GlanceModifier
                    .defaultWeight()
                    .fillMaxHeight(),
            ) {
                if (rest.isEmpty()) {
                    EmptyBentoBox(
                        pal = pal,
                        title = if (showTomorrow) "明日仅此一门" else "随后今日无课",
                        modifier = GlanceModifier.fillMaxWidth().defaultWeight(),
                    )
                } else {
                    rest.forEachIndexed { idx, c ->
                        if (idx > 0) Spacer(modifier = GlanceModifier.height(5.dp))
                        TimelineItemCard(
                            pal = pal,
                            course = c,
                            prefs = payload.prefs,
                            highlight = idx == 0,
                        )
                    }
                    Spacer(modifier = GlanceModifier.defaultWeight())
                }
                if (hasTomorrowFooter) {
                    Spacer(modifier = GlanceModifier.height(5.dp))
                    TomorrowTeaserBar(
                        pal = pal,
                        courses = runtime.effectiveTomorrow,
                        tomorrowExams = runtime.effectiveTomorrowExams,
                        hasEarlyEight = runtime.tomorrowHasEarlyEight,
                        prefs = payload.prefs,
                    )
                }
            }
        }
    }
}

// ---------------------------------------------------------------------------
// 4×4 小组件（焦点时间轴 / 今明双栏并排 / 极简日程清单）
// ---------------------------------------------------------------------------

@Composable
private fun Widget4x4Content(runtime: WidgetRuntimeState) {
    val payload = runtime.payload
    val pal = runtime.palette
    val mode = payload.prefs.effectiveLayoutMode
    val showTomorrow = runtime.showTomorrowFocus

    Column(
        modifier = GlanceModifier
            .fillMaxSize()
            .background(pal.surface)
            .cornerRadius(24.dp)
            .clickable(actionStartActivity<MainActivity>())
            .padding(13.dp),
    ) {
        val headerLeft = when {
            runtime.isStaleCrossDay -> "${payload.weekLabel} · 课表已跨天"
            showTomorrow -> {
                val prefix = if (runtime.finishedTodayCount > 0) "今日已上完 · " else ""
                "${prefix}${runtime.tomorrowDualHeader}"
            }
            mode == WidgetPrefs.LAYOUT_DUAL_COLUMN -> "${payload.weekLabel} · 今明双栏"
            else -> "${payload.weekLabel} · ${runtime.todayShortTitle}"
        }
        val examsToShow = if (showTomorrow) runtime.effectiveTomorrowExams else runtime.activeTodayExams
        val listToShow = if (showTomorrow) runtime.effectiveTomorrow else runtime.activeTodayCourses
        val remainBadge = when {
            runtime.isStaleCrossDay || mode == WidgetPrefs.LAYOUT_DUAL_COLUMN -> ""
            examsToShow.isNotEmpty() -> if (showTomorrow) "明日${examsToShow.size}考" else "今日${examsToShow.size}考"
            showTomorrow && runtime.tomorrowHasEarlyEight && payload.prefs.showRemaining -> "明日早八"
            payload.prefs.showRemaining && listToShow.isNotEmpty() ->
                if (showTomorrow) "共${listToShow.size}节" else "剩${listToShow.size}节"
            else -> ""
        }

        BentoHeader(
            pal = pal,
            leftText = headerLeft,
            remainBadge = remainBadge,
            weather = runtime.effectiveWeather,
        )
        Spacer(modifier = GlanceModifier.height(8.dp))

        if (!payload.hasData || runtime.isStaleCrossDay) {
            EmptyBentoBox(
                pal = pal,
                title = if (runtime.isStaleCrossDay) "课表数据已跨天" else "打开 AHPU Next",
                subtitle = "点击打开应用自动刷新今日课程",
                modifier = GlanceModifier.fillMaxWidth().defaultWeight(),
            )
            WeatherTipBanner(pal, runtime.effectiveWeather)
            return@Column
        }

        if (mode == WidgetPrefs.LAYOUT_DUAL_COLUMN && !showTomorrow) {
            val todayHasExam = runtime.activeTodayExams.isNotEmpty()
            val tomorrowHasExam = runtime.effectiveTomorrowExams.isNotEmpty()
            val early8 = !tomorrowHasExam && payload.prefs.showRemaining && runtime.tomorrowHasEarlyEight
            Row(
                modifier = GlanceModifier
                    .fillMaxWidth()
                    .defaultWeight(),
            ) {
                DualDayPane(
                    pal = pal,
                    title = runtime.todayDualHeader,
                    badge = if (todayHasExam) {
                        "考×${runtime.activeTodayExams.size}"
                    } else if (payload.prefs.showRemaining && runtime.activeTodayCourses.isNotEmpty()) {
                        "剩${runtime.activeTodayCourses.size}节"
                    } else {
                        ""
                    },
                    warnBadge = false,
                    dangerBadge = todayHasExam,
                    highlightTitle = true,
                    exams = runtime.activeTodayExams,
                    courses = runtime.activeTodayCourses,
                    emptyText = if (runtime.finishedTodayCount > 0) "今日已上完" else "今日无课",
                    prefs = payload.prefs,
                    nowMinutes = runtime.nowMinutes,
                    checkOngoing = true,
                    maxItems = 5,
                    modifier = GlanceModifier.defaultWeight(),
                )
                Spacer(modifier = GlanceModifier.width(8.dp))
                Box(
                    modifier = GlanceModifier
                        .width(1.dp)
                        .fillMaxHeight()
                        .padding(vertical = 4.dp)
                        .background(pal.divider),
                ) {}
                Spacer(modifier = GlanceModifier.width(8.dp))
                DualDayPane(
                    pal = pal,
                    title = runtime.tomorrowDualHeader,
                    badge = when {
                        tomorrowHasExam -> "考×${runtime.effectiveTomorrowExams.size}"
                        early8 -> "早八"
                        payload.prefs.showRemaining && runtime.effectiveTomorrow.isNotEmpty() ->
                            "${runtime.effectiveTomorrow.size}节"
                        else -> ""
                    },
                    warnBadge = early8,
                    dangerBadge = tomorrowHasExam,
                    highlightTitle = false,
                    exams = runtime.effectiveTomorrowExams,
                    courses = runtime.effectiveTomorrow,
                    emptyText = "无课安排",
                    prefs = payload.prefs,
                    nowMinutes = runtime.nowMinutes,
                    checkOngoing = false,
                    maxItems = 5,
                    modifier = GlanceModifier.defaultWeight(),
                )
            }
            val nextEx = if (!todayHasExam && !tomorrowHasExam) {
                runtime.upcomingExams.firstOrNull { it.daysLeft in 0..7 }
            } else {
                null
            }
            if (nextEx != null) {
                Spacer(modifier = GlanceModifier.height(6.dp))
                UpcomingExamTeaserBar(pal, nextEx)
            }
            WeatherTipBanner(pal, runtime.effectiveWeather)
            return@Column
        }

        Column(modifier = GlanceModifier.fillMaxWidth().defaultWeight()) {
            if (examsToShow.isEmpty() && listToShow.isEmpty()) {
                val nextEx = runtime.upcomingExams.firstOrNull { it.daysLeft in 0..14 }
                EmptyBentoBox(
                    pal = pal,
                    title = if (runtime.finishedTodayCount > 0) "今日课程已全部结束" else "今日无课安排",
                    subtitle = when {
                        nextEx != null -> {
                            val dTag = when {
                                nextEx.daysLeft <= 0 -> "今天"
                                nextEx.daysLeft == 1 -> "明天"
                                else -> "${nextEx.daysLeft}天后"
                            }
                            "近期考试：$dTag ${nextEx.courseName} ${nextEx.dateText}"
                        }
                        payload.prefs.showTomorrow && runtime.effectiveNextDayCourses.isNotEmpty() && runtime.effectiveNextDayTitle.isNotEmpty() ->
                            "下一有课日：${runtime.effectiveNextDayTitle} · ${runtime.effectiveNextDayCourses.first().name}"
                        else -> "可提前预习或好好休息"
                    },
                    modifier = GlanceModifier.fillMaxWidth().defaultWeight(),
                )
            } else if (mode == WidgetPrefs.LAYOUT_AGENDA_LIST) {
                val shownExams = examsToShow.take(5)
                val shownCourses = listToShow.take((5 - shownExams.size).coerceAtLeast(0))
                var idx = 0
                shownExams.forEach { ex ->
                    if (idx > 0) Spacer(modifier = GlanceModifier.height(5.dp))
                    val tag = when {
                        !showTomorrow && isExamOngoing(ex, runtime.nowMinutes) -> "考试中"
                        showTomorrow -> "明日考"
                        else -> "考试"
                    }
                    ExamAgendaCard(pal = pal, exam = ex, badgeText = tag)
                    idx++
                }
                shownCourses.forEach { c ->
                    if (idx > 0) Spacer(modifier = GlanceModifier.height(5.dp))
                    AgendaItemCard(
                        pal = pal,
                        course = c,
                        prefs = payload.prefs,
                        isOngoing = !showTomorrow && isCourseOngoing(c, runtime.nowMinutes),
                    )
                    idx++
                }
                val total = examsToShow.size + listToShow.size
                if (total > 5) {
                    Spacer(modifier = GlanceModifier.height(3.dp))
                    Text(
                        text = "还有 ${total - 5} 项安排…",
                        style = TextStyle(color = pal.textSecondary, fontSize = 10.sp),
                        maxLines = 1,
                    )
                }
                Spacer(modifier = GlanceModifier.defaultWeight())
            } else {
                // 焦点时间轴 4×4：当日/明日有考试时顶部切为红色考试焦点横幅 + 其余考试/课程
                val heroExam = examsToShow.firstOrNull()
                if (heroExam != null) {
                    val examOngoing = !showTomorrow && isExamOngoing(heroExam, runtime.nowMinutes)
                    Row(
                        modifier = GlanceModifier
                            .fillMaxWidth()
                            .background(pal.dangerBg)
                            .cornerRadius(16.dp)
                            .padding(horizontal = 11.dp, vertical = 9.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column {
                            Text(
                                text = heroExam.timeRange.substringBefore("-").ifEmpty { "考试" },
                                style = TextStyle(
                                    color = pal.dangerFg,
                                    fontSize = 19.sp,
                                    fontWeight = FontWeight.Bold,
                                ),
                                maxLines = 1,
                            )
                            Text(
                                text = when {
                                    examOngoing -> "● 考试中"
                                    showTomorrow -> "明日考试"
                                    else -> "今日考试"
                                },
                                style = TextStyle(
                                    color = pal.dangerFg,
                                    fontSize = 9.5.sp,
                                    fontWeight = FontWeight.Bold,
                                ),
                                maxLines = 1,
                            )
                        }
                        Spacer(modifier = GlanceModifier.width(10.dp))
                        Column(modifier = GlanceModifier.defaultWeight()) {
                            Text(
                                text = heroExam.courseName,
                                style = TextStyle(
                                    color = pal.textPrimary,
                                    fontSize = 13.5.sp,
                                    fontWeight = FontWeight.Bold,
                                ),
                                maxLines = 1,
                            )
                            val meta = buildExamMeta(heroExam)
                            if (meta.isNotEmpty()) {
                                Text(
                                    text = meta,
                                    style = TextStyle(
                                        color = pal.textSecondary,
                                        fontSize = 10.sp,
                                    ),
                                    maxLines = 1,
                                )
                            }
                        }
                    }
                    val extraExams = examsToShow.drop(1).take(2)
                    extraExams.forEach { ex ->
                        Spacer(modifier = GlanceModifier.height(5.dp))
                        ExamAgendaCard(
                            pal = pal,
                            exam = ex,
                            badgeText = if (showTomorrow) "明日考" else "考试",
                        )
                    }
                    val restCourses = listToShow.take((3 - extraExams.size).coerceAtLeast(0))
                    restCourses.forEach { c ->
                        Spacer(modifier = GlanceModifier.height(5.dp))
                        AgendaItemCard(pal = pal, course = c, prefs = payload.prefs)
                    }
                    Spacer(modifier = GlanceModifier.defaultWeight())
                } else {
                    val hero = listToShow.first()
                    val ongoing = !showTomorrow && isCourseOngoing(hero, runtime.nowMinutes)
                    Row(
                        modifier = GlanceModifier
                            .fillMaxWidth()
                            .background(pal.accentSoft)
                            .cornerRadius(16.dp)
                            .padding(horizontal = 11.dp, vertical = 9.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column {
                            Text(
                                text = hero.startTime.ifEmpty { "${hero.startNode}-${hero.endNode}节" },
                                style = TextStyle(
                                    color = pal.accent,
                                    fontSize = 20.sp,
                                    fontWeight = FontWeight.Bold,
                                ),
                                maxLines = 1,
                            )
                            Text(
                                text = if (ongoing) "● 上课中" else if (payload.prefs.showNodes) "${hero.startNode}-${hero.endNode}节" else "焦点课程",
                                style = TextStyle(
                                    color = pal.accent,
                                    fontSize = 9.5.sp,
                                    fontWeight = FontWeight.Bold,
                                ),
                                maxLines = 1,
                            )
                        }
                        Spacer(modifier = GlanceModifier.width(10.dp))
                        Column(modifier = GlanceModifier.defaultWeight()) {
                            Text(
                                text = if (hero.isEndingCourse) "${hero.name} · 结课" else hero.name,
                                style = TextStyle(
                                    color = pal.textPrimary,
                                    fontSize = 13.5.sp,
                                    fontWeight = FontWeight.Bold,
                                ),
                                maxLines = 1,
                            )
                            val meta = buildAgendaMeta(hero, payload.prefs, isOngoing = false)
                            if (meta.isNotEmpty()) {
                                Text(
                                    text = meta,
                                    style = TextStyle(
                                        color = pal.textSecondary,
                                        fontSize = 10.sp,
                                    ),
                                    maxLines = 1,
                                )
                            }
                        }
                    }
                    val rest = listToShow.drop(1).take(3)
                    rest.forEach { c ->
                        Spacer(modifier = GlanceModifier.height(5.dp))
                        AgendaItemCard(
                            pal = pal,
                            course = c,
                            prefs = payload.prefs,
                        )
                    }
                    if (listToShow.size > 4) {
                        Spacer(modifier = GlanceModifier.height(3.dp))
                        Text(
                            text = "还有 ${listToShow.size - 4} 门课…",
                            style = TextStyle(color = pal.textSecondary, fontSize = 10.sp),
                            maxLines = 1,
                        )
                    }
                    Spacer(modifier = GlanceModifier.defaultWeight())
                }
            }

            if (!showTomorrow && payload.prefs.showTomorrow &&
                (runtime.effectiveTomorrow.isNotEmpty() || runtime.effectiveTomorrowExams.isNotEmpty())
            ) {
                Spacer(modifier = GlanceModifier.height(6.dp))
                TomorrowTeaserBar(
                    pal = pal,
                    courses = runtime.effectiveTomorrow,
                    tomorrowExams = runtime.effectiveTomorrowExams,
                    hasEarlyEight = runtime.tomorrowHasEarlyEight,
                    prefs = payload.prefs,
                )
            } else if (examsToShow.isEmpty()) {
                val nextEx = runtime.upcomingExams.firstOrNull { it.daysLeft in 0..7 }
                if (nextEx != null) {
                    Spacer(modifier = GlanceModifier.height(6.dp))
                    UpcomingExamTeaserBar(pal, nextEx)
                }
            }
        }
        WeatherTipBanner(pal, runtime.effectiveWeather)
    }
}

// ---------------------------------------------------------------------------
// 4×6 小组件（Bento 日程条 / 彩色周网格）
// ---------------------------------------------------------------------------

@Composable
private fun Widget4x6Content(runtime: WidgetRuntimeState) {
    val payload = runtime.payload
    val pal = runtime.palette
    val hasWeekend = payload.weekDays.any {
        it.dayOfWeek >= 6 && (it.courses.isNotEmpty() || it.exams.isNotEmpty())
    }
    val daysToShow = if (hasWeekend) {
        payload.weekDays.take(7)
    } else {
        payload.weekDays.filter { it.dayOfWeek <= 5 }.take(5)
    }

    Column(
        modifier = GlanceModifier
            .fillMaxSize()
            .background(pal.surface)
            .cornerRadius(24.dp)
            .clickable(actionStartActivity<MainActivity>())
            .padding(13.dp),
    ) {
        val title = when {
            runtime.isStaleCrossDay || runtime.isStaleWeek -> "课表已跨周/跨天"
            payload.prefs.weekStyle == WidgetPrefs.WEEK_COLOR_GRID -> "${payload.weekLabel} · 周课表网格"
            else -> "${payload.weekLabel} · 本周课表"
        }
        BentoHeader(
            pal = pal,
            leftText = title,
            weather = runtime.effectiveWeather,
        )
        Spacer(modifier = GlanceModifier.height(8.dp))

        if (daysToShow.isEmpty() || runtime.isStaleCrossDay || runtime.isStaleWeek) {
            EmptyBentoBox(
                pal = pal,
                title = if (runtime.isStaleCrossDay || runtime.isStaleWeek) "课表数据待同步" else "打开 AHPU Next",
                subtitle = "点击同步本周最新课表",
                modifier = GlanceModifier.fillMaxWidth().defaultWeight(),
            )
            WeatherTipBanner(pal, runtime.effectiveWeather)
            return@Column
        }

        if (payload.prefs.weekStyle == WidgetPrefs.WEEK_COLOR_GRID) {
            Row(
                modifier = GlanceModifier
                    .fillMaxWidth()
                    .defaultWeight(),
            ) {
                daysToShow.forEachIndexed { dIdx, day ->
                    if (dIdx > 0) Spacer(modifier = GlanceModifier.width(4.dp))
                    val isToday = day.dayOfWeek == runtime.todayDayOfWeek
                    Column(
                        modifier = GlanceModifier
                            .defaultWeight()
                            .fillMaxHeight(),
                    ) {
                        Box(
                            modifier = GlanceModifier
                                .fillMaxWidth()
                                .background(if (isToday) pal.accent else pal.tile)
                                .cornerRadius(8.dp)
                                .padding(vertical = 4.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(
                                text = day.label.replace("周", ""),
                                style = TextStyle(
                                    color = if (isToday) pal.onAccent else pal.textPrimary,
                                    fontSize = 10.sp,
                                    fontWeight = FontWeight.Bold,
                                    textAlign = TextAlign.Center,
                                ),
                                maxLines = 1,
                            )
                        }
                        Spacer(modifier = GlanceModifier.height(5.dp))
                        if (day.exams.isEmpty() && day.courses.isEmpty()) {
                            Box(
                                modifier = GlanceModifier
                                    .fillMaxWidth()
                                    .defaultWeight()
                                    .background(pal.tile)
                                    .cornerRadius(9.dp),
                                contentAlignment = Alignment.Center,
                            ) {
                                Text(
                                    text = "休",
                                    style = TextStyle(
                                        color = pal.textSecondary,
                                        fontSize = 10.sp,
                                    ),
                                    maxLines = 1,
                                )
                            }
                        } else {
                            var rendered = 0
                            day.exams.take(2).forEach { ex ->
                                if (rendered > 0) Spacer(modifier = GlanceModifier.height(4.dp))
                                Column(
                                    modifier = GlanceModifier
                                        .fillMaxWidth()
                                        .background(pal.dangerBg)
                                        .cornerRadius(9.dp)
                                        .padding(horizontal = 4.dp, vertical = 5.dp),
                                ) {
                                    Text(
                                        text = "考·${ex.courseName}",
                                        style = TextStyle(
                                            color = pal.dangerFg,
                                            fontSize = 9.5.sp,
                                            fontWeight = FontWeight.Bold,
                                        ),
                                        maxLines = 2,
                                    )
                                    val sub = ex.room.ifEmpty { ex.timeRange }
                                    if (sub.isNotEmpty()) {
                                        Text(
                                            text = sub,
                                            style = TextStyle(
                                                color = pal.textSecondary,
                                                fontSize = 8.5.sp,
                                            ),
                                            maxLines = 1,
                                        )
                                    }
                                }
                                rendered++
                            }
                            day.courses.take((4 - rendered).coerceAtLeast(0)).forEach { c ->
                                if (rendered > 0) Spacer(modifier = GlanceModifier.height(4.dp))
                                Column(
                                    modifier = GlanceModifier
                                        .fillMaxWidth()
                                        .background(pal.courseSoftBg(c.colorIndex))
                                        .cornerRadius(9.dp)
                                        .padding(horizontal = 4.dp, vertical = 5.dp),
                                ) {
                                    Text(
                                        text = c.name,
                                        style = TextStyle(
                                            color = pal.courseBar(c.colorIndex),
                                            fontSize = 9.5.sp,
                                            fontWeight = FontWeight.Bold,
                                        ),
                                        maxLines = 2,
                                    )
                                    val sub = if (payload.prefs.showRoom && c.room.isNotEmpty()) {
                                        c.room
                                    } else if (payload.prefs.showNodes) {
                                        "${c.startNode}-${c.endNode}"
                                    } else {
                                        c.startTime
                                    }
                                    if (sub.isNotEmpty()) {
                                        Text(
                                            text = sub,
                                            style = TextStyle(
                                                color = pal.textSecondary,
                                                fontSize = 8.5.sp,
                                            ),
                                            maxLines = 1,
                                        )
                                    }
                                }
                                rendered++
                            }
                        }
                    }
                }
            }
            WeatherTipBanner(pal, runtime.effectiveWeather)
            return@Column
        }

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
                        .background(if (highlightToday) pal.accentSoft else pal.tile)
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
                                color = if (highlightToday) pal.accent else pal.textPrimary,
                                fontSize = 11.sp,
                                fontWeight = FontWeight.Bold,
                            ),
                            maxLines = 1,
                        )
                        if (day.exams.isNotEmpty()) {
                            Text(
                                text = "考×${day.exams.size}",
                                style = TextStyle(
                                    color = pal.dangerFg,
                                    fontSize = 9.sp,
                                    fontWeight = FontWeight.Bold,
                                ),
                                maxLines = 1,
                            )
                        } else if (payload.prefs.showRemaining && day.courses.isNotEmpty()) {
                            Text(
                                text = "${day.courses.size}节",
                                style = TextStyle(
                                    color = if (highlightToday) pal.accent else pal.textSecondary,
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
                            .background(pal.divider),
                    ) {}
                    Spacer(modifier = GlanceModifier.width(8.dp))
                    if (day.exams.isEmpty() && day.courses.isEmpty()) {
                        Text(
                            text = "无课安排",
                            style = TextStyle(
                                color = pal.textSecondary,
                                fontSize = 10.5.sp,
                            ),
                            maxLines = 1,
                            modifier = GlanceModifier.defaultWeight(),
                        )
                    } else {
                        val rowCap = if (hasWeekend) 2 else 3
                        Column(modifier = GlanceModifier.defaultWeight()) {
                            var rendered = 0
                            day.exams.take(rowCap).forEach { ex ->
                                if (rendered > 0) Spacer(modifier = GlanceModifier.height(2.dp))
                                val exLine = listOfNotNull(
                                    "[考] ${ex.courseName}",
                                    ex.timeRange.takeIf { it.isNotEmpty() },
                                    ex.room.takeIf { it.isNotEmpty() && payload.prefs.showRoom },
                                ).joinToString(" · ")
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Box(
                                        modifier = GlanceModifier
                                            .width(3.dp)
                                            .height(10.dp)
                                            .background(pal.dangerFg)
                                            .cornerRadius(99.dp),
                                    ) {}
                                    Spacer(modifier = GlanceModifier.width(5.dp))
                                    Text(
                                        text = exLine,
                                        style = TextStyle(
                                            color = pal.dangerFg,
                                            fontSize = 10.5.sp,
                                            fontWeight = FontWeight.Bold,
                                        ),
                                        maxLines = 1,
                                        modifier = GlanceModifier.defaultWeight(),
                                    )
                                }
                                rendered++
                            }
                            day.courses.take((rowCap - rendered).coerceAtLeast(0)).forEach { c ->
                                if (rendered > 0) Spacer(modifier = GlanceModifier.height(2.dp))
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
                                            .background(pal.courseBar(c.colorIndex))
                                            .cornerRadius(99.dp),
                                    ) {}
                                    Spacer(modifier = GlanceModifier.width(5.dp))
                                    Text(
                                        text = line,
                                        style = TextStyle(
                                            color = pal.textPrimary,
                                            fontSize = 10.5.sp,
                                            fontWeight = FontWeight.Medium,
                                        ),
                                        maxLines = 1,
                                        modifier = GlanceModifier.defaultWeight(),
                                    )
                                }
                                rendered++
                            }
                        }
                    }
                }
            }
        }
        WeatherTipBanner(pal, runtime.effectiveWeather)
    }
}
