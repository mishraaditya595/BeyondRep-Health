package `in`.beyondrep.wear.core.look

import `in`.beyondrep.wear.core.glance.Metric
import `in`.beyondrep.wear.core.session.WorkoutSummary
import org.junit.jupiter.api.Test
import java.time.Duration
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class WatchLookTest {
    @Test
    fun metricColorsAreTheDesignSystemDarkValues() {
        assertEquals(0xFFE49160, MetricColor.TRAINING.argb)
        assertEquals(0xFFFFD54A, MetricColor.TIME.argb)
        assertEquals(0xFF5CC8FF, MetricColor.DISTANCE.argb)
        assertEquals(0xFFFF6B6B, MetricColor.HEART.argb)
        assertEquals(0xFF4EE6B0, MetricColor.ENERGY.argb)
        assertEquals(0xFFC1A9FF, MetricColor.SLEEP.argb)
        assertEquals(0xFF9BD27E, MetricColor.ACTIVITY.argb)
        assertEquals(0xFFFF8AC2, MetricColor.BODY.argb)
        assertEquals(8, MetricColor.entries.size)
    }

    @Test
    fun heartIsNotTheDestructiveRed() {
        assertNotEquals(0xFFFF8587, MetricColor.HEART.argb)
    }

    @Test
    fun glanceMetricsMapToTheirColour() {
        assertEquals(MetricColor.SLEEP, metricColorOf(Metric.SLEEP))
        assertEquals(MetricColor.HEART, metricColorOf(Metric.RESTING_HR))
        assertEquals(MetricColor.HEART, metricColorOf(Metric.HRV))
        assertEquals(MetricColor.ACTIVITY, metricColorOf(Metric.STEPS))
    }

    @Test
    fun sleepStagesAreShadesOfSleep() {
        assertEquals(0xFF5B48A8, SleepStageShade.DEEP.argb)
        assertEquals(0xFF8E7AE0, SleepStageShade.CORE.argb)
        assertEquals(0xFFC1A9FF, SleepStageShade.REM.argb)
        assertEquals(0xFFB5AA9F, SleepStageShade.AWAKE.argb)
        assertEquals(MetricColor.SLEEP.argb, SleepStageShade.REM.argb)
    }

    @Test
    fun energyBandWordsComeFromTheWire() {
        val good = EnergyBand.fromWire("good")
        assertEquals(EnergyBand.GOOD, good)
        assertEquals("Good", good?.word)
        assertFalse(good!!.isWarning)
        assertEquals("Fair", EnergyBand.fromWire("fair")?.word)
        val low = EnergyBand.fromWire("low")
        assertEquals("Low", low?.word)
        assertTrue(low!!.isWarning)
        assertNull(EnergyBand.fromWire("excellent"))
        assertNull(EnergyBand.fromWire("Good"))
    }

    @Test
    fun aMissingValueTakesNoColour() {
        assertNull(MetricColor.HEART.forValue("—"))
        assertNull(MetricColor.HEART.forValue(null))
        assertEquals(MetricColor.HEART, MetricColor.HEART.forValue("54"))
    }

    @Test
    fun clockFormatsElapsedTime() {
        assertEquals("0:00", WatchLook.clock(Duration.ZERO))
        assertEquals("47:12", WatchLook.clock(Duration.ofSeconds(2832)))
        assertEquals("1:17:32", WatchLook.clock(Duration.ofSeconds(4652)))
        assertEquals("0:00", WatchLook.clock(Duration.ofSeconds(-5)))
    }

    @Test
    fun summaryLinesColourTimeAndHeart() {
        val lines = WatchLook.summaryLines(WorkoutSummary("s", "Push", Duration.ofSeconds(2832), 12, 71, null))
        assertEquals(
            listOf(
                StatLine("Time", "47:12", null, MetricColor.TIME, "Time 47:12"),
                StatLine("Sets", "12", null, null, "Sets 12"),
                StatLine("Average heart rate", "71", "bpm", MetricColor.HEART, "Average heart rate 71 beats per minute"),
            ),
            lines,
        )
    }

    @Test
    fun summaryLinesLeaveOutAnUnknownHeartRate() {
        val lines = WatchLook.summaryLines(WorkoutSummary("s", "Push", Duration.ofSeconds(2832), 12, null, null))
        assertEquals(2, lines.size)
        assertTrue(lines.none { it.color == MetricColor.HEART })
    }

    @Test
    fun fatigueLevelColoursAndWords() {
        assertEquals(0xFFE8C8A0, FatigueLevel.LIGHT.argb)
        assertEquals(0xFFE49160, FatigueLevel.MODERATE.argb)
        assertEquals(0xFFDF5A42, FatigueLevel.HEAVY.argb)
        assertEquals(
            listOf("light fatigue", "moderate fatigue", "heavy fatigue"),
            FatigueLevel.entries.map { it.spoken },
        )
    }

    @Test
    fun fatigueLevelCutPoints() {
        assertNull(FatigueLevel.of(99, true))
        assertNull(FatigueLevel.of(500, true))
        assertEquals(FatigueLevel.LIGHT, FatigueLevel.of(100, false))
        assertEquals(FatigueLevel.LIGHT, FatigueLevel.of(399, false))
        assertEquals(FatigueLevel.MODERATE, FatigueLevel.of(400, false))
        assertEquals(FatigueLevel.MODERATE, FatigueLevel.of(699, false))
        assertEquals(FatigueLevel.HEAVY, FatigueLevel.of(700, false))
        assertEquals(FatigueLevel.HEAVY, FatigueLevel.of(1000, false))
    }

    @Test
    fun recoverySpokenNamesTheLevelAndLoad() {
        assertEquals("Chest, heavy fatigue, 70 percent load", WatchLook.recoverySpoken("Chest", 700, false))
        assertEquals("Back, light fatigue, 25 percent load", WatchLook.recoverySpoken("Back", 250, false))
        assertEquals("Chest, recovered", WatchLook.recoverySpoken("Chest", 60, true))
    }

    @Test
    fun effortChoicesAreTheFourWordsInOrder() {
        assertEquals(listOf("Easy", "Good", "Hard", "Max"), EffortChoice.entries.map { it.word })
        assertEquals(listOf("4+ left", "2-3 left", "1 left", "0 left"), EffortChoice.entries.map { it.hint })
        assertEquals(
            listOf("Easy, 4 or more reps left", "Good, 2 to 3 reps left", "Hard, 1 rep left", "Max, 0 reps left"),
            EffortChoice.entries.map { it.spoken },
        )
        assertEquals(listOf(6.0, 7.5, 9.0, 10.0), EffortChoice.entries.map { it.rpe })
    }
}
