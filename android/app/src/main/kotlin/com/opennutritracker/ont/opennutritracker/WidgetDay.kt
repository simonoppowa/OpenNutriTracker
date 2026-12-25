package com.opennutritracker.ont.opennutritracker

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import org.json.JSONObject

/**
 * The logical day a widget's stored snapshot belongs to, read from the
 * `day` and `offsetMinutes` every snapshot carries. The same rule as
 * `DayBoundaryCalc` on the Dart side: subtract the offset, then take the
 * local date.
 */
internal class WidgetDay private constructor(
    private val date: LocalDate,
    private val offsetMinutes: Long,
) {
    /** How today relates to the snapshot's day: 0 on that day, 1 on the
     * next, negative when the clock or the time zone moved back past it. */
    fun daysSince(now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): Long {
        val today = now.minusSeconds(offsetMinutes * 60).atZone(zone).toLocalDate()
        return today.toEpochDay() - date.toEpochDay()
    }

    /** Asks [provider] for one update when the day [daysAhead] after this
     * one starts, instead of at the next 30-minute poll. Not an exact
     * alarm, which needs its own permission, and not a waking one: it lands
     * when the device is next awake. Replaced on every call. */
    fun scheduleUpdate(
        context: Context,
        manager: AppWidgetManager,
        provider: Class<out AppWidgetProvider>,
        daysAhead: Long,
    ) {
        // `atStartOfDay` resolves a midnight that a clock change skips or
        // repeats to the first moment of the new date.
        val start = date.plusDays(daysAhead)
            .atStartOfDay(ZoneId.systemDefault())
            .toInstant()
            .plusSeconds(offsetMinutes * 60 + 1)
        context.getSystemService(AlarmManager::class.java)?.setWindow(
            AlarmManager.RTC,
            start.toEpochMilli(),
            WINDOW_MS,
            updateIntent(context, manager, provider),
        )
    }

    companion object {
        private const val WINDOW_MS = 60_000L
        private const val REQUEST = 1

        /** Null when [snapshot] is missing or names no valid day. */
        fun of(snapshot: JSONObject?): WidgetDay? {
            val date = runCatching {
                LocalDate.parse(snapshot?.optString("day", "").orEmpty())
            }.getOrNull() ?: return null
            val offset = snapshot?.optLong("offsetMinutes", 0) ?: 0
            return WidgetDay(date, if (offset in 0 until 24 * 60) offset else 0)
        }

        fun cancelUpdate(
            context: Context,
            manager: AppWidgetManager,
            provider: Class<out AppWidgetProvider>,
        ) {
            context.getSystemService(AlarmManager::class.java)
                ?.cancel(updateIntent(context, manager, provider))
        }

        private fun updateIntent(
            context: Context,
            manager: AppWidgetManager,
            provider: Class<out AppWidgetProvider>,
        ): PendingIntent {
            val ids = manager.getAppWidgetIds(ComponentName(context, provider))
            return PendingIntent.getBroadcast(
                context,
                REQUEST,
                Intent(context, provider)
                    .setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
                    .putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
        }

        /** One value of the `home_widget` plugin's shared-preferences file,
         * or null when it is missing or not a JSON object. */
        fun readJson(context: Context, key: String): JSONObject? {
            val raw = context
                .getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
                .getString(key, null) ?: return null
            return runCatching { JSONObject(raw) }.getOrNull()
        }
    }
}
