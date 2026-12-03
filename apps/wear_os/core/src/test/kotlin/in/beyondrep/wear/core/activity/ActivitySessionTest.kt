package `in`.beyondrep.wear.core.activity

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertSame

class ActivitySessionTest {
    private fun start(kind: ActivityKind = ActivityKind.RUN, indoor: Boolean = false) =
        ActivitySession.start(kind, indoor, 1_000)

    @Test
    fun standaloneKindsExcludeIndoorHike() {
        assertFailsWith<IllegalArgumentException> { start(ActivityKind.HIKE, true) }
        for (kind in ActivityKind.entries) {
            assertEquals(ActivityPhase.ACTIVE, start(kind).phase)
        }
    }

    @Test
    fun missingMetricsStayMissingAndPausedSamplesCannotChangeThem() {
        val active = start()
        assertNull(active.distanceMeters)
        assertNull(active.movingSeconds)
        val measured = active.measure(120, 3, 5_000)
        val paused = measured.pause(6_000)
        assertSame(paused, paused.measure(150, 4, 8_000))
        val resumed = paused.resume(11_000)
        assertEquals(5_000L, resumed.pausedMillis)
        val ended = resumed.measure(180, 5, 13_000).finish(14_000)
        assertEquals(8_000L, ended.unpausedMillis(99_000))
        assertEquals(180, ended.distanceMeters)
        assertEquals(5, ended.movingSeconds)
        assertEquals(ActivityPhase.COMPLETED, ended.phase)
        assertSame(ended, ended.measure(999, 8, 15_000))
    }

    @Test
    fun cannotRegressMetricsOrAcceptOutOfOrderSamples() {
        val measured = start().measure(100, 3, 5_000)
        assertSame(measured, measured.measure(200, 4, 4_999))
        assertSame(measured, measured.measure(99, 2, 6_000))
        assertSame(measured, measured.measure(100, 99, 6_000))
        assertSame(measured, measured.measure(1000001, 3, 6_000))
        val paused = measured.pause(7_000)
        val resumed = paused.resume(10_000)
        assertSame(resumed, resumed.measure(200, 4, 9_000))
    }

    @Test
    fun pausedFinishFreezesClockAndTerminalCannotReopen() {
        val ended = start().pause(4_000).finish(10_000)
        assertEquals(6_000L, ended.pausedMillis)
        assertEquals(3_000L, ended.unpausedMillis(15_000))
        assertFailsWith<IllegalArgumentException> { ended.resume(20_000) }
        assertFailsWith<IllegalArgumentException> { ended.discard(20_000) }
    }

    @Test
    fun commandAndCadenceRespectLifecycle() {
        val active = start()
        assertEquals(15_000L, active.heartbeatMillis)
        assertEquals(30_000L, active.pause(2_000).heartbeatMillis)
        assertNull(active.discard(2_000).heartbeatMillis)
        assertFailsWith<IllegalArgumentException> { active.resume(2_000) }
        assertFailsWith<IllegalArgumentException> { active.pause(999) }
    }
}
