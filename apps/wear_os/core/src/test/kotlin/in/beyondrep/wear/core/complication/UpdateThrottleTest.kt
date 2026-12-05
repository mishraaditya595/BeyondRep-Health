package `in`.beyondrep.wear.core.complication

import kotlin.test.Test
import kotlin.test.assertFalse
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
    fun aClockSetBackAllowsARequest() {
        val throttle = UpdateThrottle(minIntervalMs = 1_000)
        assertTrue(throttle.shouldRequest(10_000))
        assertTrue(throttle.shouldRequest(5_000))
    }
}
