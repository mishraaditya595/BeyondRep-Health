package `in`.beyondrep.app.watch

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

class FullReadStampTest {
    private val t0 = Instant.parse("2026-12-14T05:00:00Z")
    private val mine = "11111111-1111-4111-8111-111111111111"
    private val app = "22222222-2222-4222-8222-222222222222"

    @Test
    fun aFirstReadIsDue() {
        assertTrue(FullReadStamp.due(null, mine, t0))
        assertTrue(FullReadStamp.due("", mine, t0))
        assertTrue(FullReadStamp.due("junk", mine, t0))
    }

    @Test
    fun theSameItemWaitsAnHour() {
        val stamp = FullReadStamp.encode(t0, mine)
        assertFalse(FullReadStamp.due(stamp, mine, t0.plusSeconds(59 * 60)))
        assertTrue(FullReadStamp.due(stamp, mine, t0.plusSeconds(60 * 60)))
    }

    @Test
    fun anItemThePhoneAppWroteSinceIsReadAtOnce() {
        val stamp = FullReadStamp.encode(t0, mine)
        assertTrue(FullReadStamp.due(stamp, app, t0.plusSeconds(15 * 60)))
    }

    @Test
    fun aClockSetBackIsDue() {
        val stamp = FullReadStamp.encode(t0, mine)
        assertTrue(FullReadStamp.due(stamp, mine, t0.minusSeconds(60)))
    }

    @Test
    fun theStampHoldsATimeAndAnIdOnly() {
        assertEquals("1797224400000 $mine", FullReadStamp.encode(t0, mine))
    }
}
