package `in`.beyondrep.app.widgets.ui

import `in`.beyondrep.app.widgets.MetricColour
import androidx.compose.ui.graphics.Color
import androidx.glance.unit.ColorProvider

/**
 * Performance V2 colours (docs/DESIGN_SYSTEM.md) as day/night pairs. Fixed brand colours, not
 * Material You dynamic colour: the metric colours carry meaning.
 */
object WidgetColors {
    private fun pair(dark: Long, light: Long): ColorProvider =
        androidx.glance.color.ColorProvider(day = Color(light), night = Color(dark))

    val surface = pair(0xFF23211F, 0xFFFFFFFF)
    val ink = pair(0xFFF5F3F0, 0xFF2A1F18)
    val inkSecondary = pair(0xFFB5AA9F, 0xFF6F5F54)

    /** Unfilled week dots and load bar tracks: secondary ink at low alpha. */
    val track = pair(0x40B5AA9F, 0x406F5F54)

    private val training = pair(0xFFE49160, 0xFFA05228)
    private val energy = pair(0xFF4EE6B0, 0xFF0A7A58)
    private val sleep = pair(0xFFC1A9FF, 0xFF6650AB)
    private val heart = pair(0xFFFF6B6B, 0xFFC0282D)
    private val activity = pair(0xFF9BD27E, 0xFF3F7A22)
    private val body = pair(0xFFFF8AC2, 0xFFA8327A)
    private val time = pair(0xFFFFD54A, 0xFF8A6400)

    /** Caution tag (energy Low band): amber, never a red number. */
    private val amber = pair(0xFFFFD18B, 0xFF896123)

    /** Recovery fatigue levels (light, moderate, heavy), the same hues as the app's muscle map. */
    private val fatigueLight = pair(0xFFE8C8A0, 0xFFE3BE8E)
    private val fatigueModerate = pair(0xFFE49160, 0xFFC0763F)
    private val fatigueHeavy = pair(0xFFDF5A42, 0xFFA3361F)

    fun of(colour: MetricColour): ColorProvider = when (colour) {
        MetricColour.TRAINING -> training
        MetricColour.ENERGY -> energy
        MetricColour.SLEEP -> sleep
        MetricColour.HEART -> heart
        MetricColour.ACTIVITY -> activity
        MetricColour.BODY -> body
        MetricColour.TIME -> time
        MetricColour.NEUTRAL -> ink
        MetricColour.AMBER -> amber
        MetricColour.FATIGUE_LIGHT -> fatigueLight
        MetricColour.FATIGUE_MODERATE -> fatigueModerate
        MetricColour.FATIGUE_HEAVY -> fatigueHeavy
    }
}
