package `in`.beyondrep.wear.core.complication

/**
 * Keys of the watch complication and Tile text: the Swift `WatchWidgetText` cases in UPPER_SNAKE.
 * `tool/test_watch_widget_strings.py` checks that keys and English equal the Swift table.
 */
enum class WatchWidgetText {
    RESUME,
    WEEK_OF_TARGET,
    WEEK_DONE,
    AS_OF,
    BAND_GOOD,
    BAND_FAIR,
    BAND_LOW,
    POSITION_OF,
    CHOOSE_PROGRAM,
    OPEN_TO_UPDATE,
    NO_RECOVERY,
    ESTIMATED_RECOVERY,
    JOINED,
    INLINE_ENERGY,
    INLINE_SLEPT,
    INLINE_STEPS,
    INLINE_RESTING,
    INLINE_HRV,
    LABEL_ENERGY,
    LABEL_SLEEP,
    LABEL_STEPS,
    LABEL_ACTIVE_KCAL,
    LABEL_RESTING_HR,
    LABEL_HRV,
    LABEL_WEEKLY,
    LABEL_RECOVERY,
    LABEL_NEXT_WORKOUT,
    LABEL_SLEEP_SCORE,
    LABEL_TRAINING_TIME,
    LABEL_VOLUME,
    LABEL_STREAK,
    OPEN_APP,
    TRAIN,
    FRACTION,
    INLINE_KCAL,
    RECOVERED_OF,
    LABEL_NOT_AVAILABLE,
    SLEEP_SCORE_LINE,
    HEART_NOW,
    LABEL_HEART_NOW,
    EXERCISE_ONE,
    EXERCISE_MANY,
    SET_ONE,
    SET_MANY,
    COUNT_PAIR,
}

/** English of every [WatchWidgetText], with the phone's `%1$s` placeholders (port of WatchWidgetStrings.swift). */
object WatchWidgetStrings {
    // One entry per line: tool/test_watch_widget_strings.py parses `WatchWidgetText.NAME -> "english"`.
    // The `when` has no else branch, so a new key fails to compile.
    fun english(key: WatchWidgetText): String = when (key) {
        WatchWidgetText.RESUME -> "Resume"
        WatchWidgetText.WEEK_OF_TARGET -> "%1\$s of %2\$s this week"
        WatchWidgetText.WEEK_DONE -> "%1\$s this week"
        WatchWidgetText.AS_OF -> "As of %1\$s"
        WatchWidgetText.BAND_GOOD -> "Good"
        WatchWidgetText.BAND_FAIR -> "Fair"
        WatchWidgetText.BAND_LOW -> "Low"
        WatchWidgetText.POSITION_OF -> "%1\$s of %2\$s"
        WatchWidgetText.CHOOSE_PROGRAM -> "Choose a program in BeyondRep"
        WatchWidgetText.OPEN_TO_UPDATE -> "Open BeyondRep to update"
        WatchWidgetText.NO_RECOVERY -> "No muscle groups yet"
        WatchWidgetText.ESTIMATED_RECOVERY -> "Estimated recovery"
        WatchWidgetText.JOINED -> "%1\$s · %2\$s"
        WatchWidgetText.INLINE_ENERGY -> "Energy %1\$s · %2\$s"
        WatchWidgetText.INLINE_SLEPT -> "Slept %1\$s"
        WatchWidgetText.INLINE_STEPS -> "%1\$s steps"
        WatchWidgetText.INLINE_RESTING -> "Resting %1\$s bpm"
        WatchWidgetText.INLINE_HRV -> "HRV %1\$s ms"
        WatchWidgetText.LABEL_ENERGY -> "Energy"
        WatchWidgetText.LABEL_SLEEP -> "Sleep"
        WatchWidgetText.LABEL_STEPS -> "Steps"
        WatchWidgetText.LABEL_ACTIVE_KCAL -> "Active kcal"
        WatchWidgetText.LABEL_RESTING_HR -> "Resting HR"
        WatchWidgetText.LABEL_HRV -> "HRV"
        WatchWidgetText.LABEL_WEEKLY -> "Weekly training"
        WatchWidgetText.LABEL_RECOVERY -> "Muscle recovery"
        WatchWidgetText.LABEL_NEXT_WORKOUT -> "Next workout"
        WatchWidgetText.LABEL_SLEEP_SCORE -> "Sleep score"
        WatchWidgetText.LABEL_TRAINING_TIME -> "Training time"
        WatchWidgetText.LABEL_VOLUME -> "Volume"
        WatchWidgetText.LABEL_STREAK -> "Weeks in a row"
        WatchWidgetText.OPEN_APP -> "Open BeyondRep"
        WatchWidgetText.TRAIN -> "Train"
        WatchWidgetText.FRACTION -> "%1\$s/%2\$s"
        WatchWidgetText.INLINE_KCAL -> "%1\$s kcal"
        WatchWidgetText.RECOVERED_OF -> "%1\$s of %2\$s recovered"
        WatchWidgetText.LABEL_NOT_AVAILABLE -> "%1\$s not available"
        WatchWidgetText.SLEEP_SCORE_LINE -> "Sleep score %1\$s"
        WatchWidgetText.HEART_NOW -> "%1\$s bpm at %2\$s"
        WatchWidgetText.LABEL_HEART_NOW -> "Heart rate"
        WatchWidgetText.EXERCISE_ONE -> "1 exercise"
        WatchWidgetText.EXERCISE_MANY -> "%1\$s exercises"
        WatchWidgetText.SET_ONE -> "1 set"
        WatchWidgetText.SET_MANY -> "%1\$s sets"
        WatchWidgetText.COUNT_PAIR -> "%1\$s, %2\$s"
    }

    /** The English of [key] with `%1$s`, `%2$s`, ... filled in. */
    fun text(key: WatchWidgetText, vararg args: String): String = fill(english(key), args.toList())

    /**
     * Replaces `%1$s` ... `%9$s` by the matching argument in one pass, so an argument that itself
     * holds a placeholder is never expanded. A missing argument gives "".
     */
    fun fill(template: String, args: List<String>): String {
        val out = StringBuilder()
        var i = 0
        while (i < template.length) {
            val digit = template.getOrNull(i + 1)?.digitToIntOrNull()
            if (i + 3 < template.length && template[i] == '%' && digit != null && template[i + 2] == '$' && template[i + 3] == 's') {
                args.getOrNull(digit - 1)?.let(out::append)
                i += 4
            } else {
                out.append(template[i])
                i += 1
            }
        }
        return out.toString()
    }
}
