package com.opennutritracker.ont.opennutritracker

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import org.json.JSONObject

/**
 * The logical day a widget's stored snapshot belongs to, read from the
 * `day` and `offsetMinutes` every snapshot carries. The same rule as
 * `DayBoundaryCalc` on the Dart side and `CalorieWidgetProvider`: take the
 * offset off the clock reading, not off elapsed time, so a clock change the
 * same night does not move the boundary.
 */
internal class WidgetDay private constructor(
    private val date: LocalDate,
    private val offsetMinutes: Long,
) {
    /** How today relates to the snapshot's day: 0 on that day, 1 on the
     * next, negative when the clock or the time zone moved back past it. */
    fun daysSince(): Long {
        return today().toEpochDay() - date.toEpochDay()
    }

    /** Whether something logged when the clock read [clock] counts for the
     * day it is now. */
    fun isToday(clock: LocalDateTime): Boolean = dayOf(clock) == today()

    private fun today(): LocalDate = dayOf(LocalDateTime.now())

    private fun dayOf(clock: LocalDateTime): LocalDate =
        clock.minusMinutes(offsetMinutes).toLocalDate()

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
        // When the clock reads the offset on that date. A boundary a clock
        // change skips resolves to the change itself, the first moment past
        // it, and one it repeats to the earlier of the two.
        val zone = ZoneId.systemDefault()
        val boundary = date.plusDays(daysAhead).atStartOfDay().plusMinutes(offsetMinutes)
        val skipped = zone.rules.getTransition(boundary)?.takeIf { it.isGap }
        val start = (skipped?.instant ?: boundary.atZone(zone).toInstant())
            // A second past the boundary, so the update reads the new day.
            .plusSeconds(1)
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
