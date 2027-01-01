package com.opennutritracker.ont.opennutritracker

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
import kotlin.math.roundToInt
import org.json.JSONObject

/**
 * The Android water widget (#532): today's water against the goal, and a
 * button that adds a glass without opening the app. A tap anywhere else
 * opens the app at the water entry.
 *
 * Shows what `WaterWidgetSnapshot` (lib/core/utils/widget) stored plus what
 * is still in [WaterWidgetQueue]. A later day than the snapshot's starts at
 * 0: whatever else is logged is logged in the app, and opening the app
 * stores a new snapshot.
 */
class WaterWidgetProvider : AppWidgetProvider() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == ACTION_ADD) addWater(context) else super.onReceive(context, intent)
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val snapshot = WidgetDay.readJson(context, SNAPSHOT_KEY)
        val day = WidgetDay.of(snapshot)
        val daysSince = day?.daysSince()
        for (id in appWidgetIds) {
            val views = if (snapshot == null || day == null || daysSince == null || daysSince < 0) {
                placeholder(context)
            } else {
                figures(context, snapshot, day, appWidgetManager.getAppWidgetOptions(id))
            }
            appWidgetManager.updateAppWidget(id, views)
        }

        if (day != null && daysSince != null && daysSince >= 0) {
            day.scheduleUpdate(context, appWidgetManager, javaClass, daysAhead = daysSince + 1)
        } else {
            WidgetDay.cancelUpdate(context, appWidgetManager, javaClass)
        }
    }

    /** Below Android 12 the layout is picked here and not by the launcher. */
    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) = onUpdate(context, appWidgetManager, intArrayOf(appWidgetId))

    /**
     * Logs for the profile and with the amount the snapshot names now. It is
     * gone once the app has cleared the widget, as in a wipe or a profile
     * switch: a tap on the button it still showed then logs nothing.
     */
    private fun addWater(context: Context) {
        val snapshot = WidgetDay.readJson(context, SNAPSHOT_KEY)
        val ml = snapshot?.optInt("addMl", 0) ?: 0
        val profile = snapshot?.optString("profile", "").orEmpty()
        if (ml > 0 && profile.isNotEmpty()) WaterWidgetQueue.add(context, ml, profile)

        val manager = AppWidgetManager.getInstance(context)
        onUpdate(context, manager, manager.getAppWidgetIds(ComponentName(context, javaClass)))
    }

    private fun figures(
        context: Context,
        snapshot: JSONObject,
        day: WidgetDay,
        options: Bundle,
    ): RemoteViews {
        val texts = snapshot.optJSONObject("texts")
        val unit = texts?.optString("unit", "").orEmpty()
        if (unit.isEmpty()) return placeholder(context)

        val profile = snapshot.optString("profile", "")
        val ml = (if (day.daysSince() == 0L) snapshot.optInt("ml", 0) else 0) +
            WaterWidgetQueue.entries(context)
                .filter { it.profile == profile && day.isToday(it.clock) }
                .sumOf { it.ml }
        val amount = "${(ml / snapshot.optDouble("mlPerUnit", 1.0)).roundToInt()} $unit"
        val goalMl = snapshot.optInt("goalMl", 0)
        val add = texts?.optString("add", "").orEmpty()

        fun build(heightDp: Int) = views(context).apply {
            val roomy = add.isEmpty() || heightDp >= ROOMY_HEIGHT_DP
            val showGoal = if (roomy && goalMl > 0) View.VISIBLE else View.GONE
            setViewVisibility(R.id.water_widget_header, if (roomy) View.VISIBLE else View.GONE)
            setViewVisibility(R.id.water_widget_amount, View.VISIBLE)
            setTextViewText(R.id.water_widget_amount, amount)
            setViewVisibility(R.id.water_widget_hint, showGoal)
            setTextViewText(R.id.water_widget_hint, texts?.optString("goal", ""))
            setViewVisibility(R.id.water_widget_bar, showGoal)
            setProgressBar(R.id.water_widget_bar, goalMl, ml.coerceIn(0, goalMl.coerceAtLeast(0)), false)
            setContentDescription(
                R.id.water_widget_root,
                texts?.optString("accessibility", "").orEmpty().replace("{amount}", amount),
            )
            setOnClickPendingIntent(R.id.water_widget_root, QuickAction.WATER.pendingIntent(context))
            setViewVisibility(R.id.water_widget_add, if (add.isEmpty()) View.GONE else View.VISIBLE)
            setTextViewText(R.id.water_widget_add, add)
            setContentDescription(R.id.water_widget_add, texts?.optString("addAccessibility", add))
            setOnClickPendingIntent(R.id.water_widget_add, addIntent(context))
        }

        // As in CalorieWidgetProvider: from Android 12 on the launcher picks
        // by the size it shows, before that there is one per orientation.
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            RemoteViews(
                listOf(MIN_HEIGHT_DP, ROOMY_HEIGHT_DP).associate {
                    SizeF(MIN_WIDTH_DP, it.toFloat()) to build(it)
                },
            )
        } else {
            RemoteViews(
                build(options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0)),
                build(options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 0)),
            )
        }
    }

    /** Nothing stored, as after a wipe, or a stored day that is still to
     * come, as after the clock moved back: the title over "Open the app". */
    private fun placeholder(context: Context): RemoteViews = views(context).apply {
        val hint = label(context, "openApp", "Open the app")
        setViewVisibility(R.id.water_widget_header, View.VISIBLE)
        setViewVisibility(R.id.water_widget_amount, View.GONE)
        setViewVisibility(R.id.water_widget_bar, View.GONE)
        setViewVisibility(R.id.water_widget_add, View.GONE)
        setViewVisibility(R.id.water_widget_hint, View.VISIBLE)
        setTextViewText(R.id.water_widget_hint, hint)
        setContentDescription(
            R.id.water_widget_root,
            "${label(context, "title", FALLBACK_TITLE)}. $hint",
        )
        // There may be no profile yet to log water for.
        context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
            setOnClickPendingIntent(
                R.id.water_widget_root,
                PendingIntent.getActivity(context, 0, it, INTENT_FLAGS),
            )
        }
    }

    private fun views(context: Context) =
        RemoteViews(context.packageName, R.layout.water_widget).apply {
            setTextViewText(R.id.water_widget_title, label(context, "title", FALLBACK_TITLE))
        }

    /** In the foreground queue, or a busy device lets the tap wait. */
    private fun addIntent(context: Context): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            0,
            Intent(context, javaClass)
                .setAction(ACTION_ADD)
                .addFlags(Intent.FLAG_RECEIVER_FOREGROUND),
            INTENT_FLAGS,
        )

    private fun label(context: Context, name: String, fallback: String): String =
        WidgetDay.readJson(context, LABELS_KEY)?.optString(name, "")
            .orEmpty()
            .ifEmpty { fallback }

    companion object {
        private const val SNAPSHOT_KEY = "ont_water_snapshot"
        private const val LABELS_KEY = "ont_water_labels"
        private const val FALLBACK_TITLE = "Water"
        private const val ACTION_ADD = "com.opennutritracker.water_widget.ADD"
        private const val INTENT_FLAGS =
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT

        /** The smallest size in water_widget_info.xml. */
        private const val MIN_WIDTH_DP = 110f
        private const val MIN_HEIGHT_DP = 110

        /** From this height on the title and the goal fit above the button,
         * each line as high as it is without the button at 110dp. */
        private const val ROOMY_HEIGHT_DP = 160
    }
}
