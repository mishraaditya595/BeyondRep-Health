package `in`.beyondrep.app.widgets

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset

class RefreshTimeTest {
    private val full: Snapshot = run {
        val json = checkNotNull(javaClass.classLoader!!.getResourceAsStream("valid/full.json"))
            .use { String(it.readBytes(), Charsets.UTF_8) }
        checkNotNull(SnapshotReader.parse(json))
    }

    @Test
    fun earliestOfExpiryAndSunday() {
        // Expiry 2026-12-05T00:00Z is past, so the Sunday rollover wins.
        val now = Instant.parse("2026-12-05T10:00:00Z")
        assertEquals(Instant.parse("2026-12-06T00:00:00Z"), RefreshTime.next(full, now, ZoneOffset.UTC))
    }

    @Test
    fun expiryWinsWhenItIsSooner() {
        val now = Instant.parse("2026-12-04T10:40:00Z")
        assertEquals(Instant.parse("2026-12-05T00:00:00Z"), RefreshTime.next(full, now, ZoneOffset.UTC))
    }

    @Test
    fun sundayIsLocalMidnightAndStrictlyAfterNow() {
        val zone = ZoneId.of("Asia/Kolkata")
        // Sunday 2026-12-06 00:00 in Kolkata is 2026-12-05T18:30Z; now is exactly then.
        val now = Instant.parse("2026-12-05T18:30:00Z")
        assertEquals(Instant.parse("2026-12-12T18:30:00Z"), RefreshTime.next(full, now, zone))
    }

    @Test
    fun nullWithoutSnapshot() {
        assertNull(RefreshTime.next(null, Instant.parse("2026-12-05T10:00:00Z"), ZoneOffset.UTC))
    }
}
