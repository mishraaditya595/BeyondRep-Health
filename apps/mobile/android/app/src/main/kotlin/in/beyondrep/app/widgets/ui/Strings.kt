package `in`.beyondrep.app.widgets.ui

import android.content.Context
import android.content.Intent
import android.net.Uri
import `in`.beyondrep.app.MainActivity
import `in`.beyondrep.app.R
import `in`.beyondrep.app.widgets.TextRes
import androidx.glance.action.Action
import androidx.glance.appwidget.action.actionStartActivity
import `in`.beyondrep.app.widgets.Text as Phrase

/** The string resource of every [TextRes] entry. Exhaustive, so a new entry fails to compile. */
fun TextRes.stringId(): Int = when (this) {
    TextRes.CONNECT_HEALTH -> R.string.widget_connect_health
    TextRes.OPEN_TO_SET_UP -> R.string.widget_open_to_set_up
    TextRes.OPEN_TO_UPDATE -> R.string.widget_open_to_update
    TextRes.ESTIMATED_RECOVERY -> R.string.widget_estimated_recovery
    TextRes.RESUME -> R.string.widget_resume
    TextRes.WEEK_OF_TARGET -> R.string.widget_week_of_target
    TextRes.WEEK_DONE -> R.string.widget_week_done
    TextRes.DAYS_TO_LEARN -> R.string.widget_days_to_learn
    TextRes.DAY_TO_LEARN -> R.string.widget_day_to_learn
    TextRes.LOAD_PERCENT -> R.string.widget_load_percent
    TextRes.FATIGUE_LIGHT -> R.string.widget_fatigue_light
    TextRes.FATIGUE_MODERATE -> R.string.widget_fatigue_moderate
    TextRes.FATIGUE_HEAVY -> R.string.widget_fatigue_heavy
    TextRes.AS_OF -> R.string.widget_as_of
    TextRes.UNIT_BPM -> R.string.widget_unit_bpm
    TextRes.UNIT_MS -> R.string.widget_unit_ms
    TextRes.RECOVERED -> R.string.widget_recovered
    TextRes.NOT_AVAILABLE -> R.string.widget_not_available
    TextRes.VALUE -> R.string.widget_value
    TextRes.BAND_GOOD -> R.string.widget_band_good
    TextRes.BAND_FAIR -> R.string.widget_band_fair
    TextRes.BAND_LOW -> R.string.widget_band_low
    TextRes.LABEL_ENERGY -> R.string.widget_label_energy
    TextRes.LABEL_SLEEP -> R.string.widget_label_sleep
    TextRes.LABEL_STEPS -> R.string.widget_label_steps
    TextRes.LABEL_ACTIVE_KCAL -> R.string.widget_label_active_kcal
    TextRes.LABEL_RESTING_HR -> R.string.widget_label_resting_hr
    TextRes.LABEL_HRV -> R.string.widget_label_hrv
    TextRes.LABEL_WEIGHT -> R.string.widget_label_weight
    TextRes.LABEL_VOLUME -> R.string.widget_label_volume
    TextRes.LABEL_STREAK -> R.string.widget_label_streak
    TextRes.LABEL_WORKOUTS_WEEK -> R.string.widget_label_workouts_week
    TextRes.LABEL_TRAINING_TIME -> R.string.widget_label_training_time
    TextRes.LABEL_WEEKLY -> R.string.widget_label_weekly
    TextRes.LABEL_RECOVERY -> R.string.widget_label_recovery
    TextRes.LABEL_NEXT_WORKOUT -> R.string.widget_label_next_workout
    TextRes.LABEL_DEEP -> R.string.widget_label_deep
    TextRes.LABEL_REM -> R.string.widget_label_rem
    TextRes.LABEL_CORE -> R.string.widget_label_core
    TextRes.LABEL_SLEEP_SCORE -> R.string.widget_label_sleep_score
    TextRes.POSITION_OF -> R.string.widget_position_of
    TextRes.EXERCISES_SETS -> R.string.widget_exercises_sets
    TextRes.CHOOSE_PROGRAM -> R.string.widget_choose_program
    TextRes.NO_RECOVERY -> R.string.widget_no_recovery
    TextRes.LABELLED_VALUE -> R.string.widget_labelled_value
    TextRes.JOINED -> R.string.widget_joined
}

/**
 * What the layouts need from Android: resolved text and the tap action for a link. Layouts take it
 * as a parameter so Glance unit tests can render them without a real Context.
 */
class WidgetUi(
    val text: (Phrase) -> String,
    val open: (String) -> Action,
    /** Largest font sizes: layouts drop secondary lines rather than clip. */
    val largeText: Boolean = false,
) {
    fun describe(parts: List<Phrase>): String = parts.joinToString(", ") { text(it) }

    /** "Sleep 7h 15m": a label and its value, word order from strings.xml. */
    fun labelled(label: Phrase, value: String): String = text(Phrase(TextRes.LABELLED_VALUE, listOf(text(label), value)))

    /** Joins details on one line ("Sample Program · 2 of 4"); null when there are none. */
    fun joined(parts: List<String>): String? = parts.reduceOrNull { a, b -> text(Phrase(TextRes.JOINED, listOf(a, b))) }

    companion object {
        private const val LARGE_FONT_SCALE = 1.3f

        fun of(context: Context): WidgetUi = WidgetUi(
            text = { context.getString(it.res.stringId(), *it.args.toTypedArray()) },
            open = { link ->
                actionStartActivity(
                    Intent(Intent.ACTION_VIEW, Uri.parse(link)).setClass(context, MainActivity::class.java),
                )
            },
            largeText = context.resources.configuration.fontScale >= LARGE_FONT_SCALE,
        )
    }
}
