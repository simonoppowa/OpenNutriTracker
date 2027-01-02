package com.opennutritracker.ont.opennutritracker

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import org.json.JSONObject

/**
 * The Android calorie home-screen widget.
 *
 * Reads the snapshot the Flutter side writes through `home_widget`
 * (`CalorieWidgetSnapshot` in lib/core/utils/widget): one JSON string
 * under `ont_calorie_snapshot` in the plugin's shared-preferences file,
 * plus translated labels under `ont_calorie_labels`. The day boundary
 * matches `DayBoundaryCalc`: take the offset off the local clock reading,
 * then its Gregorian day. When that day no longer matches the snapshot's, the
 * widget shows its placeholder instead of yesterday's intake.
 */
class CalorieWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        WidgetView.refreshAll(context, appWidgetManager, appWidgetIds)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        WidgetView.refreshOne(context, appWidgetManager, appWidgetId, newOptions)
    }
}

/** One re-render's inputs: snapshot figures, macros, figure labels, and
 * the language-only labels, read in one pass per widget update. */
private class WidgetView private constructor(
    private val snapshot: JSONObject?,
    private val labels: JSONObject,
    private val macros: WidgetMacros?,
) {
    private val consumedKcal: Int = snapshot?.optInt("consumed", 0) ?: 0
    private val goalKcal: Int = snapshot?.optInt("goal", 0) ?: 0

    /** Same rule as `DayBoundaryCalc` on the Dart side and the iOS
     * extension: take the offset off the clock reading, not off elapsed
     * time, so a clock change the same night does not move the boundary. */
    private val isCurrent: Boolean
        get() {
            if (snapshot == null) return false
            // No goal means no figures to show (the Dart side writes
            // hasData false and zeros), so the placeholder stands in.
            if (!snapshot.optBoolean("hasData", false) || goalKcal <= 0) return false
            val storedDay = snapshot.optString("day", "")
            if (storedDay.isEmpty()) return false
            val offset = snapshot.optInt("offsetMinutes", 0)
            if (offset < 0 || offset >= 24 * 60) return false
            val shifted = LocalDateTime.now().minusMinutes(offset.toLong())
            return shifted.toLocalDate().toString() == storedDay
        }

    /** Figure labels live inside the snapshot JSON under `labels`,
     * written beside the figures they describe in one value. */
    private fun figureLabel(name: String, fallback: String? = null): String? {
        val value = snapshot?.optJSONObject("labels")?.optString(name, "").orEmpty()
        return if (value.isEmpty()) fallback else value
    }

    private fun label(name: String, fallback: String): String {
        val value = labels.optString(name, "")
        return if (value.isEmpty()) fallback else value
    }

    /** API 31+ hands the launcher one layout for each size it says it shows
     * the widget at. A launcher that does not say gets one per size class
     * and picks. Before API 31, one layout per orientation; an option a
     * launcher leaves out reads as 0, which the compact narrow layout
     * covers. */
    fun render(
        context: Context,
        manager: AppWidgetManager,
        appWidgetId: Int,
        options: Bundle,
    ) {
        val fontScale = context.resources.configuration.fontScale
        val views = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val steps = reportedSizes(options).ifEmpty {
                sizeSteps(fontScale).map { (widthDp, heightDp) ->
                    SizeF(widthDp.toFloat(), heightDp)
                }
            }
            RemoteViews(
                steps.associateWith { build(context, it.width.toInt(), it.height, fontScale) },
            )
        } else {
            val (landscape, portrait) = orientationSizes(options).map {
                build(context, it.width.toInt(), it.height, fontScale)
            }
            RemoteViews(landscape, portrait)
        }
        manager.updateAppWidget(appWidgetId, views)
    }

    /** The sizes in dp the launcher shows the widget at: portrait and
     * landscape, and those of the other screen of a foldable. One made
     * before API 31 only has the options those are read from. Empty when it
     * passes neither. RemoteViews takes 16 sizes at most. */
    @Suppress("DEPRECATION")
    private fun reportedSizes(options: Bundle): List<SizeF> =
        options.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES)
            .orEmpty()
            .ifEmpty { orientationSizes(options) }
            .filter { it.width > 0 && it.height > 0 }
            .distinct()
            .take(16)

    /** The landscape and the portrait size: a portrait widget has the
     * minimum width and the maximum height, a landscape one the maximum
     * width and the minimum height, 109dp for two rows on the Pixel
     * launcher. */
    private fun orientationSizes(options: Bundle): List<SizeF> {
        fun size(width: String, height: String) =
            SizeF(options.getInt(width, 0).toFloat(), options.getInt(height, 0).toFloat())
        return listOf(
            size(
                AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH,
                AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT,
            ),
            size(
                AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH,
                AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT,
            ),
        )
    }

    /** The width and height in dp from which on the widget gets another
     * layout or one more button (#832), for a launcher that passes no size.
     * There are none for the macros under the narrow body's ring, which such
     * a launcher does not show. It takes the closest one that fits, so the
     * wide layout also needs a step at the height where the narrow one gets
     * its buttons. Without it, a widget a little too low for the wide
     * layout's buttons would lose its macro rows to the narrow layout with
     * buttons. RemoteViews takes 16 sizes at most. */
    private fun sizeSteps(fontScale: Float): List<Pair<Int, Float>> {
        val layouts = WidgetSize.entries.map { it.minWidthDp to it.minHeightDp(fontScale) }
        if (snapshot == null) return layouts
        val narrowRowDp = WidgetSize.NARROW.minHeightDp(fontScale) + QuickAction.ROW_DP
        val wideRowDp = WidgetSize.WIDE.minHeightDp(fontScale) + QuickAction.ROW_DP
        return layouts +
            QuickAction.entries.map {
                // A button that needs the wide layout's width needs its height.
                it.minWidthDp to if (it.minWidthDp < WIDE_MIN_DP) narrowRowDp else wideRowDp
            } +
            listOf(WIDE_MIN_DP to narrowRowDp, WIDE_MIN_DP to wideRowDp)
    }

    private fun build(
        context: Context,
        widthDp: Int,
        heightDp: Float,
        fontScale: Float,
    ): RemoteViews {
        val size = WidgetSize.forSize(widthDp, heightDp, fontScale)
        val views = RemoteViews(context.packageName, size.layoutId)
        views.setOnClickPendingIntent(
            R.id.calorie_widget_root,
            PendingIntent.getActivity(
                context,
                0,
                context.packageManager.getLaunchIntentForPackage(context.packageName)
                    ?: Intent(context, MainActivity::class.java),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            ),
        )

        if (isCurrent) {
            showContent(context, views, size, widthDp, heightDp, fontScale)
        } else {
            showPlaceholder(views)
        }

        // The compact layout has no button row: it is for heights that are
        // short of room for the figures alone.
        if (!size.compact) {
            QuickAction.showRow(
                context, views, labels,
                widthDp = widthDp,
                // Without a snapshot there is no profile to log for: the app
                // was never set up, or its data was just wiped.
                heightDp = if (snapshot == null) 0f else heightDp,
                // The placeholder is lower than either body.
                contentDp = (if (isCurrent) size else WidgetSize.NARROW)
                    .minHeightDp(fontScale),
                // Only stored while it is off.
                activityTracking = snapshot?.optBoolean("activityTracking", true) ?: true,
            )
        }
        return views
    }

    /** Asks for one more update when the snapshot's logical day ends, so
     * yesterday's intake is replaced by the placeholder then rather than at
     * the next 30-minute poll. A window rather than `set()`, which
     * Android stretched to an hour; Android 12 widens the one-minute window
     * asked for here to ten minutes. No exact alarm, which would need its
     * own permission. Non-waking: it lands the next time the
     * device is awake after the boundary, which is when anyone can see
     * the widget. One alarm for all instances, replaced on every update;
     * nothing is scheduled while the placeholder shows. */
    fun scheduleDayEnd(context: Context, manager: AppWidgetManager) {
        val alarms = context.getSystemService(AlarmManager::class.java) ?: return
        val ids = manager.getAppWidgetIds(
            ComponentName(context, CalorieWidgetProvider::class.java),
        )
        val intent = Intent(context, CalorieWidgetProvider::class.java)
            .setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
            .putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
        val pending = PendingIntent.getBroadcast(
            context,
            DAY_END_REQUEST,
            intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val dayEnd = if (isCurrent) dayEndMillis() else null
        if (dayEnd == null) {
            alarms.cancel(pending)
        } else {
            alarms.setWindow(AlarmManager.RTC, dayEnd, DAY_END_WINDOW_MS, pending)
        }
    }

    /** The end of the snapshot's logical day: when the clock in the device's
     * zone reads the offset on the next date. Same rule as `nextBoundary()`
     * on the Dart side. A boundary a clock change skips resolves to the
     * change itself, the first moment past it, and one it repeats to the
     * earlier of the two, which is when `isCurrent` already rejects the
     * snapshot. */
    private fun dayEndMillis(): Long? {
        val day = snapshot?.optString("day", "").orEmpty()
        val date = runCatching { LocalDate.parse(day) }.getOrNull() ?: return null
        val offset = snapshot?.optInt("offsetMinutes", 0) ?: 0
        val zone = ZoneId.systemDefault()
        val end = date.plusDays(1).atStartOfDay().plusMinutes(offset.toLong())
        val skipped = zone.rules.getTransition(end)?.takeIf { it.isGap }
        return (skipped?.instant ?: end.atZone(zone).toInstant())
            // A second past the boundary, so the update reads the new day.
            .plusSeconds(1)
            .toEpochMilli()
    }

    private fun showPlaceholder(views: RemoteViews) {
        val title = label("title", FALLBACK_TITLE)
        views.setViewVisibility(R.id.calorie_widget_title, View.VISIBLE)
        views.setTextViewText(R.id.calorie_widget_title, title)
        views.setViewVisibility(R.id.calorie_widget_body_wide, View.GONE)
        views.setViewVisibility(R.id.calorie_widget_body_narrow, View.GONE)
        views.setViewVisibility(R.id.calorie_widget_placeholder, View.VISIBLE)
        views.setTextViewText(R.id.calorie_widget_placeholder_title, title)
        views.setTextViewText(
            R.id.calorie_widget_placeholder_hint,
            label("openApp", FALLBACK_HINT),
        )
        views.setContentDescription(
            R.id.calorie_widget_root,
            label("openApp", FALLBACK_HINT),
        )
    }

    private fun showContent(
        context: Context,
        views: RemoteViews,
        size: WidgetSize,
        widthDp: Int,
        heightDp: Float,
        fontScale: Float,
    ) {
        val wide = size.wide
        val title = label("title", FALLBACK_TITLE)
        val unit = label("unit", FALLBACK_UNIT)
        // The narrow body has no room to spare; the goal caption under the
        // ring already says what a title would. Neither does a compact one.
        views.setViewVisibility(
            R.id.calorie_widget_title,
            if (wide && !size.compact) View.VISIBLE else View.GONE,
        )
        views.setTextViewText(R.id.calorie_widget_title, "$title ($unit)")
        views.setViewVisibility(R.id.calorie_widget_placeholder, View.GONE)
        views.setViewVisibility(R.id.calorie_widget_body_wide, if (wide) View.VISIBLE else View.GONE)
        views.setViewVisibility(R.id.calorie_widget_body_narrow, if (wide) View.GONE else View.VISIBLE)
        val ringId = if (wide) R.id.calorie_widget_ring_wide else R.id.calorie_widget_ring_narrow
        val consumedId = if (wide) R.id.calorie_widget_consumed_wide else R.id.calorie_widget_consumed_narrow
        val unitId = if (wide) R.id.calorie_widget_unit_wide else R.id.calorie_widget_unit_narrow

        val progress = if (goalKcal > 0) {
            (consumedKcal.toDouble() / goalKcal * RING_MAX).toInt().coerceIn(0, RING_MAX)
        } else 0
        views.setProgressBar(ringId, RING_MAX, progress, false)
        views.setTextViewText(consumedId, "$consumedKcal")
        views.setTextViewText(unitId, unit)

        // "of 2000" travels beside the figures, so it always describes
        // what is on screen, in the app's language.
        val goal = figureLabel("goal", "/ $goalKcal").orEmpty()
        val goalId = if (wide) R.id.calorie_widget_goal_wide else R.id.calorie_widget_goal_caption
        views.setTextViewText(goalId, goal)

        val shownMacros = if (wide) {
            showMacrosBesideRing(views, size, widthDp, heightDp, fontScale)
        } else {
            showMacrosUnderRing(context, views, size, goal, widthDp, heightDp, fontScale)
        }

        // Replaces the placeholder's "Open the app": a launcher may reapply
        // these views to the hierarchy that showed the placeholder.
        val calories = figureLabel("accessibility", "$consumedKcal / $goalKcal $unit").orEmpty()
        views.setContentDescription(
            R.id.calorie_widget_root,
            shownMacros?.spokenAfter(calories) ?: calories,
        )
    }

    /** Returns the macros if they fit beside the ring, and hides the rows
     * otherwise. */
    private fun showMacrosBesideRing(
        views: RemoteViews,
        size: WidgetSize,
        widthDp: Int,
        heightDp: Float,
        fontScale: Float,
    ): WidgetMacros? {
        if (macros == null) {
            WidgetMacros.hideWide(views)
            return null
        }
        val ring = if (size.compact) COMPACT_RING_DP else RING_DP
        val body = when {
            size.compact -> heightDp
            QuickAction.fitsHeight(heightDp, size.minHeightDp(fontScale)) ->
                heightDp - TITLE_DP * fontScale - TITLE_BOTTOM_DP - QuickAction.ROW_DP
            else -> heightDp - TITLE_DP * fontScale - TITLE_BOTTOM_DP
        }
        val shows = macros.showWide(
            views,
            widthDp = (widthDp - WidgetMacros.WIDGET_PADDING_DP - ring - RING_END_DP).toFloat(),
            heightDp = body - WidgetMacros.WIDGET_PADDING_DP,
            fontScale = fontScale,
        )
        return macros.takeIf { shows }
    }

    /** Shows the macros under the narrow body's ring if the widget is high
     * enough for them and the buttons, which it had first. The goal caption
     * moves into the ring, as in the wide body, when its line is what is
     * missing: a widget of two rows is 209dp high on the Pixel launcher. */
    private fun showMacrosUnderRing(
        context: Context,
        views: RemoteViews,
        size: WidgetSize,
        goal: String,
        widthDp: Int,
        heightDp: Float,
        fontScale: Float,
    ): WidgetMacros? {
        val fitting = macros?.takeIf { !size.compact && it.fitNarrow(widthDp, fontScale) }
        val withoutCaptionDp = WidgetMacros.WIDGET_PADDING_DP + NARROW_RING_DP +
            QuickAction.ROW_DP + (fitting?.narrowHeightDp ?: 0f)
        val withCaptionDp = withoutCaptionDp + CAPTION_TOP_DP +
            WidgetMacros.textHeightDp(context, goal, CAPTION_SP)
        fun fitsInRing(text: String) =
            WidgetMacros.textWidthDp(context, text, GOAL_IN_RING_SP) <= GOAL_IN_RING_DP
        val goalInRing = listOf(goal, "/ $goalKcal").firstOrNull(::fitsInRing)

        val showsCaption = heightDp >= withCaptionDp
        val shown = fitting?.takeIf {
            showsCaption || heightDp >= withoutCaptionDp && goalInRing != null
        }
        val showsGoalInRing = shown != null && !showsCaption
        views.setViewVisibility(
            R.id.calorie_widget_goal_caption,
            if (showsGoalInRing) View.GONE else View.VISIBLE,
        )
        views.setViewVisibility(
            R.id.calorie_widget_goal_narrow,
            if (showsGoalInRing) View.VISIBLE else View.GONE,
        )
        views.setTextViewText(R.id.calorie_widget_goal_narrow, goalInRing.orEmpty())
        if (shown != null) shown.showNarrow(views) else WidgetMacros.hideNarrow(views)
        return shown
    }

    companion object {
        private const val RING_MAX = 10_000
        private const val DAY_END_REQUEST = 1
        private const val DAY_END_WINDOW_MS = 60_000L

        /** Sizes in calorie_widget and calorie_widget_compact: the wide
         * body's ring and the margin after it, and the title's line with
         * its margin. */
        private const val RING_DP = 104
        private const val COMPACT_RING_DP = 82
        private const val RING_END_DP = 8
        private const val TITLE_DP = 21.5f
        private const val TITLE_BOTTOM_DP = 4

        /** The narrow body in calorie_widget: its ring, and the goal caption
         * with its margin. */
        private const val NARROW_RING_DP = 88
        private const val CAPTION_TOP_DP = 4
        private const val CAPTION_SP = 12f

        /** The goal inside the narrow body's ring: its text size, and the
         * width the hole has at that line. */
        private const val GOAL_IN_RING_SP = 10f
        private const val GOAL_IN_RING_DP = 40f

        private const val FALLBACK_TITLE = "Calories"
        private const val FALLBACK_UNIT = "kcal"
        private const val FALLBACK_HINT = "Open the app"

        /** The plugin's shared-preferences file is shared by both keys;
         * one read per update, parsed twice at most. */
        private fun readJson(context: Context, key: String): JSONObject? {
            val raw = context
                .getSharedPreferences(PREFERENCES_FILE, Context.MODE_PRIVATE)
                .getString(key, null) ?: return null
            return runCatching { JSONObject(raw) }.getOrNull()
        }

        private fun read(context: Context): WidgetView {
            val labels = readJson(context, LABELS_KEY) ?: JSONObject()
            val snapshot = readJson(context, SNAPSHOT_KEY)
            return WidgetView(snapshot, labels, WidgetMacros.of(context, snapshot, labels))
        }

        fun refreshAll(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetIds: IntArray,
        ) {
            for (appWidgetId in appWidgetIds) {
                refreshOne(
                    context,
                    appWidgetManager,
                    appWidgetId,
                    appWidgetManager.getAppWidgetOptions(appWidgetId),
                )
            }
        }

        fun refreshOne(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
            options: Bundle,
        ) {
            val view = read(context)
            view.render(context, appWidgetManager, appWidgetId, options)
            view.scheduleDayEnd(context, appWidgetManager)
        }

        /** Matches `HomeWidgetPlugin.PREFERENCES` in the `home_widget`
         * plugin (that constant is internal to the plugin's module, so it
         * is restated here with the file name it actually writes). */
        private const val PREFERENCES_FILE = "HomeWidgetPreferences"
        private const val LABELS_KEY = "ont_calorie_labels"
        private const val SNAPSHOT_KEY = "ont_calorie_snapshot"
    }
}

