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

    val surface = pair(0xFF171E24, 0xFFFFFFFF)
    val ink = pair(0xFFF5F7F6, 0xFF172B22)
    val inkSecondary = pair(0xFFA5B0B8, 0xFF586E62)

    /** Unfilled week dots and load bar tracks: secondary ink at low alpha. */
    val track = pair(0x40A5B0B8, 0x40586E62)

    private val training = pair(0xFFD6FF60, 0xFF3D7A12)
    private val energy = pair(0xFF4EE6B0, 0xFF0A7A58)
    private val sleep = pair(0xFFC1A9FF, 0xFF6650AB)
    private val heart = pair(0xFFFF6B6B, 0xFFC0282D)
    private val activity = pair(0xFFFFA24A, 0xFFA84E00)
    private val body = pair(0xFFFF8AC2, 0xFFA8327A)
    private val time = pair(0xFFFFD54A, 0xFF8A6400)

    /** Caution tag (energy Low band): amber, never a red number. */
    private val amber = pair(0xFFFFD18B, 0xFF896123)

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
    }
}
