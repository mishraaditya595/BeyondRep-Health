package `in`.beyondrep.wear.ui

import androidx.compose.ui.graphics.Color
import `in`.beyondrep.wear.core.glance.Metric
import `in`.beyondrep.wear.core.look.EnergyBand
import `in`.beyondrep.wear.core.look.SleepStageShade
import org.junit.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals

class PaletteTest {
    @Test
    fun heartIsItsOwnToken() {
        assertNotEquals(Palette.destructive, Palette.heart)
        assertEquals(Color(0xFFFF6B6B), Palette.heart)
    }

    @Test
    fun glanceMetricsUseTheMetricColours() {
        assertEquals(Color(0xFFFFA24A), Palette.accent(Metric.STEPS))
        assertEquals(Palette.heart, Palette.accent(Metric.HRV))
        assertEquals(Color(0xFFC1A9FF), Palette.accent(Metric.SLEEP))
    }

    @Test
    fun energyIsMint() {
        assertEquals(Color(0xFF4EE6B0), Palette.energy)
    }

    @Test
    fun bandWordColours() {
        assertEquals(Palette.caution, Palette.band(EnergyBand.LOW))
        assertEquals(Palette.secondary, Palette.band(EnergyBand.GOOD))
    }

    @Test
    fun awakeIsMuted() {
        assertEquals(Palette.secondary, Palette.stage(SleepStageShade.AWAKE))
    }
}
