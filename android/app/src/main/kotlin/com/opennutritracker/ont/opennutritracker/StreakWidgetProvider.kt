package com.opennutritracker.ont.opennutritracker

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject

/**
 * The Android streak widget (#533): the days in a row on track with the
 * calorie goal. A tap opens the app.
 *
 * Knows no streak rule. `StreakWidgetSnapshot` (lib/core/utils/widget)
 * stores the answer for its own day and for the days after it, and this
 * picks the one for today.
 */
class StreakWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val snapshot = WidgetDay.readJson(context, SNAPSHOT_KEY)
        val day = WidgetDay.of(snapshot)
        val days = snapshot?.optJSONArray("days")
        val lastIndex = (days?.length() ?: 0) - 1L
        val daysSince = day?.daysSince() ?: -1
        val today = if (daysSince < 0) null
        else days?.optJSONObject(minOf(daysSince, lastIndex).toInt())

        val views = if (today == null) placeholder(context) else streak(context, today)
        appWidgetManager.updateAppWidget(appWidgetIds, views)

        if (day != null && today != null && daysSince < lastIndex) {
            day.scheduleUpdate(context, appWidgetManager, javaClass, daysAhead = daysSince + 1)
        } else {
            WidgetDay.cancelUpdate(context, appWidgetManager, javaClass)
        }
    }

    private fun streak(context: Context, today: JSONObject): RemoteViews {
        val count = today.optInt("streak", 0)
        val hint = today.optString("hint", "")
        return views(context, counted = today.optBoolean("counted", false)).apply {
            setViewVisibility(R.id.streak_widget_count, View.VISIBLE)
            setTextViewText(R.id.streak_widget_count, "$count")
            // Kept in the layout when empty, so the number does not jump
            // when today starts to count.
            setTextViewText(R.id.streak_widget_hint, hint)
            setContentDescription(
                R.id.streak_widget_root,
                today.optString("accessibility", "").ifEmpty { "$count" },
            )
        }
    }

    /** Nothing stored, as after a wipe: the title over "Open the app". */
    private fun placeholder(context: Context): RemoteViews =
        views(context, counted = false).apply {
            val hint = label(context, "openApp", "Open the app")
            setViewVisibility(R.id.streak_widget_count, View.GONE)
            setTextViewText(R.id.streak_widget_hint, hint)
            setContentDescription(
                R.id.streak_widget_root,
                "${label(context, "title", FALLBACK_TITLE)}. $hint",
            )
        }

    /** A grey flame while today does not count. The hint says it in words. */
    private fun views(context: Context, counted: Boolean) =
        RemoteViews(context.packageName, R.layout.streak_widget).apply {
            setImageViewResource(
                R.id.streak_widget_flame,
                if (counted) R.drawable.streak_widget_flame
                else R.drawable.streak_widget_flame_open,
            )
            setTextViewText(R.id.streak_widget_title, label(context, "title", FALLBACK_TITLE))
            context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
                setOnClickPendingIntent(
                    R.id.streak_widget_root,
                    PendingIntent.getActivity(
                        context,
                        0,
                        it,
                        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                    ),
                )
            }
        }

    private fun label(context: Context, name: String, fallback: String): String =
        WidgetDay.readJson(context, LABELS_KEY)?.optString(name, "")
            .orEmpty()
            .ifEmpty { fallback }

    private companion object {
        const val SNAPSHOT_KEY = "ont_streak_snapshot"
        const val LABELS_KEY = "ont_streak_labels"
        const val FALLBACK_TITLE = "day streak"
    }
}
