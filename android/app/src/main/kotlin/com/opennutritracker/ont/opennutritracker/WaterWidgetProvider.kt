package com.opennutritracker.ont.opennutritracker

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject

/**
 * The Android water widget (#532): today's water against the goal. A tap
 * opens the app at the water entry.
 *
 * Shows what `WaterWidgetSnapshot` (lib/core/utils/widget) stored. On a
 * later day than the snapshot's it shows the texts for an empty day: water
 * is only logged in the app, and opening the app stores a new snapshot.
 */
class WaterWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val snapshot = WidgetDay.readJson(context, SNAPSHOT_KEY)
        val day = WidgetDay.of(snapshot)
        val daysSince = day?.daysSince()
        val views = when {
            snapshot == null || daysSince == null || daysSince < 0 -> placeholder(context)
            daysSince == 0L -> figures(context, snapshot, "texts", snapshot.optInt("ml", 0))
            else -> figures(context, snapshot, "nextDayTexts", 0)
        }
        appWidgetManager.updateAppWidget(appWidgetIds, views)

        if (day != null && daysSince == 0L) {
            day.scheduleUpdate(context, appWidgetManager, javaClass, daysAhead = 1)
        } else {
            WidgetDay.cancelUpdate(context, appWidgetManager, javaClass)
        }
    }

    private fun figures(
        context: Context,
        snapshot: JSONObject,
        textsKey: String,
        ml: Int,
    ): RemoteViews {
        val texts = snapshot.optJSONObject(textsKey)
        val amount = texts?.optString("amount", "").orEmpty()
        if (amount.isEmpty()) return placeholder(context)
        val goalMl = snapshot.optInt("goalMl", 0)
        val hasGoal = if (goalMl > 0) View.VISIBLE else View.GONE

        return views(context).apply {
            setViewVisibility(R.id.water_widget_amount, View.VISIBLE)
            setTextViewText(R.id.water_widget_amount, amount)
            setViewVisibility(R.id.water_widget_hint, hasGoal)
            setTextViewText(R.id.water_widget_hint, texts?.optString("goal", ""))
            setViewVisibility(R.id.water_widget_bar, hasGoal)
            setProgressBar(R.id.water_widget_bar, goalMl, ml.coerceIn(0, goalMl.coerceAtLeast(0)), false)
            setContentDescription(R.id.water_widget_root, texts?.optString("accessibility", amount))
            setOnClickPendingIntent(R.id.water_widget_root, waterEntryIntent(context))
        }
    }

    /** Nothing stored, as after a wipe, or a stored day that is still to
     * come, as after the clock moved back: the title over "Open the app". */
    private fun placeholder(context: Context): RemoteViews = views(context).apply {
        val hint = label(context, "openApp", "Open the app")
        setViewVisibility(R.id.water_widget_amount, View.GONE)
        setViewVisibility(R.id.water_widget_bar, View.GONE)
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

    private fun label(context: Context, name: String, fallback: String): String =
        WidgetDay.readJson(context, LABELS_KEY)?.optString(name, "")
            .orEmpty()
            .ifEmpty { fallback }

    /** Made so that the app never gets a second MainActivity, and with it a
     * second engine on the same database, when a picker or purchase screen
     * is on top of the task. CLEAR_TOP closes that screen, so the tap
     * reaches the running activity. The request is an extra on the very
     * intent the launcher sends: a task that starts with any other intent
     * gets a second activity from a later tap on the app icon. */
    private fun waterEntryIntent(context: Context): PendingIntent =
        PendingIntent.getActivity(
            context,
            // Extras do not tell two pending intents apart, this does.
            LOG_WATER_REQUEST,
            Intent.makeMainActivity(ComponentName(context, MainActivity::class.java))
                .putExtra(EXTRA_LOG_WATER, true)
                .addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP,
                ),
            INTENT_FLAGS,
        )

    companion object {
        const val EXTRA_LOG_WATER = "com.opennutritracker.extra.LOG_WATER"

        private const val LOG_WATER_REQUEST = 1
        private const val SNAPSHOT_KEY = "ont_water_snapshot"
        private const val LABELS_KEY = "ont_water_labels"
        private const val FALLBACK_TITLE = "Water"
        private const val INTENT_FLAGS =
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
    }
}