/** The layout for a size: the body by width, the ring size by height.
 * Each entry applies from its minimum width and height up, in dp; the
 * last one that fits wins. Launchers on API 31+ pick the same one: the
 * closest of the sizes that fit. */
private enum class WidgetSize(
    val layoutId: Int,
    val wide: Boolean,
    val compact: Boolean,
) {
    NARROW_COMPACT(R.layout.calorie_widget_compact, false, true),
    NARROW(R.layout.calorie_widget, false, false),
    WIDE_COMPACT(R.layout.calorie_widget_compact, true, true),
    WIDE(R.layout.calorie_widget, true, false);

    val minWidthDp: Int
        get() = if (wide) WIDE_MIN_DP else 0

    /** The height calorie_widget needs, with about 2dp to spare: 24dp
     * padding, the ring, its 4dp margin and the line of text outside the
     * ring, which grows with the system font size. At the default size
     * that is 156dp for the wide body and 134dp for the narrow one. Below
     * these heights, calorie_widget_compact. */
    fun minHeightDp(fontScale: Float): Float = when {
        compact -> 0f
        wide -> 134 + 22 * fontScale
        else -> 118 + 16 * fontScale
    }

    companion object {
        fun forSize(widthDp: Int, heightDp: Float, fontScale: Float): WidgetSize =
            entries.last {
                widthDp >= it.minWidthDp && heightDp >= it.minHeightDp(fontScale)
            }
    }
}

/** Below this width in dp, the granted cell span only fits the
 * ring; above it, the macro rows sit beside it. The 24dp padding,
 * the 104dp ring and its 8dp margin leave the rows 124dp here:
 * enough for a name and "50/125 g", where 168 left them 32dp. The
 * percentage needs more. */
private const val WIDE_MIN_DP = 260
