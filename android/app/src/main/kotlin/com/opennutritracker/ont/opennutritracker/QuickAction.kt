package com.opennutritracker.ont.opennutritracker

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject

/**
 * A home-screen widget button that opens the app at one place (#832). It
 * only opens a screen; nothing is written until the user saves there.
 *
 * In the order a narrow widget drops them, last first. [id] is what Dart
 * knows the action by (`QuickAction` in lib/core/utils/quick_action), and
 * [labelKey] names its text for screen readers among the widget's labels.
 */
enum class QuickAction(
    val id: String,
    private val viewId: Int,
    private val labelKey: String,
    private val fallbackLabel: String,
) {
    SCAN("scan", R.id.widget_quick_action_scan, "actionScan", "Scan barcode"),
    FOOD("food", R.id.widget_quick_action_food, "actionFood", "Add food"),
    WATER("water", R.id.widget_quick_action_water, "actionWater", "Log water intake"),
    WEIGHT("weight", R.id.widget_quick_action_weight, "actionWeight", "Weight"),
    ACTIVITY("activity", R.id.widget_quick_action_activity, "actionActivity", "Activity");

    /** The id is the intent's action, which is also what tells the pending
     * intents of two buttons apart; extras would not. */
    fun pendingIntent(context: Context): PendingIntent =
        PendingIntent.getActivity(
            context,
            0,
            Intent(context, QuickActionActivity::class.java).setAction(id),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

    /** The widget width in dp from which on this button shows as well. */
    val minWidthDp: Int
        get() = PADDING_DP + (ordinal + 1) * BUTTON_DP

    companion object {
        private const val BUTTON_DP = 48

        /** The widget's side paddings, and the row with its top margin. */
        private const val PADDING_DP = 24
        const val ROW_DP = 52

        /** Null for anything that is not an action, damaged or missing. */
        fun of(id: String?): QuickAction? = entries.firstOrNull { it.id == id }

        /** Whether the row fits into [heightDp] under content of [contentDp]. */
        fun fitsHeight(heightDp: Float, contentDp: Float): Boolean =
            heightDp >= contentDp + ROW_DP

        /**
         * Shows as many buttons as fit into [widthDp], or none when the row
         * does not fit into [heightDp] under content of [contentDp], so that
         * the buttons never take room from the figures. An unknown size is
         * passed as 0 and shows none. [ACTIVITY] is only offered while
         * [activityTracking] is on in Settings; as the last button, it
         * leaves no gap.
         */
        fun showRow(
            context: Context,
            views: RemoteViews,
            labels: JSONObject,
            widthDp: Int,
            heightDp: Float,
            contentDp: Float,
            activityTracking: Boolean,
        ) {
            val offered = if (activityTracking) entries.size else ACTIVITY.ordinal
            val fitting = when {
                !fitsHeight(heightDp, contentDp) -> 0
                else -> ((widthDp - PADDING_DP) / BUTTON_DP).coerceIn(0, offered)
            }
            views.setViewVisibility(
                R.id.widget_quick_actions,
                if (fitting > 0) View.VISIBLE else View.GONE,
            )
            for (action in entries) {
                val shown = action.ordinal < fitting
                views.setViewVisibility(action.viewId, if (shown) View.VISIBLE else View.GONE)
                if (!shown) continue
                views.setContentDescription(
                    action.viewId,
                    labels.optString(action.labelKey, "").ifEmpty { action.fallbackLabel },
                )
                views.setOnClickPendingIntent(action.viewId, action.pendingIntent(context))
            }
        }
    }
}
