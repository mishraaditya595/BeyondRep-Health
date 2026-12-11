package `in`.beyondrep.wear.core.complication

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class UpdateThrottleTest {
    @Test
    fun atMostOncePerTenMinutes() {
        val throttle = UpdateThrottle()
        val t = 1_800_000_000_000L
        assertTrue(throttle.shouldRequest(t))
        assertFalse(throttle.shouldRequest(t + 599_999))
        assertTrue(throttle.shouldRequest(t + 600_000))
        assertFalse(throttle.shouldRequest(t + 600_001))
    }

    @Test
    fun decideGivesTheWaitUntilTheWindowEnds() {
        val throttle = UpdateThrottle()
        val t = 1_800_000_000_000L
        assertNull(throttle.decide(t))
        assertEquals(600_000L, throttle.decide(t))
        assertEquals(1L, throttle.decide(t + 599_999))
        // A delayed answer does not move the window.
        assertNull(throttle.decide(t + 600_000))
        assertEquals(599_999L, throttle.decide(t + 600_001))
    }

    @Test
    fun decideAllowsARequestAfterAClockSetBack() {
        val throttle = UpdateThrottle(minIntervalMs = 1_000)
        assertNull(throttle.decide(10_000))
        assertNull(throttle.decide(5_000))
        assertEquals(1_000L, throttle.decide(5_000))
    }

    @Test
    fun aClockSetBackAllowsARequest() {
        val throttle = UpdateThrottle(minIntervalMs = 1_000)
        assertTrue(throttle.shouldRequest(10_000))
        assertTrue(throttle.shouldRequest(5_000))
    }
}
