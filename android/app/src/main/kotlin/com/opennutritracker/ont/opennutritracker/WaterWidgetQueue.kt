package com.opennutritracker.ont.opennutritracker

import android.content.Context
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.time.Instant
import java.time.LocalDateTime
import java.time.OffsetDateTime
import java.time.ZoneOffset
import java.util.UUID
import org.json.JSONObject

/**
 * The taps on the water widget's add button that are not in the diary yet
 * (#532). `BookQueuedWaterUsecase` in Dart stores them in the diary, which
 * only the running app may write, and takes them off here.
 *
 * Every tap is a key of its own, and adding or removing one never rewrites
 * another. So no tap is lost when one lands while the app takes others off.
 */
internal object WaterWidgetQueue {
    private const val FILE = "WaterWidgetQueue"
    private const val CHANNEL = "com.opennutritracker/water_widget_queue"

    /** [clock] is what the clock read at the tap, in the zone of the tap. */
    class Entry(val ml: Int, val profile: String, val clock: LocalDateTime)

    fun add(context: Context, ml: Int, profile: String) {
        val now = OffsetDateTime.now()
        val entry = JSONObject()
            .put("ml", ml)
            .put("at", now.toInstant().toEpochMilli())
            .put("offsetMinutes", now.offset.totalSeconds / 60)
            .put("profile", profile)
        val id = "water-widget-${UUID.randomUUID()}"
        // Not apply(): the process may end as soon as the tap is handled.
        val saved = prefs(context).edit().putString(id, entry.toString()).commit()
        // Still in memory, where the widget would count it as logged.
        if (!saved) prefs(context).edit().remove(id).apply()
    }

    fun entries(context: Context): List<Entry> =
        prefs(context).all.values.mapNotNull { value ->
            runCatching {
                val json = JSONObject(value as String)
                Entry(
                    ml = json.getInt("ml"),
                    profile = json.getString("profile"),
                    clock = LocalDateTime.ofInstant(
                        Instant.ofEpochMilli(json.getLong("at")),
                        ZoneOffset.ofTotalSeconds(json.getInt("offsetMinutes") * 60),
                    ),
                )
            }.getOrNull()
        }

    fun register(context: Context, messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "read" -> result.success(prefs(context).all)
                "remove" -> {
                    val edit = prefs(context).edit()
                    call.arguments<List<String>>()?.forEach(edit::remove)
                    if (edit.commit()) {
                        result.success(null)
                    } else {
                        result.error("write_failed", "The queue was not saved", null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun prefs(context: Context) =
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE)
}
