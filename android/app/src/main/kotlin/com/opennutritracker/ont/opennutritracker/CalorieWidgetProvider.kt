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

    /** API 31+ hands the launcher one layout per size class and lets it
     * pick for each size it shows the widget at, portrait and landscape.
     * Before that, one layout per orientation: a portrait widget has the
     * minimum width and the maximum height, a landscape one the maximum
     * width and the minimum height, 109dp for two rows on the Pixel
     * launcher. An option a launcher leaves out reads as 0, which the
     * compact narrow layout covers. */
    fun render(
        context: Context,
        manager: AppWidgetManager,
        appWidgetId: Int,
        options: Bundle,
    ) {
        val fontScale = context.resources.configuration.fontScale
        val views = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            RemoteViews(
                sizeSteps(fontScale).associate { (widthDp, heightDp) ->
                    SizeF(widthDp.toFloat(), heightDp) to
                        build(context, widthDp, heightDp, fontScale)
                },
            )
        } else {
            fun viewsFor(width: String, height: String) = build(
                context,
                options.getInt(width, 0),
                options.getInt(height, 0).toFloat(),
                fontScale,
            )
            val landscape = viewsFor(
                AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH,
                AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT,
            )
            val portrait = viewsFor(
                AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH,
                AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT,
            )
            RemoteViews(landscape, portrait)
        }
        manager.updateAppWidget(appWidgetId, views)
    }

    /** The width and height in dp from which on the widget looks different:
     * another layout, or one more button (#832). A launcher takes the closest
     * one that fits, so the wide layout also needs a step at the height where
     * the narrow one gets its buttons. Without it, a widget a little too low
     * for the wide layout's buttons would lose its macro rows to the narrow
     * layout with buttons. RemoteViews takes 16 sizes at most. */
    private fun sizeSteps(fontScale: Float): List<Pair<Int, Float>> {
        val layouts = WidgetSize.entries.map { it.minWidthDp to it.minHeightDp(fontScale) }
        if (snapshot == null) return layouts
        val narrowRowDp = WidgetSize.NARROW.minHeightDp(fontScale) + QuickAction.ROW_DP
        val wideRowDp = WidgetSize.WIDE.minHeightDp(fontScale) + QuickAction.ROW_DP
        return layouts +
            QuickAction.entries.map { it.minWidthDp to narrowRowDp } +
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
            showContent(views, size)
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
        views: RemoteViews,
        size: WidgetSize,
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
        val goalId = if (wide) R.id.calorie_widget_goal_wide else R.id.calorie_widget_goal_caption
        views.setTextViewText(goalId, figureLabel("goal", "/ $goalKcal"))

        // Replaces the placeholder's "Open the app": a launcher may reapply
        // these views to the hierarchy that showed the placeholder.
        views.setContentDescription(
            R.id.calorie_widget_root,
            figureLabel("accessibility", "$consumedKcal / $goalKcal $unit"),
        )

        val macros = snapshot?.optJSONObject("macros")
        val gram = label("gram", FALLBACK_GRAM)
        showMacroRow(
            views,
            rowId = R.id.calorie_widget_row_protein,
            nameId = R.id.calorie_widget_protein_name,
            valueId = R.id.calorie_widget_protein_value,
            percentId = R.id.calorie_widget_protein_pct,
            hidden = isHidden("protein"),
            name = label("protein", FALLBACK_PROTEIN),
            intakeG = macros?.optJSONObject("protein")?.optInt("g", 0) ?: 0,
            goalG = macros?.optJSONObject("protein")?.optInt("goalG", 0) ?: 0,
            gram = gram,
        )
        showMacroRow(
            views,
            rowId = R.id.calorie_widget_row_carbs,
            nameId = R.id.calorie_widget_carbs_name,
            valueId = R.id.calorie_widget_carbs_value,
            percentId = R.id.calorie_widget_carbs_pct,
            hidden = isHidden("carbs"),
            name = label("carbs", FALLBACK_CARBS),
            intakeG = macros?.optJSONObject("carbs")?.optInt("g", 0) ?: 0,
            goalG = macros?.optJSONObject("carbs")?.optInt("goalG", 0) ?: 0,
            gram = gram,
        )
        showMacroRow(
            views,
            rowId = R.id.calorie_widget_row_fat,
            nameId = R.id.calorie_widget_fat_name,
            valueId = R.id.calorie_widget_fat_value,
            percentId = R.id.calorie_widget_fat_pct,
            hidden = isHidden("fat"),
            name = label("fat", FALLBACK_FAT),
            intakeG = macros?.optJSONObject("fat")?.optInt("g", 0) ?: 0,
            goalG = macros?.optJSONObject("fat")?.optInt("goalG", 0) ?: 0,
            gram = gram,
        )
    }

    /** Whether the person hides this macro in the app, which then writes no
     * figure for it. */
    private fun isHidden(macro: String): Boolean {
        val hidden = labels.optJSONArray("hidden") ?: return false
        return (0 until hidden.length()).any { hidden.optString(it) == macro }
    }

    private fun showMacroRow(
        views: RemoteViews,
        rowId: Int,
        nameId: Int,
        valueId: Int,
        percentId: Int,
        hidden: Boolean,
        name: String,
        intakeG: Int,
        goalG: Int,
        gram: String,
    ) {
        views.setViewVisibility(rowId, if (hidden) View.GONE else View.VISIBLE)
        if (hidden) return
        // The name's color stays the layout's, which the launcher reads again
        // when dark mode changes; one set here would keep the old mode's.
        views.setTextViewText(nameId, name)
        // A macro goal of zero means the figure is not known yet, and
        // nothing about it is shown rather than an unreachable split.
        if (goalG > 0) {
            val percent = (intakeG.toDouble() / goalG * 100).toInt()
            views.setTextViewText(valueId, "$intakeG $gram")
            views.setTextViewText(percentId, "$percent%")
        } else {
            views.setTextViewText(valueId, "")
            views.setTextViewText(percentId, "")
        }
    }

    companion object {
        private const val RING_MAX = 10_000
        private const val DAY_END_REQUEST = 1
        private const val DAY_END_WINDOW_MS = 60_000L

        private const val FALLBACK_TITLE = "Calories"
        private const val FALLBACK_UNIT = "kcal"
        private const val FALLBACK_GRAM = "g"
        private const val FALLBACK_PROTEIN = "protein"
        private const val FALLBACK_CARBS = "carbs"
        private const val FALLBACK_FAT = "fat"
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
            return WidgetView(snapshot, labels)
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
 * enough for a name, "123 g" and the 44dp percentage, where 168
 * left them 32dp. */
private const val WIDE_MIN_DP = 260
