package `in`.beyondrep.wear.core.complication

import java.time.Instant
import java.time.ZoneId
import kotlin.test.Test
import kotlin.test.assertEquals

class ComplicationRefreshTest {
    private val newYork = ZoneId.of("America/New_York")

    @Test
    fun millisUntilNextMidnight() {
        // 09:00 in New York.
        assertEquals(15L * 3_600_000, ComplicationRefresh.millisUntilNextMidnight(Instant.parse("2026-12-08T14:00:00Z"), newYork))
    }

    @Test
    fun atMidnightTheNextOneIsADayAway() {
        assertEquals(24L * 3_600_000, ComplicationRefresh.millisUntilNextMidnight(Instant.parse("2026-12-08T05:00:00Z"), newYork))
    }

    @Test
    fun aDaylightSavingDayIsShorter() {
        // 2026-03-08 has 23 hours in New York; 00:00 EST is 05:00Z.
        assertEquals(23L * 3_600_000, ComplicationRefresh.millisUntilNextMidnight(Instant.parse("2026-03-08T05:00:00Z"), newYork))
    }
}
