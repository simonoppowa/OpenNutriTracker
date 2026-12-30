package com.opennutritracker.ont.opennutritracker

import android.content.Context
import android.graphics.Typeface
import android.os.Build
import android.text.StaticLayout
import android.text.TextPaint
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import org.json.JSONObject

/**
 * The macro rows of the calorie widget (#832), in grams: beside the ring in
 * its wide body, under the ring in its narrow one.
 *
 * What a row says depends on the room it has. The texts are measured, since
 * their size depends on the language, the figures and the font size: a line
 * of Chinese is higher than one of English. A part that does not fit is left
 * out, never cut off; only a long name may end in an ellipsis.
 */
internal class WidgetMacros private constructor(
    private val context: Context,
    private val rows: Map<Macro, Row>,
) {
    /** One macro, with its key in the snapshot and in the labels. */
    private enum class Macro(
        val key: String,
        val wideNameId: Int,
        val wideValueId: Int,
        val widePercentId: Int,
        val narrowNameId: Int,
        val narrowValueId: Int,
    ) {
        PROTEIN(
            "protein",
            R.id.calorie_widget_protein_name,
            R.id.calorie_widget_protein_value,
            R.id.calorie_widget_protein_pct,
            R.id.calorie_widget_protein_name_narrow,
            R.id.calorie_widget_protein_value_narrow,
        ),
        CARBS(
            "carbs",
            R.id.calorie_widget_carbs_name,
            R.id.calorie_widget_carbs_value,
            R.id.calorie_widget_carbs_pct,
            R.id.calorie_widget_carbs_name_narrow,
            R.id.calorie_widget_carbs_value_narrow,
        ),
        FAT(
            "fat",
            R.id.calorie_widget_fat_name,
            R.id.calorie_widget_fat_value,
            R.id.calorie_widget_fat_pct,
            R.id.calorie_widget_fat_name_narrow,
            R.id.calorie_widget_fat_value_narrow,
        ),
    }

    private class Row(
        val name: String,
        private val eatenG: Int,
        private val goalG: Int,
        private val gram: String,
    ) {
        val eaten = "$eatenG $gram"

        /** As on the dashboard: "50/125 g", or only what was eaten when
         * there is no goal. Without spaces around the slash, which would
         * turn the two around in a right-to-left text. */
        val eatenOfGoal = if (goalG > 0) "$eatenG/$goalG $gram" else eaten

        val percent =
            if (goalG > 0) "${(eatenG.toDouble() / goalG * 100).toInt()}%" else ""
    }

    /** Adds the figures to what a screen reader says for the widget. */
    fun spokenAfter(calories: String): String =
        (listOf(calories) + rows.values.map { "${it.name} ${it.eatenOfGoal}" })
            .joinToString(", ")

    /** The height the rows under the ring add to the widget. */
    val narrowHeightDp: Float
        get() = NARROW_TOP_DP + rowsHeightDp(NARROW_SP, tight = true)

    /** Fills the rows beside the ring, which have [widthDp] and [heightDp],
     * and returns whether they are shown: not when they are too high. A name
     * always takes the width the figures leave. */
    fun showWide(views: RemoteViews, widthDp: Float, heightDp: Float, fontScale: Float): Boolean {
        val fits = heightDp >= WIDE_GAPS_DP + rowsHeightDp(WIDE_SP)
        views.setViewVisibility(
            R.id.calorie_widget_macros_wide,
            if (fits) View.VISIBLE else View.GONE,
        )
        if (!fits) return false

        val names = widest(WIDE_SP, bold = true) { it.name }
        val shortNames = min(names, WIDE_NAME_DP * fontScale)
        val goals = widest(WIDE_SP) { it.eatenOfGoal } + WIDE_VALUE_MARGINS_DP
        val percents = max(widest(WIDE_SP) { it.percent }, WIDE_PERCENT_DP)
        val showsGoals = shortNames + goals <= widthDp
        // The goal says more than the percentage, which is why that is left
        // out first, and also where it would shorten a macro's name.
        val showsPercents = names + goals + percents <= widthDp &&
            rows.values.any { it.percent.isNotEmpty() }
        for ((macro, row) in rows) {
            // The name's color stays the layout's, which the launcher reads
            // again when dark mode changes; one set here would keep the old
            // mode's.
            views.setTextViewText(macro.wideNameId, row.name)
            views.setTextViewText(macro.wideValueId, if (showsGoals) row.eatenOfGoal else row.eaten)
            views.setTextViewText(macro.widePercentId, row.percent)
            views.setViewVisibility(
                macro.widePercentId,
                if (showsPercents) View.VISIBLE else View.GONE,
            )
        }
        return true
    }

    /** Whether the rows under the ring fit into a widget of [widthDp]. */
    fun fitNarrow(widthDp: Int, fontScale: Float): Boolean {
        val names = min(widest(NARROW_SP, bold = true) { it.name }, NARROW_NAME_DP * fontScale)
        val values = widest(NARROW_SP) { it.eatenOfGoal } + NARROW_VALUE_START_DP
        return names + values <= widthDp - WIDGET_PADDING_DP
    }

    fun showNarrow(views: RemoteViews) {
        views.setViewVisibility(R.id.calorie_widget_macros_narrow, View.VISIBLE)
        for ((macro, row) in rows) {
            views.setTextViewText(macro.narrowNameId, row.name)
            views.setTextViewText(macro.narrowValueId, row.eatenOfGoal)
        }
    }

    private fun widest(sp: Float, bold: Boolean = false, text: (Row) -> String): Float =
        rows.values.maxOf { textWidthDp(context, text(it), sp, bold) }

    /** All rows one under the other, without the gaps between them. */
    private fun rowsHeightDp(sp: Float, tight: Boolean = false): Float {
        val heights = rows.values.map { row ->
            val name = layout(context, row.name, sp, bold = true, tight = tight)
            val value = layout(context, row.eatenOfGoal, sp, tight = tight)
            // The two stand on one baseline, which can make the row higher
            // than either of them.
            max(name.getLineBaseline(0), value.getLineBaseline(0)) +
                max(name.height - name.getLineBaseline(0), value.height - value.getLineBaseline(0))
        }
        return heights.sum() / context.resources.displayMetrics.density
    }

    companion object {
        /** The widget's side paddings, or its top and bottom ones. */
        const val WIDGET_PADDING_DP = 24

        /** calorie_widget_macros: its text size, the two gaps between the
         * rows and 1dp to spare, the margins before and after a value and
         * the least width of a percentage. Goals show if they leave a name
         * at least the room "protein" takes. */
        private const val WIDE_SP = 13f
        private const val WIDE_GAPS_DP = 17f
        private const val WIDE_VALUE_MARGINS_DP = 10f
        private const val WIDE_PERCENT_DP = 44f
        private const val WIDE_NAME_DP = 48f

        /** The same for calorie_widget_macros_narrow, whose rows have a margin
         * above them instead of gaps. */
        private const val NARROW_SP = 11f
        private const val NARROW_TOP_DP = 4f
        private const val NARROW_VALUE_START_DP = 6f
        private const val NARROW_NAME_DP = 42f

        /** Hides the rows in a widget that has none to show. A launcher may
         * reapply the views to the hierarchy that showed them. */
        fun hideWide(views: RemoteViews) =
            views.setViewVisibility(R.id.calorie_widget_macros_wide, View.GONE)

        fun hideNarrow(views: RemoteViews) =
            views.setViewVisibility(R.id.calorie_widget_macros_narrow, View.GONE)

        /** Null when [snapshot] does not hold all three macros, as one
         * written by an older version of the app. */
        fun of(context: Context, snapshot: JSONObject?, labels: JSONObject): WidgetMacros? {
            val macros = snapshot?.optJSONObject("macros") ?: return null
            // The keys are the English names, which stand in for a label.
            fun label(key: String, fallback: String) = labels.optString(key, "").ifEmpty { fallback }
            val gram = label("gram", "g")
            val rows = Macro.entries.associateWith { macro ->
                val figures = macros.optJSONObject(macro.key) ?: return null
                Row(
                    name = label(macro.key, macro.key),
                    eatenG = figures.optInt("g", 0).coerceAtLeast(0),
                    goalG = figures.optInt("goalG", 0),
                    gram = gram,
                )
            }
            return WidgetMacros(context, rows)
        }

        /** The width of [text] at [sp] and the system's font size, in dp. */
        fun textWidthDp(context: Context, text: String, sp: Float, bold: Boolean = false): Float =
            layout(context, text, sp, bold).getLineWidth(0) /
                context.resources.displayMetrics.density

        /** The height of a line of [text], measured like the width. */
        fun textHeightDp(context: Context, text: String, sp: Float): Float =
            layout(context, text, sp).height / context.resources.displayMetrics.density

        /** [text] on one line, measured as a TextView does it. [tight] is a
         * TextView of the WidgetMacroNarrow style, whose lines are equally
         * high in every script. */
        private fun layout(
            context: Context,
            text: String,
            sp: Float,
            bold: Boolean = false,
            tight: Boolean = false,
        ): StaticLayout {
            val paint = TextPaint(TextPaint.ANTI_ALIAS_FLAG).apply {
                // In whole pixels, as a layout gives it to its TextViews.
                textSize = TypedValue.applyDimension(
                    TypedValue.COMPLEX_UNIT_SP,
                    sp,
                    context.resources.displayMetrics,
                ).roundToInt().toFloat()
                typeface = if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
            }
            return StaticLayout.Builder
                .obtain(text, 0, text.length, paint, ONE_LINE_PX)
                .setMaxLines(1)
                .setIncludePad(!tight)
                .apply {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        setUseLineSpacingFromFallbacks(!tight)
                    }
                }
                .build()
        }

        /** Wide enough that no text here is broken. */
        private const val ONE_LINE_PX = 10_000
    }
}
